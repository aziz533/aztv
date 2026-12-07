import SwiftUI

struct SearchTab: View {
    @Environment(AppStore.self) private var store
    @Environment(IPTVStore.self) private var iptv

    @State private var query = ""
    @State private var results: [JellyfinItem] = []
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    private var client: JellyfinClient? { store.session.map(JellyfinClient.init) }

    private var channelResults: [Channel] {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2 else { return [] }
        var found: [Channel] = []
        for playlist in store.playlists {
            for channel in iptv.channels[playlist.id] ?? [] where channel.name.localizedCaseInsensitiveContains(term) {
                found.append(channel)
                if found.count >= 60 { return found }
            }
        }
        return found
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 30) {
                    if let client, !results.isEmpty {
                        Shelf("أفلام ومسلسلات") {
                            ForEach(results) { ItemCard(item: $0, client: client) }
                        }
                    }
                    let channels = channelResults
                    if !channels.isEmpty {
                        Text("القنوات").font(.title3.bold())
                        ChannelGrid(channels: channels)
                    }
                    if query.count >= 2 && results.isEmpty && channels.isEmpty {
                        Text("لا توجد نتائج").foregroundStyle(.secondary).padding(.top, 60)
                    }
                }
            }
            .verticalScrollInput(point: $scrollPoint)
            .searchable(text: $query, prompt: "ابحث عن فيلم أو مسلسل أو قناة")
            .task(id: query) { await search() }
            .navigationDestination(for: Route.self) { route in
                if let client { RouteView(route: route, client: client) }
            }
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespaces)
        guard term.count >= 2, let client else { results = []; return }
        try? await Task.sleep(for: .milliseconds(400))   // debounce typing
        guard !Task.isCancelled else { return }
        let found = (try? await client.search(term)) ?? []
        if !Task.isCancelled { results = found }
    }
}
