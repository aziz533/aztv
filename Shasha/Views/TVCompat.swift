import SwiftUI

// 2026-12-09: tvOS has no DisclosureGroup, Slider, TextEditor,
// rounded-border text fields, text selection or keyboard shortcuts.
// These wrappers keep the Mac look and give the Apple TV a working
// equivalent, so the same screens build for both.

struct PlatformDisclosureGroup<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    @ViewBuilder var content: () -> Content

    init(_ title: String, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self._isExpanded = isExpanded; self.content = content
    }

    var body: some View {
        #if os(macOS)
        DisclosureGroup(title, isExpanded: $isExpanded, content: content)
        #else
        Button { isExpanded.toggle() } label: {
            Label(title, systemImage: isExpanded ? "chevron.down" : "chevron.left")
        }
        if isExpanded { content() }
        #endif
    }
}

struct PlatformSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double

    init(value: Binding<Double>, in range: ClosedRange<Double>, step: Double) {
        self._value = value; self.range = range; self.step = step
    }

    var body: some View {
        #if os(macOS)
        Slider(value: $value, in: range, step: step)
        #else
        HStack(spacing: 30) {
            Button { value = max(range.lowerBound, value - step) } label: { Image(systemName: "minus") }
            Button { value = min(range.upperBound, value + step) } label: { Image(systemName: "plus") }
        }
        #endif
    }
}

struct PlatformTextEditor: View {
    @Binding var text: String
    var body: some View {
        #if os(macOS)
        TextEditor(text: $text)
        #else
        TextField("", text: $text)
        #endif
    }
}

extension View {
    @ViewBuilder func platformRoundedBorder() -> some View {
        #if os(macOS)
        self.textFieldStyle(.roundedBorder)
        #else
        self
        #endif
    }

    @ViewBuilder func macShortcut(_ key: KeyEquivalent) -> some View {
        #if os(macOS)
        self.keyboardShortcut(key, modifiers: [])
        #else
        self
        #endif
    }

    @ViewBuilder func platformTextSelection() -> some View {
        #if os(macOS)
        self.textSelection(.enabled)
        #else
        self
        #endif
    }
}
