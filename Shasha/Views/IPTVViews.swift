import SwiftUI

struct GroupRoute: Hashable {
    let playlistId: UUID
    let group: String?   // nil = all channels
}

struct IPTVTab: View {
    @Environment(AppStore.self) private var store
    @Environment(IPTVStore.self) private var iptv
    @State private var selectedId: UUID?

    private var playlist: Playlist? {
        store.playlists.first { $0.id == selectedId } ?? store.playlists.first
    }

    var body: some View {
        NavigationStack {
            Group {
                if let playlist {
                    PlaylistView(playlist: playlist, others: store.playlists, selectedId: $selectedId)
                        .id(playlist.id)
                } else {
                    MessageView(icon: "list.bullet.rectangle",
                                title: "لا توجد قوائم IPTV",
                                message: "أضف رابط قائمة M3U من تبويب الإعدادات.")
                }
            }
            .navigationDestination(for: GroupRoute.self) { route in
                ChannelGridView(route: route)
            }
        }
    }
}

private struct PlaylistView: View {
    let playlist: Playlist
    let others: [Playlist]
    @Binding var selectedId: UUID?
    @Environment(IPTVStore.self) private var iptv
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    private let columns = [GridItem(.adaptive(minimum: px(380), maximum: px(380)), spacing: px(40))]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if others.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 20) {
                            ForEach(others) { p in
                                Button(p.name) { selectedId = p.id }
                                    .fontWeight(p.id == playlist.id ? .bold : .regular)
                            }
                        }
                        .padding(.vertical, 20)
                    }
                    .scrollClipDisabled()
                }

                if let error = iptv.errors[playlist.id] {
                    MessageView(icon: "exclamationmark.triangle", title: "مشكلة في القائمة", message: error) {
                        Task { await iptv.load(playlist, force: true) }
                    }
                } else if let channels = iptv.channels[playlist.id] {
                    HStack(alignment: .firstTextBaseline, spacing: 20) {
                        SectionTitle(text: playlist.name, size: 52)
                        Sticker(text: "\(channels.count) قناة", palette: .yellow)
                        Spacer()
                        Button {
                            Task { await iptv.load(playlist, force: true) }
                        } label: {
                            Label("تحديث", systemImage: "arrow.clockwise")
                        }
                    }
                    Text("اضغط مطولًا على أي قناة لتشغيل صورتها مع صوت قناة أخرى")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 40) {
                        GroupTile(title: "كل القنوات", count: channels.count, palette: .red,
                                  route: GroupRoute(playlistId: playlist.id, group: nil))
                        ForEach(iptv.groups[playlist.id] ?? [], id: \.self) { group in
                            GroupTile(title: group,
                                      count: iptv.byGroup[playlist.id]?[group]?.count,
                                      palette: Palette.for(group),
                                      route: GroupRoute(playlistId: playlist.id, group: group))
                        }
                    }
                } else {
                    ProgressView("جارٍ تحميل القائمة…")
                        .frame(maxWidth: .infinity, minHeight: 400)
                }
            }
            .padding(.bottom, 60)
        }
        .verticalScrollInput(point: $scrollPoint)
        .task { await iptv.load(playlist) }
    }
}

private struct GroupTile: View {
    let title: String
    let count: Int?
    let palette: Palette
    let route: GroupRoute

    var body: some View {
        NavigationLink(value: route) {
            ZStack(alignment: .bottomLeading) {
                palette.background
                Circle()
                    .fill(palette.band.opacity(0.9))
                    .frame(width: px(170), height: px(170))
                    .offset(x: px(250), y: px(-40))
                GrainOverlay(opacity: 0.16)
                VStack(alignment: .leading, spacing: 2) {
                    if let count {
                        Text("\(count)")
                            .font(Theme.display(22))
                            .foregroundStyle(palette.onBackground.opacity(0.8))
                    }
                    Text(title)
                        .font(Theme.display(40))
                        .foregroundStyle(palette.onBackground)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                }
                .padding(22)
            }
            .frame(width: px(380), height: px(170))
            .compositingGroup()
        }
        .cardButtonStyle()
    }
}

