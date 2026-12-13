import Combine
import Foundation

// Lifetime word-count milestones: a line at 1,000, 10,000 and 100,000 words, then at every million
// (Atin, 2026-12-13: a million is rare, and ten million is too far from one to wait for). The
// count only goes up. Deleting history or resetting the stats never lowers it and never un-crosses
// a line.

/// The lines and the arithmetic around them. Pure, so it is safe from any thread.
nonisolated enum WordMilestones {
    /// The lines before the first million.
    static let early = [1_000, 10_000, 100_000]
    static let million = 1_000_000
    /// One step across more million lines than this is not a real history (a billion words at
    /// once): only the highest are kept, so a corrupt count can never ask for trillions of lines.
    static let mostLinesAtOnce = 1_000

    /// The lines `t` with `old < t <= new`, ascending. Empty when `new <= old`.
    static func crossed(from old: Int, to new: Int) -> [Int] {
        guard new > old else { return [] }
        var lines = Self.early.filter { $0 > old && $0 <= new }
        let last = new / Self.million
        var first = max(old, 0) / Self.million + 1
        if last >= first {
            first = max(first, last - Self.mostLinesAtOnce + 1)
            lines.append(contentsOf: (first...last).map { $0 * Self.million })
        }
        return lines
    }

    /// The smallest line above `count`. `Int.max` once no line above it fits.
    static func next(after count: Int) -> Int {
        if let early = Self.early.first(where: { $0 > count }) {
            return early
        }
        let (next, overflow) = (count / Self.million + 1).multipliedReportingOverflow(by: Self.million)
        return overflow ? Int.max : next
    }

    /// Whether the line turns the whole grin gold: the millionth word, the ten millionth, the
    /// hundred millionth, and each power of ten after (Atin, 2026-12-13). Every other line
    /// celebrates in ink.
    static func isGold(_ threshold: Int) -> Bool {
        guard threshold >= Self.million else { return false }
        var value = threshold
        while value % 10 == 0 {
            value /= 10
        }
        return value == 1
    }

    /// The number with comma-grouped digits ("1,000,000"). Fixed grouping, not locale dependent:
    /// the placard is monospaced and reads the same everywhere.
    static func label(_ threshold: Int) -> String {
        let digits = Array(String(threshold.magnitude))
        var grouped = ""
        for (offset, digit) in digits.enumerated() {
            if offset > 0, (digits.count - offset) % 3 == 0 {
                grouped.append(",")
            }
            grouped.append(digit)
        }
        return threshold < 0 ? "-" + grouped : grouped
    }
}

/// A line the lifetime count has crossed.
nonisolated struct WordMilestoneRecord: Codable, Equatable, Sendable, Identifiable {
    enum Source: String, Codable, Sendable {
        /// Crossed by a dictation.
        case dictation
        /// Found in the history at launch or after a restore, and never celebrated.
        case history
    }

    let threshold: Int
    let reachedAt: Date
    let source: Source

    var id: Int {
        self.threshold
    }
}

/// The lifetime word counter and its ledger of crossed lines, in `defaults`.
///
/// `defaults` is injectable so tests never touch the app's own counter. Only the shared history
/// store reconciles into `shared`.
@MainActor
final class WordMilestoneStore: ObservableObject {
    /// The app's counter. In the XCTest host it lives in memory only: tests restore sample
    /// histories into the shared history store and drive dictations, and none of that belongs in
    /// the Debug build's own counter, which could never count back down.
    static let shared = WordMilestoneStore(defaults: TestHostQuietMode.isActive ? nil : .standard)

    private enum Keys {
        static let lifetimeWords = "WordMilestoneLifetimeWords"
        static let records = "WordMilestoneRecords"
        static let pendingCelebration = "WordMilestonePendingCelebration"
    }

    /// The count and the crossed lines, as the Stats page shows them.
    struct Ledger: Equatable {
        var lifetimeWords: Int
        var records: [WordMilestoneRecord]
    }

    /// Nil keeps everything in memory.
    private let defaults: UserDefaults?
    private let settleDelay: TimeInterval
    private var ledgerWork: DispatchWorkItem?

    /// Every word dictated since the counter began, plus whatever the history held when it was
    /// seeded. Only goes up. Not published: it changes on a dictation's stop path (see `ledger`).
    private(set) var lifetimeWords: Int

    /// The lines crossed, ascending by threshold.
    private(set) var records: [WordMilestoneRecord]

    /// What the Stats page observes. A dictation's words land here `settleDelay` after it, as the
    /// stats snapshot's do, so an open page never re-renders on the stop path before the paste.
    /// A reconcile with the history shows at once.
    @Published private(set) var ledger: Ledger

    /// The line to celebrate once the dictation that crossed it has been delivered. It stays
    /// until the user has closed its pop (`clearPendingCelebration`), and survives a relaunch.
    private(set) var pendingCelebration: Int?

    init(defaults: UserDefaults? = .standard, settleDelay: TimeInterval = 1) {
        self.defaults = defaults
        self.settleDelay = settleDelay
        let decoded: [WordMilestoneRecord] = defaults?.data(forKey: Keys.records)
            .flatMap { try? JSONDecoder().decode([WordMilestoneRecord].self, from: $0) } ?? []
        var seen = Set<Int>()
        let records = decoded
            .filter { seen.insert($0.threshold).inserted }
            .sorted { $0.threshold < $1.threshold }
        self.records = records
        // A recorded line means the count reached it, whatever the stored count says.
        let lifetimeWords = max(defaults?.integer(forKey: Keys.lifetimeWords) ?? 0, records.last?.threshold ?? 0, 0)
        self.lifetimeWords = lifetimeWords
        self.ledger = Ledger(lifetimeWords: lifetimeWords, records: records)
        let pending = defaults?.integer(forKey: Keys.pendingCelebration) ?? 0
        self.pendingCelebration = pending > 0 ? pending : nil
    }

