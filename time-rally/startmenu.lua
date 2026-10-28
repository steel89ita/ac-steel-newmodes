--[[
  Pre-run start menu, drawn over the live scene while the car waits on the grid, in the same
  look as the results screen (results.lua):

                        Time Rally
                      <track name>
     ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
     12 checkpoints per lap  ·  30.0 km  ·  Starting time 41s
          Bronze 700,000  ·  Silver 1,000,000  ·  Gold 1,200,000
                       Best 1,104,220
            - - - - - - - - - - - - - - - - - -           (only with track presets)
       [<] [Custom] [Preset] [Preset] [Preset] [>]        (arrows with more than 4 tiles)
            Mode     [ Standard | Infinite ]
            Laps     [-]       3       [+]     PRESET     (locked by the preset)
      Difficulty     [=========|------]  1.20

                     [  Start Rally  ]

  Custom (generated checkpoints, every option free) is the first tile, followed by the track
  presets (presets.lua); four are shown at a time and the arrows scroll through the rest. A preset locks the rows it sets: they
  show its value, dimmed, and the focus skips them.

  Every change calls onChange right away, so mode.lua rebuilds the checkpoints, targets and
  track conditions live. One focus cursor goes over the rows, driven by any device:
  - mouse: hover to focus, click to use, wheel over the tiles to scroll them;
  - keyboard: arrows, Enter/Space;
  - gamepad: D-pad, A;
  - wheel (whatever is bound in AC): gear down/up to move, a steering flick to change, the
    throttle to confirm, the POV hat like a D-pad, plus the bindable "Menu Confirm" button.
  Wheel input goes through AC's own controls, so the keyboard and gamepad that may drive the
  same controls are masked on frames where they're pressed directly (no double steps).
]]

local Format = require('format')
local Style = require('style')
local Presets = require('presets')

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
-- Preset tiles: square, this many visible at a time (Custom included).
local TILE = 160
local TILE_GAP = 20
local VISIBLE_PRESETS = 4

local FOCUS_COLOR = Style.POSITIVE_LABEL
local SELECTED_FILL = rgbm(0.92, 0.94, 0.97, 0.95)
local LOCKED_ALPHA = 0.35

-- Top to bottom; a row that disappears (locked) hands the focus to the next one down.
local ROW_ORDER = { preset = 1, mode = 2, laps = 3, difficulty = 4, start = 5 }

local MEDAL_COLORS = {}
for _, tier in ipairs(Style.TIERS) do MEDAL_COLORS[tier.label] = tier.color end

-- Bindable in the Time Rally settings panel (mode.lua), e.g. to a wheel button.
local confirmButton = ac.ControlButton('time-rally/Menu Confirm')
StartMenu.confirmButton = confirmButton

