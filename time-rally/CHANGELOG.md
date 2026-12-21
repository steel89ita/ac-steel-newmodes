# Time Rally changelog

All notable changes to Time Rally are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.4.0] - 2026-12-21

### Added
- **License:** released under the GNU GPL v3.0 or later (`LICENSE` at the repo root). The author is now SteelRacing.
- **Speed Bonuses.** Crossing one at 150 km/h or more adds 1 second (`SPEED_BONUS_TIME`, `SPEED_BONUS_MIN_KMH`). They pay again every lap and keep their full time in Infinite.
  - They are placed automatically late on the longest straights, one per 10 km of track: 1 to 3, so three on a 27 km track and one on short courses.
  - Each one is at least 500 m from any checkpoint or the start line (`SPEED_BONUS_MIN_CHECKPOINT_GAP_M`) and 2 km from the others. A bonus with no such spot is left out, and none goes on the first straight after the start line.
  - They're shown with a light blue speedometer sign on both sides of the road.
  - A preset can place them by hand (`speedBonuses`, with an optional `minSpeedKmh` each; `[]` turns them off) or set how many to place (`speedBonusCount`).
  - Auto medal targets count them.
  - The announcer calls "Speed Bonus" (`res/speed_bonus.mp3`, loudness-matched to the other callouts).
- **Track presets.** A track can ship any number of presets in `extension/time-rally/`, one JSON each, shown in filename order.
  - Each preset can have a thumbnail (`<name>.png` or `.jpg`, or the `thumbnail` key).
  - The start menu shows them as square tiles after **Custom** (generated checkpoints, session conditions), four at a time. Arrows, dots and the mouse wheel scroll through the rest.
  - Tiles show the preset's laps and the best medal won on it. Without an image, a tile is tinted by its time of day and weather.
- **Locked options.** A preset can lock Mode (`infinite`), Laps (`laps`) and Difficulty (`difficultyMultiplier`). A preset with `laps` is always a Standard run, so it locks Mode to Standard too.
  - Locked rows show the preset's value, dimmed and tagged `PRESET`, and the focus skips them.
  - Options a preset leaves out keep your own choice, which also comes back on Custom.
- **Layouts.** A preset can be limited to some of a track's layouts (`layouts`, e.g. `["a", "a_rev"]`). Without it, it shows on every layout.
- **Example presets** in `examples/`, with laps and checkpoints matched to each layout's length:
  - six for Sierra: Sierra Time Rally, Golden Hour, Night Run, Storm Front, Misty Dawn and Endurance;
  - six or seven each for Nordschleife, Lago Maggiore, Dragon Trail, Sainte Croix, Grand Valley, High Speed Ring, Autumn Ring, Cape Ring, Midfield, Apricot Hill, Rome and Top Gear Test Track;
  - six to eight each for Barcelona, Black Cat County, Brands Hatch, Highlands, Imola, Laguna Seca, Magione, Monza, Monza 1966, Mugello, Nürburgring, Red Bull Ring, Silverstone, Silverstone 1967, Spa, Vallelunga and Zandvoort;
  - point-to-point runs, always one lap and never Infinite: five for Trento-Bondone and three for Drag.
- **"Get Ready".** The announcer says "Get Ready" (`res/get_ready.mp3`) as the launch begins. The pause before "3" is now 2.3 s (was 1.5 s), so it finishes first.

### Changed
- **Start menu layout:** the route, medal targets and best score now sit right under the track name, followed by the preset tiles and then Mode, Laps and Difficulty.
- **Best scores** are kept per track layout, preset and mode (Standard/Infinite), and the menu remembers the last preset picked on each track. Earlier best scores, which were shared by every track, are no longer shown.
- **Overtakes:** a pass now counts anywhere on the road plus 10 m beyond either track edge (`OVERTAKE_EDGE_MARGIN_M`), measured from the real road width where the AI car is. It used to count within a fixed 15 m to the side of the car (`OVERTAKE_RANGE_M`, removed). Tunnels, bridges and crossing roads are still ignored.
- **Generated checkpoints:** one that would fall on the first straight after the start line is moved to just past its end, when that keeps it before the next checkpoint. The last checkpoint, on the finish line, and hand-placed checkpoints are unchanged.
- **Countdown:** the 3-2-1 countdown also holds the car when the AI is driving it (autopilot), not only under your own controls. It's released at START as usual.
- **Announcer:** a missing clip is skipped (logged once) instead of trying to play it.
- **`settings.ini`:** the "Track override" section is now "Track presets".
- **Loading screen:** new background image (`loading.png`, replacing `loading.jpg`).