struct ChannelGridView: View {
    let route: GroupRoute
    @Environment(IPTVStore.self) private var iptv
    @Environment(AppStore.self) private var store
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    private var channels: [Channel] {
        guard let group = route.group else { return iptv.channels[route.playlistId] ?? [] }
        return iptv.byGroup[route.playlistId]?[group] ?? []
    }

    /// The guide source for this playlist: Xtream's short EPG, or the
    /// XMLTV file a plain M3U list points to (Phase 4). Nil for a plain
    /// M3U list with no guide — the guide UI stays hidden, not broken.
    private var epgSource: EPGSource? {
        let playlist = store.playlists.first { $0.id == route.playlistId }
        if let account = playlist?.xtreamAccount { return .xtream(account) }
        if let url = iptv.xmltvURLs[route.playlistId] { return .xmltv(playlistId: route.playlistId, url: url) }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionTitle(text: route.group ?? "كل القنوات", size: 56)
                if let source = epgSource {
                    NowNextRow(source: source, channels: channels)
                    NavigationLink {
                        EPGGuideView(source: source, channels: channels)
                    } label: {
                        Label("دليل البرامج", systemImage: "list.bullet.rectangle")
                    }
                    .buttonStyle(.bordered)
                }
                ChannelGrid(channels: channels)
            }
            .padding(.vertical, 30)
        }
        .verticalScrollInput(point: $scrollPoint)
    }
}

// MARK: - EPG (Phase 3, from Strand's real EPG)

/// "What's on now" strip above the channel grid: the current programme
/// (+ the next one) for the first 12 channels. Channels without a guide
/// show a quiet note, and if NO channel has a guide the whole strip
/// hides itself — never an empty screen, never a hard error.
struct NowNextRow: View {
    let source: EPGSource
    let channels: [Channel]
    @State private var entries: [String: (now: EPGProgram?, next: EPGProgram?)] = [:]
    @State private var loaded = false

    private var hasAny: Bool { entries.values.contains { $0.now != nil || $0.next != nil } }

    var body: some View {
        if !channels.isEmpty && (hasAny || !loaded) {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(text: "يُعرض الآن", size: 36)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 16) {
                        ForEach(channels.prefix(12)) { channel in
                            NowNextCard(channel: channel, entry: entries[channel.id].flatMap { $0 }, source: source)
                        }
                    }
                }
                .scrollClipDisabled()
            }
            .rowFocusSection()
            .task { await load() }
        }
    }

    private func load() async {
        await withTaskGroup(of: (String, (EPGProgram?, EPGProgram?)).self) { group in
            for channel in channels.prefix(12) {
                group.addTask { (channel.id, await source.nowNext(channel: channel)) }
            }
            for await (id, pair) in group { entries[id] = pair }
        }
        loaded = true
    }
}

struct NowNextCard: View {
    let channel: Channel
    let entry: (now: EPGProgram?, next: EPGProgram?)?
    let source: EPGSource

