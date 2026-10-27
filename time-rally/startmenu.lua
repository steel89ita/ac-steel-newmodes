--[[
  Pre-run start menu, drawn over the live scene while the car waits on the grid, in the same
  look as the results screen (results.lua):

                        Time Rally
                      <track name>
            Mode     [ Standard | Infinite ]
            Laps     [-]       3       [+]
      Difficulty     [=========|------]  1.20
          Preset     [ <   Track config   > ]       (only with more than one preset)
     ------------------------------------------------
     12 checkpoints per lap  ·  30.0 km  ·  Starting time 41s
          Bronze 700,000  ·  Silver 1,000,000  ·  Gold 1,200,000

                     [  Start Rally  ]

  Every change calls onChange right away, so mode.lua rebuilds the checkpoints, targets and
  track conditions live. One focus cursor goes over the rows, driven by any device:
  - mouse: hover to focus, click to use;
  - keyboard: arrows, Enter/Space;
  - gamepad: D-pad, A;
  - wheel (whatever is bound in AC): gear down/up to move, a steering flick to change, the
    throttle to confirm, the POV hat like a D-pad, plus the bindable "Menu Confirm" button.
  Wheel input goes through AC's own controls, so the keyboard and gamepad that may drive the
  same controls are masked on frames where they're pressed directly (no double steps).
]]

local Format = require('format')
local Style = require('style')

local StartMenu = {}

local FONT_NUM = Style.FONT_NUM
local FONT_TAG = Style.FONT_TAG
local FONT_LABEL = Style.FONT_LABEL

local withAlpha = Style.withAlpha
local drawText = Style.drawFaded
local drawRight = Style.drawRight
local drawCentered = Style.drawCentered

local FADE_IN = 0.3
local MIN_LAPS = 1
local MAX_LAPS = 20
-- Same range and step as DIFFICULTY_MULTIPLIER in settings.ini.
local MIN_DIFFICULTY = 0.5
local MAX_DIFFICULTY = 2
local DIFFICULTY_STEP = 0.05
-- The whole menu is laid out at 1080p and drawn a bit smaller than the results screen.
local UI_SCALE = 0.85
-- Steering flick: past STEER_PRESS of full lock counts as one step, and the wheel has to come
-- back under STEER_RELEASE before the next one.
local STEER_PRESS = 0.35
local STEER_RELEASE = 0.15

local FOCUS_COLOR = Style.POSITIVE_LABEL
local SELECTED_FILL = rgbm(0.92, 0.94, 0.97, 0.95)

-- Bindable in the Time Rally settings panel (mode.lua), e.g. to a wheel button.
local confirmButton = ac.ControlButton('time-rally/Menu Confirm')
StartMenu.confirmButton = confirmButton

