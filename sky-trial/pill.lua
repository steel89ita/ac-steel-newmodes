--[[
  The weather pill, ported from the UI mockup: after each roll it drops in from above the
  screen edge to the top centre as an icon-only circle, opens to show the conditions, holds
  while the sky blends, then closes and rises back off screen.

      ( [icon]  LAP 3  Sunny  •  14:30  •  Azimuth 56° )
               ───────── blend progress ─────────

  Everything scales with the window height: the pill is 5.6% of it tall and rests 6% down.
  Time and azimuth are live, so they settle as the sky does.
]]

local Style = require('style')
local Icons = require('icons')

local Pill = {}

local FONT_NAME = Style.FONT_TAG
local FONT_VALUE = Style.FONT_LABEL

-- Seconds: drop in, open, total on screen, leave (the last part of the total).
local IN = 0.45
local OPEN = 0.35
local HOLD = 5
local OUT = 0.5

local FILL = rgbm(0.09, 0.1, 0.12, 0.78)
local EDGE = rgbm(1, 1, 1, 0.16)
local BAR_TRACK = rgbm(1, 1, 1, 0.12)
local FOCUS = Style.POSITIVE_LABEL

local withAlpha = Style.withAlpha

-- Friendlier names than the settings ones; two entries are day / night.
local NAMES = {
  [ac.WeatherType.Clear] = { 'Sunny', 'Clear' },
  [ac.WeatherType.FewClouds] = { 'Mostly Sunny', 'Mostly Clear' },
  [ac.WeatherType.ScatteredClouds] = { 'Partly Cloudy' },
  [ac.WeatherType.BrokenClouds] = { 'Cloudy' },
}

local function easeOutBack(x)
  return 1 + 2.6 * (x - 1) ^ 3 + 1.6 * (x - 1) ^ 2
end

local function ease(x)
  return 1 - (1 - x) ^ 3
end

local function formatTime(seconds)
  local m = math.floor(seconds / 60)
  return string.format('%02d:%02d', math.floor(m / 60) % 24, m % 60)
end

