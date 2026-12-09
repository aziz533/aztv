# GitHub Upload — Multiview + Dashboard (2026-12-08)

## Commit

- **SHA:** `fbdcab1e12643b8a6d60ff5b7fc68fad0284f10c`
- **Branch:** `phase3-copy` — https://github.com/aziz533/aztv/tree/phase3-copy
- **Commit link:** https://github.com/aziz533/aztv/commit/fbdcab1e12643b8a6d60ff5b7fc68fad0284f10c
- **Parent:** `d3216b53142d81217f311229882383b290b01db2` (Android/LG redesign)
- **Message:** "AZ TV Multiview + Dashboard copy — native MultiviewActivity (up to 4 ExoPlayers, JS bridge, mvLast), My TV Dashboard on both apps (separate copy, main untouched)"
- **Size:** 166 UTF-8 text files, 3,268,499 bytes (within the 2,000 files / 16 MiB snapshot limits)
- **Paths manifest:** `~/workspace/az-tv/multiview-dashboard-paths.txt`

## What went in (vs the redesign push)

**New paths (5):**
- `GITHUB-UPLOAD-REDESIGN.md` — the previous push's report, written after that push.
- `Shasha/Views/DashboardView.swift` — My TV Dashboard on Mac/Apple TV (new tab in `ShashaApp.swift`).
- `aztv-cross/web/js/dashboard.js` + `aztv-cross/android/app/src/main/assets/web/js/dashboard.js` — Dashboard on Android/LG (Trakt calendar in `trakt.js`, `dash` tab in `main.js`/`ui.js`, styles in `app.css`, script line in `index.html`).
- `aztv-cross/android/app/src/main/java/com/aztv/player/MultiviewActivity.java` — native Multiview on Android TV: up to 4 ExoPlayers, JS bridge `openMultiview` in `MainActivity`, `mvLast` return, manifest registration.

**Modified paths already synced:** `AndroidManifest.xml`, `MainActivity.java`, `web/js/main.js`, `ui.js`, `trakt.js`, `app.css`, `index.html` (+ their `assets/web/` mirrors), `ShashaApp.swift`, `SHASHA-CHANGES.md`, `AZTV-CROSS-CHANGES.md`.

**No paths removed.**

## What was excluded (deliberately, as in every push)

- 103 binary files (~13.85 MB: 99 PNGs, 3 MP4s, 1 `.pyc`) — never uploaded, never Base64-encoded. Building from the branch alone still requires copying the binary assets back from a trial zip at the same relative paths.
- `aztv-cross/android/local.properties` (contains this machine's SDK path).
- The sync record itself (`copy-v2.muse-github-snapshot-sync.json`, adjacent to the source dir, never inside it).

## Verification before the push

- Branch head checked live before pushing: `d3216b53…` — matched the sync record exactly; no other writer.
- `main` checked live: still `ee240d4c` ("Initial commit") — untouched.
- Sync-base spot-checks at `d3216b53`: `MultiviewActivity.java` and `web/js/dashboard.js` confirmed absent remotely (genuinely new paths); remote `MainActivity.java` contained no `openMultiview` / `MultiviewActivity`; remote `web/js/main.js` contained no `dashboard`. No divergence.
- Full manifest check: 166 files, all valid UTF-8, 0 rejected, 3,268,499 bytes total.

## Verification after the push

- `phase3-copy` head is now `fbdcab1e…` with the correct message and parent `d3216b53…`.
- `main` is still `ee240d4c` — unchanged. No merge into main, no Pull Request, no Tag, no Release.
- Sync record updated (entry 8, 166 paths) and re-read to confirm; no temp files left behind.

## Honest limits

- MultiviewActivity.java was never compiled here and nothing was tested on a real TV; the user's build on his own device and his real-TV test are the verdict.
- This report was written after the push, so it goes in with the next push.
