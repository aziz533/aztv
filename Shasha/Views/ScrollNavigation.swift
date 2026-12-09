import SwiftUI

// MARK: - Phase 6: vertical scrolling that actually works (Mac + tvOS)
//
// What was broken (reported on Mac, same root on tvOS):
// - The main screens are a vertical ScrollView full of horizontal rows.
//   On Mac there was NO keyboard path at all: arrow keys do nothing on
//   SwiftUI buttons by default, so once focus landed on a card you could
//   not move down or up; Tab was the only way, cycling through every card.
// - A mouse wheel / trackpad over a horizontal row is swallowed by that
//   row's inner ScrollView, so the outer list never scrolls while the
//   pointer is over a row — which is almost everywhere on the home screen.
// - On tvOS, focus could get stuck inside one horizontal row because the
//   rows were not focus sections, so Up/Down had no clear "next row" target.
//
// The fix, in one place so every screen gets it:
// - `verticalScrollInput(point:step:)` on a vertical ScrollView:
//   * Mac: a tiny background NSView installs window-wide local monitors
//     (arrows / PageUp / PageDown / Home / End, plus the wheel). Only the
//     frontmost screen is active — a shared router tracks it, so a pushed
//     detail screen scrolls itself and the list behind it stays still.
//     Typing in a text field is never stolen (first responder is NSText).
//   * tvOS / Mac keyboard fallback: `.onKeyPress` for PageUp / PageDown /
//     Home / End. Plain arrows are left to the tvOS focus engine, which
//     already moves focus (and scrolls) — the rows are `.focusSection()`s
//     so Up/Down always finds the next row.
// - The scroll position is a `Binding<CGPoint>` (`.scrollPosition`), so
//   keyboard, wheel and native scrolling all stay in sync.

enum ScrollKeyAction { case up, down, pageUp, pageDown, top, bottom }

extension View {
    /// Attach directly to a vertical ScrollView. Gives it arrow-key,
    /// PageUp/PageDown/Home/End and (on Mac) mouse-wheel scrolling.
    func verticalScrollInput(point: Binding<CGPoint>, step: CGFloat = 380) -> some View {
        modifier(VerticalScrollInput(point: point, step: step))
    }

    /// tvOS: one focus section per row, so Up/Down never gets stuck in a row.
    func rowFocusSection() -> some View { focusSection() }
}

/// The live scroll offset, kept in a plain reference type on purpose:
/// native scrolling updates it on every frame WITHOUT invalidating any
/// view. (Phase 6 wrote the offset into the screen's @State binding on
/// every frame, so the whole home screen re-rendered 60+ times a second
/// while scrolling — that was the heavy, laggy feel.)
final class ScrollTracker {
    var y: CGFloat = 0
    var maxY: CGFloat = .greatestFiniteMagnitude
    /// Whether the next commanded scroll animates (keys) or not (wheel).
    var animate = true
    /// Last commanded target and when its animation ends, so quick
    /// repeated key presses add up instead of restarting from mid-way.
    var target: CGFloat = 0
    var animatingUntil = Date.distantPast
    var seq: CGFloat = 0
}

