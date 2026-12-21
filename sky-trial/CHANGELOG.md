# SkyTrial changelog

All notable changes to SkyTrial are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [0.3.0] - 2026-12-21

### Added
- **License:** released under the GNU GPL v3.0 or later (`LICENSE` at the repo root). The author is now SteelRacing.
- **Weather pill.** Each change drops a pill in from above the screen to the top centre: a weather icon, the weather's name, the time and the sun's azimuth (e.g. "Sunny • 14:30 • Azimuth 56°").
  - Icons are drawn per weather and animate gently; at night the sun becomes a moon and Clear reads "Clear" instead of "Sunny".
  - Time and azimuth follow the blend live, and a line along the bottom fills as the new sky blends in.
- **Start menu** before driving (`START_MENU`), with the car held on the brakes: weather pool, hour range, time change type, step or spread, blend time and laps between changes. Works with mouse, keyboard, gamepad and wheel, and remembers the last choice.
- **Time change types** (`TIME_MODE`): Random (as before), Progressive (forward by `TIME_STEP` hours, back to the start of the range after its end) and Similar (within `TIME_SPREAD` hours of the current time).

### Changed
- The text banner is replaced by the weather pill (`SHOW_BANNER` now turns the pill on and off).
- Friendlier weather names on screen: Sunny, Mostly Sunny, Partly Cloudy, Cloudy.
- The mode is split into modules (`conditions`, `pill`, `icons`, `startmenu`, `style`) and bundles the Host Grotesk fonts it uses.

## [0.2.0] - 2026-10-27

### Changed
- Version bump alongside Time Rally 0.2; no gameplay changes.

## [0.1.0] - 2026-10-26

### Added
- First version: a hotlap where the weather, time of day and sun direction change every lap.
