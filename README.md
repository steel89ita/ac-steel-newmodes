# AC Steel New Modes

Custom game modes for Assetto Corsa, written in Lua for the Custom Shaders Patch (CSP) `new-modes` system.

## Modes

### SkyTrial (`sky-trial`)
A hotlap session where the sky never stays the same. Every time you cross the line, weather, time of day and sun direction roll to something new and blend in over a few seconds. Choose which of them change, the weather pool and the allowed time and sun ranges in the settings.

### Time Rally (`time-rally`)
Chase a countdown through a chain of checkpoints spread along the track. Every checkpoint extends your clock and adds to your score. Chain checkpoints quickly to build a combo multiplier and overtake traffic for bonus points (passes count anywhere on the road and up to 10 m beyond its edges). Speed Bonuses on the longest straights, marked with light blue signs, add a second when you cross them flat out. Colliding with traffic or cutting the grass costs time and breaks your combo. Traffic can't hit you for the first few seconds after START, so you're safe at a standing start. Going back to the pits or wrecking the car loses the run: no medal.

Before the run, a start menu lets you pick the mode, laps, difficulty and track preset, with the checkpoints and medal targets updating live. It works with mouse, keyboard, gamepad or wheel. Play a set number of laps, or Infinite mode: endless laps until the clock runs out, with time extensions that shrink the longer you drive. Medal targets are estimated from the route, unless the track's own config sets them. Tracks can also ship an `extension/time-rally.json` with hand-placed checkpoints and Speed Bonuses, and weather or time-of-day changes.

Inspired by Gran Turismo 6's "Sierra Time Rally".

## Installation

1. Install Assetto Corsa with a recent version of CSP.
2. Copy the mode folder(s) you want into:
   `assettocorsa/extension/lua/new-modes/`
3. Start the game and pick the mode from the new modes list.

Each mode has a `settings.ini` for tweaking its behaviour.

## Branches

- `main`: stable, released versions
- `develop`: ongoing work

## Credits

- Author: Cristian
- Time Rally uses the Host Grotesk font.

## License

To be decided.
