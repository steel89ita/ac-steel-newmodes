--[[
  GT6-style end-of-run results, drawn over the live scene before CSP's own results screen
  takes over (mode.lua delays ac.endSession until this is dismissed):

    Congratulations!
              Score                              1,119,392
     Time Remaining     48  ×10,000                480,000
     Overtake Count     60   ×5,000                300,000
         Max. Combo     60   ×2,000                120,000
            Perfect                                200,000
    -------------------------------------------------------
                          2,219,392

  Rows reveal one at a time with their points counting up, then the total counts up with a
  pop, then the medal. Enter/Space/click/gamepad A skips to the full breakdown; once it's
  all shown, another press (or AUTO_CONTINUE seconds) dismisses it. Real time throughout,
  like hud.lua's pulse, so a track's time-of-day multiplier can't speed it up.
]]

local Format = require('format')
local Style = require('style')

local Results = {}

local FONT_NUM = Style.FONT_NUM
local FONT_TAG = Style.FONT_TAG
local FONT_LABEL = Style.FONT_LABEL

local FADE_IN = 0.4
local ROW_START = 0.6
local ROW_STEP = 0.45
local ROW_ENTER = 0.3
local ROW_SLIDE = 40
local COUNT_TIME = 0.5
local TOTAL_DELAY = 0.6
local TOTAL_COUNT_TIME = 0.9
local TOTAL_POP = 0.3
local AUTO_CONTINUE = 20

local HEADERS = {
  finished = 'Congratulations!',
  timeout = 'Time Up',
  crashed = 'Car Wrecked',
  maxDuration = 'Time Limit Reached',
  pits = 'Out of track!',
}
-- Failed runs get their header in a red take on the count numerals' blue gradient.
local FAILED = { timeout = true, crashed = true, pits = true }

local COUNT_TOP = rgbm(0.78, 0.9, 1, 1)
local COUNT_BOTTOM = rgbm(0.3, 0.58, 1, 1)
local FAIL_TOP = rgbm(1, 0.8, 0.78, 1)
local FAIL_BOTTOM = rgbm(1, 0.22, 0.18, 1)
local MULT_COLOR = rgbm(0.86, 0.88, 0.92, 1)
local BEST_COLOR = Style.TIERS[1].color

local function easeOut(t)
  return 1 - (1 - math.saturateN(t)) ^ 3
end

local function withAlpha(c, alpha)
  return rgbm(c.r, c.g, c.b, c.mult * alpha)
end

-- Style.drawText only fades plain text; gradient colours get the alpha baked in here so
-- chrome numerals fade in too.
local function drawText(font, str, size, pos, color, alpha, s, gradientBottom)
  if gradientBottom then
    Style.drawText(font, str, size, pos, withAlpha(color, alpha), alpha, s, withAlpha(gradientBottom, alpha))
  else
    Style.drawText(font, str, size, pos, color, alpha, s)
  end
end

local function drawRight(font, str, size, rightX, centerY, color, alpha, s, gradientBottom)
  local m = Style.measure(font, str, size)
  drawText(font, str, size, vec2(rightX - m.x, centerY - m.y * 0.5), color, alpha, s, gradientBottom)
end

local function drawCentered(font, str, size, cx, centerY, color, alpha, s, gradientBottom)
  local m = Style.measure(font, str, size)
  drawText(font, str, size, vec2(cx - m.x * 0.5, centerY - m.y * 0.5), color, alpha, s, gradientBottom)
  return m
end