function StartMenu.new()
  local self = {
    active = false,
    done = false,
  }

  local state, presets, onChange, getLocks
  local focus = 'start'
  local startClock
  local held = {}
  local steerDir
  local hits = {}
  local confirmQueued = false
  local dragging = nil -- slider hit being dragged with the mouse
  local presetOffset = 0 -- first visible tile, 0-based
  local strip = nil -- preset tiles' area, for the mouse wheel

  confirmButton:onPressed(function ()
    if self.active and not self.done then confirmQueued = true end
  end)

  local function maxOffset()
    return math.max(0, #presets - VISIBLE_PRESETS)
  end

  -- Scrolls the window so the selected preset is visible.
  local function revealSelected()
    local index = state.preset - 1
    if index < presetOffset then presetOffset = index end
    if index > presetOffset + VISIBLE_PRESETS - 1 then presetOffset = index - VISIBLE_PRESETS + 1 end
    presetOffset = math.clamp(presetOffset, 0, maxOffset())
  end

  -- state: { preset, infinite, laps, difficulty } (preset indexes presets, Custom first);
  -- onChange(state, key) runs after every change, key being 'preset', 'mode', 'laps' or
  -- 'difficulty'; locks(state) returns which of mode/laps/difficulty the preset sets.
  function self:show(initialState, presetList, changed, locks)
    state, presets, onChange, getLocks = initialState, presetList, changed, locks
    focus = 'start'
    startClock = os.preciseClock()
    -- Anything already held when the menu opens (throttle, a turned wheel) must be released
    -- before it counts.
    held = {}
    steerDir = nil
    confirmQueued = false
    dragging = nil
    presetOffset = 0
    revealSelected()
    self.active = true
    self.done = false
  end

  local function locks()
    return getLocks and getLocks(state) or {}
  end

  -- Locked by the preset, or Laps in Infinite.
  local function disabled(row, l)
    return l[row] or (row == 'laps' and state.infinite)
  end

  local function rows()
    local l = locks()
    local list = {}
    if #presets > 1 then list[#list + 1] = 'preset' end
    for _, row in ipairs({ 'mode', 'laps', 'difficulty' }) do
      if not disabled(row, l) then list[#list + 1] = row end
    end
    list[#list + 1] = 'start'
    return list
  end

  -- Index of the focused row; a row that's gone passes the focus to the next one down.
  local function focusIndex(list)
    for i, row in ipairs(list) do
      if row == focus then return i end
    end
    for i, row in ipairs(list) do
      if ROW_ORDER[row] > ROW_ORDER[focus] then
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

  local function selectPreset(index)
    if index < 1 or index > #presets or index == state.preset then return end
    state.preset = index
    revealSelected()
    change('preset')
  end

  local function scrollPresets(step)
    presetOffset = math.clamp(presetOffset + step, 0, maxOffset())
  end

  -- Applies one action on a row: 'left'/'right' step the value, 'confirm' toggles or cycles,
  -- or a specific value from a mouse click ('standard', 'infinite', a preset index, a scroll).
  local function act(row, action)
    if row ~= 'start' and row ~= 'preset' and disabled(row, locks()) then return end
    if row == 'preset' then
      if type(action) == 'number' then
        selectPreset(action)
      elseif action == 'left' then
        selectPreset(state.preset - 1)
      elseif action == 'right' then
        selectPreset(state.preset + 1)
      elseif action == 'scrollLeft' then
        scrollPresets(-1)
      elseif action == 'scrollRight' then
        scrollPresets(1)
      elseif action == 'confirm' then
        local list = rows()
        focus = list[math.min(#list, focusIndex(list) + 1)]
      end
    elseif row == 'mode' then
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
    elseif row == 'start' and action == 'confirm' then
      self.done = true
    end
  end

  local function handleInput()
    local list = rows()
    local index = focusIndex(list)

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
    if strip and ui.rectHovered(strip.p1, strip.p2) then
      local wheel = ui.mouseWheel()
      if wheel ~= 0 then scrollPresets(wheel > 0 and -1 or 1) end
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

  -- Returns the y just below the last line drawn.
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
      y = y + 42 * s
      drawCentered(FONT_TAG, 'Best ' .. Format.thousands(info.bestScore), 26 * s, cx, y, Style.TIERS[1].color, alpha, s)
    end
    return y + 20 * s
  end

  -- Tile name: two lines for a long multi-word name, shrunk until it fits the tile.
  local function drawTileName(name, c, width, alpha, s)
    local size = 28 * s
    local lines = { name }
    if Style.measure(FONT_TAG, name, size).x > width and name:find(' ') then
      local best, bestDist = nil, math.huge
      for pos in name:gmatch('() ') do
        local dist = math.abs(pos - #name * 0.5)
        if dist < bestDist then best, bestDist = pos, dist end
      end
      lines = { name:sub(1, best - 1), name:sub(best + 1) }
    end
    for _, line in ipairs(lines) do
      while size > 16 * s and Style.measure(FONT_TAG, line, size).x > width do size = size - 2 * s end
    end
    local lineH = size * 1.15
    for i, line in ipairs(lines) do
      drawCentered(FONT_TAG, line, size, c.x, c.y + (i - (#lines + 1) * 0.5) * lineH, Style.LABEL_COLOR, alpha, s)
    end
  end

  -- What the tile's corner tag says about the run it sets up.
  local function tileTag(preset)
    local config = preset.config or {}
    if config.infinite == true then return 'INFINITE' end
    if config.laps then
      local n = math.max(1, math.floor(config.laps))
      return n == 1 and '1 LAP' or (n .. ' LAPS')
    end
    return preset.config and 'TIME RALLY' or 'CUSTOM'
  end

  -- Image cropped to fill the square (cover), or the preset's tint gradient without one.
  local function drawTileBackground(preset, p1, p2, alpha)
    local top, bottom = Presets.tint(preset)
    ui.drawRectFilledMultiColor(p1, p2, withAlpha(top, alpha), withAlpha(top, alpha), withAlpha(bottom, alpha), withAlpha(bottom, alpha))
    if preset.thumb then
      local size = ui.imageSize(preset.thumb)
      if size.x > 0 and size.y > 0 then
        local uv1, uv2 = vec2(0, 0), vec2(1, 1)
        if size.x > size.y then
          local u = (1 - size.y / size.x) * 0.5
          uv1.x, uv2.x = u, 1 - u
        else
          local v = (1 - size.x / size.y) * 0.5
          uv1.y, uv2.y = v, 1 - v
        end
        ui.drawImage(preset.thumb, p1, p2, rgbm(1, 1, 1, alpha), uv1, uv2)
      end
    end
    -- Darker towards the bottom, so the name reads on any image.
    local mid = vec2(p1.x, math.lerp(p1.y, p2.y, 0.4))
    ui.drawRectFilledMultiColor(mid, p2, rgbm(0, 0, 0, 0), rgbm(0, 0, 0, 0), rgbm(0, 0, 0, 0.55 * alpha), rgbm(0, 0, 0, 0.55 * alpha))
  end

  -- Three little sliders: Custom's own picture.
  local function drawCustomGlyph(c, alpha, s)
    for i, t in ipairs({ 0.3, 0.75, 0.5 }) do
      local y = c.y - 46 * s + (i - 1) * 11 * s
      local x1, x2 = c.x - 26 * s, c.x + 26 * s
      ui.drawLine(vec2(x1, y), vec2(x2, y), withAlpha(Style.PANEL_EDGE, alpha * 2), 2 * s)
      ui.drawCircleFilled(vec2(math.lerp(x1, x2, t), y), 4 * s, withAlpha(Style.CHROME_TOP, alpha), 12)
    end
  end

  local function drawTile(index, x, top, alpha, s, rowFocused)
    local preset = presets[index]
    local selected = index == state.preset
    local half = TILE * s * 0.5 * (selected and rowFocused and 1.04 or 1)
    local c = vec2(x + TILE * s * 0.5, top + TILE * s * 0.5)
    local p1, p2 = c - vec2(half, half), c + vec2(half, half)
    local hovered = ui.rectHovered(p1, p2)
    local a = alpha * (selected and 1 or (hovered and 0.85 or 0.6))

    drawTileBackground(preset, p1, p2, a)
    if not preset.config then drawCustomGlyph(c, a, s) end
    drawTileName(preset.name, c, half * 2 - 20 * s, a, s)

    -- Corner tag, top left.
    local tag = tileTag(preset)
    local tagSize = 15 * s
    local m = Style.measure(FONT_TAG, tag, tagSize)
    ui.drawRectFilled(p1, p1 + vec2(m.x + 14 * s, m.y + 6 * s), rgbm(0.04, 0.04, 0.05, 0.85 * a))
    drawText(FONT_TAG, tag, tagSize, p1 + vec2(7 * s, 3 * s), Style.LABEL_COLOR, a, s)

    -- Best Standard medal won on this preset, top right.
    local medal = MEDAL_COLORS[preset.medal]
    if medal then
      local mc = vec2(p2.x - 14 * s, p1.y + 14 * s)
      ui.drawCircleFilled(mc, 9 * s, rgbm(0, 0, 0, 0.6 * a), 16)
      ui.drawCircleFilled(mc, 7 * s, withAlpha(medal, a), 16)
    end

    -- Bottom bar and outline mark the selection.
    ui.drawRectFilled(vec2(p1.x, p2.y - 6 * s), p2, withAlpha(selected and FOCUS_COLOR or Style.PANEL_COLOR, a))
    if selected then
      ui.drawRect(p1, p2, withAlpha(rowFocused and FOCUS_COLOR or SELECTED_FILL, a), 0, nil, 3 * s)
    else
      ui.drawRect(p1, p2, withAlpha(Style.PANEL_EDGE, a), 0, nil, 1.5 * s)
    end
    addHit('preset', index, p1, p2)
  end

  -- A window of VISIBLE_PRESETS tiles (Custom first), arrows around it when there are more
  -- than fit. Returns the y just below the strip.
  local function drawPresetStrip(cx, top, alpha, s)
    local rowFocused = focus == 'preset'
    local shown = math.min(VISIBLE_PRESETS, #presets)
    local scrolling = #presets > VISIBLE_PRESETS
    local tile, gap = TILE * s, TILE_GAP * s
    local width = tile * shown + gap * (shown - 1)
    local left = cx - width * 0.5

    for k = 1, shown do
      drawTile(presetOffset + k, left + (k - 1) * (tile + gap), top, alpha, s, rowFocused)
    end
    strip = { p1 = vec2(left, top), p2 = vec2(left + width, top + tile) }

    if not scrolling then return top + tile end

    local arrowW = 44 * s
    local cy = top + tile * 0.5
    for _, arrow in ipairs({
      { '<', 'scrollLeft', left - gap - arrowW, presetOffset > 0 },
      { '>', 'scrollRight', left + width + gap, presetOffset < maxOffset() },
    }) do
      local p1, p2 = vec2(arrow[3], cy - 34 * s), vec2(arrow[3] + arrowW, cy + 34 * s)
      local a = alpha * (arrow[4] and 1 or 0.3)
      drawBox(p1, p2, a, s, false, rowFocused and arrow[4])
      boxText(arrow[1], p1, p2, a, s, false, FONT_NUM, 34 * s)
      if arrow[4] then addHit('preset', arrow[2], p1, p2) end
    end

    -- One dot per tile: bright in view, blue when selected.
    local count = #presets
    local dotGap = 16 * s
    local y = top + tile + 26 * s
    local x0 = cx - (count - 1) * dotGap * 0.5
    for i = 1, count do
      local inView = i > presetOffset and i <= presetOffset + VISIBLE_PRESETS
      local color = i == state.preset and FOCUS_COLOR or (inView and Style.LABEL_COLOR or Style.DIM_TEXT)
      ui.drawCircleFilled(vec2(x0 + (i - 1) * dotGap, y), (inView and 4 or 3) * s, withAlpha(color, alpha * (inView and 1 or 0.6)), 12)
    end
    return y + 6 * s
  end

  -- info: { trackName, gateCount, routeKm, startingTime, targets (nil in infinite), bestScore }
  function self:draw(info)
    if not self.active or self.done then return end
    handleInput()
    if self.done then return end
    hits = {}
    strip = nil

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
    local nameY = 40 * s + headerM.y + 16 * s
    drawCentered(FONT_TAG, info.trackName or '', 30 * s, cx, nameY, Style.DIM_TEXT, fade, s)

    -- Live summary of what the current choice will give, right under the track name.
    local dividerY = nameY + 40 * s
    ui.drawLine(vec2(cx - 640 * s, dividerY), vec2(cx + 640 * s, dividerY), rgbm(1, 1, 1, 0.9 * fade), 3 * s)
    local y = drawInfo(info, cx, dividerY + 44 * s, fade, s)

    -- Preset tiles, below a lighter divider.
    if #presets > 1 then
      y = y + 20 * s
      ui.drawLine(vec2(cx - 420 * s, y), vec2(cx + 420 * s, y), rgbm(1, 1, 1, 0.25 * fade), 1.5 * s)
      y = drawPresetStrip(cx, y + 30 * s, fade, s) + 16 * s
    end

    -- Settings rows: label right-aligned left of center, control right of it.
    local rowsTop = y + 10 * s
    local rowH = 84 * s
    local labelRight = cx - 40 * s
    local boxLeft = cx
    local boxW = 460 * s
    local boxH = 58 * s
    local l = locks()
    local labels = { mode = 'Mode', laps = 'Laps', difficulty = 'Difficulty' }
    for i, row in ipairs({ 'mode', 'laps', 'difficulty' }) do
      local cy = rowsTop + (i - 0.5) * rowH
      local focused = focus == row
      local off = disabled(row, l)
      local a = fade * (off and LOCKED_ALPHA or 1)
      local top, bottom = cy - boxH * 0.5, cy + boxH * 0.5
      drawRight(FONT_LABEL, labels[row], 32 * s, labelRight, cy, focused and FOCUS_COLOR or Style.LABEL_COLOR, a, s)
      if l[row] then
        drawText(FONT_TAG, 'PRESET', 18 * s, vec2(boxLeft + boxW + 16 * s, cy - 11 * s), Style.DIM_TEXT, fade * 0.8, s)
      end

      if row == 'mode' then
        local half = boxW * 0.5
        for k, opt in ipairs({ { 'standard', 'Standard', false }, { 'infinite', 'Infinite', true } }) do
          local p1 = vec2(boxLeft + (k - 1) * half, top)
          local p2 = vec2(boxLeft + k * half - (k == 1 and 6 * s or 0), bottom)
          local selected = state.infinite == opt[3]
          drawBox(p1, p2, a, s, selected, focused and selected)
          boxText(opt[2], p1, p2, a, s, selected)
          if not off then addHit(row, opt[1], p1, p2) end
        end
      elseif row == 'laps' then
        local minus1, minus2 = vec2(boxLeft, top), vec2(boxLeft + boxH, bottom)
        local plus1, plus2 = vec2(boxLeft + boxW - boxH, top), vec2(boxLeft + boxW, bottom)
        drawBox(minus1, minus2, a, s, false, focused)
        boxText('-', minus1, minus2, a, s, false, FONT_NUM, 40 * s)
        drawBox(plus1, plus2, a, s, false, focused)
        boxText('+', plus1, plus2, a, s, false, FONT_NUM, 40 * s)
        drawCentered(FONT_NUM, state.infinite and '∞' or tostring(state.laps), 52 * s, boxLeft + boxW * 0.5, cy,
          Style.CHROME_TOP, a, s, Style.CHROME_BOTTOM)
        if not off then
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
        if not off then addHit(row, 'slider', vec2(bar1.x - 14 * s, top), vec2(bar2.x + 14 * s, bottom)) end
      end
    end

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
