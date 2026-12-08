# GitHub Upload — Android/LG Redesign (2026-12-08)

## Commit

- **Branch:** `phase3-copy` — https://github.com/aziz533/aztv/tree/phase3-copy
- **New commit:** `d3216b53142d81217f311229882383b290b01db2`
  https://github.com/aziz533/aztv/commit/d3216b53142d81217f311229882383b290b01db2
- **Parent:** `45c1e48c3d588dc9fc93c3b5cfea87af5e9477d5` (Phase 8 fix)
- **Message:** "AZ TV Android/LG redesign copy — calm EPG, new sidebar/channels layout, standalone Multiview, local phone-control server, open on My Space, Settings-first fresh install, versionCode 11 (separate copy, main untouched)"
- **Files:** 161 UTF-8 text files, 3,159,720 bytes (within the 2,000 files / 16 MiB snapshot limits)
- **Manifest:** `~/workspace/az-tv/redesign-paths.txt`
- **Sync record:** `~/workspace/az-tv/copy-v2.muse-github-snapshot-sync.json` — entry 7 of 7.

## What went in (vs the Phase 8 fix push)

New paths (8):
- `GITHUB-UPLOAD-PHASE8-FIX.md` — the previous push's report (written after that push).
- `aztv-cross/web/css/epg.css` + `aztv-cross/android/app/src/main/assets/web/css/epg.css` — calm EPG styles.
- `aztv-cross/web/css/multiview.css` + `aztv-cross/android/app/src/main/assets/web/css/multiview.css` — standalone Multiview styles.
- `aztv-cross/web/js/multiview.js` + `aztv-cross/android/app/src/main/assets/web/js/multiview.js` — Multiview as its own system (layouts, per-screen channels, per-screen audio focus), separate from Dual Audio.
- `aztv-cross/android/app/src/main/java/com/aztv/player/LocalControlServer.java` — embedded pure-Java local HTTP server for phone control on a real Android TV (no external dependencies).

Modified paths include the redesign itself: calm EPG guide, new sidebar + channels grid (RTL name-truncation fix, single focus indicator), open on «مساحتي» (`main.js`: accounts present → `myspace`, fresh install with no accounts/playlists/Jellyfin → `settings` first, per the user's preference), Settings-first fresh install, and `versionCode 11` in `aztv-cross/android/app/build.gradle` (installs over the user's v10 without uninstalling).

No paths were dropped; nothing was deleted on the branch.

## Excluded (deliberately, as in every previous push)

- 103 binary files (~13.85 MB: 99 PNGs, 3 MP4s, 1 `.pyc` in `aztv-cross/tools/__pycache__/`) — never uploaded, never Base64-encoded. Building from the branch alone still requires copying the binary assets back from a trial zip at the same relative paths.
- `aztv-cross/android/local.properties` (contains this machine's SDK path).
- The sync record itself (lives beside the source dir, never inside it).

## Checks performed

- Branch head verified live before pushing: `45c1e48c` — matched the sync record exactly; no other writer.
- Sync base spot-checked: remote `aztv-cross/web/js/main.js` at `45c1e48c` contained the old always-Home start-tab code; local contains the new myspace-open + Settings-first logic — the expected local change only, no divergence.
- Full selection validated by the push tool: 161 files, 0 non-UTF-8, `web/` ↔ `assets/web/` identical (`diff -r`).
- First push attempt was cut by a service restart with unknown outcome; head was re-checked (still `45c1e48c` — the attempt had not landed) before a single safe retry, which succeeded.
- After the push: `phase3-copy` head = `d3216b53` with the correct message and parent; **`main` is still `ee240d4c` ("Initial commit") — untouched.** No merge into main, no Pull Request, no Tag, no Release.

## Honest limits

- The redesign was not tested on a real TV and the Java was never compiled here; the first build on the user's device and his real-TV test are the verdict.
- The branch alone is not a complete runnable copy (binary assets excluded — see above).
- This report was written after the push, so it enters the branch with the next push.
