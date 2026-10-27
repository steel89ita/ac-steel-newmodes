--[[
  Per-track weather / time-of-day / sun control from the track's time-rally.json, adapted
  from sky-trial/mode.lua: AC's own clock is frozen (ac.setWeatherTimeMultiplier(0)) and this
  module drives the time of day itself through ac.overrideSimTimestamp every frame, and blends
  weather through ac.overrideWeatherConditions. Without a JSON, or without any weather/time
  fields in it, nothing is overridden and the session's own conditions are left alone.

  Event fields (in "start" or in a "checkpointEvents" entry):
    weather            ac.WeatherType name, e.g. "Clear", "Fog", "Mist", "LightRain"
    time               time of day as "HH:MM"
    transitionSeconds  how long weather/time changes blend in (start conditions are instant)
    timeMultiplier     how fast the time of day flows from then on (1 = real time)
    sunHeadingDeg      start only: sun heading in degrees
    lap                checkpointEvents only: which lap the event fires on (default 1)
]]

local Effects = {}

local DAY = 24 * 60 * 60

-- The session's own time flow and sun heading, from before any track config touched them, so
-- release() can hand them back when the start menu switches to a preset without effects.
local sessionTimeMultiplier = ac.getSim().timeMultiplier
local sessionSunHeading = ac.getRealTrackHeadingAngle()
local DEFAULT_TRANSITION = 20

-- Rain intensity per weather type, same values as sky-trial/mode.lua.
local RAIN = { Drizzle = 0.1, LightRain = 0.2, Rain = 0.4, HeavyRain = 0.6, Thunderstorm = 0.55 }

local rainByType = {}
for name, rain in pairs(RAIN) do
  if ac.WeatherType[name] then
    rainByType[ac.WeatherType[name]] = rain
  end
end

-- Signed shortest difference on a circle of given size
local function wrapDelta(from, to, size)
  local d = (to - from) % size
  return d > size / 2 and d - size or d
end

local function parseTime(value)
  if type(value) == 'string' then
    local h, m = value:match('^(%d+):(%d+)$')
    if h then return (tonumber(h) * 3600 + tonumber(m) * 60) % DAY end
  end
  ac.warn('Time Rally: invalid time "' .. tostring(value) .. '", expected "HH:MM"')
  return nil
end

local function parseWeather(name)
  local t = ac.WeatherType[name]
  if t == nil then
    ac.warn('Time Rally: unknown weather "' .. tostring(name) .. '"')
  end
  return t
end

local function mentions(override, key)
  if override.start and override.start[key] ~= nil then return true end
  for _, list in ipairs({ override.checkpointEvents or {}, override.checkpoints or {} }) do
    for _, ev in ipairs(list) do
      if ev[key] ~= nil then return true end
    end
  end
  return false
end

