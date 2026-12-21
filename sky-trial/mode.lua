--[[
  SkyTrial: hotlap where conditions roll at the line every N laps. Weather, time of day and
  sun heading are each randomized within ranges and blended in smoothly (conditions.lua). The
  ranges come from settings.ini and can be changed in a start menu before driving
  (startmenu.lua); each change is announced by the weather pill (pill.lua).
]]

local Conditions = require('conditions')
local Pill = require('pill')
local StartMenu = require('startmenu')

local cfg = ac.INIConfig.scriptSettings():mapSection('SETTINGS', {
  START_MENU = true,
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
  TIME_MODE = 'RANDOM',
  TIME_STEP = 1,
  TIME_SPREAD = 2,
  TIME_FLOW = false,
  CHANGE_SUN = true,
  SUN_FROM = 0,
  SUN_TO = 360,
})

local TIME_MODES = { RANDOM = 'random', PROGRESSIVE = 'progressive', SIMILAR = 'similar' }

-- What the start menu changes, from settings.ini.
local function defaults()
  local weathers = {}
  for _, v in ipairs(Conditions.WEATHER) do
    weathers[v[1]] = cfg[v[1]] == true
  end
  return {
    weathers = weathers,
    timeFrom = cfg.TIME_FROM,
    timeTo = cfg.TIME_TO,
    timeMode = TIME_MODES[tostring(cfg.TIME_MODE):upper()] or 'random',
    timeStep = cfg.TIME_STEP,
    timeSpread = cfg.TIME_SPREAD,
    blend = cfg.BLEND_SECONDS,
    every = math.max(1, math.floor(cfg.CHANGE_EVERY_LAPS)),
  }
end

-- The live options: settings.ini, then whatever was last picked in the start menu.
local opts = defaults()
local stored = ac.storage('menu', '')
if cfg.START_MENU and stored:get() ~= '' then
  local ok, saved = pcall(JSON.parse, stored:get())
  if ok and type(saved) == 'table' then
    for k, v in pairs(saved) do
      if opts[k] ~= nil and type(v) == type(opts[k]) then opts[k] = v end
    end
  end
end

local function saveOpts()
  stored:set(JSON.stringify(opts))
end

math.randomseed(os.time())

local car = ac.getCar(0)
local conditions = Conditions.new(cfg, opts)
local weatherNames = {}
for _, v in ipairs(Conditions.WEATHER) do weatherNames[v[2]] = v[4] end
local pill = Pill.new(weatherNames)
local startMenu = StartMenu.new()
local lapsDone = 0

local function roll(instant)
  conditions:roll(instant)
  pill:show({
    lap = lapsDone,
    weather = conditions.target.weather,
    showWeather = cfg.CHANGE_WEATHER,
    showTime = cfg.CHANGE_TIME,
    showSun = cfg.CHANGE_SUN or cfg.CHANGE_TIME,
  })
end

ac.onLapCompleted(0, function (_, _, _, _, lapsCount)
  lapsDone = lapsCount
  if lapsCount % math.max(1, opts.every) == 0 then
    roll(false)
  end
end)

-- Start menu: the car is held on the brakes until it closes. Paddles shift gears while
-- browsing, so the gear the car stood in is put back afterwards.
local menuOpen = cfg.START_MENU
local menuHook = nil
local menuGear = nil

if cfg.RANDOMIZE_AT_START and not menuOpen then
  roll(true)
end

local function openMenu()
  menuGear = car and car.gear
  startMenu:show(opts, cfg, saveOpts, function ()
    local fresh = defaults()
    for k, v in pairs(fresh) do opts[k] = v end
  end)
  menuHook = ui.onExclusiveHUD(function (mode)
    if mode ~= 'game' or startMenu.done then return end
    startMenu:draw(ac.getTrackName())
    return true
  end, true)
end

local function updateMenu()
  physics.forceUserBrakesFor(0.25, 1)
  if not menuHook then openMenu() end
  if not startMenu.done then return end
  menuHook()
  menuHook = nil
  menuOpen = false
  saveOpts()
  if menuGear and car.gear ~= menuGear then physics.engageGear(0, menuGear) end
  if cfg.RANDOMIZE_AT_START then roll(true) end
end

-- Direction towards the sun as a compass bearing (0 north, 90 east) and whether it's below
-- the horizon. AC's world has +X east and -Z north.
local function sunInfo()
  local dir = ac.getSunDirection and ac.getSunDirection()
  if not dir then return nil, false end
  local azimuth = math.deg(math.atan2(dir.x, -dir.z)) % 360
  return azimuth, dir.y < 0
end

function script.update(dt)
  if menuOpen then updateMenu() end
  conditions:update(dt)
end

function script.drawUI()
  if menuOpen or not cfg.SHOW_BANNER or not pill:visible() then return end
  local azimuth, night = sunInfo()
  pill:draw({
    time = conditions:time(),
    azimuth = azimuth,
    night = night,
    blendT = conditions.blendT,
  })
end

ui.addSettings({ icon = ui.Icons.Settings, name = 'SkyTrial', size = { automatic = true } }, function()
  ui.text('Start menu confirm button (e.g. a wheel button):')
  StartMenu.confirmButton:control(vec2(240, 0))
end)
