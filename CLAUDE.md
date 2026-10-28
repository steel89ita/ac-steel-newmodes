# CLAUDE.md

Custom Assetto Corsa game modes (Lua, CSP `new-modes`). This repo lives at `assettocorsa/extension/lua/new-modes/`.

## Layout
- `sky-trial/`: SkyTrial mode (`mode.lua`, `manifest.ini`, `settings.ini`, `description.txt`)
- `time-rally/`: Time Rally mode, split into modules (`mode.lua` entry plus `hud`, `checkpoints`, `speedbonuses`, `markers`, `scoring`, `timer`, `effects`, ...), with `fonts/` and `res/` (audio)

Each mode folder needs `manifest.ini` (name, author, version, rules, tweaks) and `mode.lua`.

## Git
- `.gitignore` is a whitelist: everything at the root is ignored except the listed files and mode folders. Other local mode folders and archives are intentionally untracked. To track a new mode, add `!/<folder>/` to `.gitignore`.
- `main`: stable releases. `develop`: integration. Branch features from `develop`, merge back into `develop`, and merge `develop` into `main` for releases.
- Update `CHANGELOG.md` (Keep a Changelog format) with every user-visible change, and bump `VERSION` in the mode's `manifest.ini` on release.

## Conventions
- Match the existing Lua style of the surrounding file (naming, comment density, module split).
- Keep tunables in `settings.ini` rather than hardcoding them.
- Do not commit generated archives (`*.7z`, `*.zip`).