-- cfg.ALLOW_WEATHER_CHANGE / cfg.ALLOW_TIME_CHANGE (Content Manager toggles) let the player
-- keep their own session weather or time even when the track config defines changes.
function Effects.new(override, cfg)
  local self = {}
  local sim = ac.getSim()
  local controlWeather = cfg.ALLOW_WEATHER_CHANGE and override ~= nil and mentions(override, 'weather')
  local controlTime = cfg.ALLOW_TIME_CHANGE and override ~= nil
    and (mentions(override, 'time') or mentions(override, 'timeMultiplier'))

  local conds, wetness, water
  local weather
  if controlWeather then
    conds = ac.ConditionsSet()
    ac.getConditionsSetTo(conds)
    wetness, water = conds.rainWetness, conds.rainWater
    local t = conds.currentType
    weather = { curType = t, curRain = rainByType[t] or 0, targetType = t, targetRain = rainByType[t] or 0, blendT = 1, seconds = DEFAULT_TRANSITION }
  end

  local clock = {
    dayBase = sim.timestamp - sim.timeTotalSeconds,
    time = sim.timeTotalSeconds,
    multiplier = sim.timeMultiplier,
    jump = 0,
    jumpT = 1,
    seconds = DEFAULT_TRANSITION,
  }

  local function setWeather(name, transition)
    local t = parseWeather(name)
    if not t then return end
    -- Freeze wherever a running blend got to, so a change mid-blend doesn't jump.
    local k = math.smoothstep(weather.blendT)
    weather.curRain = math.lerp(weather.curRain, weather.targetRain, k)
    weather.curType = k < 0.5 and weather.curType or weather.targetType
    weather.targetType, weather.targetRain = t, rainByType[t] or 0
    weather.seconds = transition
    weather.blendT = transition > 0 and 0 or 1
  end

  local function setTime(value, transition)
    local target = parseTime(value)
    if not target then return end
    -- Commit any running jump, then blend from the current time of day to the target.
    clock.time = (clock.time + clock.jump * math.smoothstep(clock.jumpT)) % DAY
    clock.jump = wrapDelta(clock.time, target, DAY)
    clock.seconds = transition
    clock.jumpT = transition > 0 and 0 or 1
  end

  local function apply(ev, transition)
    if ev.weather ~= nil and controlWeather then setWeather(ev.weather, transition) end
    if ev.time ~= nil and controlTime then setTime(ev.time, transition) end
    if ev.timeMultiplier ~= nil and controlTime then clock.multiplier = ev.timeMultiplier end
  end

  function self:applyStartConditions()
    if controlTime then
      ac.setWeatherTimeMultiplier(0)
    end
    local st = override and override.start
    if not st then return end
    apply(st, 0)
    if controlWeather and st.weather ~= nil then
      wetness, water = weather.targetRain, weather.targetRain
    end
    if st.sunHeadingDeg ~= nil and cfg.ALLOW_TIME_CHANGE then
      ac.setTrackCoordinatesDeg2(ac.getTrackCoordinatesDeg(), st.sunHeadingDeg)
    end
  end

  -- Gives weather, time flow and sun back to the session. Called on the old instance when the
  -- start menu (startmenu.lua) switches preset, before the new one applies its own conditions.
  -- Time of day stays wherever this instance left it.
  function self:release()
    if controlWeather then
      ac.overrideWeatherConditions(nil)
    end
    if controlTime then
      ac.setWeatherTimeMultiplier(sessionTimeMultiplier)
      local st = override and override.start
      if st and st.sunHeadingDeg ~= nil then
        ac.setTrackCoordinatesDeg2(ac.getTrackCoordinatesDeg(), sessionSunHeading)
      end
    end
  end

  -- Each event fires on one lap only: its "lap" field, or lap 1 when omitted, so multi-lap
  -- runs don't replay the same weather changes and time jumps every lap.
  function self:onGateCrossed(gate, index, lap)
    for _, ev in ipairs(gate.events) do
      if (ev.lap or 1) == lap then
        apply(ev, ev.transitionSeconds or DEFAULT_TRANSITION)
        ac.log(string.format('Time Rally: lap %d checkpoint %d event (weather=%s, time=%s, timeMultiplier=%s)',
          lap, index, tostring(ev.weather), tostring(ev.time), tostring(ev.timeMultiplier)))
      end
    end
  end

  function self:update(dt)
    if controlWeather then
      if weather.blendT < 1 then
        weather.blendT = math.min(1, weather.blendT + dt / weather.seconds)
      end
      local k = math.smoothstep(weather.blendT)
      if weather.blendT >= 1 then
        weather.curType, weather.curRain = weather.targetType, weather.targetRain
      end
      local rain = math.lerp(weather.curRain, weather.targetRain, k)
      -- Wetness follows rain fairly quickly, puddles build up and dry out slowly
      wetness = math.applyLag(wetness, rain > 0 and 1 or 0, 0.995, dt)
      water = math.applyLag(water, rain, 0.999, dt)
      conds.currentType = weather.curType
      conds.upcomingType = weather.targetType
      conds.transition = weather.blendT >= 1 and 0 or k
      conds.rainIntensity = rain
      conds.rainWetness = wetness
      conds.rainWater = water
      ac.overrideWeatherConditions(conds)
    end

    if controlTime then
      clock.time = (clock.time + dt * clock.multiplier) % DAY
      if clock.jumpT < 1 then
        clock.jumpT = math.min(1, clock.jumpT + dt / clock.seconds)
      end
      local timeOfDay = (clock.time + clock.jump * math.smoothstep(clock.jumpT)) % DAY
      if clock.jumpT >= 1 and clock.jump ~= 0 then
        clock.time, clock.jump = timeOfDay, 0
      end
      ac.overrideSimTimestamp(clock.dayBase + timeOfDay)
    end
  end

  return self
end

return Effects
