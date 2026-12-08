import SwiftUI

@main
struct ShashaApp: App {
    @State private var store: AppStore
    @State private var iptv: IPTVStore
    @State private var profiles: ProfileStore

    init() {
        SettingsImport.run()  // before the stores read their saved accounts
        // Phase 4: profiles FIRST — ProfileStore activates the current
        // profile (and runs the one-time legacy migration) before
        // AppStore/IPTVStore read their per-profile keys, so their
        // first read already uses the right namespace.
        _profiles = State(initialValue: ProfileStore())
        _store = State(initialValue: AppStore())
        _iptv = State(initialValue: IPTVStore())
        PlaybackSettings.configureAudioSession()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(iptv)
                .environment(profiles)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "ar"))
                .preferredColorScheme(.dark)
        }
        #if os(macOS)
        .defaultSize(width: 1440, height: 900)
        #endif
    }
}

struct RootView: View {
    // Launch argument `-startTab N` opens a specific tab (handy for testing).
    @State private var tab = UserDefaults.standard.integer(forKey: "startTab")
    @Environment(IPTVStore.self) private var iptv
    @Environment(AppStore.self) private var store
    // Phase 3 Ambient Mode: a quiet slideshow after N minutes with no tab
    // change and no playback. Idle is measured coarsely (tab changes and
    // playback reset it); any tap or remote press on the slideshow exits.
    @State private var ambientVisible = false
    @State private var idleMinutes = 0
    @AppStorage(SettingsKey.ambientEnabled) private var ambientEnabled = true
    @AppStorage(SettingsKey.ambientMinutes) private var ambientMinutes = 15
    // @State, not `let`: a Timer publisher created in the view's
    // initializer would be rebuilt on every re-render and never fire.
    @State private var idleTimer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    #if DEBUG
    @State private var debugCover = false
    @State private var debugPick: DebugPick?
    @State private var debugSeries: DebugPick?
    struct DebugPick: Identifiable { let item: JellyfinItem; let client: JellyfinClient; var id: String { item.id } }
    #endif

