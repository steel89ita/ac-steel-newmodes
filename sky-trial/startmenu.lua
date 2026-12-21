--[[
  Pre-session start menu, drawn over the live scene while the car is held, laid out as the UI
  mockup:

                           SkyTrial
                         <track name>
       ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
       7 weathers  ·  07:00–19:00  ·  Progressive +1 h  ·  8 s blend
          Weather   [☀][⛅][⛅][☁][☁][≡][≡]
                    [≡][☂][☂][☂][☂][⚡][❄]
                    [❄]
                    [All dry] [All] [Reset to settings.ini]
            Hours   [====|========|====]  07:00–19:00
      Time change   [ Random | Progressive | Similar ]
                    Moves forward by the step each change, ...
             Step   [======o-----------]  +1 h          (Spread ± for Similar, hidden for Random)
      Smooth time   [====o-------------]  8 s
     Change every   [-]     Every lap      [+]

                      [  Start SkyTrial  ]

  Rows for things settings.ini doesn't change (CHANGE_WEATHER, CHANGE_TIME off) are left out.
  Every change lands in `opts` right away and calls onChange. One focus cursor goes over the
  rows, driven by any device, as in Time Rally's start menu (same input code):
  - mouse: hover to focus, click to use, drag the sliders;
  - keyboard: arrows, Enter/Space;
  - gamepad: D-pad, A;
  - wheel (whatever is bound in AC): gear down/up to move, a steering flick to change, the
    throttle to confirm, the POV hat like a D-pad, plus the bindable "Menu Confirm" button.
  On the weather row left/right walk the chips and buttons and confirm toggles; on Hours
  confirm swaps the handle that left/right move.
]]

local Style = require('style')
local Icons = require('icons')
local Conditions = require('conditions')

local StartMenu = {}

local FONT_NUM = Style.FONT_NUM
local FONT_TAG = Style.FONT_TAG
local FONT_LABEL = Style.FONT_LABEL

local withAlpha = Style.withAlpha
local drawText = Style.drawText
local drawRight = Style.drawRight
local drawCentered = Style.drawCentered

local FADE_IN = 0.3
-- Laid out in the mockup's pixels, then scaled from 1080p.
local UI_SCALE = 1.1
local STEER_PRESS = 0.35
local STEER_RELEASE = 0.15

local FOCUS_COLOR = Style.POSITIVE_LABEL
local SELECTED_FILL = rgbm(0.92, 0.94, 0.97, 0.95)

local CONTENT_W = 900
local LABEL_W = 150
local LABEL_GAP = 18
local ROW_GAP = 14
local BOX_H = 54
local CHIP_MIN = 96
local CHIP_GAP = 8
local CHIP_H = 62

local HOURS_STEP = 0.25
local STEP_MIN, STEP_MAX, STEP_STEP = 0.25, 6, 0.25
local BLEND_MAX = 30
local EVERY_MAX = 10

local MODES = { 'random', 'progressive', 'similar' }
local MODE_LABELS = { random = 'Random', progressive = 'Progressive', similar = 'Similar' }
local MODE_DESC = {
  random = 'Any time in the range, every change.',
  progressive = 'Moves forward by the step each change, wraps back to the start of the range.',
  similar = 'Random, but within ± spread of the current time and inside the range.',
}

local CHIP_NAMES = {
  W_CLEAR = 'Clear', W_FEW_CLOUDS = 'Few Clouds', W_SCATTERED = 'Scattered', W_BROKEN = 'Broken',
  W_OVERCAST = 'Overcast', W_FOG = 'Fog', W_MIST = 'Mist', W_HAZE = 'Haze', W_DRIZZLE = 'Drizzle',
  W_LIGHT_RAIN = 'Light Rain', W_RAIN = 'Rain', W_HEAVY_RAIN = 'Heavy Rain', W_THUNDERSTORM = 'Thunderstorm',
  W_LIGHT_SNOW = 'Light Snow', W_SNOW = 'Snow',
}
local DRY = { W_CLEAR = true, W_FEW_CLOUDS = true, W_SCATTERED = true, W_BROKEN = true, W_OVERCAST = true,
  W_FOG = true, W_MIST = true, W_HAZE = true }