function StartMenu.new()
  local self = {
    active = false,
    done = false,
  }

  local state, presets, onChange
  local focus = 'start'
  local startClock
  local held = {}
  local steerDir
  local hits = {}
  local confirmQueued = false
  local dragging = nil -- slider hit being dragged with the mouse

  confirmButton:onPressed(function ()
    if self.active and not self.done then confirmQueued = true end
  end)

  -- state: { infinite, laps, difficulty, preset } (preset indexes presets, a list of { name });
  -- onChange(state, key) runs after every change, key being 'mode', 'laps', 'difficulty' or
  -- 'preset'.
  function self:show(initialState, presetList, changed)
    state, presets, onChange = initialState, presetList, changed
    focus = 'start'
    startClock = os.preciseClock()
    -- Anything already held when the menu opens (throttle, a turned wheel) must be released
    -- before it counts.
    held = {}
    steerDir = nil
    confirmQueued = false
    dragging = nil
    self.active = true
    self.done = false
  end

  local function rows()
    local list = { 'mode' }
    if not state.infinite then list[#list + 1] = 'laps' end
    list[#list + 1] = 'difficulty'
    if #presets > 1 then list[#list + 1] = 'preset' end
    list[#list + 1] = 'start'
    return list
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

  -- Steering flick, one step per deflection; updated every frame, even when masked, so a
  -- keyboard-steered wheel coming back to center doesn't fire.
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

    -- Direct inputs.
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

    -- Through AC's controls (wheel, pedals, shifter). Always read, so edges stay in sync.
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
    if onChange then onChange(state, key) end
  end

  -- Snapped to DIFFICULTY_STEP; only a real change rebuilds the run.
  local function setDifficulty(value)
    value = math.clamp(math.floor(value / DIFFICULTY_STEP + 0.5) * DIFFICULTY_STEP, MIN_DIFFICULTY, MAX_DIFFICULTY)
    if math.abs(value - state.difficulty) > 1e-6 then
      state.difficulty = value
      change('difficulty')
    end
  end

  -- Mouse x over a slider's bar to a difficulty.
  local function sliderValue(hit, x)
    local t = math.saturateN((x - hit.p1.x) / math.max(1, hit.p2.x - hit.p1.x))
    return math.lerp(MIN_DIFFICULTY, MAX_DIFFICULTY, t)
  end

  -- Applies one action on a row: 'left'/'right' step the value, 'confirm' toggles or cycles,
  -- or a specific value from a mouse click ('standard', 'infinite').
  local function act(row, action)
    if row == 'mode' then
      local infinite = state.infinite
      if action == 'left' or action == 'standard' then infinite = false
      elseif action == 'right' or action == 'infinite' then infinite = true
      elseif action == 'confirm' then infinite = not infinite end
      if infinite ~= state.infinite then
        state.infinite = infinite
        change('mode')
      end
    elseif row == 'laps' then
      local laps = state.laps
      if action == 'left' then laps = laps - 1 elseif action == 'right' or action == 'confirm' then laps = laps + 1 end
      laps = math.clamp(laps, MIN_LAPS, MAX_LAPS)
      if laps ~= state.laps then
        state.laps = laps
        change('laps')
      end
    elseif row == 'difficulty' then
      if action == 'left' then setDifficulty(state.difficulty - DIFFICULTY_STEP)
      elseif action == 'right' then setDifficulty(state.difficulty + DIFFICULTY_STEP) end
    elseif row == 'preset' then
      local step = action == 'left' and -1 or 1
      state.preset = (state.preset - 1 + step) % #presets + 1
      change('preset')
    elseif row == 'start' and action == 'confirm' then
      self.done = true
    end
  end

  local function handleInput()
    local list = rows()
    local index = 1
    for i, row in ipairs(list) do
      if row == focus then index = i end
    end
    focus = list[index]

    -- Mouse: hovering moves the focus only while the mouse moves, so it doesn't fight the
    -- keyboard and pads; a click always uses what's under the cursor.
    local mouseMoved = ui.mouseDelta():length() > 0
    if dragging then
      if ui.mouseDown() then
        setDifficulty(sliderValue(dragging, ui.mouseLocalPos().x))
        return
      end
      dragging = nil
    end
    for _, hit in ipairs(hits) do
      if ui.rectHovered(hit.p1, hit.p2) then
        ui.setMouseCursor(ui.MouseCursor.Hand)
        if mouseMoved then focus = hit.row end
        if ui.mouseClicked() then
          focus = hit.row
          if hit.action == 'slider' then
            dragging = hit
            setDifficulty(sliderValue(hit, ui.mouseLocalPos().x))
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

  -- A rectangular control: dark panel, filled when selected, outlined in the focus colour.
  local function drawBox(p1, p2, alpha, s, selected, focused)
    ui.drawRectFilled(p1, p2, withAlpha(selected and SELECTED_FILL or Style.PANEL_COLOR, alpha), 4 * s)
    ui.drawRect(p1, p2, withAlpha(focused and FOCUS_COLOR or Style.PANEL_EDGE, alpha), 4 * s, nil, (focused and 3 or 1.5) * s)
  end

  local function boxText(str, p1, p2, alpha, s, selected, font, size)
    local c = (p1 + p2) * 0.5
    drawCentered(font or FONT_TAG, str, size or (30 * s), c.x, c.y, selected and Style.TAG_TEXT or Style.LABEL_COLOR, alpha, s)
  end

  local function drawInfo(info, cx, y, alpha, s)
    local route = string.format('%d checkpoints per lap  ·  %.1f km  ·  Starting time %.0fs',
      info.gateCount, info.routeKm, info.startingTime)
    drawCentered(FONT_LABEL, route, 26 * s, cx, y, Style.LABEL_COLOR, alpha, s)
    y = y + 46 * s
    if info.targets then
      -- Medal tiers in their colours, Bronze to Gold, left to right.
      local parts = {}
      for i = #Style.TIERS, 1, -1 do
        local tier = Style.TIERS[i]
        parts[#parts + 1] = { str = tier.label .. ' ' .. Format.thousands(info.targets[tier.key]), color = tier.color }
      end
      local gap = 36 * s
      local size = 28 * s
      local width = -gap
      for _, p in ipairs(parts) do
        p.m = Style.measure(FONT_TAG, p.str, size)
        width = width + p.m.x + gap
      end
      local x = cx - width * 0.5
      for _, p in ipairs(parts) do
        drawText(FONT_TAG, p.str, size, vec2(x, y - p.m.y * 0.5), p.color, alpha, s)
        x = x + p.m.x + gap
      end
    else
      drawCentered(FONT_TAG, 'No medals  ·  checkpoint time shrinks the longer you drive', 26 * s, cx, y, Style.DIM_TEXT, alpha, s)
    end
    if info.bestScore and info.bestScore > 0 then
      drawCentered(FONT_TAG, 'Best ' .. Format.thousands(info.bestScore), 26 * s, cx, y + 42 * s, Style.TIERS[1].color, alpha, s)
    end
  end

  -- info: { trackName, gateCount, routeKm, startingTime, targets (nil in infinite), bestScore }
  function self:draw(info)
    if not self.active or self.done then return end
    handleInput()
    if self.done then return end
    hits = {}

    local size = ui.windowSize()
    local W, H = size.x, size.y
    local s = H / 1080 * UI_SCALE
    local cx = W * 0.5
    local fade = 1 -(1 - math.saturateN((os.preciseClock() - startClock) / FADE_IN)) ^ 3

    Style.drawBackdrop(W, H, fade)

    local headerSize = 96 * s
    local headerM = Style.measure(FONT_NUM, 'Time Rally', headerSize)
    drawText(FONT_NUM, 'Time Rally', headerSize, vec2(cx - headerM.x * 0.5, 40 * s - (1 - fade) * 20 * s),
      Style.CHROME_TOP, fade, s, Style.CHROME_BOTTOM)
    drawCentered(FONT_TAG, info.trackName or '', 30 * s, cx, 40 * s + headerM.y + 16 * s, Style.DIM_TEXT, fade, s)

    -- Settings rows: label right-aligned left of center, control right of it.
    local rowsTop = 270 * s
    local rowH = 84 * s
    local labelRight = cx - 40 * s
    local boxLeft = cx
    local boxW = 460 * s
    local boxH = 58 * s
    local list = { 'mode', 'laps', 'difficulty' }
    if #presets > 1 then list[#list + 1] = 'preset' end
    for i, row in ipairs(list) do
      local cy = rowsTop + (i - 0.5) * rowH
      local focused = focus == row
      local disabled = row == 'laps' and state.infinite
      local a = fade * (disabled and 0.35 or 1)
      local top, bottom = cy - boxH * 0.5, cy + boxH * 0.5
      local labels = { mode = 'Mode', laps = 'Laps', difficulty = 'Difficulty', preset = 'Preset' }
      drawRight(FONT_LABEL, labels[row], 32 * s, labelRight, cy, focused and FOCUS_COLOR or Style.LABEL_COLOR, a, s)

      if row == 'mode' then
        local half = boxW * 0.5
        for k, opt in ipairs({ { 'standard', 'Standard', false }, { 'infinite', 'Infinite', true } }) do
          local p1 = vec2(boxLeft + (k - 1) * half, top)
          local p2 = vec2(boxLeft + k * half - (k == 1 and 6 * s or 0), bottom)
          local selected = state.infinite == opt[3]
          drawBox(p1, p2, a, s, selected, focused and selected)
          boxText(opt[2], p1, p2, a, s, selected)
          addHit(row, opt[1], p1, p2)
        end
      elseif row == 'laps' then
        local minus1, minus2 = vec2(boxLeft, top), vec2(boxLeft + boxH, bottom)
        local plus1, plus2 = vec2(boxLeft + boxW - boxH, top), vec2(boxLeft + boxW, bottom)
        drawBox(minus1, minus2, a, s, false, focused)
        boxText('-', minus1, minus2, a, s, false, FONT_NUM, 40 * s)
        drawBox(plus1, plus2, a, s, false, focused)
        boxText('+', plus1, plus2, a, s, false, FONT_NUM, 40 * s)
        drawCentered(FONT_NUM, disabled and '∞' or tostring(state.laps), 52 * s, boxLeft + boxW * 0.5, cy,
          Style.CHROME_TOP, a, s, Style.CHROME_BOTTOM)
        if not disabled then
          addHit(row, 'left', minus1, minus2)
          addHit(row, 'right', plus1, plus2)
        end
      elseif row == 'difficulty' then
        -- Bar on the left of the box, value on the right; the fill grows with difficulty.
        local valueW = 110 * s
        local p1, p2 = vec2(boxLeft, top), vec2(boxLeft + boxW, bottom)
        drawBox(p1, p2, a, s, false, focused)
        local bar1 = vec2(boxLeft + 20 * s, cy - 5 * s)
        local bar2 = vec2(boxLeft + boxW - valueW, cy + 5 * s)
        local t = math.saturateN((state.difficulty - MIN_DIFFICULTY) / (MAX_DIFFICULTY - MIN_DIFFICULTY))
        local knobX = math.lerp(bar1.x, bar2.x, t)
        ui.drawRectFilled(bar1, bar2, withAlpha(Style.PANEL_EDGE, a), 5 * s)
        ui.drawRectFilledMultiColor(bar1, vec2(knobX, bar2.y), withAlpha(Style.CHROME_TOP, a), withAlpha(Style.CHROME_TOP, a),
          withAlpha(Style.CHROME_BOTTOM, a), withAlpha(Style.CHROME_BOTTOM, a))
        ui.drawCircleFilled(vec2(knobX, cy), 13 * s, withAlpha(focused and FOCUS_COLOR or Style.CHROME_TOP, a), 20)
        drawCentered(FONT_NUM, string.format('%.2f', state.difficulty), 40 * s, boxLeft + boxW - valueW * 0.5 + 6 * s, cy,
          Style.CHROME_TOP, a, s, Style.CHROME_BOTTOM)
        -- The hit area covers the bar plus some slack, so the ends are easy to grab.
        addHit(row, 'slider', vec2(bar1.x - 14 * s, top), vec2(bar2.x + 14 * s, bottom))
      elseif row == 'preset' then
        local p1, p2 = vec2(boxLeft, top), vec2(boxLeft + boxW, bottom)
        drawBox(p1, p2, a, s, false, focused)
        boxText(presets[state.preset].name, p1, p2, a, s, false)
        drawCentered(FONT_TAG, '<', 30 * s, boxLeft + 22 * s, cy, Style.DIM_TEXT, a, s)
        drawCentered(FONT_TAG, '>', 30 * s, boxLeft + boxW - 22 * s, cy, Style.DIM_TEXT, a, s)
        addHit(row, 'confirm', p1, p2)
      end
    end

    -- Live summary of what the current choice will give.
    local dividerY = rowsTop + #list * rowH + 24 * s
    ui.drawLine(vec2(cx - 640 * s, dividerY), vec2(cx + 640 * s, dividerY), rgbm(1, 1, 1, 0.9 * fade), 3 * s)
    drawInfo(info, cx, dividerY + 50 * s, fade, s)

    -- Start Rally, centered at the bottom.
    local focused = focus == 'start'
    local p1, p2 = vec2(cx - 230 * s, H - 200 * s), vec2(cx + 230 * s, H - 116 * s)
    if focused then
      ui.drawRectFilledMultiColor(p1, p2, withAlpha(Style.CHROME_TOP, fade), withAlpha(Style.CHROME_TOP, fade),
        withAlpha(Style.CHROME_BOTTOM, fade), withAlpha(Style.CHROME_BOTTOM, fade))
      ui.drawRect(p1, p2, withAlpha(FOCUS_COLOR, fade), 4 * s, nil, 3 * s)
    else
      drawBox(p1, p2, fade, s, false, false)
    end
    boxText('Start Rally', p1, p2, fade, s, focused, FONT_NUM, 46 * s)
    addHit('start', 'confirm', p1, p2)

    local pulse = 0.65 + 0.25 * math.sin(os.preciseClock() * 3)
    drawCentered(FONT_LABEL, 'Arrows, D-pad or paddles to select  ·  steer to change  ·  Enter, A or throttle to confirm',
      22 * s, cx, H - 60 * s, Style.DIM_TEXT, fade * pulse, s)
  end

  return self
end

return StartMenu
