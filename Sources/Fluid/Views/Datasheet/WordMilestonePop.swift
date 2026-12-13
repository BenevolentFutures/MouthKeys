import AppKit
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
// it. Everything is stepped, as the rest of the overlay is.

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
    var opacity: Double
}

/// The pop's timing, as a pure function of the time since it appeared.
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
    /// From full gold to the start of the fade.
    static let goldHold: TimeInterval = 1.75
    /// Reduced motion: the finished card, held this long, then a cut.
    static let reducedHold: TimeInterval = 2.5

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
    static var fullGoldAt: TimeInterval {
        self.numberAt + Double(2 * self.teeth) * self.toothStep
    }

    static var fadeAt: TimeInterval {
        self.fullGoldAt + self.goldHold
    }

    /// How long the pop is on screen, its fade included.
    static func duration(reducedMotion: Bool) -> TimeInterval {
        reducedMotion ? self.reducedHold : self.fadeAt + DatasheetTheme.Motion.dismiss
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
                showsBrackets: true,
                opacity: time < self.reducedHold ? 1 : 0
            )
        }

        let t = max(0, time)
        let isFullGold = t >= self.fullGoldAt
        // The run's step: 0 for the first tooth, 13 for the last.
        let runStep = t < self.numberAt ? -1 : min(2 * self.teeth - 1, Int((t - self.numberAt) / self.toothStep))

        let jaw: CGFloat
        if isFullGold {
            // The bite, then two slow laughs.
            let beat = Int((t - self.fullGoldAt) / self.laughStep)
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
            gilding = isFullGold ? .brand : .travelling(runStep)
        }

        let fade = (t - self.fadeAt) / DatasheetTheme.Motion.dismiss
        return WordMilestonePopFrame(
            typed: self.typedCount(at: t, threshold: threshold),
            gilding: gilding,
            jaw: jaw,
            placardIsGold: isFullGold && isGoldLine,
            showsBrackets: isFullGold,
            opacity: min(1, max(0, 1 - fade))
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

/// The pop, live: the card driven by the clock from `startedAt`, with its floating shadow.
struct WordMilestonePopView: View {
    let threshold: Int
    let startedAt: Date
    let reducedMotion: Bool

    @Environment(\.datasheetPalette) private var palette

    /// The transparent room around the card, for the shadow and the brackets.
    static let margin = DatasheetTheme.Metrics.floatShadowMargin
    static let size = CGSize(
        width: WordMilestonePopCard.width + 2 * margin,
        height: WordMilestonePopCard.height + 2 * margin
    )

    var body: some View {
        TimelineView(.animation) { context in
            let frame = WordMilestoneChoreography.frame(
                at: context.date.timeIntervalSince(self.startedAt),
                threshold: self.threshold,
                reducedMotion: self.reducedMotion
            )
            WordMilestonePopCard(threshold: self.threshold, frame: frame)
                .background {
                    // The one blur (DESIGN.md §6). This panel takes no clicks, so the shadow can
                    // live in it.
                    Rectangle()
                        .fill(self.palette.surface)
                        .shadow(color: self.palette.floatShadow, radius: self.palette.floatShadowRadius, x: 0, y: self.palette.floatShadowY)
                }
                .opacity(frame.opacity)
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
/// paste. A new dictation is not blocked: the pill shows as always, under it. It gives way at once
/// to a recovery card, the history card and the microphone card, which open in the same place.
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

    private var panel: Panel?
    private var generation: UInt64 = 0
    private var dismissWork: DispatchWorkItem?

    /// The gap between the pill's top and the card, as the history card keeps.
    private static let gapAbovePill = DatasheetTheme.Metrics.historyGapAboveOverlay

    var isVisible: Bool {
        self.panel?.isVisible == true
    }

    func present(threshold: Int) {
        guard !TestHostQuietMode.isActive else { return }
        self.generation &+= 1
        let generation = self.generation
        // Window work waits for the stop pipeline's handoff (StopPipelineWindowWork).
        StopPipelineWindowWork.afterHandoff { [weak self] in
            guard let self, self.generation == generation else { return }
            self.show(threshold: threshold, generation: generation)
        }
    }

    /// Takes the pop off screen now: something else opens where it is.
    func dismiss() {
        guard self.isVisible else { return }
        self.generation &+= 1
        self.dismissWork?.cancel()
        self.dismissWork = nil
        self.panel?.orderOut(nil)
        DebugLogger.shared.info("WORD_MILESTONE pop dismissed reason=yielded", source: "WordMilestones")
    }

    private func show(threshold: Int, generation: UInt64) {
        guard !DeliveryFailureOverlayController.shared.isVisible else {
            DebugLogger.shared.info("WORD_MILESTONE pop skipped threshold=\(threshold) reason=card", source: "WordMilestones")
            return
        }
        guard let screen = Self.screen() else { return }
        let panel = self.panel ?? Self.makePanel()
        self.panel = panel

        let reducedMotion = DatasheetTheme.Motion.isReduced
        let root = WordMilestonePopView(threshold: threshold, startedAt: Date(), reducedMotion: reducedMotion)
            .datasheetPalette()
        // A fresh hosting view per pop: the clock starts with it.
        let hostingView = NSHostingView(rootView: root)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = .clear
        panel.contentView = hostingView
        panel.setFrame(Self.frame(on: screen), display: false)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: WordMilestoneChoreography.sentence(threshold),
                .priority: NSAccessibilityPriorityLevel.medium.rawValue,
            ]
        )
        DebugLogger.shared.info(
            "WORD_MILESTONE pop shown threshold=\(threshold) reducedMotion=\(reducedMotion)",
            source: "WordMilestones"
        )

        self.dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            // Off screen by then (the view fades itself); the panel leaves the window list once
            // no stop pipeline is running.
            StopPipelineWindowWork.afterHandoff { [weak self] in
                guard let self, self.generation == generation else { return }
                self.panel?.orderOut(nil)
                DebugLogger.shared.info("WORD_MILESTONE pop finished threshold=\(threshold)", source: "WordMilestones")
            }
        }
        self.dismissWork = work
        let duration = WordMilestoneChoreography.duration(reducedMotion: reducedMotion)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05, execute: work)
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
