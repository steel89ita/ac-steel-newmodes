# SkyTrial

A hotlap session where the sky never stays the same. Every time you cross the line, the weather, time of day and sun direction roll to something new and blend in over a few seconds. Wet weather affects grip (extended physics is forced on).

## Weather pill

Each change is announced by a small pill that drops in from above the screen to the top centre, opens up and shows the new conditions:

`( ☀  LAP 3  Sunny  •  14:30  •  Azimuth 56° )`

- The icon is drawn per weather (sun, moon at night, clouds, fog, rain, storm, snow) and moves gently: rays turn, clouds drift, rain and snow fall.
- Time and azimuth (compass bearing of the sun) are live, so they settle as the sky blends in. A thin line along the bottom of the pill fills with the blend.
- It stays about 5 seconds, then closes and rises back off screen. Turn it off with `SHOW_BANNER=0`.

## Start menu

Before you drive, a start menu over the live scene lets you change how the conditions roll. The car is held on the brakes until you press **Start SkyTrial**.

| Row | What it does |
|---|---|
| Weather | Pick the weather pool, one chip per weather. **All dry**, **All** and **Reset to settings.ini** are below the chips. At least one weather stays on. |
| Hours | Earliest and latest hour, two handles on a day/night bar. A start later than the end wraps past midnight. |
| Time change | **Random** (anywhere in the range), **Progressive** (forward by a step each change, back to the start of the range after its end) or **Similar** (within a spread of the current time). |
| Step / Spread | Hours per step (Progressive) or either side of the current time (Similar). Hidden for Random. |
| Smooth time | How long a change blends in (0 = instant). |
| Change every | Change every N laps. |

The menu works with mouse, keyboard, gamepad and wheel (gear paddles to move, a steering flick to change, throttle to confirm, plus a bindable **Menu Confirm** button in the SkyTrial settings panel). What you pick is remembered for the next session. Rows for things turned off in `settings.ini` (`CHANGE_WEATHER`, `CHANGE_TIME`) are left out. Turn the menu off with `START_MENU=0`, and `settings.ini` alone is used.

## Settings

All options are in `settings.ini` and shown in Content Manager. With the start menu on, they're the defaults it starts from the first time and returns to on **Reset to settings.ini**.

| Setting | What it does |
|---|---|
| `START_MENU` | Show the start menu before driving |
| `CHANGE_EVERY_LAPS` | Change conditions every N laps (1 to 10) |
| `BLEND_SECONDS` | How long a change blends in (0 = instant, up to 30) |
| `RANDOMIZE_AT_START` | Roll new conditions when the session starts (after the start menu) |
| `AVOID_REPEAT` | Never roll the same weather twice in a row |
| `SHOW_BANNER` | Show the weather pill when conditions change |
| `CHANGE_WEATHER` | Change the weather. The pool is picked with `W_CLEAR` … `W_SNOW`; dry weather is on by default, rain, fog and snow are off. |
| `CHANGE_TIME` | Change the time of day, between `TIME_FROM` and `TIME_TO` (hours; a range that wraps past midnight works). `TIME_FLOW` keeps the clock running between laps. |
| `TIME_MODE` | How the time changes: `RANDOM`, `PROGRESSIVE` (forward by `TIME_STEP` hours) or `SIMILAR` (within `TIME_SPREAD` hours of the current time) |
| `CHANGE_SUN` | Change the sun's heading, between `SUN_FROM` and `SUN_TO` degrees |

## Credits

- By SteelRacing ([Patreon](https://www.patreon.com/c/steelracing) · [YouTube](https://www.youtube.com/@SteelSimRacing)).
- Licensed under the [SteelRacing Free Attribution License](../LICENSE): free with attribution, no re-uploads, no reworks, no paid use.

See [CHANGELOG.md](CHANGELOG.md) for the version history.