### Removed
- The single per-track `extension/time-rally.json` is no longer read. To keep one as a preset, move it into `extension/time-rally/` (any file name).

## [0.3.0] - 2026-10-27

### Added
- **Start menu** before the run, in the results screen's style.
  - Pick Standard or Infinite, the number of laps, the difficulty (slider, 0.5 to 2) and, on tracks with a Time Rally config, the track preset (or the default checkpoints).
  - Checkpoints, medal targets and weather/time update live. **Start Rally** starts the countdown.
  - Works with mouse, keyboard, gamepad and wheel: paddles to select, steering to change, throttle to confirm, plus a bindable "Menu Confirm" button in the Time Rally settings.
  - `START_MENU=0` skips it.

### Changed
- Opponent strength and aggression (`AI_LEVEL_PCT`, `AI_AGGRESSION_PCT`) now always apply (`AI_OVERRIDE` on by default), instead of the launcher's AI values.
- Generated checkpoints get further apart at higher difficulty: +10% spacing at 2.0 and −10% at 0.5, linear either side of 1.0. Hand-placed checkpoints and a track's `checkpointCount` are unchanged.

### Removed
- **From `settings.ini`** (Content Manager): checkpoint spacing, difficulty, starting time, power penalty and its maximum, maximum run length, start menu toggle, laps, Infinite mode and Infinite decay.
  - Mode, laps and difficulty are now picked in the start menu.
  - Every value keeps its default in `mode.lua` and can still be added back to `settings.ini` by hand: `GATE_INTERVAL_M`, `DIFFICULTY_MULTIPLIER`, `STARTING_TIME`, `POWER_PENALTY_PER_100BHP`, `POWER_PENALTY_MAX`, `MAX_RUN_TIME_SECONDS`, `START_MENU`, `LAPS`, `INFINITE`, `INFINITE_DECAY_PCT`.
- **Also from `settings.ini`**, with their defaults kept in `mode.lua`:
  - auto medal targets (`AUTO_TARGETS`)
  - overtake bonus (`ENABLE_OVERTAKE_BONUS`), seconds per overtake (`OVERTAKE_TIME_BONUS`) and overtake range (`OVERTAKE_RANGE_M`)
  - AI override toggle (`AI_OVERRIDE`) and AI grace seconds (`AI_GRACE_SECONDS`)
  - seconds lost per Hit Car (`COLLISION_TIME_PENALTY`) and per Course Out (`OFFTRACK_TIME_PENALTY`)
  - wheels off track for a Course Out (`OFFTRACK_MIN_WHEELS`)
  - seconds gained per half second of airtime (`JUMP_TIME_BONUS`)

## [0.2.0] - 2026-10-27

### Changed
- More traffic by default: AI level 90 (was 80), up to 16 AI cars (was 8), and AI Flood forced on.
- Failed runs (timeout, wrecked car, back to the pits) show their results header in a red gradient. "Returned to Pits" now reads "Out of track!".
- Going back to the pits or wrecking the car is a lost run: no medal and no Time Remaining points.
- Each Hit Car now costs 1 second by default (`COLLISION_TIME_PENALTY`, was 0).

### Added
- Opponent strength and aggression in settings (`AI_OVERRIDE`, `AI_LEVEL_PCT`, `AI_AGGRESSION_PCT`). Off by default, so the launcher's AI values still apply.
- The car is placed on the starting line at script load (ported from Revenant), so it's never seen in the pits first. `START_FROM=HOTLAP_START` in `settings.ini` starts from the track's hotlap locator instead.
- AI grace period (`AI_GRACE_SECONDS`, default 5, 0 = off): AI cars can't collide with you from the grid until that many seconds after START, so a standing start can't get you rammed.

## [0.1.0] - 2026-10-26

### Added
- First version: a checkpoint chain against the clock, with combo and traffic overtake bonuses.
