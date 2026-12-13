import AppKit
import Combine
import SwiftUI

// The word-milestone pop (prototype: design/visual-language/prototypes/datasheet/milestones.html,
// round 2; Atin, 2026-12-13: "full gold is really cool", the words on top, "you have now spoken
// N words" with the letters filling in, the mouth under them, no fast chatter, a slower fill).
//
// A card the pill's width, shown above the pill's place right after the dictation that crossed a
// line was pasted. The words type themselves in, the number in gold; under them gold runs the
// icon's grin a tooth at a time (the top row left to right, then around the bottom row right to
// left), the jaw opening as it goes; then the jaw bites once and laughs twice, slowly.
//
// On a gold line (the millionth word, the ten millionth, the hundred millionth: Atin, 2026-12-13)
// the gold stays, tooth after tooth, until the whole grin is gold, and the placard goes gold with
// the last one. On every other line one gold tooth travels the same run and nothing stays behind
// it. Everything is stepped, as the rest of the overlay is: the card is redrawn only at the
// moments something changes (about sixty times in all), never on a frame clock.
//
// The finished card stays until it is clicked (Atin, 2026-12-13: "you need to click it to close"):
// a line comes once in a million words, and nobody should miss it for looking at the text they
// just pasted. A click on the card fades it out; nothing else of the user's is taken.
//
// "Right after" holds when a traced dictation pastes the text. A crossing whose text goes another
// way (MouthKeys itself in front, Cancel after the stop, Reprocess, Undo AI) keeps its celebration
// for the next dictation that is pasted, and so does one a recovery card cut short.

/// What the pop shows at one instant.
struct WordMilestonePopFrame: Equatable {
    /// Characters of the sentence typed so far.
    var typed: Int
    /// The gold beyond the mark's one gold tooth.
    var gilding: DatasheetGrinGilding
    /// The lower jaw's drop, 0 (closed) to `DatasheetGrinGeometry.maxJaw`.
    var jaw: CGFloat
    /// The placard is gold: orange with ink words.
    var placardIsGold: Bool
    var showsBrackets: Bool
}

/// The pop's timing, as a pure function of the time since it appeared. After `settledAt` nothing
/// changes: the card waits for its click (`WordMilestonePopController`).
enum WordMilestoneChoreography {
    static let prefix = "You have now spoken "
    static let suffix = " words"

    /// The words type in at this pace, and the number's digits a little slower.
    static let proseStep: TimeInterval = 0.028
    static let digitStep: TimeInterval = 0.055
    /// The gold run: one tooth every 80 ms, 14 teeth (the icon's grin, seven a jaw).
    static let toothStep: TimeInterval = 0.080
    static let teeth = 7
    /// After the bite the jaw laughs twice: open and closed, a quarter second each.
    static let laughStep: TimeInterval = 0.25
    /// A step is drawn this long after its moment, so rounding can never show the step before it.
    static let stepSlack: TimeInterval = 0.001

    static func number(_ threshold: Int) -> String {
        WordMilestones.label(threshold)
    }

    static func sentence(_ threshold: Int) -> String {
        self.prefix + self.number(threshold) + self.suffix
    }

    /// The number starts typing, and the gold run starts with it.
    static var numberAt: TimeInterval {
        Double(self.prefix.count) * self.proseStep
    }

    /// The whole sentence is on the placard.
    static func typedAt(_ threshold: Int) -> TimeInterval {
        self.numberAt + Double(self.number(threshold).count) * self.digitStep + Double(self.suffix.count) * self.proseStep
    }

    /// The run reaches its last tooth: on a gold line the whole grin is gold from here.
    static var runEndsAt: TimeInterval {
        self.numberAt + Double(2 * self.teeth) * self.toothStep
    }

    /// The last laugh has closed: the finished card, which changes no more.
    static var settledAt: TimeInterval {
        self.runEndsAt + 4 * self.laughStep
    }