    var body: some View {
        @Bindable var iptv = iptv
        TabView(selection: $tab) {
            LibraryTab()
                .platformMargins()
                .tabItem { Text("المكتبة") }
                .tag(0)
            DashboardTab()
                .platformMargins()
                .tabItem { Label("تلفزيوني", systemImage: "tv") }
                .tag(5)
            MySpaceTab()
                .platformMargins()
                .tabItem { Label("مساحتي", systemImage: "person.crop.circle") }
                .tag(10)
            IPTVTab()
                .platformMargins()
                .tabItem { Text("القنوات") }
                .tag(1)
            VODTab()
                .platformMargins()
                .tabItem { Text("أفلام ومسلسلات") }
                .tag(2)
            SearchTab()
                .platformMargins()
                .tabItem { Label("بحث", systemImage: "magnifyingglass") }
                .tag(3)
            SettingsView()
                .tabItem { Text("الإعدادات") }
                .tag(4)
        }
        .background(AppBackground())
        .fullScreen(item: $iptv.audioPickerFor) { video in
            ChannelPickerView(title: "صوت من أي قناة؟", exclude: video) { audio in
                iptv.audioPickerFor = nil
                // Let the sheet finish closing before the full-screen player opens.
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    iptv.dual = DualRequest(video: video, audio: audio)
                }
            }
        }
        #if os(tvOS)
        .fullScreenCover(item: $iptv.dual) { request in
            DualPlayerView(request: request)
        }
        #else
        // Mac: its own window, so it can go full screen after syncing.
        .onChange(of: iptv.dual?.id) { _, _ in
            guard let request = iptv.dual else { return }
            iptv.dual = nil
            let controller = DualPlaybackController(video: request.video, audio: request.audio,
                                                    offset: request.offset, videoVolume: request.videoVolume,
                                                    audioVolume: request.audioVolume)
            let store = iptv
            MacHostWindow.open(title: "\(request.video.name)  ⟵  \(request.audio.name)") { close in
                DualPlayerView(request: request, controller: controller, onClose: close)
                    .environment(store)
                    .environment(\.layoutDirection, .rightToLeft)
                    .preferredColorScheme(.dark)
            } onClose: {
                controller.stop()
            }
        }
        #endif
        // Phase 3 Multiview: same pattern as dual (tvOS cover, Mac window).
        #if os(tvOS)
        .fullScreenCover(item: $iptv.multi) { request in
            MultiView(request: request) { iptv.multi = nil }
        }
        #else
        .onChange(of: iptv.multi?.id) { _, _ in
            guard let request = iptv.multi else { return }
            iptv.multi = nil
            let controller = MultiViewController(channels: request.channels)
            let store = iptv
            MacHostWindow.open(title: "عرض متعدد") { close in
                MultiView(request: request, controller: controller) { close() }
                    .environment(store)
                    .environment(\.layoutDirection, .rightToLeft)
                    .preferredColorScheme(.dark)
            } onClose: {
                controller.stopAll()
            }
        }
        #endif
        // Phase 3 Ambient Mode: quiet slideshow on idle (home tab only,
        // never while anything is playing). Any tab change resets the clock.
        .fullScreen(isPresented: $ambientVisible) {
            AmbientModeView { ambientVisible = false; idleMinutes = 0 }
        }
        .onReceive(idleTimer) { _ in
            guard ambientEnabled, !ambientVisible, tab == 0,
                  iptv.dual == nil, iptv.multi == nil, iptv.audioPickerFor == nil else {
                if iptv.dual != nil || iptv.multi != nil { idleMinutes = 0 }
                return
            }
            idleMinutes += 1
            if idleMinutes >= max(5, ambientMinutes) { ambientVisible = true }
        }
        .onChange(of: tab) { _, _ in idleMinutes = 0 }
        // My Space without a server offers "فتح الإعدادات" — switch to the Settings tab.
        .onReceive(NotificationCenter.default.publisher(for: .azOpenSettings)) { _ in tab = 4 }
        .task { await TraktService.shared.loadWatched() }
        // Phase 3 Top Shelf: keep the "continue watching" cache fresh.
        .task { await TopShelfData.refresh() }
        // Phase 4: a profile switch swaps the "continue watching"
        // list, so rebuild the Top Shelf cache for the new profile
        // (Trakt and the Jellyfin session reload themselves).
        .onReceive(NotificationCenter.default.publisher(for: ProfileData.didChange)) { _ in
            Task { await TopShelfData.refresh() }
        }
        #if DEBUG
        .fullScreen(isPresented: $debugCover) { Text("اختبار النافذة").font(.largeTitle) }
        .fullScreen(isPresented: .constant(UserDefaults.standard.bool(forKey: "debugCards"))) { DebugSourceCards() }
        .fullScreen(item: $debugSeries) { pick in NavigationStack { ItemDetailView(item: pick.item, client: pick.client) } }
        .fullScreen(item: $debugPick) { pick in SourcePickerView(item: pick.item, client: pick.client) { _ in } }
        .task { await debugAutoplay() }
        #endif
    }

    #if DEBUG
    /// Test hooks: `-debugVideo URL` plays a stream; adding `-debugAudio URL` opens the mixed player.
    private func debugLog(_ text: String) {
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("debug.log")
        let line = Data((text + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: url) }
    }

    private func debugAutoplay() async {
        let defaults = UserDefaults.standard
        if let name = defaults.string(forKey: "debugOpenSeries"), let session = store.session {
            let client = JellyfinClient(session: session)
            try? await Task.sleep(for: .seconds(2))
            await TraktService.shared.loadWatched()
            if let series = try? await client.search(name).first(where: { $0.isSeries }) {
                debugSeries = DebugPick(item: series, client: client)
            }
            return
        }
        // `-debugPickPlay NAME`: same path as choosing a copy in the picker (cover closes, then the player opens).
        if let name = defaults.string(forKey: "debugPickPlay") { debugLog("start session=\(store.session != nil)") }
        if let name = defaults.string(forKey: "debugPickPlay"), let session = store.session {
            let client = JellyfinClient(session: session)
            try? await Task.sleep(for: .seconds(2))
            let found = try? await client.search(name.components(separatedBy: "|")[0])
            debugLog("search: \(found?.count ?? -1)")
            var episode: JellyfinItem?
            let parts = name.components(separatedBy: "|")
            if parts.count == 3, let series = found?.first(where: { $0.isSeries }),
               let seasons = try? await client.seasons(of: series),
               let season = seasons.first(where: { $0.indexNumber == Int(parts[1]) }),
               let eps = try? await client.episodes(of: series, season: season) {
                episode = eps.first { $0.indexNumber == Int(parts[2]) }
            }
            guard let item = episode ?? found?.first(where: { !$0.isSeries }),
                  let sources = try? await client.sources(for: item) else { debugLog("not found / session \(store.session != nil)"); return }
            let healthy = await withTaskGroup(of: (Int, Bool).self) { group in
                for (i, s) in sources.prefix(8).enumerated() { group.addTask { (i, await client.probe(s, itemId: item.id)) } }
                var ok: [Int] = []; for await (i, good) in group where good { ok.append(i) }; return ok.min()
            }
            debugLog("sources: \(sources.count) healthy: \(healthy ?? -1)")
            let source = sources[healthy ?? 0]
            debugLog("\(item.name) copy=\(source.container ?? "?") healthy=\(healthy != nil)")
            if defaults.bool(forKey: "debugShowPicker") {
                debugPick = DebugPick(item: item, client: client)
                debugLog("cover requested")
                return
            }
            debugCover = true
            try? await Task.sleep(for: .seconds(1.5))
            debugCover = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                client.play(item, source: source, resume: false)
            }
            return
        }
        // `-debugXtream "server|user|pass"` adds an Xtream account (tests the real login path).
        if let spec = defaults.string(forKey: "debugXtream"), !store.playlists.contains(where: \.isXtream) {
            let parts = spec.split(separator: "|").map(String.init)
            if parts.count == 3, let server = XtreamClient.normalize(parts[0]) {
                let account = XtreamAccount(server: server, username: parts[1], password: parts[2])
                if let info = try? await XtreamClient.login(account) {
                    store.addXtream(name: "حساب تجريبي", account: account, expiresAt: info.expiresAt)
                }
            }
        }
        guard let v = defaults.string(forKey: "debugVideo"), let videoURL = URL(string: v) else { return }
        try? await Task.sleep(for: .seconds(1.5))
        let video = Channel(id: "debug-v", name: "قناة الصورة", logo: nil, group: "اختبار", url: videoURL)
        if let a = defaults.string(forKey: "debugAudio"), let audioURL = URL(string: a) {
            let audio = Channel(id: "debug-a", name: "قناة الصوت", logo: nil, group: "اختبار", url: audioURL)
            if defaults.bool(forKey: "debugViaPicker") {
                // Same steps as the real UI: picker cover opens, closes, then the two-channel screen.
                iptv.audioPickerFor = video
                try? await Task.sleep(for: .seconds(2))
                iptv.audioPickerFor = nil
                try? await Task.sleep(for: .milliseconds(450))
            }
            iptv.dual = DualRequest(video: video, audio: audio)
        } else {
            // `-debugTitle NAME` also runs the Arabic subtitle lookup for that title.
            let title = defaults.string(forKey: "debugTitle")
            var hints = PlaybackHints()
            if defaults.bool(forKey: "debugSegments") {
                hints.segments = { MediaSegments(segments: [.init(kind: .intro, start: 2, end: 9)]) }
            }
            Player.play(url: videoURL, title: title ?? video.name, subtitle: video.group, badge: "اختبار التشغيل",
                        container: defaults.string(forKey: "debugContainer"),
                        subtitles: title.map { .lookup(title: $0, id: nil, mediaURL: videoURL) }, hints: hints)
        }
    }
    #endif
}
