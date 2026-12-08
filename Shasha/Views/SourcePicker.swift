import SwiftUI

/// Readable summary of one copy (media source) on the server.
struct SourceSummary: Identifiable, Hashable {
    let source: MediaSource
    var id: String { source.id }

    let resolution: String?       // 4K / 1080p / 720p / SD
    let width: Int
    let hdr: [String]             // ["Dolby Vision", "HDR10+"] …
    let codec: String?            // HEVC / H.264 / AV1
    let audio: String?            // TrueHD / DTS-HD MA / DD+ / DD / AAC …
    let atmos: Bool
    let channels: String?         // 7.1 / 5.1 / 2.0
    let sizeText: String?
    let sizeBytes: Int64
    let cached: Bool?             // nil = unknown
    let arabicSubs: Bool
    let arabicAudio: Bool
    let tags: [String]            // IMAX, REMUX, WEB-DL …
    let detailLines: [String]     // the server's own description

    init(_ s: MediaSource) {
        source = s
        let streams = s.mediaStreams ?? []
        let video = streams.first { $0.type == "Video" }
        let audios = streams.filter { $0.type == "Audio" }
        let name = s.name ?? ""
        let upper = name.uppercased()

        width = video?.width ?? 0
        let h = video?.height ?? 0
        if width >= 3800 || h >= 2100 || upper.contains("2160P") || upper.contains("4K") { resolution = "4K" }
        else if width >= 1900 || h >= 1060 || upper.contains("1080P") { resolution = "1080p" }
        else if width >= 1260 || h >= 700 || upper.contains("720P") { resolution = "720p" }
        else if width > 0 || upper.contains("480P") { resolution = "SD" }
        else { resolution = nil }

        var hdrs: [String] = []
        let range = (video?.videoRangeType ?? video?.videoRange ?? "").uppercased()
        if range.contains("DOVI") || upper.contains("DOLBY VISION") || upper.contains(" DV ") { hdrs.append("Dolby Vision") }
        if range.contains("HDR10PLUS") || upper.contains("HDR10+") { hdrs.append("HDR10+") }
        else if range.contains("HDR10") || (range == "HDR") || upper.contains("HDR") { if !hdrs.contains("HDR10") { hdrs.append("HDR10") } }
        if range.contains("HLG") { hdrs.append("HLG") }
        hdr = hdrs

        switch (video?.codec ?? "").lowercased() {
        case "hevc", "h265": codec = "HEVC"
        case "h264", "avc": codec = "H.264"
        case "av1": codec = "AV1"
        case "": codec = upper.contains("HEVC") || upper.contains("X265") ? "HEVC" : nil
        case let other: codec = other.uppercased()
        }

        let main = audios.first
        let audioText = audios.map { "\($0.codec ?? "") \($0.profile ?? "") \($0.displayTitle ?? "")" }.joined(separator: " ").lowercased()
        atmos = audioText.contains("atmos") || upper.contains("ATMOS")
        switch (main?.codec ?? "").lowercased() {
        case "truehd": audio = "TrueHD"
        case "dts": audio = audioText.contains("ma") || audioText.contains("hd") ? "DTS-HD MA" : (audioText.contains("x") && audioText.contains("dts:x") ? "DTS:X" : "DTS")
        case "eac3": audio = "DD+"
        case "ac3": audio = "Dolby Digital"
        case "aac": audio = "AAC"
        case "flac": audio = "FLAC"
        case "opus": audio = "Opus"
        case "": audio = nil
        case let other: audio = other.uppercased()
        }
        if let ch = audios.compactMap(\.channels).max() {
            channels = ch >= 8 ? "7.1" : ch >= 6 ? "5.1" : ch == 2 ? "2.0" : "\(ch)ch"
        } else { channels = nil }

        sizeBytes = s.size ?? 0
        if sizeBytes > 0 {
            let gb = Double(sizeBytes) / 1_073_741_824
            sizeText = gb >= 1 ? String(format: "%.1f GB", gb) : String(format: "%.0f MB", Double(sizeBytes) / 1_048_576)
        } else { sizeText = nil }

        if upper.contains("NOT CACHED") || upper.contains("UNCACHED") { cached = false }
        else if upper.contains("CACHED") || name.contains("⚡") { cached = true }
        else { cached = nil }

        arabicSubs = streams.contains { $0.isArabicSubtitle } || upper.contains("ARABIC SUB") || name.contains("ترجمة")
        arabicAudio = audios.contains { SubtitleSettings.isArabic($0.language) || SubtitleSettings.isArabic($0.displayTitle) }

        var t: [String] = []
        for tag in ["IMAX", "REMUX", "WEB-DL", "WEBRIP", "BLURAY", "HYBRID", "3D"] where upper.contains(tag) {
            t.append(tag == "BLURAY" ? "BluRay" : tag == "WEBRIP" ? "WEBRip" : tag)
        }
        tags = t
        detailLines = name.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Transparent ranking (Phase 2, Harbor's parse → trust → score → rank,
    /// simplified): quality first, then Arabic / the user's language, then
    /// known reliability. The weights are ordered on purpose — the biggest
    /// quality gap (4K vs SD = 3000) beats the whole language bonus (1000),
    /// and reliability only breaks near-ties. Health (the probe in
    /// SourcePickerView) still puts copies that don't play last, on top of
    /// this score. See scoreReasons for the human-readable breakdown.
    static func score(_ s: SourceSummary) -> Int {
        var v = 0
        // Phase 5: the picture-quality setting is real — a "saver" user
        // is not offered a 4K copy first (the server would transcode it
        // down anyway), and "balanced" narrows the 4K lead.
        switch (s.resolution, PictureQuality.current) {
        case ("4K", .saver): v += 3000
        case ("4K", .balanced): v += 3500
        case ("4K", _): v += 4000
        case ("1080p", _): v += 3000
        case ("720p", _): v += 2000
        default: v += 1000
        }
        if s.hdr.contains("Dolby Vision") { v += 300 } else if !s.hdr.isEmpty { v += 200 }
        if s.atmos { v += 50 }
        if s.codec == "HEVC" || s.codec == "AV1" { v += 20 }
        if s.arabicSubs { v += 500 }
        if s.arabicAudio { v += 500 }
        if s.cached == true { v += 100 }
        if s.cached == false { v -= 100 }
        return v
    }

    /// Why this copy ranks where it does, in the same priority order as
    /// the score: quality, then Arabic, then reliability. Shown on the card.
    var scoreReasons: [String] {
        var out: [String] = []
        if let r = resolution { out.append(r) }
        if let h = hdr.first { out.append(h) }
        if atmos { out.append("Atmos") }
        if arabicSubs { out.append("ترجمة عربية") }
        if arabicAudio { out.append("صوت عربي") }
        if cached == true { out.append("جاهزة فورًا") }
        if cached == false { out.append("غير مخزّنة") }
        return out
    }

    static func rank(_ a: SourceSummary, _ b: SourceSummary) -> Bool {
        let sa = score(a), sb = score(b)
        return sa != sb ? sa > sb : a.sizeBytes > b.sizeBytes
    }
}

// MARK: - Badges

/// Format badge drawn in the AZ style (colour per kind, icon + text).
struct FormatBadge: View {
    enum Kind { case resolution, hdr, dolbyVision, codec, audio, atmos, channels, size, ready, slow, arabic, tag }
    let text: String
    let kind: Kind

    private var colors: (bg: AnyShapeStyle, fg: Color) {
        switch kind {
        case .resolution: return (AnyShapeStyle(Theme.red), .white)
        case .dolbyVision: return (AnyShapeStyle(LinearGradient(colors: [Color(red: 0.42, green: 0.1, blue: 0.75), Color(red: 0.12, green: 0.05, blue: 0.3)], startPoint: .leading, endPoint: .trailing)), .white)
        case .hdr: return (AnyShapeStyle(LinearGradient(colors: [Color(red: 1, green: 0.55, blue: 0.1), Theme.red], startPoint: .leading, endPoint: .trailing)), .white)
        case .codec: return (AnyShapeStyle(Theme.cobalt), .white)
        case .audio, .channels: return (AnyShapeStyle(Color.white.opacity(0.14)), .white)
        case .atmos: return (AnyShapeStyle(Color.black), .white)
        case .size: return (AnyShapeStyle(Theme.cream), Theme.ink)
        case .ready: return (AnyShapeStyle(Color(red: 0.12, green: 0.62, blue: 0.32)), .white)
        case .slow: return (AnyShapeStyle(Color.white.opacity(0.1)), .white.opacity(0.7))
        case .arabic: return (AnyShapeStyle(Theme.red), .white)
        case .tag: return (AnyShapeStyle(Color.clear), Theme.cream)
        }
    }

    private var icon: String? {
        switch kind {
        case .dolbyVision, .hdr: return "sun.max.fill"
        case .codec: return "film"
        case .audio: return "speaker.wave.2.fill"
        case .atmos: return "dot.radiowaves.up.forward"
        case .channels: return "hifispeaker.2.fill"
        case .size: return "internaldrive"
        case .ready: return "bolt.fill"
        case .slow: return "hourglass"
        case .arabic: return "captions.bubble.fill"
        default: return nil
        }
    }

    var body: some View {
        HStack(spacing: px(6)) {
            if let icon { Image(systemName: icon).font(.system(size: px(17), weight: .bold)) }
            Text(text).font(.system(size: px(kind == .resolution ? 26 : 19), weight: .heavy))
        }
        .padding(.horizontal, px(12))
        .padding(.vertical, px(6))
        .background(colors.bg, in: RoundedRectangle(cornerRadius: px(8)))
        .overlay {
            if kind == .tag { RoundedRectangle(cornerRadius: px(8)).stroke(Theme.cream.opacity(0.6), lineWidth: 1.5) }
        }
        .foregroundStyle(colors.fg)
        .fixedSize()
    }
}

// MARK: - Picker

struct SourcePickerView: View {
    let item: JellyfinItem
    let client: JellyfinClient
    let onPick: (MediaSource) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sources: [SourceSummary] = []
    @State private var loading = true
    @State private var error: String?
    @State private var filter = "all"
    @State private var health: [String: Bool] = [:]

    private var filtered: [SourceSummary] {
        switch filter {
        case "4k": return sources.filter { $0.resolution == "4K" }
        case "1080": return sources.filter { $0.resolution == "1080p" }
        case "ready": return sources.filter { $0.cached == true }
        case "arabic": return sources.filter { $0.arabicSubs || $0.arabicAudio }
        default: return sources
        }
    }

    /// Working copies first (once checked), broken ones last.
    private var ordered: [SourceSummary] {
        filtered.sorted { a, b in
            let ha = health[a.id] ?? true, hb = health[b.id] ?? true
            return ha != hb ? ha : SourceSummary.rank(a, b)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: px(24)) {
                    header
                    Text("مرتبة حسب: الجودة أولاً، ثم العربية، ثم الموثوقية — والنسخ التي لا تعمل تظهر أخيراً.")
                        .font(.caption).foregroundStyle(.secondary)
                    if loading {
                        ProgressView("جارٍ جلب النسخ من السيرفر…").frame(maxWidth: .infinity, minHeight: px(300))
                    } else if let error {
                        Text(error).foregroundStyle(.red)
                    } else if sources.isEmpty {
                        Text("لا توجد نسخ متاحة لهذا العمل حاليًا.").foregroundStyle(.secondary)
                    } else {
                        filters
                        LazyVStack(alignment: .leading, spacing: px(22)) {
                            ForEach(ordered) { summary in
                                Button {
                                    dismiss()
                                    onPick(summary.source)
                                } label: {
                                    SourceCard(summary: summary, health: health[summary.id])
                                }
                                .cardButtonStyle()
                            }
                        }
                    }
                }
                .padding(px(40))
            }
            .background(AppBackground())
        }
        .task { await load() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: px(24)) {
            if let logo = client.logoURL(for: item) {
                RemoteImage(url: logo, width: px(320), height: px(110), fit: true, placeholder: "film")
                    .background(Color.clear)
            }
            VStack(alignment: .leading, spacing: px(6)) {
                SectionTitle(text: "اختر النسخة", size: 46)
                Text("\(item.name)\(item.year.map { " · \($0)" } ?? "") — \(sources.count) نسخة على السيرفر")
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var filters: some View {
        let counts: [(String, String, Int)] = [
            ("all", "الكل", sources.count),
            ("ready", "⚡ جاهزة فورًا", sources.filter { $0.cached == true }.count),
            ("4k", "4K", sources.filter { $0.resolution == "4K" }.count),
            ("1080", "1080p", sources.filter { $0.resolution == "1080p" }.count),
            ("arabic", "عربي", sources.filter { $0.arabicSubs || $0.arabicAudio }.count),
        ]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: px(16)) {
                ForEach(counts.filter { $0.0 == "all" || $0.2 > 0 }, id: \.0) { key, label, count in
                    Button { filter = key } label: {
                        Text("\(label)  \(count)")
                            .fontWeight(filter == key ? .bold : .regular)
                            .foregroundStyle(filter == key ? Theme.cream : Color.primary)
                    }
                    .tint(filter == key ? Theme.red : nil)
                }
            }
            .padding(.vertical, px(10))
        }
        .scrollClipDisabled()
    }

    private func load() async {
        do {
            let list = try await client.sources(for: item)
            sources = list.map(SourceSummary.init).sorted(by: SourceSummary.rank)
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
        // Check every copy in parallel (4 KB each) and mark which ones really play.
        await withTaskGroup(of: (String, Bool).self) { group in
            for s in sources {
                group.addTask { (s.id, await client.probe(s.source, itemId: item.id)) }
            }
            for await (id, ok) in group {
                withAnimation(.easeOut(duration: Theme.motionStandard)) { health[id] = ok }
            }
        }
    }
}

private struct SourceCard: View {
    let summary: SourceSummary
    let health: Bool?

    /// First line of the server's description is the provider; the rest describes the file.
    private var headline: String { summary.detailLines.first ?? (summary.resolution ?? "نسخة") }
    private var lines: [String] { Array(summary.detailLines.dropFirst().prefix(7)) }

    var body: some View {
        VStack(alignment: .leading, spacing: px(12)) {
            HStack(alignment: .firstTextBaseline) {
                Text(headline)
                    .font(.system(size: px(30), weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if summary.cached == true && !headline.contains("⚡") { Text("⚡").font(.system(size: px(26))) }
                Spacer(minLength: px(20))
                if let size = summary.sizeText {
                    Text(size).font(.system(size: px(24), weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                }
                switch health {
                case .some(true): FormatBadge(text: "✓ تعمل", kind: .ready)
                case .some(false): FormatBadge(text: "✗ لا تعمل الآن", kind: .arabic)
                default: ProgressView().controlSize(.small)
                }
            }
            if !lines.isEmpty {
                VStack(alignment: .leading, spacing: px(4)) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: px(21)))
                            .foregroundStyle(.white.opacity(0.82))
                            .lineLimit(1)
                    }
                }
            }
            // Why this copy ranks here (same order as the score: quality,
            // then Arabic, then reliability). Transparent, one short line.
            if !summary.scoreReasons.isEmpty {
                Text("الترتيب: " + summary.scoreReasons.joined(separator: " · "))
                    .font(.system(size: px(19), weight: .semibold))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(1)
            }
            FlowRow(spacing: px(12)) {
                ForEach(BadgeSet.names(for: summary), id: \.self) { BadgeImage(name: $0) }
                if summary.cached == false { FormatBadge(text: "غير مخزّنة", kind: .slow) }
            }
        }
        .padding(px(26))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: px(22)))
        .opacity(health == false ? 0.45 : 1)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// Which badge pictures (from the FR-Badges set in Resources/Badges) describe a copy.
enum BadgeSet {
    static func names(for s: SourceSummary) -> [String] {
        let name = (s.source.name ?? "").uppercased()
        var out: [String] = []
        switch s.resolution {
        case "4K": out.append("4k")
        case "1080p": out.append("1080p")
        case "720p": out.append("720p")
        default: break
        }
        if s.hdr.contains("Dolby Vision") {
            out.append(s.hdr.contains("HDR10+") ? "dv-hdr10plus" : s.hdr.contains("HDR10") ? "dv-hdr10" : "dolby-vision")
        } else if s.hdr.contains("HDR10+") { out.append("hdr10plus") }
        else if s.hdr.contains("HDR10") { out.append("hdr10") }
        if s.hdr.contains("HLG") { out.append("hlg") }
        if s.atmos {
            out.append(s.audio == "TrueHD" ? "atmos-truehd" : s.audio == "DD+" ? "atmos-ddplus" : "atmos")
        } else {
            switch s.audio {
            case "TrueHD": out.append("truehd")
            case "DD+": out.append("ddplus")
            case "Dolby Digital": out.append("dd")
            case "DTS-HD MA": out.append("dtshd-ma")
            case "DTS:X": out.append("dtsx")
            case "DTS": out.append("dts")
            case "AAC": out.append("aac")
            case "FLAC": out.append("flac")
            default: break
            }
        }
        switch s.channels {
        case "7.1": out.append("7-1")
        case "5.1": out.append("5-1")
        case "2.0": out.append("2-0")
        default: break
        }
        switch s.codec {
        case "HEVC": out.append("hevc")
        case "H.264": out.append("avc")
        case "AV1": out.append("av1")
        default: break
        }
        if name.contains("10BIT") || name.contains("10-BIT") { out.append("10bit") }
        for tag in s.tags {
            switch tag {
            case "REMUX": out.append("source-remux")
            case "WEB-DL": out.append("source-webdl")
            case "WEBRip": out.append("source-webrip")
            case "BluRay": out.append(s.resolution == "4K" ? "source-uhd-bluray" : "source-bluray")
            case "IMAX": out.append("imax")
            default: break
            }
        }
        let platforms: [(String, [String])] = [
            ("netflix", [" NF ", ".NF.", "NETFLIX"]), ("appletv", ["ATVP", "APPLE TV", "APPLETV"]),
            ("prime", ["AMZN", "AMAZON", "PRIME VIDEO"]), ("disney", ["DSNP", "DISNEY"]),
            ("max", ["HMAX", " MAX ", ".MAX.", "HBO"]), ("hulu", ["HULU"]), ("paramount", ["PMTP", "PARAMOUNT"]),
            ("peacock", ["PCOK", "PEACOCK"]), ("shahid", ["SHAHID"]), ("crunchyroll", ["CRUNCHYROLL", " CR "]),
        ]
        if let p = platforms.first(where: { $0.1.contains { name.contains($0) } }) { out.append(p.0) }
        let audios = (s.source.mediaStreams ?? []).filter { $0.type == "Audio" }
        let langs = Set(audios.compactMap { a -> String? in
            guard let l = a.language?.lowercased() else { return nil }
            return ["eng": "en", "en": "en", "ara": "ar", "ar": "ar", "hin": "hi", "kor": "ko", "jpn": "ja",
                    "spa": "es", "fre": "fr", "fra": "fr", "chi": "zh", "zho": "zh"][l]
        })
        if langs.count > 1 { out.append("multi-audio") }
        for l in ["ar", "en", "hi", "ko", "ja", "es", "fr", "zh"] where langs.contains(l) { out.append("lang-\(l)") }
        if s.arabicSubs { out.append("sub-ar") }
        return out.filter(BadgeImage.exists)
    }
}

/// One badge picture, sized for the TV.
struct BadgeImage: View {
    let name: String

    static func exists(_ name: String) -> Bool {
        Bundle.main.url(forResource: "badge-\(name)", withExtension: "png") != nil
    }

    var body: some View {
        #if os(tvOS)
        if let image = UIImage(named: "badge-\(name)") {
            Image(uiImage: image).resizable().aspectRatio(contentMode: .fit).frame(height: px(40))
        }
        #else
        if let image = NSImage(named: "badge-\(name)") {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(height: px(40))
        }
        #endif
    }
}

/// Simple wrapping row for badges.
struct FlowRow: Layout {
    var spacing: CGFloat = px(8)

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth { y += rowHeight + spacing; x = 0; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x)
        }
        return CGSize(width: min(widest, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { y += rowHeight + spacing; x = bounds.minX; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

#if DEBUG
/// Test screen: copy cards built from sample data (launch with `-debugCards 1`).
struct DebugSourceCards: View {
    private static let json = """
    [{"Id":"a","Name":"Jellyfin ⚡\\n2160p | Web | Cached • Sport live |\\n🎬 Ted Lasso (2020) 📅 S04 E06\\n🎞 WEB-DL 📊 30 Mbps ☀️ HDR10 | DV\\n🎧 Atmos | DD+\\n📦 10.74 GB ⏱ 47m\\n🏷 CineStream 📡 Specs: WEB-DL • HDR10 • DV • DDP 5.1 Atmos ATVP","Size":11531553100,"Container":"mkv",
      "MediaStreams":[{"Type":"Video","Codec":"hevc","Width":3840,"Height":2160,"VideoRangeType":"DOVIWithHDR10"},{"Type":"Audio","Codec":"eac3","Channels":6,"Language":"eng","DisplayTitle":"English Atmos"},{"Type":"Subtitle","Language":"ara","DisplayTitle":"Arabic"}]},
     {"Id":"b","Name":"Jellyfin\\n1080p | BluRay | Not Cached\\n🎬 Ted Lasso (2020) 📅 S04 E06\\n🎞 BluRay REMUX 📊 25 Mbps\\n🎧 TrueHD 7.1\\n📦 18.2 GB ⏱ 47m","Size":19542101196,"Container":"mkv",
      "MediaStreams":[{"Type":"Video","Codec":"h264","Width":1920,"Height":1080},{"Type":"Audio","Codec":"truehd","Channels":8,"Language":"eng"},{"Type":"Audio","Codec":"ac3","Channels":6,"Language":"hin"}]}]
    """
    var body: some View {
        let sources = (try? JSONDecoder().decode([MediaSource].self, from: Data(Self.json.utf8))) ?? []
        ScrollView {
            VStack(spacing: px(22)) {
                ForEach(sources) { SourceCard(summary: SourceSummary($0), health: $0.id == "a" ? true : nil) }
            }
            .padding(px(60))
        }
    }
}
#endif


/// Finds the copy of another episode that matches the one you were watching.
enum SourceMatcher {
    static func ranked(_ sources: [MediaSource], like previous: MediaSource) -> [MediaSource] {
        let old = SourceSummary(previous)
        let oldGroup = releaseGroup(previous.name)
        let oldHead = old.detailLines.first?.lowercased()
        return sources.map { s -> (MediaSource, Int) in
            let new = SourceSummary(s)
            var score = 0
            if new.resolution == old.resolution { score += 50 } else { score -= 40 }
            if Set(new.hdr) == Set(old.hdr) { score += 20 }
            if new.codec == old.codec { score += 10 }
            if new.audio == old.audio { score += 10 }
            if new.atmos == old.atmos { score += 5 }
            score += Set(new.tags).intersection(old.tags).count * 5
            if let oldHead, new.detailLines.first?.lowercased() == oldHead { score += 15 }
            if let oldGroup, releaseGroup(s.name) == oldGroup { score += 40 }
            if new.cached == true { score += 8 }
            return (s, score)
        }
        .filter { $0.1 >= 50 }
        .sorted { $0.1 > $1.1 }
        .map(\.0)
    }

    /// "…x265 (FraMeSToR-LUMiX)" / "…-NTb.mkv" → the release group, which stays the same across a season.
    static func releaseGroup(_ name: String?) -> String? {
        guard let name else { return nil }
        let text = name.replacingOccurrences(of: ".mkv", with: "").replacingOccurrences(of: ".mp4", with: "")
        if let m = text.firstMatch(of: /-([A-Za-z0-9]{2,20})(?:\)|\s|$)/) { return String(m.1).lowercased() }
        return nil
    }
}