function Results.new(cfg)
  local self = {
    active = false,
    done = false,
  }

  local rows, info
  local startClock, revealEnd, revealedAt
  local skipped = false
  local padHeld = true

  -- r: computeResults() table; meta: { reason, tierLabel, infinite, lost, isNewBest, laps,
  -- distanceKm, elapsed }.
  function self:show(r, meta)
    info = meta
    info.total = r.total
    rows = { { label = 'Score', points = r.score } }
    if not meta.infinite and not meta.lost then
      rows[#rows + 1] = { label = 'Time Remaining', count = r.timeLeft, mult = cfg.TIME_REMAINING_POINTS, points = r.timeLeftPoints }
    end
    rows[#rows + 1] = { label = 'Overtake Count', count = r.overtakes, mult = cfg.OVERTAKE_COUNT_POINTS, points = r.overtakePoints }
    rows[#rows + 1] = { label = 'Max. Combo', count = r.maxCombo, mult = cfg.MAX_COMBO_POINTS, points = r.maxComboPoints }
    if r.perfect then
      rows[#rows + 1] = { label = 'Perfect', points = r.perfectPoints }
    end
    for i, row in ipairs(rows) do
      row.start = ROW_START + (i - 1) * ROW_STEP
    end
    info.totalStart = rows[#rows].start + COUNT_TIME + TOTAL_DELAY
    revealEnd = info.totalStart + TOTAL_COUNT_TIME
    startClock = os.preciseClock()
    revealedAt = nil
    skipped = false
    padHeld = true
    self.active = true
    self.done = false
  end

  local function elapsed()
    return skipped and math.huge or os.preciseClock() - startClock
  end

  -- Called every frame from script.update, so auto-continue still fires even while the
  -- screen isn't being drawn (pause menu, replay).
  function self:update()
    if not self.active or self.done then return end
    if not revealedAt and elapsed() >= revealEnd then
      revealedAt = os.preciseClock()
    end
    if revealedAt and os.preciseClock() - revealedAt > AUTO_CONTINUE then
      self.done = true
    end
  end

  local function pressed()
    local pad = ac.isGamepadButtonPressed(0, ac.GamepadButton.A)
    local padEdge = pad and not padHeld
    padHeld = pad
    return ui.keyboardButtonPressed(ui.KeyIndex.Return, false)
      or ui.keyboardButtonPressed(ui.KeyIndex.Space, false)
      or ui.mouseClicked()
      or padEdge
  end

  local function drawMedalLine(cx, centerY, alpha, s)
    local size = 32 * s
    if info.infinite then
      local str = string.format('Laps %d  ·  %.1f km  ·  %s', info.laps, info.distanceKm, ac.lapTimeToString(info.elapsed * 1e3))
      drawCentered(FONT_TAG, str, size, cx, centerY, Style.LABEL_COLOR, alpha, s)
      return
    end
    local tierColor
    for _, tier in ipairs(Style.TIERS) do
      if tier.label == info.tierLabel then tierColor = tier.color end
    end
    local str = tierColor and (info.tierLabel .. ' Medal') or info.tierLabel
    local m = Style.measure(FONT_TAG, str, size)
    local dotR = tierColor and 10 * s or 0
    local gap = tierColor and 12 * s or 0
    local left = cx - (m.x + dotR * 2 + gap) * 0.5
    if tierColor then
      ui.drawCircleFilled(vec2(left + dotR, centerY), dotR, withAlpha(tierColor, alpha), 20)
    end
    drawText(FONT_TAG, str, size, vec2(left + dotR * 2 + gap, centerY - m.y * 0.5), tierColor or Style.DIM_TEXT, alpha, s)
  end

  function self:draw()
    if not self.active or self.done then return end
    if pressed() then
      if revealedAt then
        self.done = true
        return
      end
      skipped = true
    end

    local t = elapsed()
    local size = ui.windowSize()
    local W, H = size.x, size.y
    local s = H / 1080
    local cx = W * 0.5
    local fade = easeOut(t / FADE_IN)

    ui.drawRectFilledMultiColor(vec2(0, 0), vec2(W, H), rgbm(0, 0, 0, 0.6 * fade), rgbm(0, 0, 0, 0.6 * fade),
      rgbm(0, 0, 0, 0.35 * fade), rgbm(0, 0, 0, 0.35 * fade))

    -- Header drops in from slightly above.
    local headerSize = 96 * s
    local headerStr = HEADERS[info.reason] or 'Results'
    local headerM = Style.measure(FONT_NUM, headerStr, headerSize)
    local failed = FAILED[info.reason]
    drawText(FONT_NUM, headerStr, headerSize, vec2(cx - headerM.x * 0.5, 40 * s - (1 - fade) * 20 * s),
      failed and FAIL_TOP or Style.CHROME_TOP, fade, s, failed and FAIL_BOTTOM or Style.CHROME_BOTTOM)

    -- Breakdown rows.
    local rowsTop = 230 * s
    local rowH = 74 * s
    local labelRight = cx - 380 * s
    local countRight = cx - 150 * s
    local multLeft = cx - 130 * s
    local pointsRight = cx + 560 * s
    for i, row in ipairs(rows) do
      local a = easeOut((t - row.start) / ROW_ENTER)
      if a > 0 then
        local dx = -(1 - a) * ROW_SLIDE * s
        local cy = rowsTop + (i - 0.5) * rowH
        drawRight(FONT_LABEL, row.label, 32 * s, labelRight + dx, cy, Style.LABEL_COLOR, a, s)
        if row.count then
          drawRight(FONT_NUM, tostring(row.count), 60 * s, countRight + dx, cy, COUNT_TOP, a, s, COUNT_BOTTOM)
          local multStr = '×' .. Format.thousands(row.mult)
          local multM = Style.measure(FONT_TAG, multStr, 26 * s)
          drawText(FONT_TAG, multStr, 26 * s, vec2(multLeft + dx, cy - multM.y * 0.5 + 6 * s), MULT_COLOR, a, s)
        end
        local shown = row.points * easeOut((t - row.start) / COUNT_TIME)
        drawRight(FONT_NUM, Format.thousands(shown), 60 * s, pointsRight + dx, cy, Style.CHROME_TOP, a, s, Style.CHROME_BOTTOM)
      end
    end

    -- Divider sweeps out left to right just before the total.
    local dividerY = rowsTop + #rows * rowH + 14 * s
    local divA = easeOut((t - (info.totalStart - TOTAL_DELAY * 0.5)) / 0.3)
    if divA > 0 then
      local x1 = cx - 640 * s
      ui.drawLine(vec2(x1, dividerY), vec2(math.lerp(x1, pointsRight, divA), dividerY), rgbm(1, 1, 1, 0.9 * divA), 3 * s)
    end

    -- Total counts up, then pops when it lands.
    local totalT = t - info.totalStart
    if totalT > 0 then
      local totalSize = 136 * s
      local baseM = Style.measure(FONT_NUM, Format.thousands(info.total), totalSize)
      local landed = t - revealEnd
      local pop = landed > 0 and 1 + 0.12 * math.sin(math.pi * math.saturateN(landed / TOTAL_POP)) or 1
      local shown = info.total * easeOut(totalT / TOTAL_COUNT_TIME)
      local totalCenterY = dividerY + 20 * s + baseM.y * 0.5
      drawCentered(FONT_NUM, Format.thousands(shown), totalSize * pop, cx, totalCenterY, Style.CHROME_TOP,
        easeOut(totalT / 0.2), s, Style.CHROME_BOTTOM)

      -- Medal (or infinite-run stats) and New Best once the total has landed.
      local after = easeOut(landed / 0.3)
      if after > 0 then
        local lineY = totalCenterY + baseM.y * 0.5 + 26 * s
        drawMedalLine(cx, lineY, after, s)
        if info.isNewBest then
          drawCentered(FONT_TAG, 'New Best Score', 28 * s, cx, lineY + 44 * s, BEST_COLOR, after, s)
        end
      end
    end

    if revealedAt then
      local pulse = 0.65 + 0.25 * math.sin(os.preciseClock() * 3)
      drawCentered(FONT_LABEL, 'Press Enter or click to continue', 22 * s, cx, H - 60 * s, Style.DIM_TEXT, pulse, s)
    end
  end

  return self
end

return Results
