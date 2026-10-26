--[[
  HUD modeled element by element on GT6's Sierra Time Rally (user screenshots + frames from
  GT6_TimeRally*.mp4):
  - Center column, under the mirror: small "Score" label, chrome italic score, and the big
    chrome countdown below it, all centered on the middle of the screen.
  - Right of the score: slanted dark Combo panel with a coloured "x 5.8" pill and the big
    coloured overtake streak number. Hidden until the streak reaches 1.
  - Right of the countdown: event popups ("+1 Overtake", "+50 Time Extended", "Hit Car", ...).
  - Top-left: Section n/N. Top-right: Total Time, Best Score. Right side: Target tiers.

  Drawn straight into drawUI's full-screen canvas at absolute positions (like rally/mode.lua),
  laid out at 1080p and scaled to the actual window height, using the bundled Host Grotesk.
]]

local Format = require('format')
local Style = require('style')

local Hud = {}

local FONT_NUM = Style.FONT_NUM
local FONT_TAG = Style.FONT_TAG
local FONT_LABEL = Style.FONT_LABEL

local MESSAGE_LIFETIME = 2.5
local MESSAGE_FADE = 0.6
local MESSAGE_ENTER = 0.35
local MESSAGE_RISE = 36
local MAX_MESSAGES = 3

local CHROME_TOP = Style.CHROME_TOP
local CHROME_BOTTOM = Style.CHROME_BOTTOM
local URGENT_TOP = Style.URGENT_TOP
local URGENT_BOTTOM = Style.URGENT_BOTTOM
local LABEL_COLOR = Style.LABEL_COLOR
local POSITIVE_LABEL = Style.POSITIVE_LABEL
local NEGATIVE_LABEL = Style.NEGATIVE_LABEL
local PANEL_COLOR = Style.PANEL_COLOR
local PANEL_EDGE = Style.PANEL_EDGE
local TAG_TEXT = Style.TAG_TEXT
local DIM_TEXT = Style.DIM_TEXT

local TIERS = Style.TIERS

local BAR_TOP = rgbm(1, 0.8, 0.4, 1)
local BAR_BOTTOM = rgbm(0.95, 0.42, 0.04, 1)

local measure = Style.measure
local drawText = Style.drawText

-- Yellow at low streaks, orange around 50, red at 100+ (GT6 shows a yellow pill at 26 and an
-- orange one at 48; exact thresholds unknown, so this is a smooth approximation).
local function comboColor(streak)
  local t = math.saturateN(streak / 100)
  if t < 0.5 then
    return rgbm(1, math.lerp(0.86, 0.5, t / 0.5), 0.05, 1)
  end
  local k = (t - 0.5) / 0.5
  return rgbm(1, math.lerp(0.5, 0.2, k), math.lerp(0.05, 0.08, k), 1)
end

