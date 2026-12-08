# GitHub Upload — Phase 8 part 1 (branch phase3-copy)

- **Date:** 2026-12-08 (morning, Riyadh time)
- **Repo:** aziz533/aztv — branch **phase3-copy** (separate copy; `main` untouched)
- **Commit:** `ff29bb1f28ffcbf8dd8e93249f23d0ff32a1141d`
- **Commit message:** "AZ TV Phase 8 part 1 copy — design system unification: single red accent, simpler logo, unified motion, progressive disclosure in Settings (separate copy, main untouched)"
- **Commit link:** https://github.com/aziz533/aztv/commit/ff29bb1f28ffcbf8dd8e93249f23d0ff32a1141d
- **Branch link:** https://github.com/aziz533/aztv/tree/phase3-copy
- **Previous head:** `bab8fd7c627a8198213304317c133ffe33377596` (Phases 6+7)
- **Files pushed:** 152 UTF-8 text files (under the 2,000-file / 16 MiB snapshot limits)
- **Paths manifest:** `~/workspace/az-tv/phase8-paths.txt` (NUL-delimited, outside the source dir)
- **Sync record:** `~/workspace/az-tv/copy-v2.muse-github-snapshot-sync.json` (5th entry appended, verified by re-read)

## What this push contains

Phase 8, part 1 — design-system unification, on both apps:

- **Shasha (22 Swift files + CHANGES report):** `Theme.accent` is now red (was
  yellow); Editorial `AppBackground` has a single faint red glow (cobalt glow
  removed); `Palette.for` gives neutral surfaces with red reserved for roughly
  one in eight featured titles; `AZLogo` simplified (cream "AZ" on one red
  tile, small cream play triangle, "TV" as plain cream text — no yellow pill,
  no tilt, no hairline rule); `Sticker` default angle 0 with a neutral
  palette; motion constants `Theme.motionFast 0.15 / motionStandard 0.25 /
  motionSlow 0.4` applied to the main transitions in 15 files; Settings has
  three collapsed-by-default `DisclosureGroup`s ("خيارات متقدمة" in Appearance
  and Playback, plus "مفاتيح الترجمة من الإنترنت (متقدم)").
- **aztv-cross (8 web files + CHANGES report):** focus ring and spinners are
  red instead of yellow; decorative cobalt/yellow removed from the default
  theme (functional colours kept: game answer keys, remote colour buttons,
  subtitle yellow, correct/wrong green/red); `.logo-tv` is plain cream text
  at the same size as "AZ", no yellow pill, no tilt; motion tokens `--t-fast
  .12s / --t-std .25s / --t-slow .45s`; Settings has a collapsed-by-default
  "خيارات متقدمة" section (state saved in `settings.showAdvanced`).
- **Also newly included:** `GITHUB-UPLOAD-PHASE7.md` (written after the Phase
  6+7 push, so it first appears in this commit).
- **`versionCode` stays 8 on the branch** (`versionName` 1.4.0).

## Excluded (deliberately, as in previous pushes)

- **102 binary files** (99 PNGs, 3 MP4s): never uploaded, never Base64-encoded.
  This includes the 10 newly regenerated Mac app-icon PNGs
  (`Shasha/Assets.xcassets/AppIcon.appiconset/`) — the new simpler logo
  (red rounded square, cream "AZ", small play triangle) is in the trial zips
  only. `Contents.json` image-set manifests are on the branch but point at
  missing images — **building from the branch alone requires copying the
  binary assets back from a trial zip at the same relative paths.**
- **`aztv-cross/android/local.properties`** (locally generated, contains this
  machine's Android SDK path).
- Sync metadata (`*.muse-github-snapshot-sync.json`) lives beside the source
  dir, never inside it, and is never pushed.

## Verification performed before pushing

1. Read `snapshot-push.md` and followed its procedure.
2. Confirmed branch head via live `list_commits` (`sha=phase3-copy`) =
   `bab8fd7c…` (matching the sync record) before pushing.
3. Enumerated all files in copy-v2 with a Python scan: 102 binary, 0
   non-UTF-8, 152 text files to push (+1 excluded `local.properties`).
4. Compared the manifest against the Phase 6+7 push: 1 new path
   (`GITHUB-UPLOAD-PHASE7.md`), 0 paths missing. The new path was checked
   with `get_file_contents` at `bab8fd7c` and confirmed absent on the branch
   (clean addition, no divergence).
5. Spot-checked `Shasha/Views/Theme.swift` at `bab8fd7c`: remote had the
   pre-Phase-8 version (yellow accent, tilted logo comment), confirming the
   local copy descends from that base.
6. Independent verification of the work itself: `node --check` passed on all
   6 modified aztv-cross JS files; `diff -r web android/app/src/main/assets/web`
   identical; Swift brace check passed on all 22 modified Shasha files; the
   10 regenerated icon PNGs are valid with the correct sizes (visually
   checked the 1024 version: red rounded square, cream "AZ", small play
   triangle, no tilt, no yellow); original source zips untouched
   (MD5 `87188fdc…` and `6b5d3fd7…`).

## Verification after pushing

- Live `list_commits` (`sha=phase3-copy`): head is now
  `ff29bb1f28ffcbf8dd8e93249f23d0ff32a1141d` with the Phase 8 message.
- Live `list_commits` (`sha=main`): head is still `ee240d4c07e1dd56bb0ae1d72113f750eef3c3f7`
  ("Initial commit") — **main unchanged.**
- No merge into main, no Pull Request, no Tag, no Release created.

## Trial zips (Phase 8 part 1)

- Mac: `AZTV-Mac-phase8-test.zip` — https://muse.ai/files/1411141038760253/2386243178802790/2xy6pf4qcwsq1953seguy2bk/AZTV-Mac-phase8-test.zip
- Android/LG: `AZTV-Android-LG-phase8-test.zip` — https://muse.ai/files/1411141038760253/2364166867459062/ptctehxevaotsicwq0do2ti5/AZTV-Android-LG-phase8-test.zip
- Both links expire 10 December 2026 at 08:00 Riyadh time.
- The Android zip excludes `__pycache__` (the Phase 7 zip had included a `.pyc`).

## Note

This report file itself was written **after** the push, so it is not in commit
`ff29bb1f…` — it will go in with the next push, as with the Phase 3/4/5/7 reports.