private struct VerticalScrollInput: ViewModifier {
    /// Used only as a command channel: y = target offset, x = a counter so
    /// repeating the same target still fires. Native scrolling never
    /// writes to it, so the screen that owns it is not re-rendered.
    @Binding var point: CGPoint
    var step: CGFloat
    @State private var id = UUID()
    @State private var tracker = ScrollTracker()
    /// The background NSView, reported back once AppKit creates it.
    #if os(macOS)
    @State private var hostView: NSView?
    #endif
    /// True while this screen is the visible one (not covered by a push/sheet).
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .modifier(ScrollPointBinding(point: $point, tracker: tracker))
            #if os(macOS)
            .background(
                ScrollCatcherView(id: id, onView: { hostView = $0 }, onKey: handleKey, onWheel: handleWheel)
                    .onAppear {
                        appeared = true
                        if let hostView { MacScrollRouter.shared.activate(id: id, view: hostView, onKey: handleKey, onWheel: handleWheel) }
                    }
                    .onDisappear { appeared = false; MacScrollRouter.shared.deactivate(id: id) }
            )
            #else
            .onKeyPress(.pageDown) { handleKey(.pageDown); return .handled }
            .onKeyPress(.pageUp) { handleKey(.pageUp); return .handled }
            .onKeyPress(.home) { handleKey(.top); return .handled }
            .onKeyPress(.end) { handleKey(.bottom); return .handled }
            #endif
    }

    private func scroll(to y: CGFloat, animated: Bool) {
        let target = min(max(0, y), tracker.maxY)
        tracker.animate = animated
        tracker.target = target
        tracker.animatingUntil = animated ? Date().addingTimeInterval(Theme.motionStandard) : .distantPast
        tracker.seq += 1
        point = CGPoint(x: tracker.seq, y: target)
    }

    private func handleKey(_ action: ScrollKeyAction) {
        let base = Date() < tracker.animatingUntil ? tracker.target : tracker.y
        switch action {
        case .up: scroll(to: base - step, animated: true)
        case .down: scroll(to: base + step, animated: true)
        case .pageUp: scroll(to: base - step * 2, animated: true)
        case .pageDown: scroll(to: base + step * 2, animated: true)
        case .top: scroll(to: 0, animated: true)
        case .bottom: scroll(to: tracker.maxY, animated: true)
        }
    }

    /// Fallback only (when no native scroll view can take the wheel):
    /// `dy > 0` = the user scrolled up. Applied immediately, no animation,
    /// so trackpad momentum stays smooth and never fights itself.
    private func handleWheel(_ dy: CGFloat) {
        scroll(to: tracker.y - dy, animated: false)
    }
}

/// `.scrollPosition` with a ScrollPosition needs macOS 15 / tvOS 18;
/// older systems keep native scrolling only (keys/wheel do nothing).
private struct ScrollPointBinding: ViewModifier {
    @Binding var point: CGPoint
    let tracker: ScrollTracker
    func body(content: Content) -> some View {
        if #available(macOS 15, tvOS 18, *) {
            content.modifier(ScrollPointBinding15(point: $point, tracker: tracker))
        } else {
            content
        }
    }
}

@available(macOS 15, tvOS 18, *)
private struct ScrollPointBinding15: ViewModifier {
    @Binding var point: CGPoint
    let tracker: ScrollTracker
    @State private var position = ScrollPosition(edge: .top)

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGPoint.self) { geo in
                CGPoint(x: max(0, geo.contentSize.height - geo.containerSize.height), y: geo.contentOffset.y)
            } action: { _, g in
                // Reference-type write only: no view is invalidated.
                tracker.y = g.y
                tracker.maxY = g.x
            }
            .onChange(of: point) { _, p in
                if tracker.animate {
                    withAnimation(.easeOut(duration: Theme.motionStandard)) { position.scrollTo(y: p.y) }
                } else {
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) { position.scrollTo(y: p.y) }
                }
            }
    }
}

#if os(macOS)
import AppKit

/// Only the frontmost screen receives wheel/arrow events. A pushed detail
/// screen activates itself on appear and the list behind it goes quiet;
/// popping back re-activates the list. Monitors are installed once.
final class MacScrollRouter {
    static let shared = MacScrollRouter()

    private struct Target {
        let id: UUID
        weak var view: NSView?
        let onKey: (ScrollKeyAction) -> Void
        let onWheel: (CGFloat) -> Void
    }

    private var active: Target?
    private var monitorsInstalled = false

    func activate(id: UUID, view: NSView?, onKey: @escaping (ScrollKeyAction) -> Void,
                  onWheel: @escaping (CGFloat) -> Void) {
        active = Target(id: id, view: view, onKey: onKey, onWheel: onWheel)
        installMonitors()
    }

    func deactivate(id: UUID) {
        if active?.id == id { active = nil }
    }

    private func installMonitors() {
        guard !monitorsInstalled else { return }
        monitorsInstalled = true

        // Arrows / PageUp / PageDown / Home / End — only when the event
        // belongs to the active screen's window, and never while typing.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let t = self.active else { return event }
            if let window = event.window, window.firstResponder is NSText { return event }
            guard let view = t.view, event.window === view.window else { return event }
            switch event.keyCode {
            case 126: t.onKey(.up); return nil
            case 125: t.onKey(.down); return nil
            case 116: t.onKey(.pageUp); return nil
            case 121: t.onKey(.pageDown); return nil
            case 115: t.onKey(.top); return nil
            case 119: t.onKey(.bottom); return nil
            default: return event
            }
        }

