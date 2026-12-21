--[[
  Voice announcements. Events with a clip in CLIPS play it; the rest only log, so every call
  site (timer/overtakes/jumps/scoring/mode) already exists and adding a clip is one line here.

  Named events in use: 'TimeExtended', 'Overtake', 'JumpBonus', 'SpeedBonus', 'ComboLost',
  'GetReady', 'Countdown3', 'Countdown2', 'Countdown1', 'Start'. A clip whose file isn't in res/ yet is
  skipped (logged once) until it's added.
]]

local Audio = {
  volume = 1, -- set from settings by mode.lua
}

-- Extra in-game gain on top of the clips (res/ clips are boosted +14 dB with a limiter from
-- the quiet originals in res/original). ANNOUNCER_VOLUME=1 plays them at this gain.
local VOLUME_GAIN = 2

-- Paths are relative to the mode folder.
local CLIPS = {
  TimeExtended = 'res/time_extended.mp3',
  Overtake = 'res/overtake.mp3',
  JumpBonus = 'res/jump_bonus.mp3',
  SpeedBonus = 'res/speed_bonus.mp3',
  ComboLost = 'res/combo_lost.mp3',
  GetReady = 'res/get_ready.mp3',
  Countdown3 = 'res/3.mp3',
  Countdown2 = 'res/2.mp3',
  Countdown1 = 'res/1.mp3',
  Start = 'res/start.mp3',
}

-- A non-looping file event becomes invalid after playing once, so every announcement gets a
-- fresh one (the file itself stays loaded and is reused). One voice per event kind: a new
-- announcement of the same kind cuts off the previous one instead of overlapping it.
local playing = {}

function Audio.announce(eventKind)
  ac.log('Time Rally audio event: ' .. tostring(eventKind))
  local clip = CLIPS[eventKind]
  if not clip or Audio.volume <= 0 then return end
  if __dirname and not io.fileExists(__dirname .. '/' .. clip) then
    ac.log('Time Rally: no announcer clip ' .. clip .. ' yet')
    CLIPS[eventKind] = nil
    return
  end

  local previous = playing[eventKind]
  if previous then
    previous:stop()
    previous:dispose()
  end

  local ok, event = pcall(ac.AudioEvent.fromFile, { filename = clip, use3D = false, loop = false }, false)
  if not ok or not event then
    ac.warn('Time Rally: could not load announcer clip ' .. clip)
    CLIPS[eventKind] = nil
    return
  end
  -- Same loudness in every camera (cockpit, chase, trackside).
  event.cameraInteriorMultiplier = 1
  event.cameraExteriorMultiplier = 1
  event.cameraTrackMultiplier = 1
  event.volume = Audio.volume * VOLUME_GAIN
  event:start()
  playing[eventKind] = event
end

return Audio
