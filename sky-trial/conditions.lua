--[[
  Rolls and blends SkyTrial's conditions: weather, time of day and sun heading. Each roll
  picks a target within the ranges in `opts` (settings.ini, overridden by the start menu) and
  update() blends towards it over opts.blend seconds.

  Time of day rolls one of three ways (opts.timeMode):
  - 'random': anywhere in the hour range;
  - 'progressive': opts.timeStep hours later, blending forward, and back to the start of the
    range once past its end;
  - 'similar': within opts.timeSpread hours of the current time, kept inside the range.
]]

local Conditions = {}

-- Settings key, weather type, rain intensity, name
Conditions.WEATHER = {
  { 'W_CLEAR', ac.WeatherType.Clear, 0, 'Clear' },
  { 'W_FEW_CLOUDS', ac.WeatherType.FewClouds, 0, 'Few Clouds' },
  { 'W_SCATTERED', ac.WeatherType.ScatteredClouds, 0, 'Scattered Clouds' },
  { 'W_BROKEN', ac.WeatherType.BrokenClouds, 0, 'Broken Clouds' },
  { 'W_OVERCAST', ac.WeatherType.OvercastClouds, 0, 'Overcast' },
  { 'W_FOG', ac.WeatherType.Fog, 0, 'Fog' },
  { 'W_MIST', ac.WeatherType.Mist, 0, 'Mist' },
  { 'W_HAZE', ac.WeatherType.Haze, 0, 'Haze' },
  { 'W_DRIZZLE', ac.WeatherType.Drizzle, 0.1, 'Drizzle' },
  { 'W_LIGHT_RAIN', ac.WeatherType.LightRain, 0.2, 'Light Rain' },
  { 'W_RAIN', ac.WeatherType.Rain, 0.4, 'Rain' },
  { 'W_HEAVY_RAIN', ac.WeatherType.HeavyRain, 0.6, 'Heavy Rain' },
  { 'W_THUNDERSTORM', ac.WeatherType.Thunderstorm, 0.55, 'Thunderstorm' },
  { 'W_LIGHT_SNOW', ac.WeatherType.LightSnow, 0, 'Light Snow' },
  { 'W_SNOW', ac.WeatherType.Snow, 0, 'Snow' },
}

local DAY = 24 * 60 * 60

local function rainOf(weatherType)
  for _, v in ipairs(Conditions.WEATHER) do
    if v[2] == weatherType then return v[3] end
  end
  return 0
end

-- Signed shortest difference on a circle of given size
local function wrapDelta(from, to, size)
  local d = (to - from) % size
  return d > size / 2 and d - size or d
end

local function randomInRange(from, to, size)
  if from <= to then
    return math.lerp(from, to, math.random())
  end
  -- Wrapping range, e.g. 20:00 to 05:00
  return (from + math.random() * (to + size - from)) % size
end

-- Length of an hour range in seconds, and whether a time is inside it (wrapping past midnight
-- when from > to).
local function rangeLength(from, to)
  return from <= to and to - from or to + DAY - from
end

local function inRange(t, from, to)
  if from <= to then return t >= from and t <= to end
  return t >= from or t <= to
end

-- Next time of day in seconds, from the current one.
function Conditions.nextTime(cur, opts)
  local from, to = opts.timeFrom * 3600, opts.timeTo * 3600
  if opts.timeMode == 'progressive' and inRange(cur, from, to) then
    local offset = (cur - from) % DAY + opts.timeStep * 3600
    return offset > rangeLength(from, to) and from % DAY or (from + offset) % DAY
  end
  if opts.timeMode == 'similar' and inRange(cur, from, to) then
    local spread = opts.timeSpread * 3600
    for _ = 1, 20 do
      local t = (cur + (math.random() * 2 - 1) * spread) % DAY
      if inRange(t, from, to) then return t end
    end
    return cur
  end
  return randomInRange(from, to, DAY)
end

