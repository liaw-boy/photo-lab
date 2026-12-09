# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Photo_Lab adds a border and a camera-info footer to photos and writes Instagram-ready JPEGs. Two implementations share one model:

- `swift/PhotoLab` — the native macOS app (macOS 14+, Swift 6). **This is the main product.**
- `python/` — cross-platform Tk version and the **reference renderer**: the Swift code is a port of it (`ig_border.py`: `build_canvas`, `render_footer`, `read_exif`, `sanitize_style` …). Style files (`.igstyle.json`) and footer option names are shared between the two. Don't invest in the Python GUI unless asked.

`VERSION` at the repo root is the single version source for both (read by `package.sh` / `release.sh` and bundled into the app).

## Commands

All Swift commands run in `swift/PhotoLab`:

```sh
swift build                          # debug build (CI: macos-15, swift build + swift test)
swift test                           # all unit tests
swift test --filter ExportNamingTests                      # one test class
swift test --filter FooterStyleEditTests/testMoveLeft      # one test
./run.sh                             # release build + launch (debug is ~50x slower at pixel work)
./package.sh                         # dist/PhotoLab.app + zip + dmg (clean build, no logos/fonts)
./release.sh --publish               # release: needs clean, pushed main and the Sparkle key in the keychain
```

Test / run environment variables:

- `PHOTOLAB_TEST_DIR=<dir>` — run the save/naming tests on another volume. exFAT matters (no `RENAME_EXCL`, different write path): `hdiutil create -size 64m -fs ExFAT -volname T t.dmg && hdiutil attach t.dmg`, then point it at the mount.
- `PHOTOLAB_TEST_FULL_DIR=<dir>` — enables the disk-full test; use a separate ~8 MB image. Skipped otherwise.
- `PHOTOLAB_STATE_DIR=<tmp>` — launch the app without touching the real `~/Library/Application Support/Photo_Lab/settings.json`.
- `PHOTOLAB_CACHE_DIR`, `PHOTOLAB_ROOT` (where `logos/` and `fonts/` are, unpackaged builds only), `PHOTOLAB_TEXT_GAMMA` (footer text tuning).

Python (reference renderer, Python 3.12 + Tk 9):

```sh
python3 -m venv .venv && .venv/bin/pip install -r python/requirements.txt
.venv/bin/python python/ig_border_gui.py
.venv/bin/python tools/compare_swift.py   # pixel diff Swift vs Python; needs `swift build` (uses .build/debug/photolab-render)
```

## Architecture

SwiftPM package with three targets plus tests:

- **PhotoLabCore** (library, Swift 6 mode, no UI) — all rendering and file logic, kept testable:
  - `Renderer` — load photo, build canvas/border (`render`), place footer, and save (`saveJPEG` → `store` / `storeUnique` / `writeExclusive`).
  - `FooterSpec` → `FooterRenderer` (`FooterRender.swift`) — validated footer options drawn into transparent pieces; `FooterStyle` (+`Edit`) is the 3-block (left/center/right) style model, editing ops live in Core so they are unit-tested without the UI.
  - `JPEGEncoder` — own baseline encoder because ImageIO forces 4:2:0 chroma; this writes 4:4:4 with IJG quality scaling (matches Pillow's quality numbers).
  - `ExportPlan` + `OutputSignature` (`Signature.swift`) — decide output names and what to do with existing files.
  - `PhotoInfo` (EXIF, never GPS/serials), `Files` (discovery, `<name>_ig.jpg` naming), `FontLibrary`, `ThumbCache`.
- **PhotoLabApp** (SwiftUI, Swift 5 language mode, depends on Sparkle 2.10.0) — `AppModel` is the central state/controller (photo list, preview scheduling, `export()` → `plan()` → `run()`); `Settings` mirrors the Python GUI's settings and maps them to `FooterSpec` option names; `Persistence` stores `settings.json`; `Updater` wraps Sparkle; `Paper.swift` holds shared UI pieces.
- **photolab-render** — dev CLI rendering one photo, used by `tools/compare_swift.py`.

### Export / existing-file rules (non-obvious, tested in `ExportNamingTests`, `SaveJPEGTests`)

- Every output carries a JPEG comment with a render **signature** (settings fingerprint → "same settings vs different") and a **source ID**: HMAC of file name + capture time + model + serial (path only when no capture time), key in `~/Library/Application Support/Photo_Lab/source.key` (0600, created once). Folder renames/remounts still match; same-named different edits are treated as the same photo (accepted trade-off).
- The "existing file" policy (ask / auto-rename `-2` / overwrite / skip) applies **only to this photo's own previous output**. Another photo's file is never overwritten; the next free number is used instead. Outputs from before 1.2 have no source ID and match by name only.
- Writing never overwrites when it must not: APFS uses a temp file + `RENAME_EXCL`; volumes without it (exFAT) use `O_EXCL` direct writes. An output without the JPEG end marker (FFD9) counts as incomplete/"different" and is rewritten.

### Logos and fonts

Brand logos and fonts are **never shipped or committed** (trademark/licensing; `logos/*.png`, `fonts/*.tt?` are gitignored). The app reads them from `~/Library/Application Support/Photo_Lab/{logos,fonts}/` (dev builds: repo `logos/`/`fonts/` or `PHOTOLAB_ROOT`). Logo files are lower-case brand names (`sony.png`, optional `sony_dark.png` for dark backgrounds). `./package.sh --with-logos` is a personal build only — never publish it.

## Release & updates

Sparkle with EdDSA signatures; the feed is `appcast.xml` on the latest GitHub release. Flow: bump `VERSION` + `CHANGELOG.md` → commit → push `main` → `./release.sh --publish` (refuses unless the tree is clean, on `main`, pushed, and the tag/release don't exist; rebuilds, signs the appcast, creates the release with the clean zip, dmg and appcast). The private key lives only in the login keychain; CI only builds and tests. The app is ad-hoc signed and not notarized.

## Verification limits

Claude cannot click the GUI here (Apple Events are refused); GUI flows need the user to test. Screenshots: capture only the app window (`screencapture -l <windowid>`), not the full screen. Tests and docs must use made-up examples (e.g. `IMG_1234.jpg`), never real photo names or paths.

## graphify

A knowledge graph lives in `graphify-out/`. Use `graphify query "<question>"` before broad code searches; run `graphify update .` after code changes.
