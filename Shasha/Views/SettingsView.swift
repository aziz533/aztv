import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @Environment(IPTVStore.self) private var iptv
    @Environment(ProfileStore.self) private var profiles

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var loggingIn = false
    @State private var loginError: String?

    @State private var playlistName = ""
    @State private var playlistURL = ""
    @State private var playlistError: String?
    @State private var pendingDelete: Playlist?

    @State private var xtreamName = ""
    @State private var xtreamServer = ""
    @State private var xtreamUser = ""
    @State private var xtreamPassword = ""
    @State private var xtreamBusy = false
    @State private var xtreamMessage: String?
    @State private var xtreamFailed = false

    @AppStorage(SettingsKey.posterStyle) private var posterStyle = PosterStyle.defaultStyle.rawValue
    @AppStorage(SettingsKey.posterSize) private var posterSize = PosterSize.medium.rawValue
    @AppStorage(SettingsKey.showTitles) private var showTitles = true
    @AppStorage(SettingsKey.showRatings) private var showRatings = true
    @AppStorage(SettingsKey.matchContent) private var matchContent = true
    @AppStorage(SettingsKey.maxBitrate) private var maxBitrate = 0
    // Phase 5: picture quality (drives the real bitrate cap), Atmos
    // passthrough, and the top-left quality badge.
    @AppStorage(SettingsKey.pictureQuality) private var pictureQualityRaw = PictureQuality.best.rawValue
    @AppStorage(SettingsKey.audioPassthrough) private var audioPassthrough = true
    @AppStorage(SettingsKey.showQualityBadge) private var showQualityBadge = true
    @AppStorage(SettingsKey.heroBackdropStyle) private var heroBackdropStyle = HeroBackdropStyle.cinematic.rawValue
    @AppStorage(SettingsKey.heroDim) private var heroDim = HeroBackdropStyle.defaultDim
    @AppStorage(SettingsKey.heroShowCast) private var heroShowCast = true
    @AppStorage(SettingsKey.heroStyle) private var heroStyle = HeroStyle.focus.rawValue
    // Phase 3: theme engine, Hero motion, auto-skip, Ambient Mode, share.
    @AppStorage(SettingsKey.appTheme) private var appThemeRaw = AppTheme.editorial.rawValue
    @AppStorage(SettingsKey.heroMotion) private var heroMotionRaw = HeroMotion.kenBurns.rawValue
    @AppStorage(SettingsKey.autoSkipSegments) private var autoSkipSegments = false
    @AppStorage(SettingsKey.ambientEnabled) private var ambientEnabled = true
    @AppStorage(SettingsKey.ambientMinutes) private var ambientMinutes = 15
    @State private var showShareSheet = false
    @State private var showImportSheet = false
    @State private var importCode = ""
    @State private var importMessage: String?
    /// Phase 8 progressive disclosure: the advanced groups in Settings
    /// start collapsed; the essentials stay visible.
    @State private var showAdvancedAppearance = false
    @State private var showAdvancedPlayback = false
    @State private var showOnlineSubtitleKeys = false
    /// "" = never chosen: Advanced for users who already use Trakt/TMDb,
    /// Essential for a brand-new user (see settingsMode below).
    @AppStorage(SettingsKey.settingsMode) private var settingsModeRaw = ""

    /// Effective mode. An explicit choice always wins; without one, a user
    /// who already linked Trakt or set a TMDb key keeps the full settings
    /// they are used to, while a new user starts with the essentials only.
    private var settingsMode: SettingsMode {
        if let chosen = SettingsMode(rawValue: settingsModeRaw) { return chosen }
        return (trakt.isLinked || TMDBSettings.apiKey != nil) ? .advanced : .essential
    }
    private var isAdvanced: Bool { settingsMode == .advanced }
    private var advancedBinding: Binding<Bool> {
        Binding(get: { isAdvanced },
                set: { settingsModeRaw = ($0 ? SettingsMode.advanced : .essential).rawValue })
    }

    /// Panes shown in the current mode. Essential keeps accounts, library
    /// (appearance only), subtitles, playback and about; Advanced adds the
    /// Trakt/TMDb links pane and the advanced library options.
    private var visiblePanes: [Pane] {
        isAdvanced ? Pane.allCases : [.accounts, .library, .subtitles, .playback, .about]
    }

    enum Pane: String, CaseIterable, Identifiable, Hashable {
        case accounts, links, library, subtitles, playback, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .accounts: return "السيرفرات والحسابات"
            case .links: return "Trakt و TMDb"
            case .library: return "المكتبة والمظهر"
            case .subtitles: return "الترجمة"
            case .playback: return "التشغيل والجودة"
            case .about: return "حول التطبيق"
            }
        }
        var subtitle: String {
            switch self {
            case .accounts: return "Jellyfin · Xtream · قوائم M3U"
            case .links: return "متابعة المشاهدة والبوسترات العربية"
            case .library: return "ترتيب الصفحة الرئيسية · شكل البوسترات"
            case .subtitles: return "مجلد الترجمات · الحجم"
            case .playback: return "أعلى جودة · مطابقة الشاشة"
            case .about: return "الإصدار"
            }
        }
        var icon: String {
            switch self {
            case .accounts: return "server.rack"
            case .links: return "link"
            case .library: return "square.grid.2x2"
            case .subtitles: return "captions.bubble"
            case .playback: return "play.rectangle"
            case .about: return "info.circle"
            }
        }
        var color: Color {
            switch self {
            case .accounts: return Theme.red
            case .links: return Theme.red
            case .library: return Theme.paper
            case .subtitles: return Color(red: 0.2, green: 0.65, blue: 0.45)
            case .playback: return Color(red: 0.55, green: 0.3, blue: 0.85)
            case .about: return .gray
            }
        }
    }

    /// 2026-12-09: "مساحتي" — the display name and city, per profile.
    /// Saved to the active profile's namespace (`SpaceProfile`); the
    /// header of My Space and its weather / prayer times follow them.
    @State private var spaceName = SpaceProfile.name
    @State private var spacePlace = SpaceProfile.place
    @State private var editingSpace = false

    @State private var pane: Pane? = .accounts

    var body: some View {
        // Phase 3: a PIN-locked profile sees the PIN gate instead of
        // any settings page (unlocking lasts for this launch only).
        if profiles.settingsLocked {
            PinGateView()
        } else {
        #if os(macOS)
        // In-page sidebar (a NavigationSplitView would take over the window toolbar and hide the app's tabs).
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    AZLogo(height: 44).padding(.vertical, 14).padding(.horizontal, 10)
                    modeToggle
                        .padding(.horizontal, 10).padding(.bottom, 8)
                    ForEach(visiblePanes) { p in
                        Button { pane = p } label: {
                            paneRow(p)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background((pane ?? .accounts) == p ? Color.white.opacity(0.12) : .clear,
                                            in: RoundedRectangle(cornerRadius: 10))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
            .frame(width: 290)
            .background(Color.black.opacity(0.25))
            Divider()
            NavigationStack { paneContent(pane ?? .accounts) }
        }
        .onChange(of: settingsModeRaw) { _, _ in
            // Switched to Essential while on an Advanced-only pane (Links):
            // fall back to Accounts instead of showing a hidden pane.
            if let p = pane, !visiblePanes.contains(p) { pane = .accounts }
        }
        #else
        NavigationStack {
            List {
                AZLogo(height: 80).padding(.vertical, 20)
                modeToggle
                ForEach(visiblePanes) { p in
                    NavigationLink(value: p) { paneRow(p) }
                }
            }
            .navigationDestination(for: Pane.self) { paneContent($0) }
        }
        #endif
        }
    }

    /// Essential / Advanced switch, at the top of Settings on both Mac and
    /// tvOS. Essential shows only accounts, playback, subtitles and
    /// appearance; Advanced reveals Trakt/TMDb links and advanced library
    /// options. Nothing is paywalled — this only declutters a new user.
    private var modeToggle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("الإعدادات المتقدمة", isOn: advancedBinding)
                .font(.headline)
            Text(isAdvanced
                 ? "تظهر كل الأقسام، ومنها Trakt و TMDb وخيارات المكتبة المتقدمة."
                 : "تعرض الأساسيات فقط: الحسابات والتشغيل والترجمة والمظهر.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func paneRow(_ p: Pane) -> some View {
        HStack(spacing: 14) {
            Image(systemName: p.icon)
                .font(.system(size: px(26), weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: px(48), height: px(48))
                .background(p.color, in: RoundedRectangle(cornerRadius: px(11)))
            VStack(alignment: .leading, spacing: 2) {
                Text(p.title).font(.headline)
                Text(p.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }

    /// One settings page: grouped cards, centred at a comfortable reading width.
    @ViewBuilder
    private func paneContent(_ p: Pane) -> some View {
        Form {
            switch p {
            case .accounts:
                jellyfinSection
                xtreamSection
                playlistSection
                ProfilesSection()
                spaceIdentitySection
                ShareSection()
            case .links:
                traktSection
                tmdbSection
            case .library:
                // Row editor is Advanced-only; the Arabic-posters toggle is
                // an appearance choice, so it stays in Essential mode too.
                homeSection(showEditor: isAdvanced)
                appearanceSection
                heroAppearanceSection
                ambientSection
            case .subtitles:
                subtitleSection
            case .playback:
                playbackSection
            case .about:
                Section {
                    HStack {
                        AZLogo(height: 70)
                        Spacer()
                        Text("الإصدار \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 10)
                }
            }
        }
        #if os(macOS)
        .formStyle(.grouped)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .scrollContentBackground(.hidden)
        .background(AppBackground())
        #endif
        .navigationTitle(p.title)
        .confirmationDialog("حذف «\(pendingDelete?.name ?? "")»؟",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("حذف الحساب", role: .destructive) {
                if let playlist = pendingDelete {
                    iptv.forget(playlist)
                    store.removePlaylist(playlist)
                }
                pendingDelete = nil
            }
            Button("إلغاء", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("ستختفي قنواته وأفلامه من التطبيق، ويمكنك إضافته مرة أخرى في أي وقت.")
        }
    }

    // MARK: My Space identity (2026-12-09)

    /// The two open fields any user can fill: their name and their
    /// city. Saved per profile (`SpaceProfile`); the name appears at
    /// the top of My Space and the city drives its weather and prayer
    /// times. The city picker reuses `ProfileEditor` (Saudi quick
    /// cities + worldwide search, no key).
    private var spaceIdentitySection: some View {
        Section {
            TextField("اسمك (يظهر أعلى «مساحتي»)", text: $spaceName)
                .onSubmit { SpaceProfile.name = spaceName.trimmingCharacters(in: .whitespacesAndNewlines) }
                .onChange(of: spaceName) { _, _ in SpaceProfile.name = spaceName }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("المدينة").font(.headline)
                    Text("\(spacePlace.name)\(spacePlace.country.isEmpty ? "" : "، \(spacePlace.country)") — الطقس ومواقيت الصلاة يتبعانها")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("تغيير") { editingSpace = true }
            }
        } header: {
            Text("مساحتي — الاسم والمدينة")
        } footer: {
            Text("يُحفظان لكل ملف شخصي على حدة، ويظهران أعلى «مساحتي».")
        }
        // The name/city can also change from My Space's own edit
        // button; re-read when this section appears.
        .onAppear {
            spaceName = SpaceProfile.name
            spacePlace = SpaceProfile.place
        }
        .fullScreen(isPresented: $editingSpace) {
            ProfileEditor(name: spaceName, place: spacePlace) { n, p in
                spaceName = n; spacePlace = p
                SpaceProfile.name = n; SpaceProfile.place = p
                editingSpace = false
            }
        }
    }

    // MARK: Home, TMDb, Trakt

    @AppStorage("arabicPosters") private var arabicPosters = true
    @State private var tmdbKey = Keychain.get(TMDBSettings.keychainKey) ?? ""
    @State private var tmdbMessage: String?
    @State private var mdbKey = Keychain.get(MDBList.keychainKey) ?? ""
    @State private var mdbMessage: String?
    @State private var traktId = Keychain.get(TraktSettings.clientIdKey) ?? ""
    @State private var traktSecret = Keychain.get(TraktSettings.clientSecretKey) ?? ""
    private var trakt: TraktService { TraktService.shared }

    @ViewBuilder
    private func homeSection(showEditor: Bool) -> some View {
        Section {
            if showEditor {
                NavigationLink {
                    HomeRowsEditor(client: store.session.map(JellyfinClient.init))
                } label: {
                    Label("ترتيب الصفحة الرئيسية والسطور", systemImage: "list.bullet.rectangle")
                }
            }
            Toggle("بوسترات عربية مع شعار الفيلم (من TMDb)", isOn: $arabicPosters)
        } header: {
            Text("المكتبة")
        }
    }

    @ViewBuilder
    private var tmdbSection: some View {
        Section {
            SecureField("مفتاح TMDb (API Key أو Read Access Token)", text: $tmdbKey)
            Button("حفظ واختبار المفتاح") {
                Keychain.set(tmdbKey.trimmingCharacters(in: .whitespacesAndNewlines), for: TMDBSettings.keychainKey)
                Task {
                    do {
                        let list = try await TMDB.shared.trending(.movie)
                        tmdbMessage = "✓ المفتاح يعمل — \(list.first?.title ?? "")"
                    } catch {
                        tmdbMessage = error.localizedDescription
                    }
                }
            }
            if let tmdbMessage { Text(tmdbMessage).foregroundStyle(tmdbMessage.hasPrefix("✓") ? .green : .red) }
            SecureField("مفتاح MDBList (تقييمات IMDb و Rotten Tomatoes و Metacritic)", text: $mdbKey)
            Button("حفظ واختبار مفتاح التقييمات") {
                Keychain.set(mdbKey.trimmingCharacters(in: .whitespacesAndNewlines), for: MDBList.keychainKey)
                Task {
                    let r = await MDBList.ratings(tmdb: 27205, kind: .movie)      // Inception
                    mdbMessage = r.isEmpty ? "لم تصل تقييمات — تأكد من المفتاح"
                        : "✓ يعمل — " + r.map { "\($0.source) \($0.value)" }.joined(separator: " · ")
                }
            }
            if let mdbMessage { Text(mdbMessage).foregroundStyle(mdbMessage.hasPrefix("✓") ? .green : .red) }
        } header: {
            Text("TMDb — البوسترات العربية والقوائم")
        } footer: {
            Text("مجاني: themoviedb.org ← الإعدادات ← API. يفعّل البوسترات العربية، شعارات الأفلام بالعربي، قوائم المنصات (نتفليكس، آبل…) والجوائز.")
        }
    }

    @ViewBuilder
    private var traktSection: some View {
        Section {
            if trakt.isLinked {
                LabeledContent("الحساب", value: trakt.userName ?? "مربوط")
                Button("فك الربط", role: .destructive) { trakt.unlink() }
            } else {
                TextField("Client ID", text: $traktId).plainInput()
                SecureField("Client Secret (اختياري — التطبيقات الجديدة بدونه)", text: $traktSecret)
                if let code = trakt.pendingCode {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("افتح \(trakt.pendingURL ?? "trakt.tv/activate") وأدخل الرمز:")
                        Text(code).font(Theme.display(64)).foregroundStyle(Theme.red)
                            .environment(\.layoutDirection, .leftToRight)
                        Button("إلغاء") { trakt.cancelLink() }
                    }
                } else {
                    Button("ربط حساب Trakt") {
                        Keychain.set(traktId.trimmingCharacters(in: .whitespacesAndNewlines), for: TraktSettings.clientIdKey)
                        Keychain.set(traktSecret.trimmingCharacters(in: .whitespacesAndNewlines), for: TraktSettings.clientSecretKey)
                        Task { await trakt.startLink() }
                    }
                    .disabled(traktId.isEmpty)
                }
                if let err = trakt.linkError { Text(err).foregroundStyle(.red) }
            }
        } header: {
            Text("Trakt — متابعة أعمالك")
        } footer: {
            Text("أنشئ تطبيقًا مجانيًا في trakt.tv/oauth/applications (Redirect URI: urn:ietf:wg:oauth:2.0:oob) وانسخ Client ID. بعد الربط: تُسجَّل مشاهداتك تلقائيًا وتظهر قائمة مشاهدتك في الرئيسية.")
        }
        .task { if trakt.isLinked && trakt.userName == nil { await trakt.loadUser() } }
    }

    @ViewBuilder
    private var appearanceSection: some View {
        Section {
            // Phase 3 theme engine: three whole-app looks. Only colours
            // and grain change — layout and type stay the same, so every
            // screen follows a theme change live.
            Picker("الثيم", selection: $appThemeRaw) {
                ForEach(AppTheme.allCases) { theme in
                    HStack {
                        ForEach(theme.swatches, id: \.self) { swatch in
                            Circle().fill(swatch).frame(width: 14, height: 14)
                        }
                        Text(theme.label)
                    }
                    .tag(theme.rawValue)
                }
            }
            Text(AppTheme(rawValue: appThemeRaw)?.detail ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
            // Phase 8: poster shape/size and the per-poster toggles are
            // advanced appearance — collapsed by default, theme stays out.
            PlatformDisclosureGroup("خيارات متقدمة", isExpanded: $showAdvancedAppearance) {
                Picker("شكل البوسترات", selection: $posterStyle) {
                    ForEach(PosterStyle.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("حجم البوسترات", selection: $posterSize) {
                    ForEach(PosterSize.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Toggle("إظهار العنوان تحت البوستر", isOn: $showTitles)
                Toggle("إظهار التقييم على البوستر", isOn: $showRatings)
            }
        } header: {
            Text("المظهر")
        }
    }

    /// Hero background settings. Saved in AppStorage under the same keys
    /// HomeHeroSection reads, so changing them updates the home screen live.
    @ViewBuilder
    private var heroAppearanceSection: some View {
        Section {
            Picker("نمط Hero", selection: $heroStyle) {
                ForEach(HeroStyle.allCases) { Text($0.label).tag($0.rawValue) }
            }
            Text(HeroStyle(rawValue: heroStyle)?.detail ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("خلفية الرئيسية", selection: $heroBackdropStyle) {
                ForEach(HeroBackdropStyle.allCases) { Text($0.label).tag($0.rawValue) }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("شدة التعتيم خلف النص")
                    Spacer()
                    Text("\(Int(heroDim * 100))٪").foregroundStyle(.secondary).monospacedDigit()
                }
                PlatformSlider(value: $heroDim, in: 0.35...0.95, step: 0.05)
            }
            Toggle("إظهار طاقم العمل في Hero", isOn: $heroShowCast)
            // Phase 4 Hero motion: Ken Burns drift, still, or silent
            // trailer (a local Jellyfin trailer when the server has
            // one, else drift — YouTube links are never played; see
            // TrailerSource).
            Picker("حركة خلفية Hero", selection: $heroMotionRaw) {
                ForEach(HeroMotion.allCases) { Text($0.label).tag($0.rawValue) }
            }
            Text(HeroMotion(rawValue: heroMotionRaw)?.detail ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("المظهر والخلفية")
        } footer: {
            Text("نمط Hero يغيّر طريقة اختيار العنوان المعروض فقط، والهوية اللونية نفسها في كل الأنماط. الخلفية السينمائية تعرض صورة العمل الحالي، والثابتة تعرض خلفية التطبيق الداكنة. التعتيم الأقوى يسهّل قراءة النص العربي على الصور الفاتحة. وتتوقف كل حركة تماماً عند تفعيل «تقليل الحركة» في إعدادات النظام.")
        }
    }

    /// Ambient Mode (Phase 3): a quiet slideshow of your backdrops
    /// after N idle minutes on the home tab. One tap exits it.
    @ViewBuilder
    private var ambientSection: some View {
        Section {
            Toggle("الوضع الهادئ عند الخمول", isOn: $ambientEnabled)
            if ambientEnabled {
                Picker("يبدأ بعد", selection: $ambientMinutes) {
                    Text("5 دقائق").tag(5)
                    Text("15 دقيقة").tag(15)
                    Text("30 دقيقة").tag(30)
                    Text("ساعة").tag(60)
                }
                Text("عرض شرائح هادئ من خلفيات ما تشاهده، بلا صوت وبلا أزرار — اضغط أي زر للخروج. لا يبدأ أبداً أثناء التشغيل.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("الوضع الهادئ (Ambient)")
        }
    }

    @State private var subdlKey = OnlineSubtitleKeys.value(OnlineSubtitleKeys.subdl) ?? ""
    @State private var openSubsKey = OnlineSubtitleKeys.value(OnlineSubtitleKeys.openSubtitles) ?? ""
    @State private var wyzieKey = OnlineSubtitleKeys.value(OnlineSubtitleKeys.wyzie) ?? ""
    @State private var onlineSubsMessage: String?
    @AppStorage(SubtitleSettings.folderKey) private var subtitleFolder = ""
    @AppStorage(SubtitleSettings.sizeKey) private var subtitleSize = SubtitleSize.medium.rawValue

    @ViewBuilder
    private var subtitleSection: some View {
        Section {
            Label("الترجمة العربية تعمل تلقائيًا ودائمًا مع كل الأفلام والمسلسلات", systemImage: "captions.bubble.fill")
            TextField("مجلد الترجمات على سيرفرك، مثل http://192.168.1.10/subs", text: $subtitleFolder)
                .urlInput()
            Picker("حجم الترجمة", selection: $subtitleSize) {
                ForEach(SubtitleSize.allCases) { Text($0.label).tag($0.rawValue) }
            }
            Text("ضع ملف الترجمة في المجلد باسم الفيلم كما يظهر في التطبيق، مثل «اسم الفيلم.ar.srt». للحلقات: «اسم المسلسل S01E02.ar.srt». يعمل أيضًا ملف بجانب الفيديو على نفس السيرفر. الصيغ: SRT وVTT وASS.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("الترجمة")
        }
        // Online subtitle keys are Advanced-only: Essential mode keeps the
        // local subtitle folder and size, which is all a new user needs.
        // Phase 8: API keys are developer options — collapsed by default.
        if isAdvanced {
            Section {
                PlatformDisclosureGroup("مفاتيح الترجمة من الإنترنت (متقدم)", isExpanded: $showOnlineSubtitleKeys) {
                    SecureField("مفتاح SubDL (الأقوى للعربي) — subdl.com", text: $subdlKey)
                    SecureField("مفتاح OpenSubtitles.com — opensubtitles.com/consumers", text: $openSubsKey)
                    SecureField("مفتاح Wyzie Subs — sub.wyzie.io/redeem", text: $wyzieKey)
                    Button("حفظ واختبار (فيلم Inception)") {
                        Keychain.set(subdlKey.trimmingCharacters(in: .whitespacesAndNewlines), for: OnlineSubtitleKeys.subdl)
                        Keychain.set(openSubsKey.trimmingCharacters(in: .whitespacesAndNewlines), for: OnlineSubtitleKeys.openSubtitles)
                        Keychain.set(wyzieKey.trimmingCharacters(in: .whitespacesAndNewlines), for: OnlineSubtitleKeys.wyzie)
                        onlineSubsMessage = "جارٍ الاختبار…"
                        Task {
                            let q = OnlineSubtitleQuery(imdb: "tt1375666")
                            async let a = OnlineSubtitles.subdl(q)
                            async let b = OnlineSubtitles.openSubtitles(q)
                            async let c = OnlineSubtitles.wyzie(q)
                            async let d = OnlineSubtitles.stremio(q)
                            async let e = OnlineSubtitles.ourSubtitles(q)
                            let (sa, sb, sc, sd, se) = await (a.count, b.count, c.count, d.count, e.count)
                            func mark(_ n: Int, _ hasKey: Bool) -> String { !hasKey ? "بدون مفتاح" : n > 0 ? "✓ \(n)" : "✗ لا نتائج — تأكد من المفتاح" }
                            onlineSubsMessage = "SubDL: \(mark(sa, !subdlKey.isEmpty))\nOpenSubtitles.com: \(mark(sb, !openSubsKey.isEmpty))\nWyzie: \(mark(sc, !wyzieKey.isEmpty))\nOurSubtitles (مجاني): \(se > 0 ? "✓ \(se)" : "لا نتائج")\nالمصدر المجاني: \(sd > 0 ? "✓ \(sd)" : "لا نتائج")"
                        }
                    }
                    if let onlineSubsMessage { Text(onlineSubsMessage).font(.caption) }
                    Text("عندما لا يجد التطبيق ترجمة عربية في سيرفرك (أو ليعطيك خيارات أكثر) يبحث في هذه المواقع ويختار الأنسب لتوقيت نسختك. المفاتيح مجانية. OpenSubtitles.com له حد يومي للتنزيل فيُستخدم فقط إذا لم يجد الباقي شيئًا.")
                        .font(.caption).foregroundStyle(.secondary)
                }
        } header: {
            Text("ترجمة عربية من الإنترنت")
        }
        }
    }

    @ViewBuilder
    private var playbackSection: some View {
        Section {
            // Phase 5: one choice that really drives the pipeline — the
            // Jellyfin bitrate cap, the AVPlayer peak bitrate, and which
            // copy SourcePicker ranks first (a "saver" user is not
            // offered a 4K copy first).
            Picker("جودة الصورة", selection: $pictureQualityRaw) {
                ForEach(PictureQuality.allCases) { q in Text(q.label).tag(q.rawValue) }
            }
            .onChange(of: pictureQualityRaw) { _, raw in
                if let q = PictureQuality(rawValue: raw) {
                    PictureQuality.apply(q)
                    maxBitrate = q.maxBitrate
                }
            }
            Toggle("مطابقة الشاشة للفيديو (4K، HDR، Dolby Vision، معدل الإطارات)", isOn: $matchContent)
            // Phase 8: passthrough, the quality badge and auto-skip are
            // advanced playback — collapsed by default.
            PlatformDisclosureGroup("خيارات متقدمة", isExpanded: $showAdvancedPlayback) {
                Toggle("تمرير الصوت إلى جهاز الاستقبال (Dolby Digital / Atmos)", isOn: $audioPassthrough)
                Text("مفعّل: يصل الصوت الرقمي إلى جهاز الاستقبال دون فك ترميز، فيسمع Atmos كما هو. متوقف: يفك النظام الترميز إلى PCM متعدد القنوات. على Mac بلا جهاز صوت خارجي لا فرق يُسمع — السماعات الداخلية تستقبل PCM دائماً.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("إظهار شارة الجودة أعلى اليسار أثناء التشغيل", isOn: $showQualityBadge)
                Text("الشارة تعرض ما يُشغَّل فعلاً (الدقة، HDR، معدل الإطارات، الترميز، Atmos، مباشر أم محوّل) — لا ما هو مكتوب في البيانات فقط.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // Phase 3 auto-skip (off by default): intro / recap / preview
                // jump past on their own. Credits never auto-skip. Positions
                // come from IntroDB (no key) first, then the Jellyfin server.
                Toggle("تخطي المقدمة والملخص تلقائياً", isOn: $autoSkipSegments)
                Text("يعمل مع زر التخطي اليدوي نفسه — إن لم تتوفر مواضع المقاطع لعنوان ما، لا يحدث شيء. الخاتمة لا تُتخطى تلقائياً أبداً.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("لتتحوّل الشاشة تلقائيًا: في إعدادات Apple TV ← الفيديو والصوت ← مطابقة المحتوى، فعّل «النطاق الديناميكي» و«معدل الإطارات».")
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("التشغيل")
        }
    }

    @ViewBuilder
    private var jellyfinSection: some View {
        Section {
            if let session = store.session {
                LabeledContent("السيرفر", value: session.server.absoluteString)
                LabeledContent("المستخدم", value: session.userName)
                // Phase 3 QR: scan the server address with a phone to
                // open it in the phone's browser. This is the half of
                // QR sign-in that works without a companion server —
                // the password is never in the QR, so manual login
                // stays the way in; the QR only saves typing the address.
                QRImage(text: session.server.absoluteString, size: 180)
                Text("امسح الرمز بهاتفك لفتح السيرفر في المتصفح.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("تسجيل الخروج", role: .destructive) {
                    let client = JellyfinClient(session: session)
                    Task { await client.logout() }
                    store.setSession(nil)
                }
            } else {
                TextField("عنوان السيرفر، مثل 192.168.1.10:8096", text: $server)
                    .plainInput()
                    .autocorrectionDisabled()
                TextField("اسم المستخدم", text: $username)
                    .plainInput()
                    .autocorrectionDisabled()
                SecureField("كلمة المرور", text: $password)
                Button(loggingIn ? "جارٍ تسجيل الدخول…" : "تسجيل الدخول") {
                    Task { await login() }
                }
                .disabled(loggingIn || server.isEmpty || username.isEmpty)
                if let loginError {
                    Text(loginError).foregroundStyle(.red)
                }
            }
        } header: {
            Text("سيرفر Jellyfin")
        }
    }

    @ViewBuilder
    private var playlistSection: some View {
        Section {
            ForEach(store.playlists) { playlist in
                Button {
                    pendingDelete = playlist
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(playlist.name)
                            Text(playlist.isXtream ? "Xtream" : "M3U")
                                .font(.caption2.bold())
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(playlist.isXtream ? Theme.cobalt : Theme.paper, in: Capsule())
                                .foregroundStyle(Theme.cream)
                        }
                        Text(playlist.isXtream
                             ? "\(playlist.xtreamUser ?? "") @ \(playlist.url.host ?? "")"
                             : playlist.url.absoluteString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let expires = playlist.expiresAt {
                            Text("ينتهي الاشتراك: \(expires.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption2)
                                .foregroundStyle(expires < Date().addingTimeInterval(7 * 86400) ? Theme.yellow : .secondary)
                        }
                        Text("اضغط لخيارات الحذف").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            TextField("اسم القائمة", text: $playlistName)
            TextField("رابط M3U", text: $playlistURL)
                .plainInput()
                .autocorrectionDisabled()
            Button("إضافة القائمة") { addPlaylist() }
                .disabled(playlistURL.isEmpty)
            if let playlistError {
                Text(playlistError).foregroundStyle(.red)
            }
        } header: {
            Text("قوائم IPTV")
        }
    }

    @ViewBuilder
    private var xtreamSection: some View {
        Section {
            TextField("اسم الحساب (اختياري)", text: $xtreamName)
            TextField("رابط السيرفر، مثل http://example.com:8080", text: $xtreamServer)
                .plainInput()
                .autocorrectionDisabled()
            TextField("اسم المستخدم", text: $xtreamUser)
                .plainInput()
                .autocorrectionDisabled()
            SecureField("كلمة المرور", text: $xtreamPassword)
            Button(xtreamBusy ? "جارٍ التحقق من الحساب…" : "إضافة حساب Xtream") {
                Task { await addXtream() }
            }
            .disabled(xtreamBusy || xtreamServer.isEmpty || xtreamUser.isEmpty || xtreamPassword.isEmpty)
            if let xtreamMessage {
                Text(xtreamMessage).foregroundStyle(xtreamFailed ? .red : .green)
            }
        } header: {
            Text("حساب Xtream Codes")
        }
    }

    private func addXtream() async {
        guard let server = XtreamClient.normalize(xtreamServer) else {
            xtreamFailed = true
            xtreamMessage = XtreamError.badServer.localizedDescription
            return
        }
        xtreamBusy = true
        defer { xtreamBusy = false }
        let account = XtreamAccount(server: server,
                                    username: xtreamUser.trimmingCharacters(in: .whitespaces),
                                    password: xtreamPassword)
        do {
            let info = try await XtreamClient.login(account)
            let name = xtreamName.trimmingCharacters(in: .whitespaces)
            store.addXtream(name: name.isEmpty ? (server.host ?? "Xtream") : name,
                            account: account, expiresAt: info.expiresAt)
            var message = "تمت إضافة الحساب. القنوات في تبويب «القنوات»."
            if let max = info.maxConnections { message += " عدد الأجهزة المسموح: \(max)." }
            xtreamFailed = false
            xtreamMessage = message
            xtreamName = ""; xtreamServer = ""; xtreamUser = ""; xtreamPassword = ""
        } catch {
            xtreamFailed = true
            xtreamMessage = error.localizedDescription
        }
    }

    private func login() async {
        guard let url = JellyfinClient.normalize(server) else {
            loginError = JellyfinError.badServerAddress.localizedDescription
            return
        }
        loggingIn = true
        defer { loggingIn = false }
        do {
            let session = try await JellyfinClient.login(server: url, username: username, password: password)
            store.setSession(session)
            password = ""
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
    }

    private func addPlaylist() {
        let text = playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            playlistError = "الرابط يجب أن يبدأ بـ http:// أو https://"
            return
        }
        let name = playlistName.trimmingCharacters(in: .whitespaces)
        store.addPlaylist(name: name.isEmpty ? (url.host ?? "قائمة") : name, url: url)
        playlistName = ""
        playlistURL = ""
        playlistError = nil
    }
}