    /// The moments the picture changes, ascending from 0. The pop is drawn at these (plus
    /// `stepSlack`) and at no other time.
    static func changeTimes(threshold: Int, reducedMotion: Bool = false) -> [TimeInterval] {
        guard !reducedMotion else { return [0] }
        let digits = self.number(threshold).count
        let numberDone = self.numberAt + Double(digits) * self.digitStep
        var times: [TimeInterval] = [0]
        times += (1...self.prefix.count).map { Double($0) * self.proseStep }
        times += (1...digits).map { self.numberAt + Double($0) * self.digitStep }
        times += (1...self.suffix.count).map { numberDone + Double($0) * self.proseStep }
        times += (0..<2 * self.teeth).map { self.numberAt + Double($0) * self.toothStep }
        times += (0...4).map { self.runEndsAt + Double($0) * self.laughStep }
        times.sort()
        // Two changes at the same moment are one redraw.
        return times.reduce(into: []) { kept, time in
            if let last = kept.last, time - last < self.stepSlack { return }
            kept.append(time)
        }
    }

    static func frame(at time: TimeInterval, threshold: Int, reducedMotion: Bool = false) -> WordMilestonePopFrame {
        let sentenceLength = self.sentence(threshold).count
        let isGoldLine = WordMilestones.isGold(threshold)
        if reducedMotion {
            return WordMilestonePopFrame(
                typed: sentenceLength,
                gilding: isGoldLine ? .run(2 * self.teeth) : .brand,
                jaw: 0,
                placardIsGold: isGoldLine,
                showsBrackets: true
            )
        }

        let t = max(0, time)
        let runEnded = t >= self.runEndsAt
        // The run's step: 0 for the first tooth, 13 for the last.
        let runStep = t < self.numberAt ? -1 : min(2 * self.teeth - 1, Int((t - self.numberAt) / self.toothStep))

        let jaw: CGFloat
        if runEnded {
            // The bite, then two slow laughs.
            let beat = Int((t - self.runEndsAt) / self.laughStep)
            jaw = beat == 1 || beat == 3 ? DatasheetGrinGeometry.maxJaw : 0
        } else if runStep >= 0 {
            // The jaw opens a step for every two teeth of the upper row, and stays open.
            jaw = min(DatasheetGrinGeometry.maxJaw, CGFloat(min(runStep, self.teeth - 1) / 2))
        } else {
            jaw = 0
        }

        let gilding: DatasheetGrinGilding
        if runStep < 0 {
            gilding = .brand
        } else if isGoldLine {
            gilding = .run(runStep + 1)
        } else {
            // One tooth travels the run; at its end only the mark's own gold tooth is left.
            gilding = runEnded ? .brand : .travelling(runStep)
        }

        return WordMilestonePopFrame(
            typed: self.typedCount(at: t, threshold: threshold),
            gilding: gilding,
            jaw: jaw,
            placardIsGold: runEnded && isGoldLine,
            showsBrackets: runEnded
        )
    }

    private static func typedCount(at t: TimeInterval, threshold: Int) -> Int {
        let digits = self.number(threshold).count
        if t < self.numberAt {
            return min(self.prefix.count, Int(t / self.proseStep))
        }
        let numberDone = self.numberAt + Double(digits) * self.digitStep
        if t < numberDone {
            return self.prefix.count + min(digits, Int((t - self.numberAt) / self.digitStep))
        }
        return self.prefix.count + digits + min(self.suffix.count, Int((t - numberDone) / self.proseStep))
    }
}

/// One frame of the pop: the placard with the words, and the icon's tile with the grin.
struct WordMilestonePopCard: View {
    let threshold: Int
    let frame: WordMilestonePopFrame

    @Environment(\.datasheetPalette) private var palette

