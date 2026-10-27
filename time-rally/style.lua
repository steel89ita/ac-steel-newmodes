--[[
  Shared GT6 look for the race HUD (hud.lua), the results screen (results.lua) and the start
  menu (startmenu.lua): bundled
  Host Grotesk fonts, chrome numeral colours, medal tier colours and outlined text drawing.
]]

local Style = {}

Style.FONT_NUM = 'Host Grotesk:fonts;Weight=UltraBold;Style=Italic'
Style.FONT_TAG = 'Host Grotesk:fonts;Weight=Bold;Style=Italic'
Style.FONT_LABEL = 'Host Grotesk:fonts;Weight=SemiBold'

Style.CHROME_TOP = rgbm(1, 1, 1, 1)
Style.CHROME_BOTTOM = rgbm(0.66, 0.73, 0.82, 1)
Style.URGENT_TOP = rgbm(1, 0.72, 0.62, 1)
Style.URGENT_BOTTOM = rgbm(0.9, 0.12, 0.08, 1)
Style.LABEL_COLOR = rgbm(0.95, 0.96, 0.98, 1)
Style.POSITIVE_LABEL = rgbm(0.55, 0.78, 1, 1)
Style.NEGATIVE_LABEL = rgbm(1, 0.38, 0.28, 1)
Style.PANEL_COLOR = rgbm(0.09, 0.1, 0.12, 0.72)
Style.PANEL_EDGE = rgbm(1, 1, 1, 0.18)
Style.TAG_TEXT = rgbm(0.05, 0.05, 0.05, 1)
Style.DIM_TEXT = rgbm(0.6, 0.62, 0.66, 1)

Style.TIERS = {
  { key = 'gold', label = 'Gold', color = rgbm(1, 0.82, 0.2, 1) },
  { key = 'silver', label = 'Silver', color = rgbm(0.82, 0.84, 0.9, 1) },
  { key = 'bronze', label = 'Bronze', color = rgbm(0.82, 0.52, 0.26, 1) },
}

function Style.measure(font, str, size)
  ui.pushDWriteFont(font)
  local v = ui.measureDWriteText(str, size)
  ui.popDWriteFont()
  return v
end

-- Text with a thin dark outline and drop shadow so it reads on any background. With
-- gradientBottom set, the glyphs get a vertical top->bottom gradient (GT6's chrome numerals).
function Style.drawText(font, str, size, pos, color, alpha, s, gradientBottom)
  local o = 1.5 * s
  local dark = rgbm(0, 0, 0, 0.55 * alpha)
  ui.pushDWriteFont(font)
  ui.dwriteDrawText(str, size, pos + vec2(o * 1.5, o * 2), rgbm(0, 0, 0, 0.45 * alpha))
  ui.dwriteDrawText(str, size, pos + vec2(o, 0), dark)
  ui.dwriteDrawText(str, size, pos + vec2(-o, 0), dark)
  ui.dwriteDrawText(str, size, pos + vec2(0, o), dark)
  ui.dwriteDrawText(str, size, pos + vec2(0, -o), dark)
  if gradientBottom then
    local h = ui.measureDWriteText(str, size).y
    ui.beginGradientShade()
    ui.dwriteDrawText(str, size, pos, rgbm(1, 1, 1, alpha))
    ui.endGradientShade(pos + vec2(0, h * 0.2), pos + vec2(0, h * 0.85), color, gradientBottom)
  else
    ui.dwriteDrawText(str, size, pos, rgbm(color.r, color.g, color.b, color.mult * alpha))
  end
  ui.popDWriteFont()
end

-- Full-screen helpers shared by the results screen (results.lua) and the start menu
-- (startmenu.lua), both of which fade everything in with one alpha.

function Style.withAlpha(c, alpha)
  return rgbm(c.r, c.g, c.b, c.mult * alpha)
end

-- Style.drawText only fades plain text; gradient colours get the alpha baked in here so
-- chrome numerals fade in too.
function Style.drawFaded(font, str, size, pos, color, alpha, s, gradientBottom)
  if gradientBottom then
    Style.drawText(font, str, size, pos, Style.withAlpha(color, alpha), alpha, s, Style.withAlpha(gradientBottom, alpha))
  else
    Style.drawText(font, str, size, pos, color, alpha, s)
  end
end

function Style.drawRight(font, str, size, rightX, centerY, color, alpha, s, gradientBottom)
  local m = Style.measure(font, str, size)
  Style.drawFaded(font, str, size, vec2(rightX - m.x, centerY - m.y * 0.5), color, alpha, s, gradientBottom)
end

function Style.drawCentered(font, str, size, cx, centerY, color, alpha, s, gradientBottom)
  local m = Style.measure(font, str, size)
  Style.drawFaded(font, str, size, vec2(cx - m.x * 0.5, centerY - m.y * 0.5), color, alpha, s, gradientBottom)
  return m
end

-- Dark top-to-bottom backdrop behind a full-screen overlay.
function Style.drawBackdrop(W, H, fade)
  ui.drawRectFilledMultiColor(vec2(0, 0), vec2(W, H), rgbm(0, 0, 0, 0.6 * fade), rgbm(0, 0, 0, 0.6 * fade),
    rgbm(0, 0, 0, 0.35 * fade), rgbm(0, 0, 0, 0.35 * fade))
end

return Style
