# Changelog

All notable changes to this project are documented here.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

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
