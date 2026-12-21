--[[
  Overtake and collision detection against AI traffic.

  A pass is judged along the track, not around the player: each AI car's gap is the
  difference in AC's own spline position (car.splinePosition), in meters. An overtake counts
  when the player goes from behind a car to ahead of it while that car is alongside: within
  ALONG_WINDOW_M along the track and at about the same height, with the player anywhere on the
  road or up to OVERTAKE_EDGE_MARGIN_M beyond either track edge (measured at the AI car's
  spline position, so the window follows the real road width). The player's heading doesn't
  matter, so wide lines, passes through the run-off and passing a whole group all count.

  Tunnels, bridges and crossing roads (e.g. Autumn Ring):
  - two cars at the same spot on different parts of the circuit have very different spline
    positions, so the along-track window ignores them;
  - a bridge right above the road is rejected by the height check;
  - a sudden jump in the gap (AC re-snapping a car onto another branch at a crossing) disarms
    that car instead of being read as a pass.

  A collision costs both score and clock time, and queues the exact "Hit Car" HUD wording
  confirmed from GT6_TimeRally2.mp4. Every rejected pass is logged with the reason.

  Cars are non-colliding from the grid until AI_GRACE_SECONDS after START (see holdGhosts).
]]

local Overtakes = {}

local sim = ac.getSim()

-- A car within this many meters ahead of or behind the player (along the track) is alongside.
local ALONG_WINDOW_M = 30
-- Bridges and tunnels sit well over this above or below the road.
local MAX_HEIGHT_DIFF_M = 4
-- Hysteresis, so a car exactly beside the player doesn't flicker between behind and ahead.
local PASS_MARGIN_M = 1
-- The gap can't plausibly close faster than this (m/s); anything faster is a spline re-snap.
local MAX_GAP_RATE = 150
-- Contact only counts as Hit Car this close.
local COLLISION_RANGE_M = 10
-- An AI car must be moving along the track at least this fast (m/s) for a pass to count.
local MIN_AI_FORWARD_SPEED = 1
-- Where the track has no usable width (same bounds and fallback as markers.lua), the road is
-- taken as this many meters either side of the AI spline.
local FALLBACK_HALF_WIDTH_M = 8

local function newState()
  return { armed = false, collided = false, everOvertaken = false, prevGap = nil }
end

-- Signed along-track gap in meters, positive when the player is ahead, wrapped so the
-- start/finish line doesn't read as a whole lap of distance.
local function trackGap(player, car)
  local d = player.splinePosition - car.splinePosition
  if d > 0.5 then d = d - 1 elseif d < -0.5 then d = d + 1 end
  return d * sim.trackLengthM
end

-- Meters the player is beyond the road edge (0 while on the road), at the AI car's own spline
-- position. trackCoordinateToWorld takes that progress directly, so a crossing road or a tunnel
-- can't snap it to another part of the circuit the way a nearest-point lookup could.
local function beyondEdge(player, car)
  local p = car.splinePosition
  local left = ac.trackCoordinateToWorld(vec3(-1, 0, p))
  local right = ac.trackCoordinateToWorld(vec3(1, 0, p))
  local ax, az = right.x - left.x, right.z - left.z
  local width = math.sqrt(ax * ax + az * az)
  if width < 2 or width > 60 then
    local center = ac.trackProgressToWorldCoordinate(p)
    local fwd = ac.trackProgressToWorldCoordinate(p + 2 / sim.trackLengthM) - center
    fwd.y = 0
    local across = fwd:cross(vec3(0, 1, 0)):normalize()
    local lateral = math.abs(math.dot(player.position - center, across))
    return math.max(0, lateral - FALLBACK_HALF_WIDTH_M)
  end
  local t = ((player.position.x - left.x) * ax + (player.position.z - left.z) * az) / (width * width)
  return math.max(0, -t, t - 1) * width
end

local function forwardSpeed(car)
  local p = car.splinePosition
  local dir = ac.trackProgressToWorldCoordinate(p + 2 / sim.trackLengthM) - ac.trackProgressToWorldCoordinate(p)
  return math.dot(car.velocity, dir:normalize())
end

