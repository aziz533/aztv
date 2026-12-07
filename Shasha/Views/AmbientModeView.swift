import SwiftUI

/// A quiet slideshow for an idle TV (Phase 3, from Nuvio's Ambient Mode
/// and Harbor's Theme Studio).
///
/// Backdrops come from what you were already watching (your "continue
/// watching" titles, via TMDb) — no new data source, no audio, no
/// controls except "leave". Each slide drifts slowly (Ken Burns); when
/// "Reduce Motion" is on, the drift stops and slides simply crossfade.
/// There is always an off switch: Settings → Appearance → Ambient Mode.
struct AmbientModeView: View {
    var onExit: () -> Void
    @State private var images: [URL] = []
    @State private var index = 0
    @State private var zoomed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var timer = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    private var slide: URL? { images.isEmpty ? nil : images[index % images.count] }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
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
        .onReceive(timer) { _ in advance() }
        .task { await load() }
        .onExitCommand { onExit() }
        .onTapGesture { onExit() }
        .onAppear { zoomed = true }
    }

    private func advance() {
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
    private func load() async {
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