function Pill.new(names)
  local self = {}
  local t0 = -1
  local info = nil

  function self:visible()
    return t0 >= 0 and os.preciseClock() - t0 < HOLD
  end

  -- info: { lap (0 before the first lap), weather (type), showWeather, showTime, showSun }.
  -- While the pill is up, a new roll skips the drop and opens again from the circle.
  function self:show(newInfo)
    info = newInfo
    local now = os.preciseClock()
    t0 = self:visible() and now - IN or now
  end

  -- Weather name for the pill, by day or by night.
  local function weatherName(night)
    local n = NAMES[info.weather]
    if n then return n[night and 2 or 1] or n[1] end
    return names[info.weather] or 'Unknown'
  end

  -- The text row: { str, font, size, color, kind, slot } in order; slot is a fixed width for
  -- live values, so the pill doesn't wobble as the digits change.
  local function items(live, fs)
    local list = {}
    local function sep()
      if #list > 0 and list[#list].kind ~= 'lap' then
        list[#list + 1] = { str = '•', font = FONT_VALUE, size = fs, color = Style.DIM_TEXT }
      end
    end
    if info.lap > 0 then
      list[#list + 1] = { str = 'LAP ' .. info.lap, font = FONT_NAME, size = fs * 0.72, color = Style.TAG_TEXT, kind = 'lap' }
    end
    if info.showWeather then
      list[#list + 1] = { str = weatherName(live.night), font = FONT_NAME, size = fs, color = Style.LABEL_COLOR }
    end
    if info.showTime then
      sep()
      list[#list + 1] = { str = formatTime(live.time), font = FONT_VALUE, size = fs, color = Style.LABEL_COLOR, slot = '00:00' }
    end
    if info.showSun and live.azimuth then
      sep()
      list[#list + 1] = { str = string.format('Azimuth %d°', math.round(live.azimuth) % 360), font = FONT_VALUE, size = fs,
        color = Style.LABEL_COLOR, slot = 'Azimuth 000°' }
    end
    return list
  end

  -- live: { time (seconds of the day), azimuth (degrees, or nil), night, blendT }
  function self:draw(live)
    if not info or not self:visible() then return end
    local now = os.preciseClock()
    local age = now - t0
    local size = ui.windowSize()
    local W, H = size.x, size.y
    local h = 0.056 * H
    local topY = 0.06 * H
    local yOff = -1.6 * h
    local fs = h * 0.5
    local em = fs
    local s = H / 1080

    -- Layout of the text row, measured on every frame (cheap) with fixed slots for values.
    local list = items(live, fs)
    local gap = 0.55 * em
    local textW = 0
    for i, it in ipairs(list) do
      it.m = Style.measure(it.font, it.str, it.size)
      it.w = it.slot and math.max(it.m.x, Style.measure(it.font, it.slot, it.size).x) or it.m.x
      if it.kind == 'lap' then it.w = it.w + 0.66 * em end
      textW = textW + it.w + (i > 1 and gap or 0)
    end
    local fullW = h + textW + 1.1 * em

    local y, width, textAlpha
    if age < IN then
      y = yOff + (topY - yOff) * easeOutBack(age / IN)
      width, textAlpha = h, 0
    elseif age < IN + OPEN then
      local p = ease((age - IN) / OPEN)
      y, width, textAlpha = topY, h + (fullW - h) * p, math.max(0, 2 * p - 1)
    elseif age < HOLD - OUT then
      y, width, textAlpha = topY, fullW, 1
    else
      local p = ease((age - (HOLD - OUT)) / OUT)
      width = fullW - (fullW - h) * math.min(1, 1.6 * p)
      textAlpha = math.max(0, 1 - 3 * p)
      y = topY - (topY - yOff) * math.max(0, 1.6 * p - 0.6)
    end

    local p1 = vec2(W * 0.5 - width * 0.5, y)
    local p2 = vec2(W * 0.5 + width * 0.5, y + h)
    local r = h * 0.5

    -- Soft drop shadow: a few widening, fading rects under the pill.
    for i, a in ipairs({ 0.14, 0.08, 0.04 }) do
      local grow = i * 3 * s
      ui.drawRectFilled(p1 + vec2(-grow, 6 * s - grow), p2 + vec2(grow, 6 * s + grow), rgbm(0, 0, 0, a), r + grow)
    end
    ui.drawRectFilled(p1, p2, FILL, r)
    ui.drawRect(p1, p2, EDGE, r, nil, math.max(1, s))

    -- Icon in the left h x h cell, at 72% of it.
    Icons.draw(info.weather, vec2(p1.x + h * 0.5, y + h * 0.5), h * 0.72, 1, now, live.night)

    if textAlpha > 0 then
      ui.pushClipRect(p1, p2, true)
      local x = p1.x + h
      local cy = y + h * 0.5
      for _, it in ipairs(list) do
        if it.kind == 'lap' then
          local padX, padY = 0.33 * em, 0.06 * em
          local t1 = vec2(x, cy - it.m.y * 0.5 - padY)
          local t2 = vec2(x + it.w, cy + it.m.y * 0.5 + padY)
          ui.drawRectFilled(t1, t2, withAlpha(FOCUS, textAlpha), 0.22 * em)
          Style.drawPlain(it.font, it.str, it.size, vec2(x + padX, cy - it.m.y * 0.5), it.color, textAlpha)
        else
          Style.drawPlain(it.font, it.str, it.size, vec2(x, cy - it.m.y * 0.5), it.color, textAlpha)
        end
        x = x + it.w + gap
      end
      ui.popClipRect()
    end

    -- Blend progress along the bottom, inset 14% each side.
    local inset = width * 0.14
    local b1 = vec2(p1.x + inset, p2.y - 0.087 * h - 0.058 * h)
    local b2 = vec2(p2.x - inset, p2.y - 0.087 * h)
    ui.drawRectFilled(b1, b2, BAR_TRACK, 0.058 * h)
    local k = math.saturateN(live.blendT)
    if k > 0 then
      local fillEnd = vec2(math.lerp(b1.x, b2.x, k), b2.y)
      local white, blue = rgbm(1, 1, 1, 1), FOCUS
      ui.drawRectFilledMultiColor(b1, fillEnd, white, blue, blue, white)
    end
  end

  return self
end

return Pill