    static let width = DatasheetTheme.Metrics.pillWidth
    /// Inside the surface's 1 px edge: the placard (its bottom rule included) and the tile.
    static let placardHeight: CGFloat = 43
    static let tileHeight: CGFloat = 111
    static let height = placardHeight + tileHeight + 2 * DatasheetTheme.Metrics.edgeWidth
    private static let grinWidth: CGFloat = 132
    private static let grinHeight: CGFloat = 78
    private static let caret = CGSize(width: 7, height: 15)
    private static let caretGap: CGFloat = 1
    /// The app icon's tile (DESIGN.md §17): ink in both appearances.
    private static let tile = DatasheetTheme.Palette.dark.surface

    var body: some View {
        VStack(spacing: 0) {
            self.placard
            Rectangle()
                .fill(Self.tile)
                .frame(height: Self.tileHeight)
                .overlay {
                    // The grin's frame keeps room for the jaw to drop; lowered by half of it, the
                    // closed mouth sits in the middle of the tile.
                    DatasheetGrin(jaw: self.frame.jaw, gilding: self.frame.gilding)
                        .frame(width: Self.grinWidth, height: Self.grinHeight)
                        .offset(y: 4)
                        .environment(\.datasheetPalette, .dark)
                }
        }
        // The surface draws its edge behind its content: leave it showing all round.
        .padding(DatasheetTheme.Metrics.edgeWidth)
        .frame(width: Self.width, height: Self.height)
        .datasheetSurface()
        .datasheetBracket(.card, visible: self.frame.showsBrackets)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WordMilestoneChoreography.sentence(self.threshold))
    }

    private var placard: some View {
        let isGold = self.frame.placardIsGold
        let sentence = WordMilestoneChoreography.sentence(self.threshold)
        let isTyping = self.frame.typed < sentence.count
        return ZStack(alignment: .leading) {
            // The whole sentence and the caret's room hold the width, so the typed words never move.
            HStack(spacing: Self.caretGap) {
                Text(self.styled(typed: sentence.count))
                Color.clear.frame(width: Self.caret.width, height: Self.caret.height)
            }
            .hidden()
            HStack(spacing: Self.caretGap) {
                Text(self.styled(typed: self.frame.typed))
                Rectangle()
                    .fill(self.palette.accent)
                    .frame(width: Self.caret.width, height: Self.caret.height)
                    .opacity(isTyping ? 1 : 0)
            }
        }
        .lineLimit(1)
        .fixedSize()
        // The caret's room trails the sentence; the same room ahead of it centres the words.
        .padding(.leading, Self.caret.width + Self.caretGap)
        .frame(maxWidth: .infinity)
        .frame(height: Self.placardHeight)
        .background(isGold ? self.palette.accent : self.palette.surface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(isGold ? self.palette.accent : self.palette.ruleSoft).frame(height: 1)
        }
    }

    /// The first `typed` characters of the sentence: prose in SF Pro, the number mono and gold.
    private func styled(typed: Int) -> AttributedString {
        let prefix = WordMilestoneChoreography.prefix
        let number = WordMilestoneChoreography.number(self.threshold)
        let suffix = WordMilestoneChoreography.suffix
        let role = DatasheetTheme.Typography.deliveredHeadline
        let words = self.frame.placardIsGold ? self.palette.onAccent : self.palette.text

        var lead = AttributedString(String(prefix.prefix(typed)))
        lead.font = role.font
        lead.foregroundColor = words
        var digits = AttributedString(String(number.prefix(max(0, typed - prefix.count))))
        digits.font = .system(size: role.size, weight: role.weight, design: .monospaced)
        digits.foregroundColor = self.frame.placardIsGold ? self.palette.onAccent : self.palette.accent
        var tail = AttributedString(String(suffix.prefix(max(0, typed - prefix.count - number.count))))
        tail.font = role.font
        tail.foregroundColor = words
        return lead + digits + tail
    }
}

/// The pop on screen: the frame the panel's steps set.
@MainActor
final class WordMilestonePopModel: ObservableObject {
    let threshold: Int
    @Published var frame: WordMilestonePopFrame

