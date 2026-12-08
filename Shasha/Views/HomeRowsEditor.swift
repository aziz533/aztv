import SwiftUI

/// Shelves builder (Phase 3): reorder / show / hide home rows, choose
/// each row's look, rename any row, and add new rows from any source
/// the app already has — Jellyfin libraries (from the server), Trakt
/// lists, live channels, and TMDb lists. Rows are saved in the same
/// layout the home screen reads, so changes show up at once.
///
/// "Remove" is deliberately hide, not delete: a hidden row stays in
/// the saved layout and can be shown again. (Deleting a row would
/// just make `HomeLayout.merged` re-add it from the defaults.)
struct HomeRowsEditor: View {
    let client: JellyfinClient?
    @State private var rows: [HomeRowConfig] = []
    @State private var loaded = false
    /// Row being renamed (inline text field instead of its title).
    @State private var editingId: String?

    /// Sources you can add as a row. Libraries already come from the
    /// server; these are the extra shelves Phase 3 added.
    private static let addable: [(id: String, title: String, style: RowStyle)] = [
        ("live.favorites", "قنواتي المفضلة", .posters),
        ("live.all", "كل القنوات المباشرة", .posters),
        ("tmdb.trending-movies", "أفلام رائجة (TMDb)", .posters),
        ("tmdb.trending-series", "مسلسلات رائجة (TMDb)", .posters),
        ("tmdb.top-movies", "أعلى الأفلام تقييماً (TMDb)", .top10),
        ("tmdb.top-series", "أعلى المسلسلات تقييماً (TMDb)", .top10),
    ]

    private var missing: [(id: String, title: String, style: RowStyle)] {
        Self.addable.filter { source in !rows.contains { $0.id == source.id } }
    }

    var body: some View {
        Form {
            Section {
                if !loaded { ProgressView() }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    HStack(spacing: px(16)) {
                        Toggle(isOn: Binding(get: { rows[index].visible }, set: { rows[index].visible = $0; save() })) {
                            VStack(alignment: .leading, spacing: 2) {
                                if editingId == row.id {
                                    TextField("اسم السطر", text: Binding(
                                        get: { rows[index].title },
                                        set: { rows[index].title = $0 }))
                                    .onSubmit { editingId = nil; save() }
                                } else {
                                    Text(row.title)
                                }
                                if isLibrary(row) { Text(rows[index].style.label).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                        Button { editingId = editingId == row.id ? nil : row.id } label: {
                            Image(systemName: "pencil")
                        }
                        if isLibrary(row) {
                            Menu {
                                ForEach(RowStyle.allCases) { style in
                                    Button(style.label) { rows[index].style = style; save() }
                                }
                            } label: { Image(systemName: "rectangle.grid.1x2") }
                        }
                        Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(index == 0)
                        Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(index == rows.count - 1)
                    }
                }
            } header: {
                Text("ترتيب سطور الصفحة الرئيسية")
            } footer: {
                Text("فعّل أو أخفِ أي سطر، وحرّكه للأعلى أو للأسفل، واختر شكله: مرقّم (أفضل 10) أو بوسترات أو صور عريضة. اضغط القلم لإعادة تسمية سطر — الاسم الجديد يبقى حتى بعد تحديث المكتبات.")
            }
            if !missing.isEmpty {
                Section {
                    ForEach(missing, id: \.id) { source in
                        Button {
                            rows.append(HomeRowConfig(id: source.id, title: source.title, visible: true, style: source.style))
                            save()
                        } label: {
                            Label("إضافة «\(source.title)»", systemImage: "plus.circle")
                        }
                    }
                } header: {
                    Text("إضافة سطر جديد")
                } footer: {
                    Text("سطور من القنوات المباشرة وقوائم TMDb. سطر TMDb يظهر فقط عند وجود مفتاح TMDb، وسطر «قنواتي المفضلة» يظهر فقط بعد تفضيل قناة (ضغطة مطولة على قناة ← «أضف إلى المفضلة»).")
                }
            }
            Section {
                Button("إعادة الترتيب الافتراضي", role: .destructive) {
                    HomeLayout.save([])
                    Task { await load() }
                }
            }
        }
        .navigationTitle("ترتيب الصفحة الرئيسية")
        .task { await load() }
    }

    private func isLibrary(_ row: HomeRowConfig) -> Bool {
        !["continue", "platforms", "awards", "libraries", "trakt.watchlist", "trakt.continue", "studios", "trakt.upnext", "trakt.upcoming",
          "live.favorites", "live.all", "tmdb.trending-movies", "tmdb.trending-series", "tmdb.top-movies", "tmdb.top-series"].contains(row.id)
    }

    private func move(_ index: Int, by delta: Int) {
        let target = index + delta
        guard rows.indices.contains(target) else { return }
        withAnimation(.easeOut(duration: Theme.motionStandard)) { rows.swapAt(index, target) }
        save()
    }

    private func save() { HomeLayout.save(rows) }

    private func load() async {
        let libs = (try? await client?.libraries()) ?? []
        rows = HomeLayout.merged(libraries: libs)
        loaded = true
    }
}
