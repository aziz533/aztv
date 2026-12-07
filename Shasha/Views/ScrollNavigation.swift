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

private struct VerticalScrollInput: ViewModifier {
    @Binding var point: CGPoint
    var step: CGFloat
    @State private var id = UUID()
    /// The background NSView, reported back once AppKit creates it.
    @State private var hostView: NSView?
    /// True while this screen is the visible one (not covered by a push/sheet).
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .scrollPosition(point: $point)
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

    private func handleKey(_ action: ScrollKeyAction) {
        switch action {
        case .up: point.y = max(0, point.y - step)
        case .down: point.y += step
        case .pageUp: point.y = max(0, point.y - step * 2)
        case .pageDown: point.y += step * 2
        case .top: point.y = 0
        case .bottom: point.y = .greatestFiniteMagnitude
        }
    }

    /// `dy > 0` = the user scrolled up (show earlier content).
    private func handleWheel(_ dy: CGFloat) {
        point.y = max(0, point.y - dy)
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

        // Wheel: vertical-dominant scrolls the outer list (the inner
        // horizontal rows keep horizontal swipes for themselves).
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let t = self.active else { return event }
            guard let view = t.view, event.window === view.window else { return event }
            let dx = event.scrollingDeltaX, dy = event.scrollingDeltaY
            guard abs(dy) > abs(dx), abs(dy) > 0.1 else { return event }
            let step = event.hasPreciseScrollingDeltas ? dy : event.deltaY * 40
            t.onWheel(step)
            return nil
        }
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
