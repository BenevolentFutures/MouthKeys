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

/// The pop's timing, as a pure function of the time since it appeared. The fade at the end is
/// the panel's (`WordMilestonePopController`): 120 ms linear from `fadeAt`.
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
    /// From the end of the run to the start of the fade.
    static let endHold: TimeInterval = 1.75
    /// Reduced motion: the finished card, held this long, then a cut.
    static let reducedHold: TimeInterval = 2.5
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

    static var fadeAt: TimeInterval {
        self.runEndsAt + self.endHold
    }

    /// How long the pop is on screen, its fade included.
    static func duration(reducedMotion: Bool) -> TimeInterval {
        reducedMotion ? self.reducedHold : self.fadeAt + DatasheetTheme.Motion.dismiss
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

/// The pop, live: the card for the model's frame, with its floating shadow.
struct WordMilestonePopView: View {
    @ObservedObject var model: WordMilestonePopModel

    @Environment(\.datasheetPalette) private var palette

    /// The transparent room around the card, for the shadow and the brackets.
    static let margin = DatasheetTheme.Metrics.floatShadowMargin
    static let size = CGSize(
        width: WordMilestonePopCard.width + 2 * margin,
        height: WordMilestonePopCard.height + 2 * margin
    )

    var body: some View {
        WordMilestonePopCard(threshold: self.model.threshold, frame: self.model.frame)
            .background {
                // The one blur (DESIGN.md §6). This panel takes no clicks, so the shadow can live
                // in it.
                Rectangle()
                    .fill(self.palette.surface)
                    .shadow(color: self.palette.floatShadow, radius: self.palette.floatShadowRadius, x: 0, y: self.palette.floatShadowY)
            }
            .frame(width: Self.size.width, height: Self.size.height)
            .allowsHitTesting(false)
    }
}

// MARK: - Panel

/// Shows the pop in a panel of its own, above the pill's place.
///
/// The panel never takes anything from the user: it ignores mouse events from creation (clicks
/// pass to the app beneath), cannot become key or main, never activates the app, and is ordered
/// in only after the stop pipeline has handed its text to the typing worker, so it cannot delay a
/// paste. A new dictation is not blocked: the pill shows as always, under it, and the pop costs
/// the main thread one small redraw per step and nothing in between. When it is over the panel
/// goes clear and drops its content at once (neither is window-list work), and leaves the window
/// list only after an idle wait, as the pill parks. It gives way at once to a recovery card, the
/// history card and the microphone card, which open in the same place.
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

    private typealias Pop = WordMilestoneChoreography

    private var panel: Panel?
    private var generation: UInt64 = 0
    private var steps: [DispatchWorkItem] = []
    /// Told once per pop whether it played to the end of its run.
    private var finished: ((Bool) -> Void)?
    /// A pop is on screen (from its first frame to the end of its fade).
    private(set) var isShowing = false

    /// The gap between the pill's top and the card, as the history card keeps.
    private static let gapAbovePill = DatasheetTheme.Metrics.historyGapAboveOverlay
    /// How long the cleared panel waits before it leaves the window list: the next dictation may
    /// start or stop in the seconds after a pop, and window-list work must not land there
    /// (`BottomOverlayWindowController.idleParkingDelay`).
    static var orderOutDelay: TimeInterval = 8

    /// Shows the pop for `threshold`. `finished` hears, once, whether it played to the end of its
    /// run: false when it could not show, or when something took its place before then.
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
        DebugLogger.shared.info("WORD_MILESTONE pop dismissed reason=yielded", source: "WordMilestones")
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
        // A pop still playing gives way to this one.
        self.endCurrent()
        let generation = self.generation
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel

        let reducedMotion = DatasheetTheme.Motion.isReduced
        let model = WordMilestonePopModel(
            threshold: threshold,
            frame: Pop.frame(at: 0, threshold: threshold, reducedMotion: reducedMotion)
        )
        // A fresh hosting view per pop.
        let hostingView = NSHostingView(rootView: WordMilestonePopView(model: model).datasheetPalette())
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
        self.isShowing = true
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

        // One redraw per step, each for its own moment, so a busy main thread only makes a step late.
        for time in Pop.changeTimes(threshold: threshold, reducedMotion: reducedMotion) where time > 0 {
            self.step(after: time, generation: generation) {
                model.frame = Pop.frame(at: time + Pop.stepSlack, threshold: threshold)
            }
        }
        // The run has ended (the finished card has been up a moment): the pop has been seen.
        self.step(after: reducedMotion ? 0.5 : Pop.runEndsAt, generation: generation) { [weak self] in
            self?.report(played: true)
        }
        if !reducedMotion {
            // The fade is the window server's: nothing is drawn for it.
            self.step(after: Pop.fadeAt, generation: generation) {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = DatasheetTheme.Motion.dismiss
                    context.timingFunction = CAMediaTimingFunction(name: .linear)
                    panel.animator().alphaValue = 0
                }, completionHandler: nil)
            }
        }
        self.step(after: Pop.duration(reducedMotion: reducedMotion), generation: generation) { [weak self] in
            self?.finish(threshold: threshold, generation: generation)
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

    /// The pop is over: clear at once, out of the window list later.
    private func finish(threshold: Int, generation: UInt64) {
        self.clear()
        DebugLogger.shared.info("WORD_MILESTONE pop finished threshold=\(threshold)", source: "WordMilestones")
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.orderOutDelay) { [weak self] in
            StopPipelineWindowWork.afterHandoff { [weak self] in
                guard let self, self.generation == generation, !self.isShowing else { return }
                self.panel?.orderOut(nil)
            }
        }
    }

    /// Ends the pop on screen, if any: its steps are dropped and it is told it did not play
    /// (unless its run had already ended).
    private func endCurrent() {
        self.generation &+= 1
        self.report(played: false)
        self.clear()
    }

    /// Nothing left to draw: the panel goes clear and drops its SwiftUI content. Neither changes
    /// the window list.
    private func clear() {
        self.steps.forEach { $0.cancel() }
        self.steps.removeAll()
        self.isShowing = false
        self.panel?.alphaValue = 0
        self.panel?.contentView = nil
    }

    private func report(played: Bool) {
        let finished = self.finished
        self.finished = nil
        finished?(played)
    }

    private static func makePanel() -> Panel {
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
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        // Never takes a click. Set once here, never toggled.
        panel.ignoresMouseEvents = true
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
        let margin = WordMilestonePopView.margin
        let pillHeight = DatasheetOverlayGeometry.forSize(SettingsStore.shared.overlaySize).pillHeight
        let insets = DatasheetTheme.Metrics.windowInsets
        // Where a pill-only window this wide would sit; its content's bottom edge is the pill's.
        let pillWindow = BottomOverlayWindowController.anchoredOrigin(
            for: NSSize(width: size.width, height: pillHeight + insets.top + insets.bottom),
            on: screen
        )
        let pillTop = pillWindow.y + insets.bottom + pillHeight
        let highest = screen.visibleFrame.maxY - size.height + margin
        let y = min(pillTop + self.gapAbovePill - margin, highest)
        return NSRect(x: pillWindow.x, y: y, width: size.width, height: size.height)
    }
}
