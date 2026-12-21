# Time Rally

Chase a countdown through a chain of checkpoints spread along the track. Inspired by Gran Turismo 6's "Sierra Time Rally".

- **Checkpoints:** every checkpoint extends your clock and adds to your score. Chain them quickly to build a combo multiplier.
- **Traffic:** overtakes earn bonus points. A pass counts anywhere on the road and up to 10 m beyond its edges. Traffic can't hit you for the first few seconds after START, so a standing start is safe.
- **Speed Bonuses:** placed on the longest straights and marked with light blue signs. Cross one flat out to gain a second.
- **Penalties:** colliding with traffic or cutting the grass costs time and breaks your combo. Going back to the pits or wrecking the car loses the run, with no medal.
- **Results:** a GT6-style breakdown of Score, Time Remaining, Overtake Count, Max. Combo and Perfect, with Bronze, Silver and Gold medals.

## Start menu

Before the run, the start menu lets you pick a track preset, the mode, the laps and the difficulty. The checkpoints, medal targets, weather and time of day update live as you browse. The menu works with mouse, keyboard, gamepad or wheel:

- **Wheel:** paddles to select, a steering flick to change, throttle to confirm.
- **Menu Confirm:** a bindable button in the Time Rally settings.

Modes:

- **Standard:** a set number of laps, finishing on the line.
- **Infinite:** endless laps until the clock runs out. Time extensions shrink the longer you drive, and there are no medals.

Medal targets are estimated from the route unless the preset sets them. Best scores and medals are kept per track layout, preset and mode.

## Track presets

Presets live in the track's own folder, one JSON file each:

```
content/tracks/<track>/extension/time-rally/
  01-morning.json
  01-morning.png      (optional thumbnail, or .jpg)
  02-storm.json
```

They appear as tiles in filename order, after **Custom**. Custom uses generated checkpoints and the session's own weather, and leaves every option to you.

| Key | What it does |
|---|---|
| `name` | Name shown on the tile (default: the file name) |
| `thumbnail` | Image file next to the JSON (default: same name, `.png` or `.jpg`). Without one, the tile is tinted by the preset's time of day and weather. |
| `layouts` | Only show the preset on these layout folders, e.g. `["a", "a_rev"]` (default: every layout) |
| `laps` | Locks Laps, and locks Mode to Standard |
| `infinite` | Locks Mode (`true` = Infinite) |
| `difficultyMultiplier` | Locks Difficulty |
| `checkpointCount` | Splits the lap into N equal sections |
| `checkpoints` | Hand-placed checkpoints: `[{ "progress": 0.12 }, ...]` |
| `speedBonuses` / `speedBonusCount` | Hand-placed Speed Bonuses (`[]` turns them off), or how many to place automatically |
| `targetScores` | `{ "bronze": N, "silver": N, "gold": N }` instead of the estimate |
| `start` | Conditions when the run begins: `weather`, `time` (`"HH:MM"`), `timeMultiplier`, `sunHeadingDeg` |
| `checkpointEvents` | Weather or time changes when crossing checkpoint N: `{ "checkpoint": 4, "weather": "Rain", "transitionSeconds": 30, "lap": 2 }` |

Options a preset leaves out stay your choice.

[`examples/`](examples/) has ready-made presets for Sierra, Lago Maggiore, Dragon Trail, Sainte Croix, Grand Valley, High Speed Ring, Autumn Ring, Cape Ring, Midfield, Apricot Hill, Rome, Top Gear Test Track and the Kunos tracks with an AI line: Barcelona, Black Cat County, Brands Hatch, Drag, Highlands, Imola, Laguna Seca, Magione, Monza, Monza 1966, Mugello, Nordschleife, Nürburgring, Red Bull Ring, Silverstone, Silverstone 1967, Spa, Trento-Bondone, Vallelunga and Zandvoort. Drag and Trento-Bondone are point to point, so their presets are one lap with no Infinite. To install them, copy a track's folder to `content/tracks/<track>/extension/time-rally/`. [`examples/st_sierra/01-sierra-time-rally.json`](examples/st_sierra/01-sierra-time-rally.json) documents every key, including the weather names.

## Settings

`settings.ini` holds what Content Manager shows:

- opponent strength and aggression
- announcer volume
- whether presets may change the time of day and the weather

Every other tunable keeps its default in `mode.lua` and can be added to `settings.ini` by hand, for example `STARTING_TIME`, `GATE_INTERVAL_M` or `INFINITE_DECAY_PCT`.

## Credits

- By SteelRacing ([Patreon](https://www.patreon.com/c/steelracing) · [YouTube](https://www.youtube.com/@SteelSimRacing)).
- Licensed under the [SteelRacing Free Attribution License](../LICENSE): free with attribution, no re-uploads, no reworks, no paid use.
- Uses the Host Grotesk font (`fonts/`).
- Announcer clips are in `res/`. The originals they were loudness-matched from are in `res/original/`.

See [CHANGELOG.md](CHANGELOG.md) for the version history.
