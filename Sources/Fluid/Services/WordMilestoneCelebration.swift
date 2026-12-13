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

    /// Shows the pop. Tests replace it.
    var presenter: (_ threshold: Int, _ source: Source) -> Void = { threshold, _ in
        WordMilestonePopController.shared.present(threshold: threshold)
    }

    /// A dictation's text was delivered: fires the pending celebration, if any.
    func dictationDelivered() {
        guard let threshold = WordMilestoneStore.shared.takePendingCelebration() else { return }
        self.celebrate(threshold: threshold, source: .dictation)
    }

    /// Shows the pop for `threshold` now (the debug trigger and the Stats replay). It changes
    /// nothing in the store. The app-hosted tests never show it.
    func celebrate(threshold: Int, source: Source) {
        DebugLogger.shared.info(
            "WORD_MILESTONE celebrate threshold=\(threshold) source=\(source.rawValue)",
            source: "WordMilestones"
        )
        guard !TestHostQuietMode.isActive else { return }
        self.presenter(threshold, source)
    }
}
