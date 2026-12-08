# GitHub Upload — Phases 6 + 7 (branch phase3-copy)

- **Date:** 2026-12-07 (evening, Riyadh time)
- **Repo:** aziz533/aztv — branch **phase3-copy** (separate copy; `main` untouched)
- **Commit:** `bab8fd7c627a8198213304317c133ffe33377596`
- **Commit message:** "AZ TV Phases 6+7 copy — football games, scroll/full-screen fix, Dual Audio (separate copy, main untouched)"
- **Commit link:** https://github.com/aziz533/aztv/commit/bab8fd7c627a8198213304317c133ffe33377596
- **Branch link:** https://github.com/aziz533/aztv/tree/phase3-copy
- **Previous head:** `ad7dea4f15e37d54d7f9ca509c08b83411af69e6` (Phase 5)
- **Files pushed:** 151 UTF-8 text files, 2,953,541 bytes (under the 2,000-file / 16 MiB snapshot limits)
- **Paths manifest:** `~/workspace/az-tv/phase6-7-paths.txt` (NUL-delimited, outside the source dir)
- **Sync record:** `~/workspace/az-tv/copy-v2.muse-github-snapshot-sync.json` (4th entry appended, verified by re-read)

## What this push contains

Phases 6 and 7, both previously unpushed:

- **Phase 6 — football games + scroll/full-screen fix:** new files
  `Shasha/Views/FootballGamesPhase6.swift`, `Shasha/Views/GameControls.swift`,
  `Shasha/Views/ScrollNavigation.swift`, `aztv-cross/web/controller.html` (+ synced copy
  under `android/app/src/main/assets/web/controller.html`); updated quiz/game data and
  CHANGES reports.
- **Phase 7 — Dual Audio:** new file `Shasha/Core/DualAudio.swift` plus updated player
  code and CHANGES reports on both apps (picture from one source, commentator audio
  from another, per-source volume, audio-sync offset, saved combos).
- **Also newly included:** `GITHUB-UPLOAD-PHASE5.md` (written after the Phase 5 push, so it
  first appears in this commit).
- **`versionCode` now 8 on the branch:** `aztv-cross/android/app/build.gradle` changed
  from `versionCode 7` (remote base at `ad7dea4f`) to `versionCode 8`, matching copy-v2.
  `versionName` stays `1.4.0`.

## Excluded (deliberately, as in previous pushes)

- **103 binary files, ~13.85 MB** (99 PNGs, 3 MP4s, 1 `.pyc`): never uploaded, never
  Base64-encoded. `Contents.json` image-set manifests are on the branch but point at
  missing images — **building from the branch alone requires copying the binary assets
  back from a trial zip at the same relative paths.**
- **`aztv-cross/android/local.properties`** (locally generated, contains this machine's
  Android SDK path).
- Sync metadata (`*.muse-github-snapshot-sync.json`) lives beside the source dir, never
  inside it, and is never pushed.

## Verification performed before pushing

1. Read `snapshot-push.md` and followed its procedure.
2. Confirmed branch head via live `list_commits` (`sha=phase3-copy`) = `ad7dea4f…`
   (matching the sync record) before pushing.
3. Enumerated all 255 files in copy-v2 with a Python scan: 103 binary, 0 non-UTF-8,
   151 text files to push (+1 excluded `local.properties`).
4. Compared the manifest against the Phase 5 push: 7 new paths, 0 paths missing.
   All 7 new paths were checked with `get_file_contents` at `ad7dea4f` and confirmed
   absent on the branch (clean additions, no divergence).
5. Spot-checked `aztv-cross/android/app/build.gradle` at `ad7dea4f`: remote had
   `versionCode 7`, confirming the local copy descends from that base.

## Incident during this push (resolved)

- The first `push-files` attempt was interrupted by a service restart with an
  unknown outcome. Before retrying, the branch head was re-checked live and was
  still `ad7dea4f` — the interrupted push had **not** applied. The retry then
  succeeded and returned the full commit SHA `bab8fd7c…`. The sync record was
  advanced only from the confirmed provider result, never from the later head
  lookup alone.

## Verification after pushing

- Live `list_commits` (`sha=phase3-copy`): head is now
  `bab8fd7c627a8198213304317c133ffe33377596` with the Phase 6+7 message.
- Live `list_commits` (`sha=main`): head is still `ee240d4c07e1dd56bb0ae1d72113f750eef3c3f7`
  ("Initial commit") — **main unchanged.**
- No merge into main, no Pull Request, no Tag, no Release created.

## Note

This report file itself was written **after** the push, so it is not in commit
`bab8fd7c…` — it will go in with the next push, as with the Phase 3/4/5 reports.
