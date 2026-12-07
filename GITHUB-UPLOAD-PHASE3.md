# AZ TV Phase 3 — GitHub upload report

**Date:** 2026-12-07
**Repository:** aziz533/aztv
**Branch:** `phase3-copy`
**Branch link:** https://github.com/aziz533/aztv/tree/phase3-copy
**Commit:** `1c30a6205135becc39d9819ec74bcc49998273af`
**Commit link:** https://github.com/aziz533/aztv/commit/1c30a6205135becc39d9819ec74bcc49998273af
**Commit message:** "AZ TV Phase 3 copy — Shasha (Apple TV/Mac) + aztv-cross (Android TV/LG), separate copy, main untouched"

## What was done

The Phase 3 working copy (`~/workspace/az-tv/copy-v2/`) was uploaded to
the same repository on a **separate branch only**. The procedure in
`/opt/hatch/connectors/github/references/snapshot-push.md` was followed
in full.

- The branch did **not** exist before this upload (confirmed by 404 on
  both `list_commits` for `sha=phase3-copy` and `get_file_contents` for
  `refs/heads/phase3-copy`). It was created from `main`.
- Branch starting head (recorded before writing):
  `ee240d4c07e1dd56bb0ae1d72113f750eef3c3f7` ("Initial commit", the only
  commit on `main`).
- No prior sync record existed for this source directory, so all
  selected paths were treated as new additions on the new branch.
  The branch inherited only `README.md` from `main`; that file was not
  in the selection and remains untouched.
- **Main was not touched, nothing was merged, no Pull Request was
  created, and the `v1.0.0` release was not changed.**

## Verification (all passed)

- The commit SHA above comes from the `push_files` tool result itself,
  not from a later head lookup.
- After the push, `list_commits` on `phase3-copy` shows the new commit
  `1c30a620…` on top of `ee240d4c…` with the exact commit message.
- `README_PHASE3.md` was read back from the branch (blob SHA
  `0c67960e16bc6a439a04d2b0cb72ba3cf73a00ca`).
- `Shasha/Views/HomeHero.swift` was read back from the branch (blob SHA
  `0755f927798dc141398b7361789c2f637de17030`).
- The `web/` and `android/app/src/main/assets/web/` trees in the
  uploaded copy are identical (`diff -r` clean, verified earlier).
- Sync record saved atomically at the adjacent location required by the
  procedure: `~/workspace/az-tv/copy-v2.muse-github-snapshot-sync.json`
  (1 entry, 132 paths, commit `1c30a620…`). The record lives *beside*
  the source directory, not inside it, and was excluded from the upload.

## Uploaded files — 132 files, 2,241,669 bytes (UTF-8 text only)

All files are UTF-8 (verified by decoding every file before upload).
No symlinks. Counts by type:

| Type | Files |
|---|---|
| Swift (`.swift`) | 56 |
| JavaScript (`.js`) | 30 |
| JSON (`.json`, incl. Xcode `Contents.json` and `quiz.json`) | 20 |
| Java (`.java`) | 6 |
| Markdown (`.md`) | 4 (`AZTV-CROSS-CHANGES.md`, `README_MAC_TEST.md`, `README_PHASE3.md`, `SHASHA-CHANGES.md`) |
| XML (`.xml`) | 3 |
| Gradle (`.gradle`) | 3 |
| Python (`.py`) | 2 |
| HTML (`.html`) | 2 |
| CSS (`.css`) | 2 |
| Shell (`.sh`) | 1 |
| Properties (`.properties`) | 1 |
| plist (`.plist`) | 1 |
| Xcode project (`.pbxproj`) | 1 |
| **Total** | **132** |

Full list (repo-relative paths):

- `AZTV-CROSS-CHANGES.md` (38569 bytes)
- `README_MAC_TEST.md` (4170 bytes)
- `README_PHASE3.md` (3410 bytes)
- `SHASHA-CHANGES.md` (61017 bytes)
- `Shasha-Info.plist` (625 bytes)
- `Shasha.xcodeproj/project.pbxproj`
- `Shasha.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/configuration/*.json` (see list below)
- `Shasha/Assets.xcassets/**/Contents.json` (19 files — image-set manifests only; the images themselves were excluded, see below)
- `Shasha/Core/*.swift` (25 files)
- `Shasha/ShashaApp.swift`
- `Shasha/Views/*.swift` (23 files)
- `Shasha/Resources/quiz.json` (159304 bytes)
- `aztv-cross/android/app/build.gradle`, `aztv-cross/android/build.gradle`, `aztv-cross/android/gradle.properties`, `aztv-cross/android/settings.gradle`
- `aztv-cross/android/app/src/main/AndroidManifest.xml`
- `aztv-cross/android/app/src/main/java/com/aztv/player/*.java` (6 files)
- `aztv-cross/android/app/src/main/res/layout/texture_player.xml`, `aztv-cross/android/app/src/main/res/values/styles.xml`
- `aztv-cross/android/app/src/main/assets/web/**` (mirror of `web/`, 15 files)
- `aztv-cross/web/index.html`
- `aztv-cross/web/css/app.css`
- `aztv-cross/web/js/*.js` (15 files)
- `aztv-cross/tools/build-android.sh`, `aztv-cross/tools/build-webos.py`, `aztv-cross/tools/devserver.py`

