import SwiftUI

struct LibraryTab: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationStack {
            if let session = store.session {
                let client = JellyfinClient(session: session)
                JellyfinHomeView(client: client)
                    .id(session.token)
                    .navigationDestination(for: Route.self) { RouteView(route: $0, client: client) }
            } else {
                VStack(spacing: 40) {
                    AZLogo(height: 110)
                    MessageView(icon: "server.rack",
                                title: "لا يوجد سيرفر",
                                message: "أضف سيرفر Jellyfin من تبويب الإعدادات لعرض أفلامك ومسلسلاتك.")
                        .frame(maxHeight: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct LibraryTile: View {
    let library: JellyfinItem
    let client: JellyfinClient

    var body: some View {
        let palette = Palette.for(library.id)
        NavigationLink(value: Route.library(library)) {
            ZStack(alignment: .bottomLeading) {
                palette.background
                RemoteImage(url: client.imageURL(library.id, maxHeight: 450), width: px(400), height: px(225),
                            placeholder: library.collectionType == "tvshows" ? "tv" : "film")
                    .grayscale(1)
                    .contrast(1.3)
                    .blendMode(.multiply)
                GrainOverlay(opacity: 0.2)
                Text(library.name.uppercased())
                    .font(Theme.display(50))
                    .foregroundStyle(palette.onBackground)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(20)
            }
            .frame(width: px(400), height: px(225))
            .compositingGroup()
        }
        .cardButtonStyle()
    }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case server, added, name, year, rating, premiere
    var id: String { rawValue }
    var label: String {
        switch self {
        case .server: return "ترتيب السيرفر"
        case .added: return "الأحدث إضافة"
        case .name: return "الاسم"
        case .year: return "سنة الإنتاج"
        case .rating: return "التقييم"
        case .premiere: return "تاريخ العرض"
        }
    }
    var jellyfinKey: String? {
        switch self {
        case .server: return nil
        case .added: return "DateCreated,SortName"
        case .name: return "SortName"
        case .year: return "ProductionYear,SortName"
        case .rating: return "CommunityRating,SortName"
        case .premiere: return "PremiereDate,SortName"
        }
    }
    var defaultAscending: Bool { self == .name }
}

enum LibraryLayout: String, CaseIterable, Identifiable {
    case grid, list, ranked
    var id: String { rawValue }
    var label: String {
        switch self {
        case .grid: return "بوسترات"
        case .list: return "قائمة"
        case .ranked: return "مرقّمة"
        }
    }
    var icon: String {
        switch self {
        case .grid: return "square.grid.3x2"
        case .list: return "list.bullet"
        case .ranked: return "list.number"
        }
    }
}

struct LibraryGridView: View {
    let library: JellyfinItem
    let client: JellyfinClient

    @AppStorage("library.sort") private var sortRaw = LibrarySort.server.rawValue
    @AppStorage("library.ascending") private var ascending = false
    @AppStorage("library.layout") private var layoutRaw = LibraryLayout.grid.rawValue

    @State private var items: [JellyfinItem] = []
    @State private var total = Int.max
    @State private var loading = false
    @State private var error: String?
    /// Phase 6 scroll fix: keyboard arrows / wheel position (Mac) and PageUp/Down.
    @State private var scrollPoint = CGPoint.zero

    private var sort: LibrarySort { LibrarySort(rawValue: sortRaw) ?? .server }
    private var layout: LibraryLayout { LibraryLayout(rawValue: layoutRaw) ?? .grid }
    private let columns = [GridItem(.adaptive(minimum: px(240), maximum: px(240)), spacing: px(48))]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: px(20)) {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle(text: HomeLayout.arabicName(library.name), size: 52)
                    if total != Int.max { Sticker(text: "\(total)", palette: .yellow) }
                }
                controls
                if let error, items.isEmpty {
                    MessageView(icon: "exclamationmark.triangle", title: "حدث خطأ", message: error) {
                        Task { await reload() }
                    }
                }
                switch layout {
                case .grid:
                    LazyVGrid(columns: columns, alignment: .leading, spacing: px(50)) {
                        ForEach(items) { item in
                            ItemCard(item: item, client: client).onAppear { more(after: item) }
                        }
                    }
                case .list, .ranked:
                    LazyVStack(alignment: .leading, spacing: px(18)) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                            LibraryListRow(item: item, client: client, rank: layout == .ranked ? index + 1 : nil)
                                .onAppear { more(after: item) }
                        }
                    }
                }
                if loading { ProgressView().padding() }
            }
            .padding(.vertical, px(24))
        }
        .verticalScrollInput(point: $scrollPoint)
        .task(id: "\(sortRaw)|\(ascending)") { await reload() }
    }

    private var controls: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: px(14)) {
                Menu {
                    Picker("الترتيب", selection: $sortRaw) {
                        ForEach(LibrarySort.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                } label: {
                    Label("الترتيب: \(sort.label)", systemImage: "arrow.up.arrow.down")
                }
                if sort != .server {
                    Button { ascending.toggle() } label: {
                        Label(ascending ? "تصاعدي" : "تنازلي", systemImage: ascending ? "arrow.up" : "arrow.down")
                    }
                }
                ForEach(LibraryLayout.allCases) { l in
                    Button { layoutRaw = l.rawValue } label: {
                        Label(l.label, systemImage: l.icon)
                            .foregroundStyle(layout == l ? Theme.cream : Color.primary)
                    }
                    .tint(layout == l ? Theme.red : nil)
                }
            }
            .padding(.vertical, px(10))
        }
        .scrollClipDisabled()
    }

    private func more(after item: JellyfinItem) {
        if item.id == items.last?.id { Task { await loadMore() } }
    }

    private func reload() async {
        items = []
        total = Int.max
        await loadMore()
    }

    private func loadMore() async {
        guard !loading, items.count < total else { return }
        loading = true
        defer { loading = false }
        do {
            let page: (items: [JellyfinItem], total: Int)
            if let key = sort.jellyfinKey {
                page = try await client.items(in: library, start: items.count, sortBy: key, ascending: ascending)
            } else if items.isEmpty {
                let first = try await client.rowItems(library, limit: 200)
                page = (first, first.count)
            } else {
                page = ([], items.count)
            }
            items += page.items
            total = page.items.isEmpty ? items.count : page.total
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Compact row: (rank) poster, title, year, rating, overview.
struct LibraryListRow: View {
    let item: JellyfinItem
    let client: JellyfinClient
    let rank: Int?

    var body: some View {
        NavigationLink(value: Route.item(item)) {
            HStack(alignment: .center, spacing: px(22)) {
                if let rank {
                    Text("\(rank)")
                        .font(Theme.display(64))
                        .foregroundStyle(rank <= 3 ? Theme.yellow : Theme.cream)
                        .frame(width: px(90))
                }
                ArabicItemPoster(item: item, client: client, size: CGSize(width: px(110), height: px(165)))
                    .clipShape(RoundedRectangle(cornerRadius: px(10)))
                VStack(alignment: .leading, spacing: px(8)) {
                    Text(item.name).font(.headline).lineLimit(1)
                    HStack(spacing: px(14)) {
                        if let y = item.year { Text(String(y)) }
                        if let r = item.rating { Label(String(format: "%.1f", r), systemImage: "star.fill") }
                        if let rt = item.runtimeText { Text(rt) }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    if let o = item.overview { Text(o).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
            .padding(px(16))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .cardButtonStyle()
    }
}
