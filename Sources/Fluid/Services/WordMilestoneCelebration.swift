import Foundation

/// Where a lifetime word-count milestone turns into a pop. The store decides which line was
/// crossed; this fires it at the right moment and keeps the presenter replaceable.
@MainActor
final class WordMilestoneCelebration {
    static let shared = WordMilestoneCelebration()

    enum Source: String {
        case dictation
        case debug
        case replay
    }

    /// Shows the pop, then tells `finished`, once, whether the user closed it with a click (false
    /// when it could not show, or when something took its place first). Tests replace it.
    var presenter: (_ threshold: Int, _ source: Source, _ finished: @escaping (Bool) -> Void) -> Void = { threshold, _, finished in
        WordMilestonePopController.shared.present(threshold: threshold, finished: finished)
    }

    /// The pending line whose pop is on its way or waiting for its click, so a later delivery does
    /// not restart it.
    private var inFlight: Int?

    /// A dictation's text was delivered: shows the pending celebration, if any. The line stays
    /// pending until the user has closed its pop: one that could not show, or that a card or a
    /// relaunch took away before the click, comes back with the next delivered dictation, so
    /// nobody misses a line.
    func dictationDelivered() {
        let store = WordMilestoneStore.shared
        guard let threshold = store.pendingCelebration, threshold != self.inFlight else { return }
        self.inFlight = threshold
        self.log(threshold, .dictation)
        self.presenter(threshold, .dictation) { [weak self] played in
            if self?.inFlight == threshold {
                self?.inFlight = nil
            }
            if played {
                store.clearPendingCelebration(threshold)
            } else {
                DebugLogger.shared.info("WORD_MILESTONE celebration kept threshold=\(threshold)", source: "WordMilestones")
            }
        }
    }

    /// Shows the pop for `threshold` now, whatever the store holds: the debug trigger and the
    /// Stats replay. It changes nothing in the store. In the app-hosted tests the pop's panel
    /// shows nothing.
    func celebrate(threshold: Int, source: Source) {
        self.log(threshold, source)
        self.presenter(threshold, source) { _ in }
    }

    private func log(_ threshold: Int, _ source: Source) {
        DebugLogger.shared.info(
            "WORD_MILESTONE celebrate threshold=\(threshold) source=\(source.rawValue)",
            source: "WordMilestones"
        )
    }
}
