--[[
  Track presets the start menu (startmenu.lua) picks from: every JSON file in the track's
  extension/time-rally/ folder, in filename order (so "01-...", "02-..." set the order), after
  the built-in Custom preset (generated checkpoints, session conditions, every option free).

  A preset file uses the per-track config schema read by checkpoints.lua, speedbonuses.lua,
  targets.lua and effects.lua, plus:
    name                  shown on its tile (defaults to the file name)
    thumbnail             image file next to the JSON (defaults to <file>.png, then <file>.jpg)
    layouts               layout folders the preset shows on, e.g. ["a", "a_rev"] (default: all)
    infinite, laps,       lock the start menu's Mode, Laps and Difficulty rows to these
    difficultyMultiplier  values (laps also locks Mode to Standard); options a preset leaves
                          out stay the player's choice
]]

local Presets = {}

-- Fallback tile colours (top, bottom) for presets without a thumbnail, by start time of day
-- and weather.
local TINTS = {
  custom = { rgbm(0.2, 0.22, 0.26, 0.95), rgbm(0.07, 0.08, 0.1, 0.95) },
  dawn = { rgbm(0.93, 0.62, 0.36, 0.95), rgbm(0.32, 0.22, 0.3, 0.95) },
  day = { rgbm(0.42, 0.66, 0.92, 0.95), rgbm(0.14, 0.27, 0.44, 0.95) },
  dusk = { rgbm(0.95, 0.45, 0.24, 0.95), rgbm(0.3, 0.12, 0.2, 0.95) },
  night = { rgbm(0.14, 0.18, 0.36, 0.95), rgbm(0.03, 0.04, 0.1, 0.95) },
  wet = { rgbm(0.4, 0.45, 0.52, 0.95), rgbm(0.12, 0.14, 0.18, 0.95) },
  fog = { rgbm(0.62, 0.65, 0.7, 0.95), rgbm(0.24, 0.26, 0.3, 0.95) },
}
local WET = { Drizzle = true, LightRain = true, Rain = true, HeavyRain = true, Thunderstorm = true,
  LightSnow = true, Snow = true, OvercastClouds = true }
local FOGGY = { Fog = true, Mist = true, Haze = true }

local function parse(path)
  -- A present-but-broken file (e.g. a missing comma) must not be skipped silently.
  local ok, result = pcall(function() return JSON.parse(io.load(path) or '') end)
  if not ok or type(result) ~= 'table' then
    ac.warn('Time Rally: ' .. path .. ' could not be parsed (check JSON syntax), preset skipped')
    return nil
  end
  return result
end

local function findThumb(dir, id, config)
  local candidates = type(config.thumbnail) == 'string' and { config.thumbnail } or { id .. '.png', id .. '.jpg' }
  for _, name in ipairs(candidates) do
    local path = dir .. '/' .. name
    if io.fileExists(path) then return path end
  end
  return nil
end

-- Returns { { id, name, config, thumb }, ... }, Custom first. Custom has no config.
function Presets.load()
  local list = { { id = 'custom', name = 'Custom' } }
  local trackId = ac.getTrackID()
  if not trackId then return list end
  local dir = ac.getFolder(ac.FolderID.ContentTracks) .. '/' .. trackId .. '/extension/time-rally'
  if not io.dirExists(dir) then return list end

  local layout = ac.getTrackLayout() or ''
  local files = io.scanDir(dir, '*.json') or {}
  table.sort(files, function (a, b) return a:lower() < b:lower() end)
  for _, file in ipairs(files) do
    local config = parse(dir .. '/' .. file)
    if config and type(config.layouts) == 'table' and not table.contains(config.layouts, layout) then
      config = nil
    end
    if config then
      local id = file:gsub('%.[jJ][sS][oO][nN]$', '')
      list[#list + 1] = {
        id = id,
        name = type(config.name) == 'string' and config.name or id,
        config = config,
        thumb = findThumb(dir, id, config),
      }
    end
  end
  ac.log(string.format('Time Rally: %d track preset(s) in %s', #list - 1, dir))
  return list
end

-- Which start menu rows a preset locks to its own values.
function Presets.locks(preset)
  local c = preset and preset.config
  return {
    -- A set number of laps is a Standard run: no Infinite.
    mode = c ~= nil and (c.infinite ~= nil or c.laps ~= nil),
    laps = c ~= nil and c.laps ~= nil,
    difficulty = c ~= nil and c.difficultyMultiplier ~= nil,
  }
end

-- Fallback tile gradient (top, bottom) for a preset without a thumbnail.
function Presets.tint(preset)
  local config = preset and preset.config
  local st = config and config.start or {}
  local key = 'day'
  if not config then
    key = 'custom'
  elseif WET[st.weather] then
    key = 'wet'
  elseif FOGGY[st.weather] then
    key = 'fog'
  elseif type(st.time) == 'string' then
    local h = tonumber(st.time:match('^(%d+)'))
    if h then
      if h < 5 or h >= 21 then key = 'night'
      elseif h < 9 then key = 'dawn'
      elseif h >= 17 then key = 'dusk' end
    end
  end
  return TINTS[key][1], TINTS[key][2]
end

return Presets