-- After the 15 chips, the weather row's buttons.
local QUICK = { { 'dry', 'All dry' }, { 'all', 'All' }, { 'reset', 'Reset to settings.ini' } }

-- Day/night colours along the Hours bar, as the mockup's gradient (hour, colour).
local HOUR_STOPS = {
  { 0, Style.hex('#121b33') }, { 4.8, Style.hex('#1c2547') }, { 6.5, Style.hex('#f2a65a') },
  { 9.6, Style.hex('#9fd0ff') }, { 12, Style.hex('#c9e6ff') }, { 14.9, Style.hex('#9fd0ff') },
  { 18.5, Style.hex('#f28a4a') }, { 20.2, Style.hex('#1c2547') }, { 24, Style.hex('#121b33') },
}

local confirmButton = ac.ControlButton('sky-trial/Menu Confirm')
StartMenu.confirmButton = confirmButton

local function snap(value, step, min, max)
  return math.clamp(math.floor(value / step + 0.5) * step, min, max)
end

local function formatHour(h)
  local m = math.round(h * 60)
  return string.format('%02d:%02d', math.floor(m / 60) % 24, m % 60)
end

local function formatHours(v)
  return (v % 1 == 0 and string.format('%d', v) or string.format('%g', v)) .. ' h'
end

function StartMenu.new()
  local self = {
    active = false,
    done = false,
  }

  local opts, cfg, onChange, onReset
  local focus = 'start'
  local cell = 1 -- focused chip or button on the weather row
  local handle = 1 -- Hours handle that left/right move: 1 from, 2 to
  local startClock
  local held = {}
  local steerDir
  local hits = {}
  local confirmQueued = false
  local dragging = nil

  confirmButton:onPressed(function ()
    if self.active and not self.done then confirmQueued = true end
  end)

  -- opts: the live options (conditions.lua); config: settings.ini, for which rows to show;
  -- changed(key) runs after every change; reset() puts opts back to settings.ini.
  function self:show(liveOpts, config, changed, reset)
    opts, cfg, onChange, onReset = liveOpts, config, changed, reset
    focus = 'start'
    cell = 1
    handle = 1
    startClock = os.preciseClock()
    held = {}
    steerDir = nil
    confirmQueued = false
    dragging = nil
    self.active = true
    self.done = false
  end

  local function rows()
    local list = {}
    if cfg.CHANGE_WEATHER then list[#list + 1] = 'weather' end
    if cfg.CHANGE_TIME then
      list[#list + 1] = 'hours'
      list[#list + 1] = 'mode'
      if opts.timeMode ~= 'random' then list[#list + 1] = 'step' end
    end
    list[#list + 1] = 'blend'
    list[#list + 1] = 'every'
    list[#list + 1] = 'start'
    return list
  end

  local function focusIndex(list)
    for i, row in ipairs(list) do
      if row == focus then return i end
    end
    -- Step went away (Random): the focus stays on Time change, just above it.
    for i, row in ipairs(list) do
      if row == 'mode' then
        focus = row
        return i
      end
    end
    focus = list[#list]
    return #list
  end

  -- True on the frame `down` goes from released to pressed. Unknown inputs count as held, so
  -- nothing fires on the first frame.
  local function edge(name, down)
    local was = held[name]
    if was == nil then was = true end
    held[name] = down
    return down and not was
  end

  local function readPov()
    local up, down, left, right = false, false, false, false
    for j = 0, ac.getJoystickCount() - 1 do
      local v = ac.getJoystickDpadValue(j, 0)
      if v and v >= 0 then
        if v >= 31500 or v < 4500 then up = true
        elseif v < 13500 then right = true
        elseif v < 22500 then down = true
        else left = true end
      end
    end
    return up, down, left, right
  end

  -- Steering flick, one step per deflection.
  local function readSteer()
    local v = ac.getControllerSteerValue()
    if steerDir == nil or steerDir ~= 0 then
      if math.abs(v) < STEER_RELEASE then steerDir = 0 end
      return 0
    end
    if v > STEER_PRESS then steerDir = 1 elseif v < -STEER_PRESS then steerDir = -1 end
    return steerDir
  end

  local function readNav()
    local key = ui.keyboardButtonDown
    local pad = function (b) return ac.isGamepadButtonPressed(0, b) end
    local B = ac.GamepadButton
    local K = ui.KeyIndex

    local nav = {
      up = ui.keyboardButtonPressed(K.Up, true) or edge('padUp', pad(B.DPadUp)),
      down = ui.keyboardButtonPressed(K.Down, true) or edge('padDown', pad(B.DPadDown)),
      left = ui.keyboardButtonPressed(K.Left, true) or edge('padLeft', pad(B.DPadLeft)),
      right = ui.keyboardButtonPressed(K.Right, true) or edge('padRight', pad(B.DPadRight)),
      confirm = ui.keyboardButtonPressed(K.Return, false) or ui.keyboardButtonPressed(K.Space, false)
        or edge('padA', pad(B.A)) or confirmQueued,
    }
    confirmQueued = false
    local direct = key(K.Up) or key(K.Down) or key(K.Left) or key(K.Right) or key(K.Return) or key(K.Space)
      or pad(B.DPadUp) or pad(B.DPadDown) or pad(B.DPadLeft) or pad(B.DPadRight)
      or pad(B.A) or pad(B.B) or pad(B.X) or pad(B.Y)

    local povUp, povDown, povLeft, povRight = readPov()
    local wheel = {
      up = edge('gearDown', ac.isControllerGearDownPressed()) or edge('povUp', povUp),
      down = edge('gearUp', ac.isControllerGearUpPressed()) or edge('povDown', povDown),
      left = edge('povLeft', povLeft),
      right = edge('povRight', povRight),
      confirm = edge('gas', ac.isControllerGasPressed()),
    }
    local steer = readSteer()
    if not direct then
      nav.up = nav.up or wheel.up
      nav.down = nav.down or wheel.down
      nav.left = nav.left or wheel.left or steer < 0
      nav.right = nav.right or wheel.right or steer > 0
      nav.confirm = nav.confirm or wheel.confirm
    end
    return nav
  end

  local function change(key)
    if onChange then onChange(key) end
  end

  local function setValue(key, value)
    if math.abs(value - opts[key]) > 1e-6 then
      opts[key] = value
      change(key)
    end
  end

  local function stepKey()
    return opts.timeMode == 'similar' and 'timeSpread' or 'timeStep'
  end

  local function countWeathers()
    local n = 0
    for _, v in ipairs(Conditions.WEATHER) do
      if opts.weathers[v[1]] then n = n + 1 end
    end
    return n
  end

  -- A chip (1..15) toggles, never turning off the last one; past them, the quick buttons.
  local function useCell(index)
    local w = Conditions.WEATHER[index]
    if w then
      local on = not opts.weathers[w[1]]
      if not on and countWeathers() <= 1 then return end
      opts.weathers[w[1]] = on
      change('weathers')
      return
    end
    local quick = QUICK[index - #Conditions.WEATHER]
    if not quick then return end
    if quick[1] == 'reset' then
      if onReset then onReset() end
      change('reset')
    else
      for _, v in ipairs(Conditions.WEATHER) do
        opts.weathers[v[1]] = quick[1] == 'all' or DRY[v[1]] == true
      end
      change('weathers')
    end
  end

  local function setHour(which, value)
    value = snap(value, HOURS_STEP, 0, 24)
    setValue(which == 1 and 'timeFrom' or 'timeTo', value)
  end

  local function sliderT(hit, x)
    return math.saturateN((x - hit.p1.x) / math.max(1, hit.p2.x - hit.p1.x))
  end

  -- Mouse over a slider: Hours moves the handle being dragged, the others set their value.
  local function dragTo(hit, x)
    local t = sliderT(hit, x)
    if hit.row == 'hours' then
      setHour(hit.handle, t * 24)
    elseif hit.row == 'step' then
      setValue(stepKey(), snap(math.lerp(STEP_MIN, STEP_MAX, t), STEP_STEP, STEP_MIN, STEP_MAX))
    elseif hit.row == 'blend' then
      setValue('blend', snap(t * BLEND_MAX, 1, 0, BLEND_MAX))
    end
  end

  local function act(row, action)
    if row == 'weather' then
      local count = #Conditions.WEATHER + #QUICK
      if type(action) == 'number' then
        cell = action
        useCell(action)
      elseif action == 'left' then cell = math.max(1, cell - 1)
      elseif action == 'right' then cell = math.min(count, cell + 1)
      elseif action == 'confirm' then useCell(cell) end
    elseif row == 'hours' then
      if action == 'confirm' then handle = 3 - handle
      elseif action == 'left' or action == 'right' then
        local key = handle == 1 and 'timeFrom' or 'timeTo'
        setHour(handle, opts[key] + (action == 'left' and -HOURS_STEP or HOURS_STEP))
      end
    elseif row == 'mode' then
      local index = 1
      for i, m in ipairs(MODES) do
        if m == opts.timeMode then index = i end
      end
      if action == 'left' then index = math.max(1, index - 1)
      elseif action == 'right' then index = math.min(#MODES, index + 1)
      elseif action == 'confirm' then index = index % #MODES + 1
      elseif type(action) == 'string' and MODE_LABELS[action] then
        for i, m in ipairs(MODES) do
          if m == action then index = i end
        end
      end
      if MODES[index] ~= opts.timeMode then
        opts.timeMode = MODES[index]
        change('timeMode')
      end
    elseif row == 'step' then
      local key = stepKey()
      if action == 'left' then setValue(key, snap(opts[key] - STEP_STEP, STEP_STEP, STEP_MIN, STEP_MAX))
      elseif action == 'right' then setValue(key, snap(opts[key] + STEP_STEP, STEP_STEP, STEP_MIN, STEP_MAX)) end
    elseif row == 'blend' then
      if action == 'left' then setValue('blend', math.max(0, opts.blend - 1))
      elseif action == 'right' then setValue('blend', math.min(BLEND_MAX, opts.blend + 1)) end
    elseif row == 'every' then
      if action == 'left' then setValue('every', math.max(1, opts.every - 1))
      elseif action == 'right' or action == 'confirm' then setValue('every', math.min(EVERY_MAX, opts.every + 1)) end
    elseif row == 'start' and action == 'confirm' then
      self.done = true
    end
  end

  local function handleInput()
    local list = rows()
    local index = focusIndex(list)

    local mouseMoved = ui.mouseDelta():length() > 0
    if dragging then
      if ui.mouseDown() then
        dragTo(dragging, ui.mouseLocalPos().x)
        return
      end
      dragging = nil
    end
    for _, hit in ipairs(hits) do
      if ui.rectHovered(hit.p1, hit.p2) then
        ui.setMouseCursor(ui.MouseCursor.Hand)
        if mouseMoved then
          focus = hit.row
          if hit.row == 'weather' and type(hit.action) == 'number' then cell = hit.action end
        end
        if ui.mouseClicked() then
          focus = hit.row
          if hit.action == 'slider' then
            -- Hours: grab the handle nearest the click.
            if hit.row == 'hours' then
              local h = sliderT(hit, ui.mouseLocalPos().x) * 24
              hit.handle = math.abs(h - opts.timeFrom) <= math.abs(h - opts.timeTo) and 1 or 2
              handle = hit.handle
            end
            dragging = hit
            dragTo(hit, ui.mouseLocalPos().x)
          else
            act(hit.row, hit.action)
          end
          return
        end
      end
    end

    local nav = readNav()
    if nav.up then index = math.max(1, index - 1) end
    if nav.down then index = math.min(#list, index + 1) end
    if nav.up or nav.down then
      focus = list[index]
      return
    end
    if nav.left then act(focus, 'left') end
    if nav.right then act(focus, 'right') end
    if nav.confirm then act(focus, 'confirm') end
  end

  local function addHit(row, action, p1, p2)
    hits[#hits + 1] = { row = row, action = action, p1 = p1, p2 = p2 }
  end

  -- Dark panel, filled when selected, outlined in the focus colour.
  local function drawBox(p1, p2, alpha, s, selected, focused, radius)
    radius = (radius or 6) * s
    ui.drawRectFilled(p1, p2, withAlpha(selected and SELECTED_FILL or Style.PANEL_COLOR, alpha), radius)
    ui.drawRect(p1, p2, withAlpha(focused and FOCUS_COLOR or Style.PANEL_EDGE, alpha), radius, nil, (focused and 3 or 1.5) * s)
  end

  local function boxText(str, p1, p2, alpha, s, selected, font, size)
    local c = (p1 + p2) * 0.5
    drawCentered(font or FONT_TAG, str, size or (15 * s), c.x, c.y, selected and Style.TAG_TEXT or Style.LABEL_COLOR, alpha, s)
  end

  -- Chrome value on the right of a box.
  local function drawValue(str, rightX, cy, alpha, s)
    drawRight(FONT_NUM, str, 22 * s, rightX, cy, Style.CHROME_TOP, alpha, s, Style.CHROME_BOTTOM)
  end

  local function hourColor(h)
    for i = 2, #HOUR_STOPS do
      local a, b = HOUR_STOPS[i - 1], HOUR_STOPS[i]
      if h <= b[1] then
        local t = (h - a[1]) / (b[1] - a[1])
        return rgbm(math.lerp(a[2].r, b[2].r, t), math.lerp(a[2].g, b[2].g, t), math.lerp(a[2].b, b[2].b, t), 1)
      end
    end
    return HOUR_STOPS[#HOUR_STOPS][2]
  end

  -- Horizontal slider: dim track, white fill up to a white knob (blue when focused).
  local function drawSlider(row, x1, x2, cy, t, alpha, s, focused)
    local bar1, bar2 = vec2(x1, cy - 3 * s), vec2(x2, cy + 3 * s)
    local knobX = math.lerp(x1, x2, math.saturateN(t))
    ui.drawRectFilled(bar1, bar2, withAlpha(Style.PANEL_EDGE, alpha), 3 * s)
    ui.drawRectFilled(bar1, vec2(knobX, bar2.y), withAlpha(Style.CHROME_TOP, alpha), 3 * s)
    ui.drawCircleFilled(vec2(knobX, cy), 9 * s, withAlpha(focused and FOCUS_COLOR or Style.CHROME_TOP, alpha), 20)
    addHit(row, 'slider', vec2(x1 - 12 * s, cy - 20 * s), vec2(x2 + 12 * s, cy + 20 * s))
  end

  local function drawWeatherRow(x, y, width, alpha, s, focused, now)
    local cols = math.max(1, math.floor((width + CHIP_GAP * s) / ((CHIP_MIN + CHIP_GAP) * s)))
    local chipW = (width - (cols - 1) * CHIP_GAP * s) / cols
    local chipH = CHIP_H * s
    for i, w in ipairs(Conditions.WEATHER) do
      local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
      local p1 = vec2(x + c * (chipW + CHIP_GAP * s), y + r * (chipH + CHIP_GAP * s))
      local p2 = p1 + vec2(chipW, chipH)
      local on = opts.weathers[w[1]] == true
      drawBox(p1, p2, alpha, s, on, focused and cell == i)
      Icons.draw(w[2], vec2((p1.x + p2.x) * 0.5, p1.y + 8 * s + 15 * s), 30 * s, alpha * (on and 1 or 0.5), now, false)
      drawCentered(FONT_TAG, CHIP_NAMES[w[1]], 12 * s, (p1.x + p2.x) * 0.5, p2.y - 13 * s,
        on and Style.TAG_TEXT or Style.DIM_TEXT, alpha, s)
      addHit('weather', i, p1, p2)
    end
    local chipRows = math.ceil(#Conditions.WEATHER / cols)
    local qy = y + chipRows * (chipH + CHIP_GAP * s)
    local qx = x
    for k, q in ipairs(QUICK) do
      local m = Style.measure(FONT_TAG, q[2], 12 * s)
      local p1 = vec2(qx, qy)
      local p2 = p1 + vec2(m.x + 20 * s, 26 * s)
      drawBox(p1, p2, alpha, s, false, focused and cell == #Conditions.WEATHER + k)
      boxText(q[2], p1, p2, alpha, s, false, FONT_TAG, 12 * s)
      addHit('weather', #Conditions.WEATHER + k, p1, p2)
      qx = p2.x + 8 * s
    end
    return qy + 26 * s - y
  end

  local function drawHoursRow(x, y, width, alpha, s, focused)
    local p1, p2 = vec2(x, y), vec2(x + width, y + BOX_H * s)
    drawBox(p1, p2, alpha, s, false, focused)
    local valueW = 140 * s
    local x1, x2 = x + 16 * s, x + width - 16 * s - valueW - 16 * s
    local cy = y + BOX_H * s * 0.5 - 4 * s
    local function hx(h) return math.lerp(x1, x2, h / 24) end

    -- Day/night bar, dimmed, in a few gradient steps.
    for i = 2, #HOUR_STOPS do
      local a, b = HOUR_STOPS[i - 1], HOUR_STOPS[i]
      local ca, cb = withAlpha(a[2], 0.35 * alpha), withAlpha(b[2], 0.35 * alpha)
      ui.drawRectFilledMultiColor(vec2(hx(a[1]), cy - 4 * s), vec2(hx(b[1]), cy + 4 * s), ca, cb, cb, ca)
    end
    -- Selected range in white, two segments when it wraps past midnight.
    local white = rgbm(1, 1, 1, 0.9 * alpha)
    if opts.timeFrom <= opts.timeTo then
      ui.drawRectFilled(vec2(hx(opts.timeFrom), cy - 4 * s), vec2(hx(opts.timeTo), cy + 4 * s), white, 4 * s)
    else
      ui.drawRectFilled(vec2(hx(opts.timeFrom), cy - 4 * s), vec2(hx(24), cy + 4 * s), white, 4 * s)
      ui.drawRectFilled(vec2(hx(0), cy - 4 * s), vec2(hx(opts.timeTo), cy + 4 * s), white, 4 * s)
    end
    for k, h in ipairs({ opts.timeFrom, opts.timeTo }) do
      local active = focused and handle == k
      ui.drawCircleFilled(vec2(hx(h), cy), 11 * s, withAlpha(Style.PANEL_COLOR, alpha * 1.3), 20)
      ui.drawCircleFilled(vec2(hx(h), cy), 8 * s, active and withAlpha(FOCUS_COLOR, alpha) or withAlpha(hourColor(h), alpha), 20)
      ui.drawCircle(vec2(hx(h), cy), 8 * s, rgbm(1, 1, 1, alpha), 20, 2 * s)
    end
    for i, label in ipairs({ '00', '06', '12', '18', '24' }) do
      drawCentered(FONT_LABEL, label, 10 * s, hx((i - 1) * 6), cy + 15 * s, Style.DIM_TEXT, alpha, s)
    end
    addHit('hours', 'slider', vec2(x1 - 12 * s, y), vec2(x2 + 12 * s, y + BOX_H * s))
    drawValue(formatHour(opts.timeFrom) .. '–' .. formatHour(opts.timeTo), x + width - 16 * s, y + BOX_H * s * 0.5, alpha, s)
    return BOX_H * s
  end

  local function drawModeRow(x, y, width, alpha, s, focused)
    local gap = 6 * s
    local w = (width - gap * 2) / 3
    for i, m in ipairs(MODES) do
      local p1 = vec2(x + (i - 1) * (w + gap), y)
      local p2 = p1 + vec2(w, BOX_H * s)
      local selected = opts.timeMode == m
      drawBox(p1, p2, alpha, s, selected, focused and selected)
      boxText(MODE_LABELS[m], p1, p2, alpha, s, selected, FONT_TAG, 15 * s)
      addHit('mode', m, p1, p2)
    end
    drawText(FONT_LABEL, MODE_DESC[opts.timeMode], 13 * s, vec2(x, y + BOX_H * s + 4 * s), Style.DIM_TEXT, alpha, s)
    return BOX_H * s + 22 * s
  end

  -- A box with a slider and its value on the right.
  local function drawSliderRow(row, x, y, width, t, value, alpha, s, focused)
    local p1, p2 = vec2(x, y), vec2(x + width, y + BOX_H * s)
    drawBox(p1, p2, alpha, s, false, focused)
    local valueW = 110 * s
    drawSlider(row, x + 20 * s, x + width - 16 * s - valueW - 16 * s, y + BOX_H * s * 0.5, t, alpha, s, focused)
    drawValue(value, x + width - 16 * s, y + BOX_H * s * 0.5, alpha, s)
    return BOX_H * s
  end

  local function drawEveryRow(x, y, width, alpha, s, focused)
    local p1, p2 = vec2(x, y), vec2(x + width, y + BOX_H * s)
    drawBox(p1, p2, alpha, s, false, focused)
    local bw, bh = 44 * s, 40 * s
    local cy = y + BOX_H * s * 0.5
    local m1, m2 = vec2(x + 16 * s, cy - bh * 0.5), vec2(x + 16 * s + bw, cy + bh * 0.5)
    local q1, q2 = vec2(x + width - 16 * s - bw, cy - bh * 0.5), vec2(x + width - 16 * s, cy + bh * 0.5)
    drawBox(m1, m2, alpha, s, false, false)
    boxText('−', m1, m2, alpha, s, false, FONT_NUM, 22 * s)
    drawBox(q1, q2, alpha, s, false, false)
    boxText('+', q1, q2, alpha, s, false, FONT_NUM, 22 * s)
    addHit('every', 'left', m1, m2)
    addHit('every', 'right', q1, q2)
    drawCentered(FONT_NUM, opts.every == 1 and 'Every lap' or (opts.every .. ' laps'), 22 * s, x + width * 0.5, cy,
      Style.CHROME_TOP, alpha, s, Style.CHROME_BOTTOM)
    return BOX_H * s
  end

  local function summary()
    local parts = {}
    if cfg.CHANGE_WEATHER then parts[#parts + 1] = countWeathers() .. ' weathers' end
    if cfg.CHANGE_TIME then
      parts[#parts + 1] = formatHour(opts.timeFrom) .. '–' .. formatHour(opts.timeTo)
      if opts.timeMode == 'progressive' then parts[#parts + 1] = 'Progressive +' .. formatHours(opts.timeStep)
      elseif opts.timeMode == 'similar' then parts[#parts + 1] = 'Similar ±' .. formatHours(opts.timeSpread)
      else parts[#parts + 1] = 'Random' end
    end
    parts[#parts + 1] = opts.blend > 0 and (opts.blend .. ' s blend') or 'instant'
    return table.concat(parts, '  ·  ')
  end

  function self:draw(trackName)
    if not self.active or self.done then return end
    handleInput()
    if self.done then return end
    hits = {}

    local size = ui.windowSize()
    local W, H = size.x, size.y
    local s = H / 1080 * UI_SCALE
    local cx = W * 0.5
    local fade = 1 - (1 - math.saturateN((os.preciseClock() - startClock) / FADE_IN)) ^ 3
    local now = os.preciseClock()

    Style.drawBackdrop(W, H, fade)

    local y = 28 * s - (1 - fade) * 20 * s
    local titleM = Style.measure(FONT_NUM, 'SkyTrial', 56 * s)
    drawText(FONT_NUM, 'SkyTrial', 56 * s, vec2(cx - titleM.x * 0.5, y), Style.CHROME_TOP, fade, s, Style.CHROME_BOTTOM)
    y = y + titleM.y + 6 * s
    local trackM = drawCentered(FONT_TAG, trackName or '', 15 * s, cx, y + 10 * s, Style.DIM_TEXT, fade, s)
    y = y + math.max(20 * s, trackM.y) + 14 * s
    ui.drawLine(vec2(cx - CONTENT_W * 0.5 * s, y), vec2(cx + CONTENT_W * 0.5 * s, y), rgbm(1, 1, 1, 0.9 * fade), 3 * s)
    y = y + 14 * s
    drawCentered(FONT_LABEL, summary(), 15 * s, cx, y + 10 * s, Style.LABEL_COLOR, fade, s)
    y = y + 20 * s + 18 * s

    local left = cx - CONTENT_W * 0.5 * s
    local labelRight = left + LABEL_W * s
    local controlX = labelRight + LABEL_GAP * s
    local controlW = CONTENT_W * s - LABEL_W * s - LABEL_GAP * s
    local labels = { weather = 'Weather', hours = 'Hours', mode = 'Time change', step = 'Step', blend = 'Smooth time',
      every = 'Change every' }
    if opts.timeMode == 'similar' then labels.step = 'Spread' end

    for _, row in ipairs(rows()) do
      if row ~= 'start' then
        local focused = focus == row
        local h
        if row == 'weather' then
          h = drawWeatherRow(controlX, y, controlW, fade, s, focused, now)
        elseif row == 'hours' then
          h = drawHoursRow(controlX, y, controlW, fade, s, focused)
        elseif row == 'mode' then
          h = drawModeRow(controlX, y, controlW, fade, s, focused)
        elseif row == 'step' then
          local v = opts[stepKey()]
          h = drawSliderRow(row, controlX, y, controlW, (v - STEP_MIN) / (STEP_MAX - STEP_MIN),
            (opts.timeMode == 'similar' and '±' or '+') .. formatHours(v), fade, s, focused)
        elseif row == 'blend' then
          h = drawSliderRow(row, controlX, y, controlW, opts.blend / BLEND_MAX,
            opts.blend > 0 and (opts.blend .. ' s') or 'Instant', fade, s, focused)
        elseif row == 'every' then
          h = drawEveryRow(controlX, y, controlW, fade, s, focused)
        end
        -- Label centred on the control (on its box for Time change, not the description).
        local labelH = row == 'mode' and BOX_H * s or h
        drawRight(FONT_LABEL, labels[row], 18 * s, labelRight, y + labelH * 0.5, focused and FOCUS_COLOR or Style.LABEL_COLOR,
          fade, s)
        y = y + h + ROW_GAP * s
      end
    end

    -- Start SkyTrial, centred under the rows.
    y = y + 22 * s - ROW_GAP * s
    local focused = focus == 'start'
    local bm = Style.measure(FONT_NUM, 'Start SkyTrial', 24 * s)
    local p1 = vec2(cx - bm.x * 0.5 - 56 * s, y)
    local p2 = vec2(cx + bm.x * 0.5 + 56 * s, y + bm.y + 28 * s)
    ui.drawRectFilledMultiColor(p1, p2, withAlpha(Style.CHROME_TOP, fade), withAlpha(Style.CHROME_TOP, fade),
      withAlpha(Style.CHROME_BOTTOM, fade), withAlpha(Style.CHROME_BOTTOM, fade))
    ui.drawRect(p1, p2, withAlpha(focused and FOCUS_COLOR or Style.PANEL_EDGE, fade), 6 * s, nil, (focused and 3 or 1.5) * s)
    boxText('Start SkyTrial', p1, p2, fade, s, true, FONT_NUM, 24 * s)
    addHit('start', 'confirm', p1, p2)

    local pulse = 0.775 + 0.225 * math.cos(now * math.pi * 2 / 2.2)
    drawCentered(FONT_LABEL, 'Arrows, D-pad or paddles to select  ·  steer to change  ·  Enter, A or throttle to confirm',
      12 * s, cx, p2.y + 12 * s + 8 * s, Style.DIM_TEXT, fade * pulse, s)
  end

  return self
end

return StartMenu
