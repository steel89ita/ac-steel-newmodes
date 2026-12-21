--[[
  GT6-style 3D markers: a "pin" sign on a post at each side of the road. Checkpoints use a
  yellow stopwatch sign (next checkpoint only), Speed Bonuses a light blue speedometer one
  (Markers.CHECKPOINT / Markers.SPEED_BONUS styles).

  The sign is drawn once into an ExtraCanvas (no image asset) and rendered as a fixed,
  upright quad facing along the track with render.shaderedQuad -- the same approach
  rally/mode.lua uses for its starting gate highlight. Positions are computed lazily per
  gate and cached, so later laps reuse them.
]]

local Markers = {}

local TEX_SIZE = vec2(256, 512)
local SIGN_WIDTH = 2.4
local SIGN_HEIGHT = 4.8
local EDGE_OFFSET = 2
local FADE_FAR = 900
local FADE_NEAR = 700
local BRIGHTNESS = 1.2

local BLACK = rgbm(0.03, 0.03, 0.03, 1)
local POST = rgbm(0.14, 0.14, 0.15, 1)

Markers.CHECKPOINT = { name = 'Time Rally checkpoint marker', color = rgbm(1, 0.85, 0, 1), icon = ui.Icons.Stopwatch }
Markers.SPEED_BONUS = { name = 'Time Rally speed bonus marker', color = rgbm(0.3, 0.75, 1, 1), icon = ui.Icons.Speedometer }

local function buildTexture(style)
  local cx, cy = TEX_SIZE.x * 0.5, 120
  return ui.ExtraCanvas(TEX_SIZE, 6):setName(style.name):clear(rgbm(0, 0, 0, 0)):update(function ()
    -- Post from the pin's tip to the ground.
    ui.drawRectFilled(vec2(cx - 9, 290), vec2(cx + 9, TEX_SIZE.y), POST)
    -- Pin: black outline, then the colored face inset into it.
    ui.drawCircleFilled(vec2(cx, cy), 114, BLACK, 64)
    ui.drawTriangleFilled(vec2(cx - 82, cy + 80), vec2(cx + 82, cy + 80), vec2(cx, 312), BLACK)
    ui.drawCircleFilled(vec2(cx, cy), 98, style.color, 64)
    ui.drawTriangleFilled(vec2(cx - 66, cy + 80), vec2(cx + 66, cy + 80), vec2(cx, 290), style.color)
    ui.drawIcon(style.icon, vec2(cx - 64, cy - 64), vec2(cx + 64, cy + 64), BLACK)
  end):mipsUpdate()
end

-- Ground point at each road edge (left, right) plus the shared across-track axis, so both
-- signs read left-to-right (unmirrored) for a driver approaching the gate.
local function computePlacement(gate)
  local edges = {}
  for i, side in ipairs({ -1, 1 }) do
    local edge = ac.trackCoordinateToWorld(vec3(side, 0, gate.progress))
    local d = edge:distance(gate.worldPos)
    if d < 1 or d > 60 then
      -- No usable track width here: fall back to 8 m either side of the gate line.
      edge = gate.worldPos + gate.startDelta:clone():normalize():scale(8 * side)
    end
    local out = edge - gate.worldPos
    out.y = 0
    local base = edge + out:normalize():scale(EDGE_OFFSET)
    local hit = vec3()
    if physics.raycastTrack(base + vec3(0, 20, 0), vec3(0, -1, 0), 60, hit) >= 0 then
      base.y = hit.y
    else
      base.y = edge.y
    end
    edges[i] = base
  end
  local across = edges[2] - edges[1]
  across.y = 0
  across:normalize()
  return { bases = edges, halfWidth = across:scale(SIGN_WIDTH * 0.5) }
end

function Markers.new(style)
  local self = {}

  local texture = buildTexture(style or Markers.CHECKPOINT)
  local up = vec3(0, SIGN_HEIGHT, 0)
  -- Reused every frame (see render.shaderedQuad docs: don't add new keys later).
  local quad = {
    p1 = vec3(), p2 = vec3(), p3 = vec3(), p4 = vec3(),
    textures = { txSign = texture },
    values = { gAlpha = 1, gBrightness = BRIGHTNESS },
    shader = [[
      float4 main(PS_IN pin) {
        float4 c = txSign.Sample(samAnisotropic, pin.Tex);
        float3 col = USE_LINEAR_COLOR_SPACE ? pow(max(c.rgb, 0), 2.2) : c.rgb;
        return pin.ApplyFog(float4(col * gWhiteRefPoint * gBrightness, c.a * gAlpha));
      }
    ]],
  }

  function self:draw(gate, carPos)
    if not gate then return end
    local alpha = math.saturateN((FADE_FAR - carPos:distance(gate.worldPos)) / (FADE_FAR - FADE_NEAR))
    if alpha <= 0 then return end
    if not gate.marker then
      gate.marker = computePlacement(gate)
    end

    render.setBlendMode(render.BlendMode.AlphaBlend)
    render.setCullMode(render.CullMode.None)
    render.setDepthMode(render.DepthMode.ReadOnly)
    quad.values.gAlpha = alpha
    local hw = gate.marker.halfWidth
    for _, base in ipairs(gate.marker.bases) do
      if render.isVisible(base + up * 0.5, SIGN_HEIGHT * 0.6, false) then
        quad.p1:set(base):sub(hw):add(up)
        quad.p2:set(base):add(hw):add(up)
        quad.p3:set(base):add(hw)
        quad.p4:set(base):sub(hw)
        render.shaderedQuad(quad)
      end
    end
  end

  return self
end

return Markers