    init(threshold: Int, frame: WordMilestonePopFrame) {
        self.threshold = threshold
        self.frame = frame
    }
}

/// The pop, live: the card for the model's frame. The whole card is one button that closes it.
struct WordMilestonePopView: View {
    @ObservedObject var model: WordMilestonePopModel
    let floatShadow: DatasheetFloatShadow.State
    let onClose: () -> Void

    /// The room around the card, as the pill's window keeps: the brackets, the drop rule and the
    /// outer border draw in it, and the rest is clear. Clear pixels pass a click to the app
    /// beneath; a click on anything painted closes the pop, since the whole frame is the button.
    static let insets = DatasheetTheme.Metrics.windowInsets
    static let size = CGSize(
        width: WordMilestonePopCard.width + insets.leading + insets.trailing,
        height: WordMilestonePopCard.height + insets.top + insets.bottom
    )

    /// The card as it is: no highlight and no dimming while pressed.
    private struct CardButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.contentShape(Rectangle())
        }
    }

    var body: some View {
        Button(action: self.onClose) {
            WordMilestonePopCard(threshold: self.model.threshold, frame: self.model.frame)
                .datasheetFloatShadowSource(self.floatShadow)
                .padding(Self.insets)
                .frame(width: Self.size.width, height: Self.size.height)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(WordMilestoneChoreography.sentence(self.model.threshold))
        .accessibilityHint("Closes this")
    }
}

// MARK: - Panel

/// Shows the pop in a panel of its own, above the pill's place, until it is clicked.
///
/// The panel takes one thing from the user: a click on the card, which closes it. It cannot
/// become key or main and never activates the app, so the keyboard stays where it was; the
/// transparent margin around the card passes clicks to the app beneath (the panel never sets
/// `ignoresMouseEvents`, and its shadow is a click-through child panel, as the cards' are). It is
/// ordered in only after the stop pipeline has handed its text to the typing worker, so it cannot
/// delay a paste. A new dictation is not blocked: the pill shows as always, under it, and the pop
/// costs the main thread one small redraw per step and nothing once it has settled. Closed, the
/// panel goes clear and drops its content at once (neither is window-list work), and leaves the
/// window list only after an idle wait, as the pill parks. It gives way at once to a recovery
/// card, the history card and the microphone card, which open in the same place.
@MainActor
final class WordMilestonePopController {
    static let shared = WordMilestonePopController()

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool {
            false
        }

