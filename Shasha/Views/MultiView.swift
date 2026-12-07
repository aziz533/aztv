import SwiftUI

/// Up to 4 live channels at once (Phase 3 Multiview, from Strand, Harbor
/// and Nuvio's tvOS client).
///
/// Deliberately NOT a rewrite of `DualPlayerView`: that screen is a
/// two-stream *sync* engine (picture from one channel, sound from
/// another, with automatic lip-sync). Multiview is a different job —
/// several independent streams side by side — so it reuses only the
/// stream factory (`DualPlaybackController.makeStream`) and gives each
/// tile its own player. The sound always follows the tile the remote
/// is on; the other tiles stay muted.
///
/// Provider limit, stated in the UI too: every tile is an independent
/// stream, so a provider that allows 1–2 simultaneous connections will
/// refuse the 3rd/4th tile. That is the provider's limit, not a bug.
@Observable
@MainActor
final class MultiViewController {
    static let maxTiles = 4

    private(set) var channels: [Channel]
    @ObservationIgnored private var streams: [String: any DualStream] = [:]
    private(set) var focusedId: String?
    var volume: Float = 1

    init(channels: [Channel]) {
        self.channels = Array(channels.prefix(Self.maxTiles))
        self.focusedId = self.channels.first?.id
    }

    /// One player per tile, created lazily. `picture: false` on purpose:
    /// for KSPlayer it means "do not switch the TV's display mode"
    /// (several tiles must not fight over it); for VLC it means the
    /// tile keeps its audio track, which focus then unmutes.
    func stream(for channel: Channel) -> any DualStream {
        if let s = streams[channel.id] { return s }
        let s = DualPlaybackController.makeStream(channel.url, picture: false)
        // A fresh tile starts muted unless it is the focused one, so
        // several tiles never sound at once while the view is loading.
        s.setMuted(channel.id != focusedId)
        if channel.id == focusedId { s.setVolume(volume) }
        streams[channel.id] = s
        return s
    }

    func add(_ channel: Channel) {
        guard channels.count < Self.maxTiles, !channels.contains(channel) else { return }
        channels.append(channel)
        setFocus(channel)
    }

    func remove(_ channel: Channel) {
        streams[channel.id]?.stop()
        streams[channel.id] = nil
        channels.removeAll { $0.id == channel.id }
        if focusedId == channel.id { focusedId = channels.first?.id }
        applyAudio()
    }

    func replace(_ old: Channel, with new: Channel) {
        guard let index = channels.firstIndex(of: old), !channels.contains(new) else { return }
        streams[old.id]?.stop()
        streams[old.id] = nil
        channels[index] = new
        setFocus(new)
    }

    /// The sound follows the focused tile; every other tile is muted.
    func setFocus(_ channel: Channel) {
        guard channels.contains(channel) else { return }
        focusedId = channel.id
        applyAudio()
    }

    func changeVolume(by delta: Float) {
        volume = min(1, max(0, ((volume + delta) * 10).rounded() / 10))
        applyAudio()
    }

    private func applyAudio() {
        for (id, stream) in streams {
            stream.setMuted(id != focusedId)
            if id == focusedId { stream.setVolume(volume) }
        }
    }

    func stopAll() {
        streams.values.forEach { $0.stop() }
        streams.removeAll()
    }
}

struct MultiView: View {
    let request: MultiRequest
    @State private var controller: MultiViewController
    @State private var pickingFor: Channel?
    @State private var choosingAdd = false
    @FocusState private var focusedTile: String?
    @Environment(\.dismiss) private var dismiss

    var onClose: (() -> Void)? = nil

    init(request: MultiRequest, controller: MultiViewController? = nil, onClose: (() -> Void)? = nil) {
        self.request = request
        self.onClose = onClose
        _controller = State(initialValue: controller ?? MultiViewController(channels: request.channels))
    }

    private func close() {
        controller.stopAll()
        if let onClose { onClose() } else { dismiss() }
    }

