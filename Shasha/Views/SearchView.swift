import SwiftUI

/// One EPG hit in the unified search (Phase 9): the programme, its
/// channel, and the guide source that knows how to play it (live,
/// or "from the beginning" when the provider offers an archive).
struct ProgramHit: Identifiable {
    let channel: Channel
    let program: EPGProgram
    let source: EPGSource
    var id: String { channel.id + "|" + program.id }
}

struct SearchTab: View {
    @Environment(AppStore.self) private var store
    @Environment(IPTVStore.self) private var iptv

    @State private var query = ""
    @State private var results: [JellyfinItem] = []
    @State private var programResults: [ProgramHit] = []
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    private var client: JellyfinClient? { store.session.map(JellyfinClient.init) }

    private var channelResults: [(playlist: Playlist, channel: Channel)] {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2 else { return [] }
        var found: [(Playlist, Channel)] = []
        for playlist in store.playlists {
            for channel in iptv.channels[playlist.id] ?? [] where channel.name.localizedCaseInsensitiveContains(term) {
                found.append((playlist, channel))
                if found.count >= 60 { return found }
            }
        }
        return found
    }

    /// Guide sources, one per playlist that has a guide (Xtream's
    /// short EPG, or the XMLTV file a plain-M3U list points to),
    /// with the channels worth searching: favourites first, then
    /// the first 40 of the list. A playlist with no guide is not a
    /// source at all — its channels never appear in «البرامج», and
    /// a channel with no guide simply has no programmes to match.
    private var epgSources: [(source: EPGSource, channels: [Channel])] {
        var out: [(EPGSource, [Channel])] = []
        for playlist in store.playlists {
            let source: EPGSource?
            if let account = playlist.xtreamAccount {
                source = .xtream(account)
            } else if let url = iptv.xmltvURLs[playlist.id] {
                source = .xmltv(playlistId: playlist.id, url: url)
            } else {
                source = nil
            }
            guard let source else { continue }
            let all = iptv.channels[playlist.id] ?? []
            var picked: [Channel] = []
            var seen = Set<String>()
            for channel in all where iptv.isFavorite(channel) {
                picked.append(channel)
                seen.insert(channel.id)
            }
            for channel in all where !seen.contains(channel.id) {
                if picked.count >= 40 { break }
                picked.append(channel)
            }
            guard !picked.isEmpty else { continue }
            out.append((source, picked))
        }
        return out
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 30) {
                    if let client, !results.isEmpty {
                        Shelf("أفلام ومسلسلات") {
                            ForEach(results) { ItemCard(item: $0, client: client, showSearchBadges: true) }
                        }
                    }
                    let channels = channelResults
                    if !channels.isEmpty {
                        Text("القنوات").font(.title3.bold())
                        ChannelGrid(channels: channels.map(\.channel)) { channel in
                            channels.first { $0.channel.id == channel.id }?.playlist.name
                        }
                    }
                    if !programResults.isEmpty {
                        Text("البرامج").font(.title3.bold())
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(programResults) { hit in
                                EPGProgramRow(channel: hit.channel, program: hit.program, source: hit.source)
                            }
                        }
                    }
                    if query.count >= 2 && results.isEmpty && channels.isEmpty && programResults.isEmpty {
                        Text("لا توجد نتائج").foregroundStyle(.secondary).padding(.top, 60)
                    }
                }
            }
            .verticalScrollInput(point: $scrollPoint)
            .searchable(text: $query, prompt: "ابحث عن فيلم أو مسلسل أو قناة أو برنامج")
            .task(id: query) { await search() }
            .navigationDestination(for: Route.self) { route in
                if let client { RouteView(route: route, client: client) }
            }
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2, let client else { results = []; programResults = []; return }
        try? await Task.sleep(for: .milliseconds(400))   // debounce typing
        guard !Task.isCancelled else { return }
        let found = (try? await client.search(term)) ?? []
        if !Task.isCancelled { results = found }
        // Programmes: same debounce, same cancellation; every guide
        // source is searched in parallel (favourites + first 40
        // channels per list, as in the guide view).
        let sources = epgSources
        guard !sources.isEmpty else { programResults = []; return }
        let hits = await withTaskGroup(of: [ProgramHit].self) { group in
            for (source, channels) in sources {
                group.addTask {
                    let found = await source.search(channels: channels, query: term)
                    return found.map { ProgramHit(channel: $0.channel, program: $0.program, source: source) }
                }
            }
            var all: [ProgramHit] = []
            for await found in group { all += found }
            return all
        }
        guard !Task.isCancelled else { return }
        programResults = Array(hits.sorted { $0.program.start < $1.program.start }.prefix(40))
    }
}