        override var canBecomeMain: Bool {
            false
        }
    }

    private enum Stage {
        /// Nothing on screen.
        case idle
        /// Playing, or settled and waiting for its click.
        case showing
        /// Clicked: fading out, inert.
        case closing
    }

    private typealias Pop = WordMilestoneChoreography

    private var panel: Panel?
    /// The card's floating shadow (DESIGN.md §6), in its own click-through panel under the pop's.
    /// Made with the first pop: the cards touch `shared` to make a pop yield, and that alone must
    /// not create a window.
    private lazy var floatShadow = DatasheetFloatShadow { state in DatasheetFloatShadowView(state: state).datasheetPalette() }
    private var generation: UInt64 = 0
    private var steps: [DispatchWorkItem] = []
    /// Told once per pop whether the user closed it (true), or it went another way (false).
    private var finished: ((Bool) -> Void)?
    private var stage = Stage.idle

    /// A pop is on screen.
    var isShowing: Bool {
        self.stage != .idle
    }

    private init() {
        // A pop can wait a long time for its click: when the displays change it moves back above
        // the pill's place, as the pill does, or gives way if its screen is gone.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    private func screensChanged() {
        guard self.stage == .showing, let panel = self.panel else { return }
        guard let screen = panel.screen ?? Self.screen() else {
            self.dismiss()
            return
        }
        panel.setFrame(Self.frame(on: screen), display: false)
    }

    /// The gap between the pill's top and the card, as the history card keeps.
    private static let gapAbovePill = DatasheetTheme.Metrics.historyGapAboveOverlay
    /// How long the cleared panel waits before it leaves the window list: the next dictation may
    /// start or stop in the seconds after a pop, and window-list work must not land there
    /// (`BottomOverlayWindowController.idleParkingDelay`).
    static var orderOutDelay: TimeInterval = 8

    /// Shows the pop for `threshold`. `finished` hears, once, whether the user saw it out: true
    /// when they closed it with a click, false when it could not show or something took its place
    /// first (a card, another pop, a display that went away).
    func present(threshold: Int, finished: @escaping (_ played: Bool) -> Void = { _ in }) {
        guard !TestHostQuietMode.isActive else {
            finished(false)
            return
        }
        // Window work waits for the stop pipeline's handoff (StopPipelineWindowWork).
        StopPipelineWindowWork.afterHandoff { [weak self] in
            guard let self else { return }
            self.show(threshold: threshold, finished: finished)
        }
    }

    /// Takes the pop off screen now: something else opens where it is.
    func dismiss() {
        guard self.isShowing else { return }
        self.endCurrent()
        self.panel?.orderOut(nil)
        DebugLogger.shared.info("WORD_MILESTONE pop closed reason=yielded", source: "WordMilestones")
    }

    private func show(threshold: Int, finished: @escaping (Bool) -> Void) {
        guard !DeliveryFailureOverlayController.shared.isVisible else {
            DebugLogger.shared.info("WORD_MILESTONE pop skipped threshold=\(threshold) reason=card", source: "WordMilestones")
            finished(false)
            return
        }
        guard let screen = Self.screen() else {
            DebugLogger.shared.info("WORD_MILESTONE pop skipped threshold=\(threshold) reason=no_screen", source: "WordMilestones")
            finished(false)
            return
        }
        // A pop still up gives way to this one.
        self.endCurrent()
        let generation = self.generation
        let panel = self.panel ?? self.makePanel()
        self.panel = panel

        let reducedMotion = DatasheetTheme.Motion.isReduced
        let model = WordMilestonePopModel(
            threshold: threshold,
            frame: Pop.frame(at: 0, threshold: threshold, reducedMotion: reducedMotion)
        )
        // A fresh hosting view per pop; it reports its own surface to the shadow when it lays out.
        self.floatShadow.state.surface = nil
        let root = WordMilestonePopView(model: model, floatShadow: self.floatShadow.state) { [weak self] in
            self?.closeFromClick(threshold: threshold, generation: generation)
        }
        let hostingView = NSHostingView(rootView: root.datasheetPalette())
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = .clear
        panel.contentView = hostingView
        panel.setFrame(Self.frame(on: screen), display: false)
        // Opaque from the first frame: a zero-length group supersedes a fade still on the animator.
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0
            panel.animator().alphaValue = 1
        }, completionHandler: nil)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        self.stage = .showing
        self.finished = finished

        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: Pop.sentence(threshold),
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
        DebugLogger.shared.info(
            "WORD_MILESTONE pop shown threshold=\(threshold) reducedMotion=\(reducedMotion)",
            source: "WordMilestones"
        )

        // One redraw per step, each for its own moment, so a busy main thread only makes a step
        // late. After the last one nothing runs: the card waits for its click.
        for time in Pop.changeTimes(threshold: threshold, reducedMotion: reducedMotion) where time > 0 {
            self.step(after: time, generation: generation) {
                model.frame = Pop.frame(at: time + Pop.stepSlack, threshold: threshold)
            }
        }
    }

    private func step(after delay: TimeInterval, generation: UInt64, _ work: @escaping () -> Void) {
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == generation else { return }
            work()
        }
        self.steps.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// The card was clicked: it fades out over 120 ms (a cut under reduced motion) and is gone.
    /// The fade is the window server's; nothing is drawn for it.
    private func closeFromClick(threshold: Int, generation: UInt64) {
        guard self.stage == .showing, self.generation == generation, let panel = self.panel else { return }
        self.stage = .closing
        self.report(played: true)
        self.cancelSteps()
        DebugLogger.shared.info("WORD_MILESTONE pop closed threshold=\(threshold) reason=click", source: "WordMilestones")
        guard !DatasheetTheme.Motion.isReduced else {
            // A cut, on the next main-queue turn: the hosting view is not dropped from inside its
            // own button's action.
            self.step(after: 0, generation: generation) { [weak self] in
                self?.finish(generation: generation)
            }
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = DatasheetTheme.Motion.dismiss
            context.timingFunction = CAMediaTimingFunction(name: .linear)
            panel.animator().alphaValue = 0
        }, completionHandler: nil)
        self.step(after: DatasheetTheme.Motion.dismiss + 0.03, generation: generation) { [weak self] in
            self?.finish(generation: generation)
        }
    }

    /// The pop is over: clear at once, out of the window list later.
    private func finish(generation: UInt64) {
        self.clear()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.orderOutDelay) { [weak self] in
            StopPipelineWindowWork.afterHandoff { [weak self] in
                guard let self, self.generation == generation, !self.isShowing else { return }
                self.panel?.orderOut(nil)
            }
        }
    }

    /// Ends the pop on screen, if any: its steps are dropped and it is told the user did not close
    /// it (unless their click already did).
    private func endCurrent() {
        self.generation &+= 1
        self.report(played: false)
        self.clear()
    }

    private func cancelSteps() {
        self.steps.forEach { $0.cancel() }
        self.steps.removeAll()
    }

    /// Nothing left to draw: the panel goes clear and drops its SwiftUI content. Neither changes
    /// the window list.
    private func clear() {
        self.cancelSteps()
        self.stage = .idle
        self.panel?.alphaValue = 0
        self.panel?.contentView = nil
        self.floatShadow.state.surface = nil
    }

    private func report(played: Bool) {
        let finished = self.finished
        self.finished = nil
        finished?(played)
    }

    private func makePanel() -> Panel {
        let panel = Panel(
            contentRect: NSRect(origin: .zero, size: WordMilestonePopView.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // No window-server shadow (it would rim the brackets); the floating shadow is its own
        // click-through panel. `ignoresMouseEvents` is never set: set even once, it makes the
        // transparent margin take clicks for good (BottomOverlayWindowController).
        panel.hasShadow = false
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        self.floatShadow.attach(to: panel)
        return panel
    }

    /// The screen the pill is on, or would be on.
    private static func screen() -> NSScreen? {
        if let pill = BottomOverlayWindowController.shared.presentedFrame,
           let screen = NSScreen.screens.first(where: { $0.frame.intersects(pill) })
        {
            return screen
        }
        return OverlayScreenResolver.screenForCurrentPointer()
    }

    /// The panel's frame: the card centred on the pill's anchor, `gapAbovePill` above the pill's
    /// top, and inside the screen's visible frame.
    static func frame(on screen: NSScreen) -> NSRect {
        let size = WordMilestonePopView.size
        let insets = WordMilestonePopView.insets
        let pillHeight = DatasheetOverlayGeometry.forSize(SettingsStore.shared.overlaySize).pillHeight
        // Where a pill-only window this wide would sit; its content's bottom edge is the pill's.
        let pillWindow = BottomOverlayWindowController.anchoredOrigin(
            for: NSSize(width: size.width, height: pillHeight + insets.top + insets.bottom),
            on: screen
        )
        let pillTop = pillWindow.y + insets.bottom + pillHeight
        let highest = screen.visibleFrame.maxY - size.height + insets.top
        let y = min(pillTop + self.gapAbovePill - insets.bottom, highest)
        return NSRect(x: pillWindow.x, y: y, width: size.width, height: size.height)
    }
}
