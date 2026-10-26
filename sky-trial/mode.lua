--[[
  SkyTrial: hotlap where conditions roll at the line every N laps. Weather, time of day and
  sun heading are each randomized within ranges from settings.ini and blended in smoothly.
]]

local cfg = ac.INIConfig.scriptSettings():mapSection('SETTINGS', {
  CHANGE_EVERY_LAPS = 1,
  BLEND_SECONDS = 8,
  RANDOMIZE_AT_START = false,
  AVOID_REPEAT = true,
  SHOW_BANNER = true,
  CHANGE_WEATHER = true,
  W_CLEAR = true,
  W_FEW_CLOUDS = true,
  W_SCATTERED = true,
  W_BROKEN = true,
  W_OVERCAST = true,
  W_FOG = false,
  W_MIST = true,
  W_HAZE = true,
  W_DRIZZLE = false,
  W_LIGHT_RAIN = false,
  W_RAIN = false,
  W_HEAVY_RAIN = false,
  W_THUNDERSTORM = false,
  W_LIGHT_SNOW = false,
  W_SNOW = false,
  CHANGE_TIME = true,
  TIME_FROM = 7,
  TIME_TO = 19,
  TIME_FLOW = false,
  CHANGE_SUN = true,
  SUN_FROM = 0,
  SUN_TO = 360,
})

-- Settings key, weather type, rain intensity, banner name
local weatherOptions = {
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

local weatherPool = {}
local weatherNames = {}
for _, v in ipairs(weatherOptions) do
  weatherNames[v[2]] = v[4]
  if cfg[v[1]] then
    table.insert(weatherPool, { type = v[2], rain = v[3] })
  end
end
if #weatherPool == 0 then
  table.insert(weatherPool, { type = ac.WeatherType.Clear, rain = 0 })
end

local function rainOf(weatherType)
  for _, v in ipairs(weatherOptions) do
    if v[2] == weatherType then return v[3] end
  end
  return 0
end

local daySeconds = 24 * 60 * 60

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

-- Initial state
math.randomseed(os.time())

local sim = ac.getSim()
local conds = ac.ConditionsSet()
ac.getConditionsSetTo(conds)

local dayBase = sim.timestamp - sim.timeTotalSeconds
local baseCoords = ac.getTrackCoordinatesDeg()
local wetness, water = conds.rainWetness, conds.rainWater

local cur = {
  weather = conds.currentType,
  rain = rainOf(conds.currentType),
  time = sim.timeTotalSeconds,
  sun = 0,
}
local target = table.clone(cur, false)
local blendT = 1
local flowOffset = 0
local lastSunApplied = nil
local bannerTime = -1
local bannerText = ''
local lapsDone = 0

if cfg.CHANGE_TIME then
  ac.setWeatherTimeMultiplier(cfg.TIME_FLOW and sim.timeMultiplier or 0)
end

local function currentTime(k)
  return (cur.time + wrapDelta(cur.time, target.time, daySeconds) * k + flowOffset) % daySeconds
end

local function currentSun(k)
  return (cur.sun + wrapDelta(cur.sun, target.sun, 360) * k) % 360
end

local function rollNext(instant)
  -- Freeze wherever the previous blend got to, so a new roll mid-blend doesn’t jump
  local k = math.smoothstep(blendT)
  cur.time = currentTime(k)
  cur.sun = currentSun(k)
  cur.rain = math.lerp(cur.rain, target.rain, k)
  cur.weather = k < 0.5 and cur.weather or target.weather
  flowOffset = 0

  if cfg.CHANGE_WEATHER then
    local candidates = weatherPool
    if cfg.AVOID_REPEAT and #weatherPool > 1 then
      candidates = table.filter(weatherPool, function (w) return w.type ~= cur.weather end)
    end
    local pick = candidates[math.random(#candidates)]
    target.weather, target.rain = pick.type, pick.rain
  else
    target.weather, target.rain = cur.weather, cur.rain
  end

  target.time = cfg.CHANGE_TIME and randomInRange(cfg.TIME_FROM * 3600, cfg.TIME_TO * 3600, daySeconds) or cur.time
  target.sun = cfg.CHANGE_SUN and randomInRange(cfg.SUN_FROM, cfg.SUN_TO, 360) or cur.sun

  blendT = (instant or cfg.BLEND_SECONDS <= 0) and 1 or 0

  local parts = {}
  if cfg.CHANGE_WEATHER then table.insert(parts, weatherNames[target.weather] or 'Unknown') end
  if cfg.CHANGE_TIME then
    local t = math.floor(target.time / 60)
    table.insert(parts, string.format('%02d:%02d', math.floor(t / 60) % 24, t % 60))
  end
  if cfg.CHANGE_SUN then table.insert(parts, string.format('Sun %d°', math.round(target.sun))) end
  bannerText = (lapsDone > 0 and 'LAP '..lapsDone..' → ' or '')..table.concat(parts, ' · ')
  bannerTime = os.preciseClock()
end

ac.onLapCompleted(0, function (_, _, _, _, lapsCount)
  lapsDone = lapsCount
  if lapsCount % math.max(1, cfg.CHANGE_EVERY_LAPS) == 0 then
    rollNext(false)
  end
end)

if cfg.RANDOMIZE_AT_START then
  rollNext(true)
  wetness, water = target.rain, target.rain
end

function script.update(dt)
  if blendT < 1 then
    blendT = math.min(1, blendT + dt / cfg.BLEND_SECONDS)
  end
  local k = math.smoothstep(blendT)

  if cfg.CHANGE_WEATHER then
    if blendT >= 1 then
      cur.weather, cur.rain = target.weather, target.rain
    end
    local rain = math.lerp(cur.rain, target.rain, k)
    -- Wetness follows rain fairly quickly, puddles build up and dry out slowly
    wetness = math.applyLag(wetness, rain > 0 and 1 or 0, 0.995, dt)
    water = math.applyLag(water, rain, 0.999, dt)
    conds.currentType = cur.weather
    conds.upcomingType = target.weather
    conds.transition = blendT >= 1 and 0 or k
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

function script.drawUI()
  if not cfg.SHOW_BANNER or bannerTime < 0 then return end
  local age = os.preciseClock() - bannerTime
  if age > 5 then return end

  local alpha = math.saturate(age * 4) * math.saturate((5 - age) * 2)
  local uiState = ac.getUI()
  ui.pushStyleVarAlpha(alpha)
  ui.beginTransparentWindow('skyTrialBanner', vec2(uiState.windowSize.x * 0.5 - 300, 80), vec2(600, 60))
  ui.beginOutline()
  ui.pushFont(ui.Font.Title)
  ui.textAligned(bannerText, ui.Alignment.Center, vec2(600, 60))
  ui.popFont()
  ui.endOutline(rgbm(0, 0, 0, 0.3))
  ui.endTransparentWindow()
  ui.popStyleVar()
end