function Conditions.new(cfg, opts)
  local sim = ac.getSim()
  local conds = ac.ConditionsSet()
  ac.getConditionsSetTo(conds)

  local dayBase = sim.timestamp - sim.timeTotalSeconds
  local baseCoords = ac.getTrackCoordinatesDeg()
  local wetness, water = conds.rainWetness, conds.rainWater

  local self = {
    cur = {
      weather = conds.currentType,
      rain = rainOf(conds.currentType),
      time = sim.timeTotalSeconds,
      sun = 0,
    },
    -- 0 to 1 through the current blend; 1 when settled.
    blendT = 1,
  }
  local cur = self.cur
  local target = table.clone(cur, false)
  self.target = target
  -- Progressive rolls blend the clock forward, never the short way back.
  local forward = false
  local flowOffset = 0
  local lastSunApplied = nil

  if cfg.CHANGE_TIME then
    ac.setWeatherTimeMultiplier(cfg.TIME_FLOW and sim.timeMultiplier or 0)
  end

  local function timeDelta()
    local d = wrapDelta(cur.time, target.time, DAY)
    if forward and d < 0 then d = d + DAY end
    return d
  end

  local function currentTime(k)
    return (cur.time + timeDelta() * k + flowOffset) % DAY
  end

  local function currentSun(k)
    return (cur.sun + wrapDelta(cur.sun, target.sun, 360) * k) % 360
  end

  -- Time of day being shown right now, in seconds.
  function self:time()
    return currentTime(math.smoothstep(self.blendT))
  end

  function self:roll(instant)
    -- Freeze wherever the previous blend got to, so a new roll mid-blend doesn’t jump
    local k = math.smoothstep(self.blendT)
    cur.time = currentTime(k)
    cur.sun = currentSun(k)
    cur.rain = math.lerp(cur.rain, target.rain, k)
    cur.weather = k < 0.5 and cur.weather or target.weather
    flowOffset = 0

    if cfg.CHANGE_WEATHER then
      local pool = {}
      for _, v in ipairs(Conditions.WEATHER) do
        if opts.weathers[v[1]] then pool[#pool + 1] = { type = v[2], rain = v[3] } end
      end
      if #pool == 0 then pool[1] = { type = ac.WeatherType.Clear, rain = 0 } end
      local candidates = pool
      if cfg.AVOID_REPEAT and #pool > 1 then
        candidates = table.filter(pool, function (w) return w.type ~= cur.weather end)
      end
      local pick = candidates[math.random(#candidates)]
      target.weather, target.rain = pick.type, pick.rain
    else
      target.weather, target.rain = cur.weather, cur.rain
    end

    target.time = cfg.CHANGE_TIME and Conditions.nextTime(cur.time, opts) or cur.time
    -- A progressive step blends forward; its wrap back to the start of the range takes the
    -- short way, so a night range doesn't sweep through the day.
    forward = cfg.CHANGE_TIME and opts.timeMode == 'progressive'
      and (target.time - cur.time) % DAY <= opts.timeStep * 3600 + 1
    target.sun = cfg.CHANGE_SUN and randomInRange(cfg.SUN_FROM, cfg.SUN_TO, 360) or cur.sun

    self.blendT = (instant or opts.blend <= 0) and 1 or 0
    if instant then
      wetness, water = target.rain, target.rain
    end
  end

  function self:update(dt)
    if self.blendT < 1 then
      self.blendT = math.min(1, self.blendT + dt / math.max(0.01, opts.blend))
    end
    local k = math.smoothstep(self.blendT)

    if cfg.CHANGE_WEATHER then
      if self.blendT >= 1 then
        cur.weather, cur.rain = target.weather, target.rain
      end
      local rain = math.lerp(cur.rain, target.rain, k)
      -- Wetness follows rain fairly quickly, puddles build up and dry out slowly
      wetness = math.applyLag(wetness, rain > 0 and 1 or 0, 0.995, dt)
      water = math.applyLag(water, rain, 0.999, dt)
      conds.currentType = cur.weather
      conds.upcomingType = target.weather
      conds.transition = self.blendT >= 1 and 0 or k
      conds.rainIntensity = rain
      conds.rainWetness = wetness
      conds.rainWater = water
      ac.overrideWeatherConditions(conds)
    end

    if cfg.CHANGE_TIME then
      if cfg.TIME_FLOW then
        flowOffset = flowOffset + dt * sim.timeMultiplier
      end
      ac.overrideSimTimestamp(dayBase + currentTime(k))
    end

    if cfg.CHANGE_SUN then
      local sun = currentSun(k)
      if not lastSunApplied or math.abs(wrapDelta(lastSunApplied, sun, 360)) > 0.25 then
        ac.setTrackCoordinatesDeg2(baseCoords, sun)
        lastSunApplied = sun
      end
    end
  end

  return self
end

return Conditions
