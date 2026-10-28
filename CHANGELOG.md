# Changelog

All notable changes to this project are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Time Rally: Speed Bonuses. Crossing one at 150 km/h or more adds 1 second (`SPEED_BONUS_TIME`, `SPEED_BONUS_MIN_KMH`); they pay again every lap and keep their full time in Infinite. They are placed automatically late on the longest straights, one per 10 km of track (1 to 3: three on a 27 km track, one on short courses), at least 500 m from any checkpoint or the start line (`SPEED_BONUS_MIN_CHECKPOINT_GAP_M`; a bonus with no such spot is left out) and 2 km from each other, never on the first straight after the start line, and shown with a light blue speedometer sign on both sides of the road. A track's `time-rally.json` can place them by hand (`speedBonuses`, with an optional `minSpeedKmh` each; `[]` turns them off) or set how many to place (`speedBonusCount`). Auto medal targets count them. The announcer plays `res/speed_bonus.mp3` once it's added.

### Changed
- Time Rally: an overtake now counts anywhere on the road plus 10 m beyond either track edge (`OVERTAKE_EDGE_MARGIN_M`), measured from the real road width where the AI car is, instead of within a fixed 15 m to the side of it (`OVERTAKE_RANGE_M`, removed). Tunnels, bridges and crossing roads are still ignored.
- Time Rally: a generated checkpoint that would fall on the first straight after the start line is moved to just past its end (when that keeps it before the next checkpoint). The last checkpoint, on the finish line, and hand-placed checkpoints are unchanged.
- Time Rally: the 3-2-1 countdown also holds the car when the AI is driving it (autopilot), not only under your own controls; it's released at START as usual.
- Time Rally: a missing announcer clip is skipped (logged once) instead of trying to play it.

## [0.3.0] - 2026-10-27

### Added
- Time Rally 0.3 (SkyTrial stays at 0.2, unchanged).
- Time Rally: start menu before the run, in the results screen's style. Pick Standard or Infinite, the number of laps, the difficulty (slider, 0.5 to 2) and, on tracks with a Time Rally config, the track preset (or the default checkpoints). Checkpoints, medal targets and weather/time update live, then **Start Rally** starts the countdown. Works with mouse, keyboard, gamepad and wheel (paddles to select, steering to change, throttle to confirm, plus a bindable "Menu Confirm" button in the Time Rally settings). `START_MENU=0` skips it.

### Changed
- Time Rally: opponent strength and aggression (`AI_LEVEL_PCT`, `AI_AGGRESSION_PCT`) now always apply (`AI_OVERRIDE` on by default), instead of the launcher's AI values.
- Time Rally: generated checkpoints get further apart at higher difficulty: +10% spacing at 2.0, -10% at 0.5 (linear either side of 1.0). Hand-placed checkpoints and a track's `checkpointCount` are unchanged.

### Removed
- Time Rally: removed from `settings.ini` (Content Manager): checkpoint spacing, difficulty, starting time, power penalty and its maximum, maximum run length, start menu toggle, laps, Infinite mode and Infinite decay. Mode, laps and difficulty are now picked in the start menu. Every value keeps its default in `mode.lua` and can still be added back to `settings.ini` by hand (`GATE_INTERVAL_M`, `DIFFICULTY_MULTIPLIER`, `STARTING_TIME`, `POWER_PENALTY_PER_100BHP`, `POWER_PENALTY_MAX`, `MAX_RUN_TIME_SECONDS`, `START_MENU`, `LAPS`, `INFINITE`, `INFINITE_DECAY_PCT`).
- Time Rally: also removed from `settings.ini`, with their defaults kept in `mode.lua`: auto medal targets (`AUTO_TARGETS`), overtake bonus (`ENABLE_OVERTAKE_BONUS`), seconds per overtake (`OVERTAKE_TIME_BONUS`), overtake range (`OVERTAKE_RANGE_M`), AI override toggle (`AI_OVERRIDE`), AI grace seconds (`AI_GRACE_SECONDS`), seconds lost per Hit Car (`COLLISION_TIME_PENALTY`) and per Course Out (`OFFTRACK_TIME_PENALTY`), wheels off track for a Course Out (`OFFTRACK_MIN_WHEELS`), and seconds gained per half second of airtime (`JUMP_TIME_BONUS`).

## [0.2.0] - 2026-10-27

### Changed
- SkyTrial and Time Rally bumped to 0.2. SkyTrial has no gameplay changes.
- Time Rally: more traffic by default: AI level 90 (was 80), up to 16 AI cars (was 8), and AI Flood forced on.
- Time Rally: failed runs (timeout, wrecked car, back to the pits) show their results header in a red gradient; "Returned to Pits" now reads "Out of track!".
- Time Rally: going back to the pits or wrecking the car is a lost run: no medal and no Time Remaining points.
- Time Rally: each Hit Car now costs 1 second by default (`COLLISION_TIME_PENALTY`, was 0).

### Added
- Time Rally: opponent strength and aggression in settings (`AI_OVERRIDE`, `AI_LEVEL_PCT`, `AI_AGGRESSION_PCT`); off by default, so the launcher's AI values still apply.
- Time Rally: the car is placed on the starting line at script load (ported from Revenant), so it's never seen in the pits first. `START_FROM=HOTLAP_START` in `settings.ini` starts from the track's hotlap locator instead.
- Time Rally: AI grace period (`AI_GRACE_SECONDS`, default 5, 0 = off). AI cars can't collide with you from the grid until that many seconds after START, so a standing start can't get you rammed.

## [0.1.0] - 2026-10-26

### Added
- SkyTrial 0.1: hotlap where weather, time of day and sun direction change every lap.
- Time Rally 0.1: checkpoint chain against the clock with combo and traffic overtake bonuses.
- Project documentation: README, TODO, CLAUDE and this changelog.
