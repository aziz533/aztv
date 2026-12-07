# AZ TV — Phase 3 + 4 + 5 copy (separate branch)

This branch (`phase3-copy`) is a **separate working copy** of AZ TV after
Phase 1–5 improvements. It is **not** the main line and it is **not** a
release. The `main` branch and the `v1.0.0` release (APK/IPK, Downloader
code 8495974) are untouched.

## What is in this branch

- `Shasha/` — Apple TV / Mac app (SwiftUI, Arabic RTL). Phases 1–4:
  Hero with Play/Resume button, three Hero modes, Essential/Advanced
  settings, smart source ranking, Board + Calendar, shelves builder,
  Xtream EPG, Catch-up, PIN profiles, Multiview up to 4, skip-intro,
  cache-first home, QR + setup-code sharing, themes + Ambient Mode,
  Top Shelf provider, full per-profile data separation (Phase 4),
  M3U/XMLTV EPG (Phase 4), real local Jellyfin hero trailers
  (Phase 4), and Top Shelf App Group + plist (Phase 4).
  Phase 5 (player): quality badge top-left (resolution, HDR type,
  frame rate, codecs, bitrate, direct vs transcode), frame-rate
  matching, picture-quality setting that really affects track
  choice, engine-fallback chain, and real Dolby Atmos detection
  with passthrough.
- `aztv-cross/` — Android TV / LG webOS app (WebView + Java wrapper).
  Phases 1, 3 and 4: Hero page, theme engine (4 themes), rows builder,
  real EPG (Xtream + XMLTV), Catch-up, PIN profiles, Multiview up to 4,
  cache-first home, setup-code sharing, Ambient Mode, Android home
  recommendations row (Phase 4), pure-JS QR encoder (Phase 4),
  Jellyfin-chapter skip positions (Phase 4), SHA-256 PIN hashing
  (Phase 4). Phase 5 (player): ExoPlayer quality badge top-left,
  Surface frame-rate matching (API 30+), hardware-first decoding
  for HDR, format fallback chain, best-audio-track selection and
  Dolby Atmos detection with passthrough.
- `SHASHA-CHANGES.md` and `AZTV-CROSS-CHANGES.md` — full per-phase
  change logs, including what was deliberately *not* done and why.
- `README_MAC_TEST.md` — how to test the Mac build.
- `ANDROID-APK-BUILD.md` — notes from the (failed) attempt to build a
  debug APK on Linux; the APK must be built on a machine with JDK 17,
  Android SDK and Gradle (see below).

## What is NOT in this branch (binary assets)

The connector used for this upload only accepts UTF-8 text files, so the
binary assets were **not** uploaded here:

- All `*.png` (app icons, Top Shelf images, rating/badge images,
  Android launcher/banner images) — 99 files.
- All `*.mp4` sample/test clips in `aztv-cross/tools/` — 3 files.
- `aztv-cross/tools/__pycache__/devserver.cpython-312.pyc` — 1 file.

The `Contents.json` files for the image sets *are* included, but the
images they point to are missing from this branch, so an Xcode build
from this branch alone will lack app icons and Top Shelf art until the
assets are restored.

**The complete copy (source + all binary assets) is in the trial ZIPs**
sent to the owner: `AZTV-Mac-phase5-test.zip` and
`AZTV-Android-LG-phase5-test.zip` (Phase 5; Phase 4 and Phase 3 ZIPs
are the older sets). To build from this branch, copy the missing assets back from one
of those ZIPs (same relative paths).

## Building

### Mac (Shasha)

1. Restore the binary assets from the trial ZIP (see above).
2. Open `Shasha.xcodeproj` in Xcode.
3. Select the **My Mac** destination and Run (Cmd+R).
4. Note: Top Shelf still needs its Xcode Target added by hand — see the
   Phase 3 section of `SHASHA-CHANGES.md`. AppIcon PNGs also need
   manual export in Xcode if the logo is redesigned.

### Android TV (aztv-cross)

1. Restore the binary assets from the trial ZIP.
2. Quick web test: `cd aztv-cross/tools && python3 devserver.py`,
   then open `http://localhost:8765` (demo login via `/mock`, `test`/`test`).
3. Android APK: `./aztv-cross/tools/build-android.sh`
   (needs JDK 17, Android SDK and Gradle in `~/aztv-tools/`).
4. LG webOS: `python3 aztv-cross/tools/build-webos.py`
   (uses macOS `sips`, so it does not run as-is on Linux).

## Status / honesty notes

- The Swift project was **not** built on Linux (no Xcode/swiftc there);
  the first real build happens in Xcode on a Mac.
- The web app passed `node --check` and a devserver smoke test, but was
  **not** tested on a real TV or in a real browser.
- Multiview with 4 streams is best-effort: weak WebView devices and a
  provider's `max_connections` limit will constrain it.
- AZ TV remains a **player only** — no channels or content are bundled;
  the user adds their own subscription in Settings.