    var body: some View {
        Button {
            Player.play(url: channel.url, title: channel.name, subtitle: channel.group)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    RemoteImage(url: channel.logo, width: px(80), height: px(45), fit: true, placeholder: "tv")
                    Text(channel.name).font(.headline).lineLimit(1)
                }
                if let entry {
                    if let now = entry.now {
                        Text(now.title).font(.subheadline).bold().lineLimit(1)
                        ProgressBar(value: now.progress)
                        Text(now.timeRange).font(.caption).foregroundStyle(.secondary)
                        if let next = entry.next {
                            Text("بعدها: \(next.title)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    } else {
                        Text("لا يوجد دليل برامج لهذه القناة الآن")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .frame(width: px(340), alignment: .leading)
            .padding(16)
            .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
        }
        .cardButtonStyle()
        .contextMenu {
            if let now = entry?.now, let url = source.catchupURL(channel: channel, program: now) {
                Button {
                    Player.play(url: url, title: channel.name, subtitle: "من البداية — \(now.title)")
                } label: {
                    Label("من البداية", systemImage: "gobackward")
                }
            }
        }
    }
}

/// The full guide: pick a channel, pick a day, read the programmes.
/// Search reads titles AND descriptions. Xtream data covers today
/// only; an XMLTV guide usually covers several days, so "tomorrow"
/// is a real day there and the empty-day message says so.
struct EPGGuideView: View {
    let source: EPGSource
    let channels: [Channel]
    @State private var selected: Channel?
    @State private var programs: [EPGProgram] = []
    @State private var loading = false
    @State private var loadedOnce = false
    @State private var dayOffset = 0
    @State private var query = ""
    @State private var results: [(channel: Channel, program: EPGProgram)] = []
    @State private var searching = false

    private var dayDate: Date {
        Calendar.current.date(byAdding: .day, value: dayOffset,
                              to: Calendar.current.startOfDay(for: Date())) ?? Date()
    }
    private var dayPrograms: [EPGProgram] {
        let cal = Calendar.current
        return programs.filter { cal.isDate($0.start, inSameDayAs: dayDate) }
    }
    private var dayLabel: String {
        switch dayOffset {
        case 0: return "اليوم"
        case 1: return "غداً"
        default:
            return dayDate.formatted(.dateTime.weekday(.wide).day().month(.abbreviated).locale(Locale(identifier: "ar")))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SectionTitle(text: "دليل البرامج", size: 52)
                TextField("ابحث في البرامج — العنوان أو الوصف…", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .font(.title3)
                if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                    searchSection
                } else {
                    channelPicker
                    dayPicker
                    programmesSection
                }
                Text(source.guideNote)
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 30)
        }
        .navigationTitle("دليل البرامج")
        .task { selected = channels.first }
        .task(id: selected?.id) { await loadPrograms() }
        .task(id: query) { await runSearch() }
    }

    private var channelPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(channels) { channel in
                    Button(channel.name) { selected = channel }
                        .buttonStyle(.bordered)
                        .tint(selected?.id == channel.id ? Theme.yellow : nil)
                        .fontWeight(selected?.id == channel.id ? .bold : .regular)
                }
            }
        }
        .scrollClipDisabled()
    }

    private var dayPicker: some View {
        HStack(spacing: 12) {
            ForEach(0..<3) { offset in
                Button(offset == 0 ? "اليوم" : offset == 1 ? "غداً" : "بعد غداً") { dayOffset = offset }
                    .buttonStyle(.bordered)
                    .tint(dayOffset == offset ? Theme.yellow : nil)
                    .fontWeight(dayOffset == offset ? .bold : .regular)
            }
        }
    }

    private var programmesSection: some View {
        Group {
            if loading {
                ProgressView("جارٍ تحميل الدليل…").frame(maxWidth: .infinity, minHeight: 300)
            } else if let channel = selected {
                if dayPrograms.isEmpty {
                    if dayOffset == 0 && loadedOnce {
                        MessageView(icon: "list.bullet.rectangle", title: "لا يوجد دليل لهذه القناة",
                                    message: "مزودك لا يرسل دليل برامج لهذه القناة. جرّب قناة أخرى، أو شاهدها مباشرة من شبكة القنوات.")
                    } else if dayOffset > 0 {
                        MessageView(icon: "calendar", title: "لا توجد برامج في \(dayLabel)",
                                    message: source.coversOnlyToday
                                        ? "الدليل الذي يرسله مزودك يغطي اليوم فقط. اختر «اليوم» لعرض البرامج."
                                        : "لا توجد برامج في هذا اليوم ضمن الدليل الذي أرسله مزودك.")
                    }
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("\(channel.name) — \(dayLabel)")
                            .font(.title2).bold()
                        ForEach(dayPrograms) { program in
                            EPGProgramRow(channel: channel, program: program, source: source)
                        }
                    }
                }
            }
        }
    }

    private var searchSection: some View {
        Group {
            if searching {
                ProgressView("جارٍ البحث في الدليل…")
            } else if results.isEmpty {
                MessageView(icon: "magnifyingglass", title: "لا توجد نتائج",
                            message: "لا يوجد برنامج يطابق «\(query)» في العنوان أو الوصف لهذه القائمة.")
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("\(results.count) نتيجة")
                        .font(.title2).bold()
                    ForEach(results, id: \.program.id) { hit in
                        EPGProgramRow(channel: hit.channel, program: hit.program, source: source)
                    }
                }
            }
        }
    }

    private func loadPrograms() async {
        guard let channel = selected else { return }
        loading = true
        defer { loading = false; loadedOnce = true }
        programs = await source.programs(channel: channel)
    }

    private func runSearch() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else { results = []; searching = false; return }
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else { return }
        searching = true
        results = await source.search(channels: channels, query: term)
        searching = false
    }
}

