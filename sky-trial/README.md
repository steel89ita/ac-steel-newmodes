# SkyTrial

A hotlap session where the sky never stays the same. Every time you cross the line, the weather, time of day and sun direction roll to something new and blend in over a few seconds. Wet weather affects grip (extended physics is forced on).

## Settings

All options are in `settings.ini` and shown in Content Manager:

| Setting | What it does |
|---|---|
| `CHANGE_EVERY_LAPS` | Change conditions every N laps (1 to 10) |
| `BLEND_SECONDS` | How long a change blends in (0 = instant, up to 30) |
| `RANDOMIZE_AT_START` | Roll new conditions when the session starts |
| `AVOID_REPEAT` | Never roll the same weather twice in a row |
| `SHOW_BANNER` | Show the new conditions on screen |
| `CHANGE_WEATHER` | Change the weather. The pool is picked with `W_CLEAR` … `W_SNOW`; dry weather is on by default, rain, fog and snow are off. |
| `CHANGE_TIME` | Change the time of day, between `TIME_FROM` and `TIME_TO` (hours; a range that wraps past midnight works). `TIME_FLOW` keeps the clock running between laps. |
| `CHANGE_SUN` | Change the sun's heading, between `SUN_FROM` and `SUN_TO` degrees |

See [CHANGELOG.md](CHANGELOG.md) for the version history.
