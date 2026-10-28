--[[
  Vector weather icons for the pill (pill.lua) and the start menu's weather chips
  (startmenu.lua), drawn from circles, lines and triangles on a 48x48 design grid, the same
  shapes as the UI mockup. The 15 weather types map onto 11 glyphs; each animates gently with
  the clock t: sun rays turn, clouds and fog drift, rain and snow fall.
]]

local Style = require('style')

local Icons = {}

local hex = Style.hex
local SUN = hex('#ffd34d')
local MOON = hex('#e8ecff')
local BOLT = hex('#ffd34d')

-- Weather type to glyph kind.
local KIND = {
  [ac.WeatherType.Clear] = 'sun',
  [ac.WeatherType.FewClouds] = 'suncloud',
  [ac.WeatherType.ScatteredClouds] = 'suncloud',
  [ac.WeatherType.BrokenClouds] = 'cloud',
  [ac.WeatherType.OvercastClouds] = 'clouds',
  [ac.WeatherType.Fog] = 'fog',
  [ac.WeatherType.Mist] = 'fog',
  [ac.WeatherType.Haze] = 'haze',
  [ac.WeatherType.Drizzle] = 'drizzle',
  [ac.WeatherType.LightRain] = 'rain',
  [ac.WeatherType.Rain] = 'rain',
  [ac.WeatherType.HeavyRain] = 'heavy',
  [ac.WeatherType.Thunderstorm] = 'storm',
  [ac.WeatherType.LightSnow] = 'snow',
  [ac.WeatherType.Snow] = 'snow',
}

-- Drops per glyph: count, length, colour, cloud colour.
local RAIN = {
  drizzle = { 3, 4, hex('#8cc7ff'), hex('#d9dee7') },
  rain = { 4, 7, hex('#8cc7ff'), hex('#c9cfda') },
  heavy = { 5, 9, hex('#6fb4ff'), hex('#8f98a8') },
}

function Icons.kind(weatherType)
  return KIND[weatherType] or 'cloud'
end

-- Draws weather type's icon centred on c, size px across (the 48 grid scaled to it).
function Icons.draw(weatherType, c, size, alpha, t, night)
  local k = size / 48
  local o = c - vec2(24, 24) * k
  local function P(x, y) return o + vec2(x, y) * k end
  local function col(color, a) return rgbm(color.r, color.g, color.b, color.mult * alpha * (a or 1)) end
  local kind = Icons.kind(weatherType)
  local drift = math.sin(t * math.pi * 2 / 3.5) * 1

  local function sun(cx, cy, r)
    ui.drawCircleFilled(P(cx, cy), r * k, col(SUN), 24)
    local spin = t * math.pi * 2 / 12
    for i = 0, 7 do
      local a = spin + i * math.pi / 4
      local d = vec2(math.cos(a), math.sin(a))
      ui.drawLine(P(cx + d.x * (r + 3), cy + d.y * (r + 3)), P(cx + d.x * (r + 7), cy + d.y * (r + 7)), col(SUN), 2.4 * k)
    end
  end

  -- Crescent, horns to the right: between the left half of the circle and a half ellipse
  -- 0.35 r wide, filled in thin quads (it isn't convex, so no single path fill).
  local function moon(cx, cy, r)
    local steps = 12
    local function edge(i, w)
      local phi = -math.pi / 2 + math.pi * i / steps
      return P(cx + r * 0.35 - r * w * math.cos(phi), cy + r * math.sin(phi))
    end
    for i = 0, steps - 1 do
      ui.drawQuadFilled(edge(i, 1), edge(i + 1, 1), edge(i + 1, 0.35), edge(i, 0.35), col(MOON))
    end
  end

  local function light(cx, cy, r)
    if night then moon(cx, cy, r + 1) else sun(cx, cy, r) end
  end

  local function cloud(dx, dy, color)
    local x = dx + drift
    ui.drawCircleFilled(P(15 + x, 27 + dy), 7 * k, col(color), 20)
    ui.drawCircleFilled(P(23 + x, 22 + dy), 9 * k, col(color), 20)
    ui.drawCircleFilled(P(31 + x, 27 + dy), 7 * k, col(color), 20)
    ui.drawRectFilled(P(14 + x, 27 + dy), P(32 + x, 34 + dy), col(color))
  end

  -- Falling item: 10 px down with a fade in and out, a 1.1 s loop, staggered by `delay`.
  local function fall(delay)
    local f = ((t + delay) / 1.1) % 1
    local a = f < 0.3 and f / 0.3 or 1 - (f - 0.3) / 0.7
    return -4 + f * 10, a
  end

  if kind == 'sun' then
    if night then moon(24, 22, 11) else sun(24, 24, 9) end
  elseif kind == 'suncloud' then
    light(30, 15, 6)
    cloud(-3, 4, hex('#f4f6fa'))
  elseif kind == 'cloud' then
    cloud(1, -1, hex('#e6eaf1'))
  elseif kind == 'clouds' then
    cloud(5, -6, hex('#9aa3b2'))
    cloud(-3, 2, hex('#d9dee7'))
  elseif kind == 'fog' then
    for i, y in ipairs({ 16, 22, 28, 34 }) do
      local x1 = 9 + ((i - 1) % 2) * 4 + drift
      local x2 = 39 - (i % 2) * 4 + drift
      ui.drawLine(P(x1, y), P(x2, y), col(hex('#cfd5de')), 2.6 * k)
    end
  elseif kind == 'haze' then
    light(24, 17, 6)
    for _, y in ipairs({ 30, 36 }) do
      ui.drawLine(P(10 + drift, y), P(38 + drift, y), col(hex('#d9c79c')), 2.6 * k)
    end
  elseif RAIN[kind] then
    local r = RAIN[kind]
    cloud(1, -4, r[4])
    for i = 0, r[1] - 1 do
      local dy, a = fall(i * 0.27)
      ui.drawLine(P(16 + i * 6, 36 + dy), P(14 + i * 6, 36 + r[2] + dy), col(r[3], a), 2.2 * k)
    end
  elseif kind == 'storm' then
    cloud(1, -4, hex('#7d8696'))
    -- Bolt: two triangles, as the mockup's zig-zag path.
    ui.drawTriangleFilled(P(25, 30), P(20, 39), P(27, 37), col(BOLT))
    ui.drawTriangleFilled(P(24, 36), P(29, 36), P(21, 47), col(BOLT))
  elseif kind == 'snow' then
    cloud(1, -4, hex('#e6eaf1'))
    for i, x in ipairs({ 16, 24, 32 }) do
      local dy, a = fall((i - 1) * 0.4)
      ui.drawCircleFilled(P(x, 39 + dy), 2 * k, rgbm(1, 1, 1, alpha * a), 12)
    end
  end
end

return Icons