/// One programme: time, title, description, progress when live, and
/// "play live" / "from the beginning" (the latter only when the
/// programme has started AND the source offers an archive for this
/// channel — see `EPGSource.catchupURL`).
struct EPGProgramRow: View {
    let channel: Channel
    let program: EPGProgram
    let source: EPGSource

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(program.timeRange).font(.caption).foregroundStyle(Theme.yellow).monospacedDigit()
                Text(channel.name).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if program.isNow {
                    Text("الآن").font(.caption).bold().foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Theme.red, in: Capsule())
                }
            }
            Text(program.title).font(.headline)
            if let desc = program.description, !desc.isEmpty {
                Text(desc).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            if program.isNow { ProgressBar(value: program.progress) }
            HStack(spacing: 12) {
                Button {
                    Player.play(url: channel.url, title: channel.name, subtitle: program.title)
                } label: {
                    Label("تشغيل مباشر", systemImage: "play.fill")
                }
                if let url = source.catchupURL(channel: channel, program: program) {
                    Button {
                        Player.play(url: url, title: channel.name, subtitle: "من البداية — \(program.title)")
                    } label: {
                        Label("من البداية", systemImage: "gobackward")
                    }
                }
            }
            .font(.subheadline)
        }
        .padding(16)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ChannelGrid: View {
    let channels: [Channel]
    private let columns = [GridItem(.adaptive(minimum: px(300), maximum: px(300)), spacing: px(40))]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 50) {
            ForEach(channels) { ChannelCard(channel: $0) }
        }
    }
}

struct ChannelCard: View {
    let channel: Channel
    @Environment(IPTVStore.self) private var iptv
    /// Phase 7: reopen a saved Dual Audio combo from the channel menu.
    @State private var showCombos = false

    var body: some View {
        VStack(spacing: 14) {
            Button {
                Player.play(url: channel.url, title: channel.name, subtitle: channel.group)
            } label: {
                ZStack {
                    Theme.paper
                    RemoteImage(url: channel.logo, width: px(300), height: px(170), fit: true, placeholder: "tv")
                }
                .frame(width: px(300), height: px(170))
            }
            .cardButtonStyle()
            .contextMenu {
                Button {
                    Player.play(url: channel.url, title: channel.name, subtitle: channel.group)
                } label: {
                    Label("تشغيل", systemImage: "play.fill")
                }
                Button {
                    iptv.audioPickerFor = channel
                } label: {
                    Label("تشغيل الصورة مع صوت قناة أخرى", systemImage: "speaker.wave.2.bubble")
                }
                // Phase 7: saved picture+sound pairings, reachable
                // without starting a dual session first.
                Button {
                    showCombos = true
                } label: {
                    Label("تركيبات الصوت الثنائي المحفوظة", systemImage: "bookmark")
                }
                Button {
                    iptv.toggleFavorite(channel)
                } label: {
                    Label(iptv.isFavorite(channel) ? "إزالة من المفضلة" : "أضف إلى المفضلة",
                          systemImage: iptv.isFavorite(channel) ? "star.slash" : "star")
                }
                Button {
                    iptv.multi = MultiRequest(channels: [channel])
                } label: {
                    Label("عرض متعدد مع هذه القناة", systemImage: "rectangle.split.2x2")
                }
            }
            Text(channel.name)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: px(300))
        }
        // Phase 7: open a saved combo straight from the channel menu.
        .sheet(isPresented: $showCombos) {
            DualComboListSheet { combo in
                guard let pair = DualAudioComboStore.shared.resolve(combo, in: iptv.allChannels) else { return }
                showCombos = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(450))
                    iptv.dual = DualRequest(video: pair.video, audio: pair.audio,
                                            offset: combo.offset, videoVolume: combo.videoVolume,
                                            audioVolume: combo.audioVolume)
                }
            }
        }
    }
}
