import SwiftUI

/// A quiet slideshow for an idle TV (Phase 3, from Nuvio's Ambient Mode
/// and Harbor's Theme Studio).
///
/// Backdrops come from what you were already watching (your "continue
/// watching" titles, via TMDb) — no new data source, no audio, no
/// controls except "leave". Each slide drifts slowly (Ken Burns); when
/// "Reduce Motion" is on, the drift stops and slides simply crossfade.
/// There is always an off switch: Settings → Appearance → Ambient Mode.
///
/// 2026-12-09 — space mode: when My Space is left idle for 90 s,
/// `RootView` shows this same view with `spaceMode: true` instead of
/// the backdrop slideshow: a calm big clock, the Hijri/Gregorian date,
/// the weather and the next prayer with its countdown, and a dhikr
/// rotating every 20 s (the same timer that advances the slides).
/// Same exit (any press) and same off switch — no second ambient
/// implementation.
struct AmbientModeView: View {
    var spaceMode = false
    var onExit: () -> Void
    @State private var images: [URL] = []
    @State private var index = 0
    @State private var zoomed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var timer = Timer.publish(every: 20, on: .main, in: .common).autoconnect()
    /// Space mode data (loaded in `load()`): the profile's city, its
    /// weather, today's + tomorrow's prayer times, the rotating dhikr.
    @State private var spacePlace = SpaceProfile.place
    @State private var spaceWeather: Weather?
    @State private var spacePrayers: [PrayerTimes.Prayer] = []
    @State private var spaceTomorrow: [PrayerTimes.Prayer] = []
    @State private var dhikrIndex = 0
    private static let makkahTZ = TimeZone(identifier: "Asia/Riyadh")!

    private var slide: URL? { images.isEmpty ? nil : images[index % images.count] }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if spaceMode {
                spaceCalmContent
            } else {
                if let url = slide {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Color.black
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .scaleEffect(zoomed && !reduceMotion ? 1.12 : 1.0)
                    .animation(.easeInOut(duration: 18), value: zoomed)
                    .transition(.opacity)
                    .id(url)
                }
                // A soft scrim so the clock stays readable on any backdrop.
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    .ignoresSafeArea()
                VStack {
                    Spacer()
                    Text(Date.now, style: .time)
                        .font(Theme.display(120))
                        .foregroundStyle(.white)
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ar"))))
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text("الوضع الهادئ — اضغط أي زر للخروج")
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.top, 8)
                    Spacer()
                    AZLogo(height: 44)
                        .opacity(0.85)
                }
                .padding(60)
            }
        }
        .onReceive(timer) { _ in advance() }
        .task { await load() }
        .onExitCommand { onExit() }
        .onTapGesture { onExit() }
        .onAppear { zoomed = true }
    }

    /// My Space, left open: date, time, weather, next prayer with its
    /// countdown, and a dhikr rotating with the 20 s timer. No
    /// backdrops, no buttons — any press exits.
    private var spaceCalmContent: some View {
        VStack(spacing: 0) {
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(spacing: px(14)) {
                    Text(ctx.date, style: .time)
                        .font(Theme.display(120))
                        .foregroundStyle(.white)
                    Text(ctx.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ar"))))
                        .font(.title2)
                        .foregroundStyle(.white.opacity(0.8))
                    Text(SpaceHeader.format(ctx.date, "EEEE d MMMM yyyy", .islamicUmmAlQura, Self.makkahTZ) + " هـ")
                        .font(.title3)
                        .foregroundStyle(.white.opacity(0.8))
                    HStack(spacing: px(48)) {
                        if let w = spaceWeather {
                            Label("\(Int(w.temp.rounded()))° · \(w.label) · \(spacePlace.name)", systemImage: w.symbol)
                                .font(.title2).foregroundStyle(.white.opacity(0.85))
                        }
                        if let next = PrayerTimes.next(after: ctx.date, in: spacePrayers)
                            ?? PrayerTimes.next(after: ctx.date, in: spaceTomorrow) {
                            Label("\(next.name) بعد \(SpaceHeader.countdown(next.time.timeIntervalSince(ctx.date)))",
                                  systemImage: "moon.stars")
                                .font(.title2).foregroundStyle(.white.opacity(0.85)).monospacedDigit()
                        }
                    }
                }
            }
            Spacer()
            let entry = Dhikr.all[dhikrIndex % Dhikr.all.count]
            VStack(spacing: px(10)) {
                Text(entry.text)
                    .font(.system(size: px(44), weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Text(entry.source)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, px(80))
            .animation(.easeInOut(duration: 1.2), value: dhikrIndex)
            Spacer()
            Text("مساحتي — اضغط أي زر للخروج")
                .font(.callout)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.bottom, px(40))
            AZLogo(height: 44)
                .opacity(0.85)
        }
        .padding(60)
    }

    private func advance() {
        if spaceMode {
            withAnimation(.easeInOut(duration: 1.2)) {
                dhikrIndex = (dhikrIndex + 1) % Dhikr.all.count
            }
            return
        }
        guard !images.isEmpty else { return }
        withAnimation(.easeInOut(duration: 1.2)) {
            index = (index + 1) % images.count
        }
        zoomed.toggle()
    }

    /// Backdrops of what you were watching (newest first). No titles,
    /// no audio, no network beyond the TMDb artwork the app already
    /// fetches. Empty (a fresh install with nothing watched yet) just
    /// shows the clock and the logo — still a quiet screen.
    /// In space mode the backdrops are skipped: the calm content loads
    /// the profile's weather and prayer times instead.
    private func load() async {
        if spaceMode {
            spacePlace = SpaceProfile.place
            spaceWeather = await PlaceSearch.weather(spacePlace)
            spacePrayers = await PrayerTimes.day(Date(), at: spacePlace)
            spaceTomorrow = await PrayerTimes.day(Date().addingTimeInterval(86_400), at: spacePlace)
            return
        }
        var urls: [URL] = []
        for recent in Array(WatchProgress.recents.prefix(12)) {
            if let details = try? await TMDB.shared.details(recent.tmdb, kind: recent.isSeries ? .series : .movie),
               let url = TMDBSettings.imageURL(details.backdropPath, size: "w1280") {
                urls.append(url)
            }
        }
        images = urls
    }
}