function Hud.new(cfg, storage)
  local self = {
    cfg = cfg,
    storage = storage,
    messages = {},
    -- Smoothed checkpoint progress bar fill, snapped when the target checkpoint changes.
    barProgress = 0,
    barGate = nil,
  }

  -- label: small text ("Overtake", "Time Extended", "Hit Car"); mood: 1/0 positive, -1
  -- negative; value: optional big italic prefix such as '+1' or '+50'.
  function self.addMessage(label, mood, value)
    if not storage.showPopups then return end
    table.insert(self.messages, 1, { label = label, value = value, mood = mood, age = 0, currentPos = 1 })
    while #self.messages > MAX_MESSAGES do
      table.remove(self.messages)
    end
  end

  local function updateMessages(dt)
    for i = #self.messages, 1, -1 do
      local m = self.messages[i]
      m.age = m.age + dt
      if m.age > MESSAGE_LIFETIME then
        table.remove(self.messages, i)
      end
    end
    for i, m in ipairs(self.messages) do
      m.currentPos = math.applyLag(m.currentPos, i, 0.8, dt)
    end
  end

  local function drawRight(font, str, size, rightX, y, color, s, gradientBottom)
    local m = measure(font, str, size)
    drawText(font, str, size, vec2(rightX - m.x, y), color, 1, s, gradientBottom)
    return m
  end

  local function drawCenterColumn(ctx, W, H, s)
    local cx = W * 0.5
    local labelSize = 22 * s
    local scoreSize = 56 * s
    local countdownSize = 104 * s
    -- Near the top of the screen, roughly where AC's own start-message bar sits.
    local yTop = H * 0.07

    -- Score
    local scoreStr = Format.thousands(ctx.scoring.score)
    local labelM = measure(FONT_LABEL, 'Score', labelSize)
    local scoreM = measure(FONT_NUM, scoreStr, scoreSize)
    local scorePos = vec2(cx - scoreM.x * 0.5, yTop + labelM.y * 0.78)
    drawText(FONT_LABEL, 'Score', labelSize, vec2(cx - labelM.x * 0.5, yTop), LABEL_COLOR, 1, s)
    drawText(FONT_NUM, scoreStr, scoreSize, scorePos, CHROME_TOP, 1, s, CHROME_BOTTOM)

    -- Countdown: whole seconds like GT6, turning red and pulsing for the last 10 seconds.
    local timeRemaining = math.max(0, ctx.timer.timeRemaining)
    local cdStr = tostring(math.ceil(timeRemaining))
    local cdM = measure(FONT_NUM, cdStr, countdownSize)
    local cdPos = vec2(cx - cdM.x * 0.5, scorePos.y + scoreM.y * 0.72)
    if timeRemaining < 10 then
      -- Real time, not sim time: a track's time-of-day multiplier would otherwise speed it up.
      local pulse = 0.75 + 0.25 * math.sin(os.preciseClock() * 8)
      drawText(FONT_NUM, cdStr, countdownSize, cdPos, URGENT_TOP, pulse, s, URGENT_BOTTOM)
    else
      drawText(FONT_NUM, cdStr, countdownSize, cdPos, CHROME_TOP, 1, s, CHROME_BOTTOM)
    end

    -- Combo panel, anchored right of the widest expected score so it never jumps around.
    local streak = ctx.scoring.comboStreak
    if streak >= 1 then
      local col = comboColor(streak)
      local maxScoreW = measure(FONT_NUM, '9,999,999', scoreSize).x
      local left = cx + maxScoreW * 0.5 + 14 * s
      local top = yTop - 2 * s
      local bottom = scorePos.y + scoreM.y * 0.92
      local width = 250 * s
      local slant = (bottom - top) * 0.2
      ui.drawQuadFilled(vec2(left + slant, top), vec2(left + slant + width, top), vec2(left + width, bottom), vec2(left, bottom), PANEL_COLOR)
      ui.drawLine(vec2(left + slant, top), vec2(left + slant + width, top), PANEL_EDGE, 1.5 * s)

      drawText(FONT_LABEL, 'Combo', labelSize, vec2(left + slant + 12 * s, top + 1 * s), LABEL_COLOR, 1, s)

      local tagStr = string.format('× %.1f', ctx.scoring:multiplier())
      local tagSize = 24 * s
      local tagM = measure(FONT_TAG, tagStr, tagSize)
      local pad = vec2(9 * s, 1 * s)
      local tagPos = vec2(left + 16 * s, bottom - tagM.y - pad.y * 2 - 12 * s)
      ui.drawRectFilled(tagPos, tagPos + tagM + pad * 2, col, 4 * s)
      ui.pushDWriteFont(FONT_TAG)
      ui.dwriteDrawText(tagStr, tagSize, tagPos + pad, TAG_TEXT)
      ui.popDWriteFont()

      local numStr = tostring(streak)
      local numSize = 66 * s
      local numM = measure(FONT_NUM, numStr, numSize)
      local numPos = vec2(tagPos.x + tagM.x + pad.x * 2 + 16 * s, bottom - numM.y * 0.95)
      drawText(FONT_NUM, numStr, numSize, numPos, rgbm(1, math.min(1, col.g + 0.3), 0.35, 1), 1, s, col)
    end

    -- Popups to the right of the countdown, newest on top. Like GT6, each one rises into
    -- place from below while fading in (ease-out), then fades out at the end of its life.
    local popX = cdPos.x + cdM.x + 18 * s
    local popY = cdPos.y + cdM.y * 0.28
    local lineH = 40 * s
    for _, m in ipairs(self.messages) do
      local enter = 1 - (1 - math.saturateN(m.age / MESSAGE_ENTER)) ^ 3
      local alpha = math.min(enter, math.saturateN((MESSAGE_LIFETIME - m.age) / MESSAGE_FADE))
      local x = popX
      local y = popY + (m.currentPos - 1) * lineH + (1 - enter) * MESSAGE_RISE * s
      local labelCol = m.mood == -1 and NEGATIVE_LABEL or POSITIVE_LABEL
      if m.value then
        local valueSize = 40 * s
        local valueM = measure(FONT_NUM, m.value, valueSize)
        drawText(FONT_NUM, m.value, valueSize, vec2(x, y), CHROME_TOP, alpha, s, CHROME_BOTTOM)
        local lM = measure(FONT_LABEL, m.label, labelSize)
        drawText(FONT_LABEL, m.label, labelSize, vec2(x + valueM.x + 8 * s, y + valueM.y - lM.y - 4 * s), labelCol, alpha, s)
      else
        drawText(FONT_TAG, m.label, 28 * s, vec2(x, y + 6 * s), labelCol, alpha, s)
      end
    end
  end

  local function drawCorners(ctx, W, H, s)
    local margin = 28 * s
    local labelSize = 22 * s

    -- Top-left: Section n/N.
    local secM = measure(FONT_LABEL, 'Section', labelSize)
    drawText(FONT_LABEL, 'Section', labelSize, vec2(margin, margin), LABEL_COLOR, 1, s)
    local cur = tostring(ctx.gateIndex)
    local curSize = 46 * s
    local curM = measure(FONT_NUM, cur, curSize)
    local secY = margin + secM.y * 0.8
    drawText(FONT_NUM, cur, curSize, vec2(margin + 4 * s, secY), CHROME_TOP, 1, s, CHROME_BOTTOM)
    local totStr = '/' .. ctx.gateCount
    local totSize = 26 * s
    local totM = measure(FONT_NUM, totStr, totSize)
    drawText(FONT_NUM, totStr, totSize, vec2(margin + 4 * s + curM.x + 2 * s, secY + curM.y - totM.y - 6 * s), CHROME_TOP, 1, s, CHROME_BOTTOM)

    -- Progress toward the next checkpoint: slanted dark track with an orange gradient fill.
    local barTop = secY + curM.y * 0.9
    local barH = 12 * s
    local barW = 240 * s
    local barSlant = barH * 0.8
    local barBottom = barTop + barH
    ui.drawQuadFilled(vec2(margin + barSlant, barTop), vec2(margin + barSlant + barW, barTop), vec2(margin + barW, barBottom), vec2(margin, barBottom), PANEL_COLOR)
    local fillW = barW * self.barProgress
    if fillW > 0.5 then
      ui.beginGradientShade()
      ui.drawQuadFilled(vec2(margin + barSlant, barTop), vec2(margin + barSlant + fillW, barTop), vec2(margin + fillW, barBottom), vec2(margin, barBottom), rgbm.colors.white)
      ui.endGradientShade(vec2(0, barTop), vec2(0, barBottom), BAR_TOP, BAR_BOTTOM)
    end
    ui.drawLine(vec2(margin + barSlant, barTop), vec2(margin + barSlant + barW, barTop), PANEL_EDGE, 1.5 * s)

    -- Lap counter, for multi-lap and infinite runs (no total there), plus the shrinking
    -- time bonus in infinite mode.
    if ctx.laps > 1 or ctx.infinite then
      local lapY = barBottom + 8 * s
      local lapM = measure(FONT_LABEL, 'Lap', labelSize)
      drawText(FONT_LABEL, 'Lap', labelSize, vec2(margin, lapY), LABEL_COLOR, 1, s)
      local lapStr = ctx.infinite and tostring(ctx.lap) or string.format('%d/%d', ctx.lap, ctx.laps)
      local lapNumM = measure(FONT_NUM, lapStr, 30 * s)
      drawText(FONT_NUM, lapStr, 30 * s, vec2(margin + lapM.x + 8 * s, lapY - 4 * s), CHROME_TOP, 1, s, CHROME_BOTTOM)
      if ctx.infinite then
        local bonusY = lapY + lapNumM.y * 0.95
        local bonusM = measure(FONT_LABEL, 'Extension', labelSize)
        drawText(FONT_LABEL, 'Extension', labelSize, vec2(margin, bonusY), LABEL_COLOR, 1, s)
        drawText(FONT_NUM, string.format('%.0f%%', ctx.timer.bonusScale * 100), 30 * s, vec2(margin + bonusM.x + 8 * s, bonusY - 4 * s), CHROME_TOP, 1, s, CHROME_BOTTOM)
      end
    end

    -- Top-right: Total Time and Best Score (record-keeping only, never a fail condition).
    local rx = W - margin
    local y = margin
    local m = drawRight(FONT_LABEL, 'Total Time', labelSize, rx, y, LABEL_COLOR, s)
    y = y + m.y * 0.8
    m = drawRight(FONT_NUM, ac.lapTimeToString(math.max(0, ctx.timer.elapsedRunTime) * 1e3), 30 * s, rx, y, CHROME_TOP, s, CHROME_BOTTOM)
    y = y + m.y * 0.95
    m = drawRight(FONT_LABEL, 'Best Score', labelSize, rx, y, LABEL_COLOR, s)
    y = y + m.y * 0.8
    drawRight(FONT_NUM, Format.thousands(ctx.bestScore or 0), 30 * s, rx, y, CHROME_TOP, s, CHROME_BOTTOM)

    -- Right side: Target tiers, lit up once the running score passes them. Infinite runs
    -- have no targets.
    if not ctx.targets then return end
    y = H * 0.27
    m = drawRight(FONT_LABEL, 'Target', labelSize, rx, y, LABEL_COLOR, s)
    y = y + m.y * 0.9
    local tierSize = 26 * s
    for _, tier in ipairs(TIERS) do
      local value = ctx.targets[tier.key]
      local str = Format.thousands(value)
      local tm = drawRight(FONT_NUM, str, tierSize, rx, y, ctx.scoring.score >= value and tier.color or DIM_TEXT, s)
      ui.drawCircleFilled(vec2(rx - tm.x - 14 * s, y + tm.y * 0.55), 6 * s, tier.color, 16)
      y = y + tm.y * 0.95
    end
  end

  -- GT6-style launch countdown ("3", "2", "1", "START") at screen center: each step pops in
  -- (shrinking from 135% with a quick fade-in) and fades out before the next one.
  local function drawCountdown(cd, W, H, s)
    local isStart = cd.label == 'START'
    local pop = 1 - (1 - math.saturateN(cd.age / 0.15)) ^ 3
    local fadeOut = math.saturateN((cd.duration - cd.age) / (isStart and 0.35 or 0.25))
    local alpha = math.min(pop, fadeOut)
    if alpha <= 0 then return end
    local size = (isStart and 130 or 190) * s * (1 + 0.35 * (1 - pop))
    local m = measure(FONT_NUM, cd.label, size)
    drawText(FONT_NUM, cd.label, size, vec2(W * 0.5 - m.x * 0.5, H * 0.45 - m.y * 0.5), CHROME_TOP, alpha, s, CHROME_BOTTOM)
  end

  function self:draw(ctx)
    local dt = ac.getUI().dt
    updateMessages(dt)
    local gateKey = ctx.lap * 10000 + ctx.gateIndex
    if gateKey ~= self.barGate then
      self.barGate = gateKey
      self.barProgress = ctx.gateProgress
    else
      self.barProgress = math.applyLag(self.barProgress, ctx.gateProgress, 0.8, dt)
    end
    if not self.storage.showHud then return end

    local size = ui.windowSize()
    local s = size.y / 1080
    drawCenterColumn(ctx, size.x, size.y, s)
    drawCorners(ctx, size.x, size.y, s)
    if ctx.countdown then
      drawCountdown(ctx.countdown, size.x, size.y, s)
    end
  end

  return self
end

return Hud
