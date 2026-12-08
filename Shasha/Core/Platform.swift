import SwiftUI

/// Small cross-platform layer so the same screens run on Apple TV and Mac.

/// Converts a tvOS layout size (designed for a 1920-point-wide TV) to the current platform.
@inline(__always)
func px(_ value: CGFloat) -> CGFloat {
    #if os(macOS)
    return value * 0.6
    #else
    return value
    #endif
}

extension View {
    /// tvOS: focus "card" lift. Mac: gentle hover lift.
    @ViewBuilder
    func cardButtonStyle() -> some View {
        #if os(tvOS)
        self.buttonStyle(.card)
        #else
        self.buttonStyle(HoverCardStyle())
        #endif
    }

    @ViewBuilder
    func urlInput() -> some View {
        #if os(tvOS)
        self.keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        self.autocorrectionDisabled()
        #endif
    }

    @ViewBuilder
    func plainInput() -> some View {
        #if os(tvOS)
        self.textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        self.autocorrectionDisabled()
        #endif
    }

    /// tvOS already has TV-safe margins; Mac windows need their own.
    @ViewBuilder
    func platformMargins() -> some View {
        #if os(macOS)
        self.padding(.horizontal, 36).padding(.top, 8)
        #else
        self
        #endif
    }

    /// Play/Pause on the Siri Remote; Space bar on Mac.
    @ViewBuilder
    func onPlayPause(_ action: @escaping () -> Void) -> some View {
        #if os(tvOS)
        self.onPlayPauseCommand(perform: action)
        #else
        self.onKeyPress(.space) { action(); return .handled }
        #endif
    }

    /// Full-screen cover on Apple TV; a large sheet on Mac.
    @ViewBuilder
    func fullScreen<Item: Identifiable, Content: View>(item: Binding<Item?>,
                                                         @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        #if os(tvOS)
        self.fullScreenCover(item: item) { value in
            content(value)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppBackground().ignoresSafeArea())
        }
        #else
        self.sheet(item: item) { value in
            content(value).frame(minWidth: 1100, minHeight: 680)
        }
        #endif
    }
}

extension View {
    /// Same as `fullScreen(item:)` for a Bool flag.
    @ViewBuilder
    func fullScreen<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(tvOS)
        self.fullScreenCover(isPresented: isPresented) {
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(AppBackground().ignoresSafeArea())
        }
        #else
        self.sheet(isPresented: isPresented) { content().frame(minWidth: 1000, minHeight: 680) }
        #endif
    }
}

/// Remote-style keys, so player screens handle the Siri Remote and a Mac keyboard the same way.
enum RemoteKey { case left, right, up, down, playPause, exit, info, options }

extension View {
    /// Mac: a first-responder view that turns the keyboard into a remote
    /// (arrows, Space = play/pause, Esc = back). tvOS already gets these from the remote.
    @ViewBuilder
    func macRemoteKeys(_ handler: @escaping (RemoteKey) -> Void) -> some View {
        #if os(macOS)
        self.background(MacKeyCatcher(handler: handler))
        #else
        self
        #endif
    }
}

#if os(macOS)
struct MacKeyCatcher: NSViewRepresentable {
    let handler: (RemoteKey) -> Void

    final class KeyView: NSView {
        var handler: ((RemoteKey) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
            }
            // A button clicked in the player (subtitle list, size …) keeps the keyboard: take it back on the
            // next key press so S, arrows, space and Esc keep working. Text fields keep their typing.
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      window.firstResponder !== self, !(window.firstResponder is NSText) else { return event }
                window.makeFirstResponder(self)
                return event
            }
        }
        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 123: handler?(.left)
            case 124: handler?(.right)
            case 125: handler?(.down)
            case 126: handler?(.up)
            case 49: handler?(.playPause)
            case 53: handler?(.exit)
            case 34: handler?(.info)          // i
            case 1: handler?(.options)        // s: subtitles & audio
            default: super.keyDown(with: event)
            }
        }
        // Clicking anywhere on the player takes the keyboard back.
        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            super.mouseDown(with: event)
        }
    }

    func makeNSView(context: Context) -> KeyView {
        let view = KeyView()
        view.handler = handler
        return view
    }

    func updateNSView(_ view: KeyView, context: Context) {
        view.handler = handler
    }
}

struct HoverCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverCard(configuration: configuration)
    }

    private struct HoverCard: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .shadow(color: .black.opacity(hovering ? 0.5 : 0.25), radius: hovering ? 18 : 6, y: hovering ? 10 : 3)
                .scaleEffect(configuration.isPressed ? 0.97 : (hovering ? 1.05 : 1))
                .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hovering)
                .animation(.easeOut(duration: Theme.motionFast), value: configuration.isPressed)
                .onHover { hovering = $0 }
                .contentShape(Rectangle())
        }
    }
}
#endif
