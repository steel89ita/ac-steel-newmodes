# AC Steel New Modes

Custom game modes for Assetto Corsa, written in Lua for the Custom Shaders Patch (CSP) `new-modes` system.

## Modes

| Mode | Folder | Docs |
|---|---|---|
| **SkyTrial**: a hotlap where every lap brings a new sky (weather, time of day and sun direction) | `sky-trial/` | [README](sky-trial/README.md) · [Changelog](sky-trial/CHANGELOG.md) |
| **Time Rally**: chase a countdown through checkpoints, chain combos and overtake traffic; track presets with weather and time-of-day changes. Inspired by GT6's "Sierra Time Rally". | `time-rally/` | [README](time-rally/README.md) · [Changelog](time-rally/CHANGELOG.md) |

## Installation

1. Install Assetto Corsa with a recent version of CSP.
2. Copy the mode folder(s) you want into:
   `assettocorsa/extension/lua/new-modes/`
3. Start the game and pick the mode from the new modes list.

Each mode has a `settings.ini` for tweaking its behaviour. For Time Rally track presets, see its README.

## Branches

- `main`: stable, released versions
- `develop`: ongoing work

## Credits

- Author: **SteelRacing**
  - Patreon: <https://www.patreon.com/c/steelracing>
  - YouTube: <https://www.youtube.com/@SteelSimRacing>

## License

Released under the [GNU General Public License v3.0](LICENSE) (GPL-3.0-or-later). You may use, share and modify it, including commercially, as long as any copy or modified version stays under the GPL with its source available and keeps the copyright notices, including the credit to SteelRacing.

Third-party material keeps its own terms, e.g. the Host Grotesk font and the Assetto Corsa content and CSP.