    /// Adds the words of a dictation. Returns the highest line it crossed, which is now the
    /// pending celebration, or nil when it crossed none. Several lines crossed at once are all
    /// recorded with the same date; only the highest is celebrated.
    @discardableResult
    func recordDictation(words: Int, at date: Date = Date()) -> Int? {
        guard words > 0 else { return nil }
        let old = self.lifetimeWords
        let (sum, overflow) = old.addingReportingOverflow(words)
        let new = overflow ? Int.max : sum
        let lines = WordMilestones.crossed(from: old, to: new).filter { !self.hasRecord(for: $0) }
        // The lines before the count: a recorded line vouches for the count when the app next
        // starts, never the other way round.
        if !lines.isEmpty {
            self.insert(lines.map { WordMilestoneRecord(threshold: $0, reachedAt: date, source: .dictation) })
        }
        self.lifetimeWords = new
        self.defaults?.set(new, forKey: Keys.lifetimeWords)
        self.scheduleLedger()

        guard let highest = lines.last else { return nil }
        self.pendingCelebration = highest
        self.defaults?.set(highest, forKey: Keys.pendingCelebration)
        for line in lines {
            DebugLogger.shared.info(
                "WORD_MILESTONE crossed threshold=\(line) lifetime=\(new) source=dictation",
                source: "WordMilestones"
            )
        }
        return highest
    }

    /// Counts the words of `text` exactly as the history does, and adds them.
    @discardableResult
    func recordDictation(text: String, at date: Date = Date()) -> Int? {
        self.recordDictation(words: TranscriptionHistoryStore.countWords(in: text), at: date)
    }

    /// Raises the lifetime count to the history's word total when the history holds more, and
    /// records the lines that passes, silently: each line's date is that of the history entry
    /// that crossed it, and nothing is celebrated. This seeds a fresh install from its history.
    /// It also puts back any line the count has reached that the stored ledger lost (damaged
    /// records beside a good count), dated from the history where the history reaches it.
    /// Never lowers anything, so a smaller or emptied history changes nothing.
    func reconcile(withHistory entries: [TranscriptionHistoryEntry]) {
        var total = 0
        for entry in entries {
            total += entry.wordCount
        }
        let old = self.lifetimeWords
        let lines = WordMilestones.crossed(from: 0, to: max(old, total)).filter { !self.hasRecord(for: $0) }
        guard total > old || !lines.isEmpty else { return }

        if !lines.isEmpty {
            let dates = Self.crossingDates(of: lines, in: entries)
            self.insert(lines.map {
                WordMilestoneRecord(threshold: $0, reachedAt: dates[$0] ?? Date(), source: .history)
            })
        }
        if total > old {
            self.lifetimeWords = total
            self.defaults?.set(total, forKey: Keys.lifetimeWords)
        }
        self.publishLedger()
        DebugLogger.shared.info(
            "WORD_MILESTONE reconciled lifetime=\(self.lifetimeWords) added=\(lines.count)",
            source: "WordMilestones"
        )
    }

    /// The user closed the pop for `threshold`: it is no longer pending (also on disk). A higher
    /// line that became pending meanwhile stays.
    func clearPendingCelebration(_ threshold: Int) {
        guard self.pendingCelebration == threshold else { return }
        self.pendingCelebration = nil
        self.defaults?.removeObject(forKey: Keys.pendingCelebration)
    }

    // MARK: - Private

    /// Publishes the ledger once the dictation has settled; a burst of dictations publishes once.
    private func scheduleLedger() {
        self.ledgerWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.publishLedger() }
        self.ledgerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + self.settleDelay, execute: work)
    }

    private func publishLedger() {
        self.ledgerWork?.cancel()
        self.ledgerWork = nil
        let ledger = Ledger(lifetimeWords: self.lifetimeWords, records: self.records)
        if ledger != self.ledger {
            self.ledger = ledger
        }
    }

    private func hasRecord(for threshold: Int) -> Bool {
        self.records.contains { $0.threshold == threshold }
    }

    private func insert(_ added: [WordMilestoneRecord]) {
        self.records = (self.records + added).sorted { $0.threshold < $1.threshold }
        if let data = try? JSONEncoder().encode(self.records) {
            self.defaults?.set(data, forKey: Keys.records)
        }
    }

    /// For each of `lines` (ascending), the timestamp of the entry whose words took the running
    /// sum, oldest first, to that line. The history is newest first, but the order is checked
    /// rather than assumed.
    private static func crossingDates(of lines: [Int], in entries: [TranscriptionHistoryEntry]) -> [Int: Date] {
        let ordered: [TranscriptionHistoryEntry]
        if entries.count < 2 || zip(entries, entries.dropFirst()).allSatisfy({ $0.timestamp >= $1.timestamp }) {
            ordered = entries.reversed()
        } else if zip(entries, entries.dropFirst()).allSatisfy({ $0.timestamp <= $1.timestamp }) {
            ordered = entries
        } else {
            ordered = entries.sorted { $0.timestamp < $1.timestamp }
        }

        var dates: [Int: Date] = [:]
        var pending = lines[...]
        var running = 0
        for entry in ordered {
            running += entry.wordCount
            while let line = pending.first, running >= line {
                dates[line] = entry.timestamp
                pending = pending.dropFirst()
            }
            if pending.isEmpty { break }
        }
        return dates
    }
}