        // Wheel / trackpad. Phase 6 swallowed every vertical wheel event
        // and replayed it as a 0.2 s animation, which killed the native
        // momentum and made the list jump back up mid-scroll. Now the
        // event goes to the real (native) scroll view: if the pointer is
        // over a horizontal row, the gesture is forwarded to the vertical
        // list around it; otherwise AppKit handles it untouched. The route
        // is chosen once per gesture so its momentum follows it.
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let t = self.active else { return event }
            guard let view = t.view, let window = view.window, event.window === window else { return event }
            if event.phase.contains(.mayBegin) || event.phase.contains(.began) { self.route = nil }
            let legacyWheel = event.phase.isEmpty && event.momentumPhase.isEmpty
            if legacyWheel || self.route == nil {
                let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
                if dx == 0 && dy == 0 { return event }
                self.route = Self.decide(event, in: window, vertical: abs(dy) > abs(dx))
            }
            switch self.route {
            case .forward(let box)?:
                guard let outer = box.view else { return event }
                outer.scrollWheel(with: event)
                return nil
            case .manual?:
                let dy = event.scrollingDeltaY
                t.onWheel(event.hasPreciseScrollingDeltas ? dy : dy * 10)
                return nil
            default:
                return event
            }
        }
    }

    private final class WeakScroll { weak var view: NSScrollView?; init(_ v: NSScrollView) { view = v } }
    private enum WheelRoute { case native, forward(WeakScroll), manual }
    private var route: WheelRoute?

    private static func canScrollVertically(_ sv: NSScrollView) -> Bool {
        guard let doc = sv.documentView else { return false }
        return doc.frame.height > sv.contentView.bounds.height + 1
    }

    /// Native if the scroll view under the pointer can scroll vertically
    /// itself; forward to the nearest vertical ancestor if the pointer is
    /// over a horizontal-only row; manual only if no AppKit scroll view
    /// exists at all under the pointer.
    private static func decide(_ event: NSEvent, in window: NSWindow, vertical: Bool) -> WheelRoute {
        guard vertical, let content = window.contentView else { return .native }
        let p = content.superview.map { $0.convert(event.locationInWindow, from: nil) } ?? event.locationInWindow
        var v = content.hitTest(p)
        var insideRow = false, sawScrollView = false
        while let cur = v {
            if let sv = cur as? NSScrollView {
                sawScrollView = true
                if canScrollVertically(sv) { return insideRow ? .forward(WeakScroll(sv)) : .native }
                insideRow = true
            }
            v = cur.superview
        }
        return sawScrollView ? .native : .manual
    }
}

/// A zero-size background view that gives the router a window to check
/// against, and re-registers itself when SwiftUI rebuilds it.
private struct ScrollCatcherView: NSViewRepresentable {
    let id: UUID
    let onView: (NSView) -> Void
    let onKey: (ScrollKeyAction) -> Void
    let onWheel: (CGFloat) -> Void

    final class CatcherNSView: NSView {
        var catcherID = UUID()
        var onKey: ((ScrollKeyAction) -> Void)?
        var onWheel: ((CGFloat) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil {
                MacScrollRouter.shared.deactivate(id: catcherID)
            } else if let onKey, let onWheel {
                MacScrollRouter.shared.activate(id: catcherID, view: self, onKey: onKey, onWheel: onWheel)
            }
        }
    }

    func makeNSView(context: Context) -> CatcherNSView {
        let view = CatcherNSView()
        view.catcherID = id
        view.onKey = onKey
        view.onWheel = onWheel
        DispatchQueue.main.async { onView(view) }
        return view
    }

    // Closures are intentionally not refreshed here: they capture the
    // scroll-position binding, which keeps pointing at the same state
    // for the life of the screen, so a stale closure still scrolls.
    func updateNSView(_ view: CatcherNSView, context: Context) {}
}
#endif
