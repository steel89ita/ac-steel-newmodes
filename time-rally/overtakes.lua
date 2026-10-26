--[[
  Overtake and collision detection against AI traffic.

  A pass is judged along the track, not around the player: each AI car's gap is the
  difference in AC's own spline position (car.splinePosition), in meters. An overtake counts
  when the player goes from behind a car to ahead of it while that car is alongside: within
  ALONG_WINDOW_M along the track, OVERTAKE_RANGE_M to the side and at about the same height.
  The player's heading doesn't matter, so wide lines, passes through the run-off and passing a
  whole group in one move all count.

  Tunnels, bridges and crossing roads (e.g. Autumn Ring):
  - two cars at the same spot on different parts of the circuit have very different spline
    positions, so the along-track window ignores them;
  - a bridge right above the road is rejected by the height check;
  - a sudden jump in the gap (AC re-snapping a car onto another branch at a crossing) disarms
    that car instead of being read as a pass.

  A collision costs both score and clock time, and queues the exact "Hit Car" HUD wording
  confirmed from GT6_TimeRally2.mp4. Every rejected pass is logged with the reason.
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

  function self:update(dt, player)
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
        local alongside = math.abs(gap) < ALONG_WINDOW_M and side < self.cfg.OVERTAKE_RANGE_M and sameRoad
        local near = car.position:closerToThan(player.position, COLLISION_RANGE_M)
        local respawned = state.prevGap ~= nil and dt > 0 and math.abs(gap - state.prevGap) > MAX_GAP_RATE * dt + 2
        state.prevGap = gap

        -- Hitting traffic costs score and clock time, but never ends the run on its own;
        -- only catastrophic engine damage (checked in mode.lua) does that.
        if near and sameRoad and car.collidedWith == 1 and not state.collided then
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
            reject(i, string.format('passed outside the window (%.1f m to the side, %.1f m height difference)', side, offset.y))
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