    private var columns: [GridItem] {
        let count = max(1, controller.channels.count)
        return Array(repeating: GridItem(.flexible(), spacing: 12), count: count == 1 ? 1 : 2)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    SectionTitle(text: "عرض متعدد", size: 44)
                    Spacer()
                    Text("كل بلاطة بث مستقل — مزودك قد يحدّ عدد الاتصالات المتزامنة")
                        .font(.system(size: px(18)))
                        .foregroundStyle(.secondary)
                }
                if controller.channels.isEmpty {
                    MessageView(icon: "rectangle.split.2x2", title: "لا توجد قنوات",
                                message: "أضف قناة من زر «إضافة قناة» بالأسفل.")
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(controller.channels) { channel in
                            tile(for: channel)
                        }
                        if controller.channels.count < MultiViewController.maxTiles {
                            addTile
                        }
                    }
                }
                Spacer(minLength: 0)
                controlBar
            }
            .padding(40)
        }
        .background(Color.black)
        .onChange(of: focusedTile) { _, id in
            if let id, let channel = controller.channels.first(where: { $0.id == id }) {
                controller.setFocus(channel)
            }
        }
        .onExitCommand { close() }
        .macRemoteKeys { key in if key == .exit { close() } }
        .onAppear { focusedTile = controller.focusedId }
        .onDisappear { controller.stopAll() }
        .fullScreen(isPresented: $choosingAdd) {
            ChannelPickerView(title: "أضف قناة إلى العرض المتعدد") { channel in
                choosingAdd = false
                controller.add(channel)
                focusedTile = channel.id
            }
        }
        .fullScreen(item: $pickingFor) { old in
            ChannelPickerView(title: "بدّل «\(old.name)» بقناة أخرى", exclude: old) { channel in
                pickingFor = nil
                controller.replace(old, with: channel)
                focusedTile = channel.id
            }
        }
    }

    private func tile(for channel: Channel) -> some View {
        let isFocused = focusedTile == channel.id
        return ZStack(alignment: .bottomLeading) {
            controller.stream(for: channel)
                .makeView(onReady: { controller.stream(for: channel).play() })
                .frame(maxWidth: .infinity)
                .aspectRatio(16 / 9, contentMode: .fit)
            Label(channel.name, systemImage: isFocused ? "speaker.wave.2.fill" : "tv")
                .font(.system(size: px(20), weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, px(12)).padding(.vertical, px(6))
                .background(.black.opacity(0.65), in: Capsule())
                .padding(px(10))
        }
        .overlay(RoundedRectangle(cornerRadius: 12)
            .stroke(isFocused ? Theme.yellow : .clear, lineWidth: 4))
        .focused($focusedTile, equals: channel.id)
        .contextMenu {
            Button { controller.setFocus(channel) } label: {
                Label("الصوت من هنا", systemImage: "speaker.wave.2.fill")
            }
            Button { pickingFor = channel } label: {
                Label("تبديل القناة", systemImage: "arrow.triangle.2.circlepath")
            }
            Button(role: .destructive) { controller.remove(channel) } label: {
                Label("إغلاق البلاطة", systemImage: "xmark.circle")
            }
        }
    }

    private var addTile: some View {
        Button { choosingAdd = true } label: {
            VStack(spacing: 10) {
                Image(systemName: "plus.circle.fill").font(.system(size: px(48)))
                Text("إضافة قناة").font(.system(size: px(22), weight: .bold))
                Text("حتى \(MultiViewController.maxTiles) قنوات").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(16 / 9, contentMode: .fit)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
            .foregroundStyle(.white)
        }
        .cardButtonStyle()
    }

    private var controlBar: some View {
        HStack(spacing: 18) {
            Button { controller.changeVolume(by: -0.1) } label: {
                Label("أخفض", systemImage: "speaker.minus.fill")
            }
            Text("الصوت \(Int((controller.volume * 100).rounded()))٪")
                .font(.headline).monospacedDigit()
                .frame(minWidth: px(120))
            Button { controller.changeVolume(by: 0.1) } label: {
                Label("أعلى", systemImage: "speaker.plus.fill")
            }
            Spacer()
            Text("حرّك الريموت بين البلاطات — الصوت يتبع البلاطة المركّزة · ضغطة مطولة لتبديل أو إغلاق بلاطة")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(role: .destructive) { close() } label: {
                Label("إغلاق العرض", systemImage: "xmark.circle.fill")
            }
        }
        .font(.headline)
    }
}
