# GitHub Upload — Phase 8 fix: Claude default-profile rescue + smooth scrolling (branch phase3-copy)

- **Date:** 2026-12-08 (morning, Riyadh time)
- **Repo:** aziz533/aztv — branch **phase3-copy** (separate copy; `main` untouched)
- **Commit:** `45c1e48c3d588dc9fc93c3b5cfea87af5e9477d5`
- **Commit message:** "AZ TV Phase 8 fix copy — Claude default-profile rescue (server/Trakt/continue-watching no longer lost on relaunch), native smooth scrolling, VLC no-snapshot-preview/no-osd, open on Home (separate copy, main untouched)"
- **Commit link:** https://github.com/aziz533/aztv/commit/45c1e48c3d588dc9fc93c3b5cfea87af5e9477d5
- **Branch link:** https://github.com/aziz533/aztv/tree/phase3-copy
- **Previous head:** `ff29bb1f28ffcbf8dd8e93249f23d0ff32a1141d` (Phase 8 part 1)
- **Files pushed:** 153 UTF-8 text files, 3,030,740 bytes (under the 2,000-file / 16 MiB snapshot limits)
- **Paths manifest:** `~/workspace/az-tv/phase8-fix-paths.txt` (NUL-delimited, outside the source dir)
- **Sync record:** `~/workspace/az-tv/copy-v2.muse-github-snapshot-sync.json` (6th entry appended, verified by re-read)

## What this push contains

The merged fix for the three regressions the user reported on 2026-12-08 (Claude fixed them on Mac; Muse verified the diagnosis in copy-v2 code and merged the fix surgically — 5 files only, so the Phase 8 design work and the My Space fix were preserved):

- **Shasha — default profile now saved (root cause of the disappearing server/Trakt/Continue Watching):** `Core/Profiles.swift` — `ProfileStore.init()` used to create the default profile "الأساسي" with a fresh random UUID on every launch and never called `save()`, so the per-profile data (Jellyfin login, Trakt token, watch history) was written under an id the next launch no longer knew. Now the default profile is saved right away. `Core/ProfileData.swift` — new orphan-rescue section (`bestOrphanedProfile`, `mergeOrphanedData`): on the first launch after the fix it takes over the newest orphaned profile id, restores the last Trakt/Jellyfin login, and merges watch history (newest position per title), hidden titles and channel favourites from the orphaned copies. Nothing is deleted. `Core/AppStore.swift` — `Keychain.allKeys()` (both branches) used by the rescue scan.
- **Shasha — smooth scrolling:** `Views/ScrollNavigation.swift` — the Phase 6 scroll code wrote the scroll offset into the screen's `@State` binding on every frame (whole screen re-rendered 60+ times a second) and swallowed every wheel/trackpad event, replaying it as a 0.2 s animation, which killed native momentum and made the list jump back up. Now the live offset lives in a plain reference type (`ScrollTracker`, no view invalidation) and wheel/trackpad gestures go to the native scroll view (forwarded to the vertical list when the pointer is over a horizontal row). Keys still command scrolls via a `ScrollPosition` binding.
- **Shasha — snapshot path no longer shown:** `Views/DualPlayerView.swift` — `VLCMediaPlayer(options: ["--no-snapshot-preview", "--no-osd"])` (the user's own one-line fix).
- **aztv-cross — open on Home:** `web/js/main.js` (and the synced `android/app/src/main/assets/web/js/main.js`) — a fresh install with empty storage used to force the app onto the Settings tab, so the user saw no content until a server was entered. The app now always opens on Home, which already shows a friendly "add subscription" banner when nothing is configured.
- **Also newly included:** `GITHUB-UPLOAD-PHASE8.md` (written after the Phase 8 part 1 push, so it first appears in this commit).
- **`versionCode` stays 8 on the branch** (`versionName` 1.4.0). The user built and published versionCode 10 himself from his own machine on Downloader code 8495974; that is his release, not this branch.

## Excluded (deliberately, as in previous pushes)

- **103 binary files** (~13.85 MB: 99 PNGs, 3 MP4s, 1 `.pyc`): never uploaded, never Base64-encoded. `Contents.json` image-set manifests are on the branch but point at missing images — **building from the branch alone requires copying the binary assets back from a trial zip at the same relative paths.**
- **`aztv-cross/android/local.properties`** (locally generated, contains this machine's Android SDK path).
- Sync metadata (`*.muse-github-snapshot-sync.json`) lives beside the source dir, never inside it, and is never pushed.

## Verification performed before pushing

1. Read `snapshot-push.md` and followed its procedure.
2. Confirmed branch head via live `list_commits` (`sha=phase3-copy`) = `ff29bb1f…` (matching the sync record) before pushing.
3. Confirmed the remote `Shasha/Core/Profiles.swift` at the recorded head does NOT contain `bestOrphanedProfile` — the remote base is the pre-merge version, no divergence, no other writer.
4. Enumerated all files in copy-v2 with a Python scan: 103 binary, 0 non-UTF-8, 153 text files to push (+1 excluded `local.properties`).
5. Compared the manifest against the Phase 8 part 1 push: 1 new path (`GITHUB-UPLOAD-PHASE8.md`), 0 removed; the changed files are modifications of already-synced paths.
6. Confirmed `web/` and `android/app/src/main/assets/web/` are identical (`diff -r`).
7. After pushing: re-checked the branch head live = `45c1e48c…` with the expected message; `main` still `ee240d4c` ("Initial commit") — untouched. No merge into main, no Pull Request, no Tag, no Release.

## Not verified

- No Swift build and no APK build were done here; nothing was tested on a real device. The user already tested the fix on his Mac ("AZ TV - المرحلة 7 إصلاح"): server connected, Continue Watching back, everything persisted after relaunch. Apple TV shares the Mac code but the fix has not been built or tested on a real Apple TV.
