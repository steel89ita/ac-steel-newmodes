# CLAUDE.md

Custom Assetto Corsa game modes (Lua, CSP `new-modes`). This repo lives at `assettocorsa/extension/lua/new-modes/`.

## Layout
- `README.md`: repo overview and installation, linking to each mode's own docs. `TODO.md`: open work for all modes.
- `LICENSE`: GNU GPL v3.0 or later. The author is always SteelRacing, never a personal name; Patreon <https://www.patreon.com/c/steelracing>, YouTube <https://www.youtube.com/@SteelSimRacing>.
- `sky-trial/`: SkyTrial mode (`mode.lua`, `manifest.ini`, `settings.ini`, `description.txt`, `README.md`, `CHANGELOG.md`)
- `time-rally/`: Time Rally mode, split into modules (`mode.lua` entry plus `hud`, `startmenu`, `presets`, `checkpoints`, `speedbonuses`, `markers`, `scoring`, `timer`, `effects`, ...), with `fonts/`, `res/` (announcer audio, loudness-matched; untouched originals in `res/original/`), `examples/` (track presets, one folder per track), `README.md` and `CHANGELOG.md`

Each mode folder needs `manifest.ini` (name, author, version, rules, tweaks) and `mode.lua`.

## Time Rally track presets
- Presets live outside the repo, in `content/tracks/<track>/extension/time-rally/*.json` (plus optional same-name `.png`/`.jpg` thumbnails). Keep a copy of every preset we ship in `time-rally/examples/<track>/`, and keep the two in sync.
- `examples/st_sierra/01-sierra-time-rally.json` carries the `_notes` documenting every key. Update it, and the key table in `time-rally/README.md`, when the schema changes.
- Use `layouts` when a preset only suits some of a track's layouts (e.g. laps or checkpoint counts tuned to a layout's length).

## Docs
- Each mode keeps its own `README.md` and `CHANGELOG.md` (Keep a Changelog format). Update the mode's `CHANGELOG.md` with every user-visible change to that mode, and its `README.md` when features or settings change.
- The root `README.md` only lists the modes; update it when a mode is added or its one-line summary changes.

## Git
- `.gitignore` is a whitelist: everything at the root is ignored except the listed files and mode folders. Other local mode folders and archives are intentionally untracked. To track a new mode, add `!/<folder>/` to `.gitignore`.
- `main`: stable releases. `develop`: integration. Branch features from `develop`, merge back into `develop`, and merge `develop` into `main` for releases.
- On release, bump `VERSION` in the mode's `manifest.ini` and turn its changelog's `[Unreleased]` section into the new version.

## Conventions
- Match the existing Lua style of the surrounding file (naming, comment density, module split).
- Keep tunables in `settings.ini` rather than hardcoding them.
- Announcer clips: loudness-match new ones to their neighbours (in-run callouts about −9 to −10 LUFS, countdown about −10 to −12 LUFS, true peak ≤ −1 dBFS) and keep the original in `res/original/`.
- Releases: after the version bump is merged into `main`, tag the mode there as `<folder>-v<version>` (e.g. `time-rally-v0.4.0`, matching `VERSION` in its `manifest.ini` and a `## [<version>]` changelog section) and push the tag. `.github/workflows/release.yml` then builds `steelracing-<folder>-<version>.zip` (containing `new-modes/<folder>/`) and publishes a GitHub release with that changelog section as notes. Tag only when asked.
- Do not commit generated archives (`*.7z`, `*.zip`).