function Overtakes.new(cfg, scoring, timer, hud, audio)
  local self = {
    cfg = cfg,
    carsState = {}, -- by AI car index
  }

  local function reject(index, reason)
    ac.log(string.format('Time Rally: pass on AI car #%d not counted: %s', index, reason))
  end

  local function countOvertake(index, side)
    scoring:onEvent('overtake', math.ceil(10 * scoring:multiplier()), 1, false)
    timer:addTime(self.cfg.OVERTAKE_TIME_BONUS)
    hud.addMessage('Overtake', 0, string.format('+%g', self.cfg.OVERTAKE_TIME_BONUS))
    audio.announce('Overtake')
    ac.log(string.format('Time Rally: overtook AI car #%d, %.1f m to the side', index, side))
  end

  -- AI grace period: car-to-car collisions are disabled from the grid until AI_GRACE_SECONDS
  -- after START, so a standing start can't get the player rammed. The cars stay visible and
  -- keep driving. Both the player and every AI car are ghosted, and the flag is re-applied
  -- every frame: AI Flood manages collisions on its own cars and would otherwise turn them
  -- back on (setting it once per car still left contact at the start).
  local graceLeft = self.cfg.AI_GRACE_SECONDS
  local graceOver = graceLeft <= 0

  function self:holdGhosts()
    if graceOver then return end
    for i = 0, sim.carsCount - 1 do
      physics.disableCarCollisions(i, true)
    end
  end

  -- Opponent strength/aggression override (AI_OVERRIDE). Applied once per AI slot and again
  -- when an AI Flood slot is recycled (justJumped), which resets the car's AI settings.
  local tuned = {} -- by AI car index

  function self:tuneAI()
    if not self.cfg.AI_OVERRIDE then return end
    local level = math.saturateN(self.cfg.AI_LEVEL_PCT / 100)
    -- A launcher's 100% aggression reads as 0.95 on the car (see SDK), so scale the same way.
    local aggression = math.saturateN(self.cfg.AI_AGGRESSION_PCT / 100) * 0.95
    for i = 1, sim.carsCount - 1 do
      local car = ac.getCar(i)
      if car and (not tuned[i] or car.justJumped) then
        physics.setAILevel(i, level)
        physics.setAIAggression(i, aggression)
        tuned[i] = true
      end
    end
  end

  function self:releaseGhosts()
    if graceOver then return end
    graceOver = true
    for i = 0, sim.carsCount - 1 do
      physics.disableCarCollisions(i, false)
    end
  end

  function self:update(dt, player)
    self:tuneAI()
    if not graceOver then
      graceLeft = graceLeft - dt
      if graceLeft <= 0 then
        self:releaseGhosts()
        ac.log('Time Rally: AI grace period over, AI collisions enabled')
      else
        self:holdGhosts()
      end
    end

    if self.cfg.ENABLE_OVERTAKE_BONUS ~= 1 then return end

    for i = 1, sim.carsCount - 1 do
      local car = ac.getCar(i)
      if car then
        -- AI Flood traffic recycles car slots: a car that drives off gets teleported back
        -- into the flow as effectively a brand new car in the same slot. car.justJumped fires
        -- for one frame on exactly that teleport, so treat the slot as a new car, including
        -- everOvertaken; otherwise a recycled slot could never be overtaken again.
        if not self.carsState[i] or car.justJumped then
          self.carsState[i] = newState()
        end
        local state = self.carsState[i]

        local gap = trackGap(player, car)
        local offset = car.position - player.position
        local horizontalSq = offset.x * offset.x + offset.z * offset.z
        local side = math.sqrt(math.max(0, horizontalSq - gap * gap))
        local sameRoad = math.abs(offset.y) < MAX_HEIGHT_DIFF_M
        -- Only measured for cars already close along the track and on the same level.
        local beyond = (math.abs(gap) < ALONG_WINDOW_M and sameRoad) and beyondEdge(player, car) or nil
        local alongside = beyond ~= nil and beyond <= self.cfg.OVERTAKE_EDGE_MARGIN_M
        local near = car.position:closerToThan(player.position, COLLISION_RANGE_M)
        local respawned = state.prevGap ~= nil and dt > 0 and math.abs(gap - state.prevGap) > MAX_GAP_RATE * dt + 2
        state.prevGap = gap

        -- Hitting traffic costs score and clock time, but never ends the run on its own;
        -- only catastrophic engine damage (checked in mode.lua) does that.
        if graceOver and near and sameRoad and car.collidedWith == 1 and not state.collided then
          scoring:onEvent('collision', -self.cfg.COLLISION_SCORE_PENALTY, 0, true)
          timer:applyPenalty(self.cfg.COLLISION_TIME_PENALTY)
          hud.addMessage('Hit Car', -1)
          state.collided = true
          ac.log(string.format('Time Rally: Hit Car (AI car #%d), engineLifeLeft %.2f', i, player.engineLifeLeft))
        end

        if respawned then
          if state.armed then reject(i, 'spline position jumped (crossing or tunnel)') end
          state.armed = false
        elseif alongside then
          if gap < -PASS_MARGIN_M then
            state.armed = true
          elseif gap > PASS_MARGIN_M and state.armed then
            state.armed = false
            if state.collided then
              reject(i, 'contact during the pass')
            elseif state.everOvertaken then
              reject(i, 'already overtaken this run')
            elseif forwardSpeed(car) < MIN_AI_FORWARD_SPEED then
              reject(i, 'car stopped or going the wrong way')
            else
              state.everOvertaken = true
              countOvertake(i, side)
            end
          end
        else
          -- Swinging wide while still behind keeps the car armed, so coming back into the
          -- window still counts; getting ahead out there doesn't.
          if state.armed and gap > PASS_MARGIN_M then
            reject(i, beyond and string.format('passed %.1f m beyond the track edge (window %g m)', beyond, self.cfg.OVERTAKE_EDGE_MARGIN_M)
              or string.format('passed outside the window (%.1f m height difference, %.1f m along the track)', offset.y, gap))
            state.armed = false
          elseif math.abs(gap) >= ALONG_WINDOW_M or not sameRoad then
            state.armed = false
          end
          if not state.armed and not near then state.collided = false end
        end
      end
    end
  end

  return self
end

return Overtakes