(The exact 132-path manifest is in the sync record above and in
`~/workspace/az-tv/phase3-paths.txt`.)

## Excluded binary files — 103 files, ~13.85 MB (NOT uploaded)

The `push_files` connector accepts UTF-8 text only (max 2000 files /
16 MiB). These files were **not** uploaded, **not** converted to
Base64, and are **not** claimed to be on the branch:

| Type | Files | Approx. size |
|---|---|---|
| PNG images (`.png`) | 99 | ~10.7 MB |
| MP4 clips (`.mp4`) | 3 | ~3.3 MB |
| Python bytecode (`.pyc`) | 1 | ~20 KB |
| **Total excluded** | **103** | **~13.85 MB** |

Breakdown of the PNGs:

- `Shasha/Assets.xcassets/` — 23 files: AppIcon sizes (mac-16 to
  mac-512) and Top Shelf / App Icon imagestack layers.
- `Shasha/Resources/Badges/` — 55 files: `badge-*.png` (resolution,
  codec, audio, language, platform badges).
- `Shasha/Resources/Ratings/` — 8 files: `rating-*.png` (IMDb, TMDb,
  Trakt, Rotten Tomatoes, Metacritic, etc.).
- `aztv-cross/web/img/icon.png` and
  `aztv-cross/android/app/src/main/assets/web/img/icon.png` — 2 files
  (same image, mirrored).
- `aztv-cross/android/app/src/main/res/drawable-xhdpi/banner.png` and
  `aztv-cross/tools/banner.png` — 2 files (same image).
- `aztv-cross/android/app/src/main/res/mipmap-*/ic_launcher.png` —
  5 files.
- `aztv-cross/tools/sample-video.mp4`, `sample.mp4`, `test-clip.mp4`
  — 3 MP4 files.
- `aztv-cross/tools/__pycache__/devserver.cpython-312.pyc` — 1 file.

**Consequence:** the branch alone is *not* a complete buildable copy.
An Xcode build from the branch will lack app icons, Top Shelf art,
rating/badge images; the Android build will lack its launcher icon and
banner. The `Contents.json` manifests for those image sets *are* on the
branch, but point at missing images. **The complete copy (source +
all binary assets) remains in the trial ZIPs already sent to the
owner** (`AZTV-Mac-phase3-test.zip`, `AZTV-Android-LG-phase3-test.zip`).
To build from the branch, copy the missing assets back from a ZIP at
the same relative paths. This is also explained in `README_PHASE3.md`
on the branch.

No secrets were found in the uploaded files: API keys/tokens are only
*referenced* (Keychain keys, `api_key` query parameters built at
runtime from user-entered keys) — no literal key, password or token
value appears in the source. `Shasha/Core/SettingsImport.swift` only
reads a runtime import file (`aztv-import.json`) on the device.

## Errors encountered and how they were solved

1. **`list_commits` ignored the `branch` parameter.** The first branch
   check passed `branch: "phase3-copy"` and returned `main`'s commit,
   which falsely suggested the branch already existed. The live tool
   catalogue showed `list_commits` takes `sha` (branch/tag/commit),
   not `branch`. Re-running with `sha: "phase3-copy"` returned 404,
   and `get_file_contents` for `refs/heads/phase3-copy` also returned
   404 — confirming the branch genuinely did not exist before it was
   created.
2. **`.java` files were first classified as binary.** The initial
   extension filter did not include `.java`, so the 6 Android Java
   files appeared in the binary list. They were re-checked: all 6 are
   valid UTF-8 text and were included in the upload (132 files total,
   not 125).
3. **No push failures.** `create_branch` and `push_files` both
   succeeded on the first attempt (write approvals granted). No retry
   was needed, and no file was rejected by the CLI's validation.

## What was not done

- No merge into `main`, no Pull Request, no tag, no release.
- No binary assets uploaded (see above).
- No files deleted from `main` (snapshot pushes do not delete; the
  inherited `README.md` remains on the branch).
- The sync record was saved locally only; it is not part of the branch.
