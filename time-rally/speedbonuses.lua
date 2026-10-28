--[[
  Speed Bonuses: lines on the longest straights that add SPEED_BONUS_TIME seconds when crossed
  at SPEED_BONUS_MIN_KMH or faster (GT6 Time Rally has 2-3 on Sierra's 27 km, 1 on short
  courses). They can be crossed in any order, once per lap, and pay again every lap. Like
  overtake and jump seconds, they are not scaled down in infinite mode.

  Placement, in order of precedence (from the track's time-rally.json, same as checkpoints):
  - "speedBonuses": [ { "progress": 0.31 }, { "progress": 0.62, "minSpeedKmh": 200 } ] places
    them by hand (an empty list turns them off);
  - "speedBonusCount": N places N automatically;
  - otherwise one per SPEED_BONUS_KM_PER_BONUS of track, 1 to SPEED_BONUS_MAX.
  Automatic placement samples the AI spline, finds straights (heading change under
  SPEED_BONUS_STRAIGHT_MAX_TURN_DEG over 80 m) of at least SPEED_BONUS_MIN_STRAIGHT_M, and puts
  bonuses late on the longest ones, away from checkpoints and from each other, and never on the
  first straight after the start line (Checkpoints.firstStraightEnd).

  Each bonus is a checkpoints.lua gate (buildGate/checkCrossing), so markers.lua can draw it.
]]

local Checkpoints = require('checkpoints')

local SpeedBonuses = {}

local sim = ac.getSim()

local SAMPLE_M = 20
-- Heading change is measured between samples this many steps before and after (+-40 m).
local TURN_WINDOW = 2
-- Where along a straight the bonus goes (late, where the car is near top speed), with
-- fallbacks if that spot is too close to a checkpoint or the start line.
local STRAIGHT_FRACTIONS = { 0.65, 0.5, 0.8 }

-- Wrapped along-track distance in meters between two progress values.
local function trackDistance(a, b)
  local d = math.abs(a - b)
  return math.min(d, 1 - d) * sim.trackLengthM
end

local function horizontalDir(a, b)
  local d = b - a
  d.y = 0
  return d:normalize()
end

-- Straight runs along the spline as { from = progress, length = meters }, longest first.
local function findStraights(cfg)
  local n = math.floor(sim.trackLengthM / SAMPLE_M)
  if n < 2 * TURN_WINDOW + 2 then return {} end
  local points = {}
  for i = 0, n do
    points[i] = ac.trackProgressToWorldCoordinate(i / n)
  end
  local dirs = {}
  for i = 0, n - 1 do
    dirs[i] = horizontalDir(points[i], points[i + 1])
  end

  local maxTurn = math.rad(cfg.SPEED_BONUS_STRAIGHT_MAX_TURN_DEG)
  local runs, runStart = {}, nil
  local function closeRun(lastIndex)
    local length = (lastIndex - runStart + 1) * SAMPLE_M
    if length >= cfg.SPEED_BONUS_MIN_STRAIGHT_M then
      runs[#runs + 1] = { from = runStart / n, length = length }
    end
    runStart = nil
  end
  for i = TURN_WINDOW, n - 1 - TURN_WINDOW do
    local turn = math.acos(math.clamp(math.dot(dirs[i - TURN_WINDOW], dirs[i + TURN_WINDOW]), -1, 1))
    if turn < maxTurn then
      runStart = runStart or i
    elseif runStart then
      closeRun(i - 1)
    end
  end
  if runStart then closeRun(n - 1 - TURN_WINDOW) end

  table.sort(runs, function (a, b) return a.length > b.length end)
  return runs
end

-- A bonus closer than SPEED_BONUS_MIN_CHECKPOINT_GAP_M to a checkpoint or the start line isn't
-- placed at all: if no straight has a spot clear of them, the lap simply has fewer (or none).
local function clearOfGates(progress, gates, cfg)
  local minGap = cfg.SPEED_BONUS_MIN_CHECKPOINT_GAP_M
  if trackDistance(progress, 0) < minGap then return false end
  for _, gate in ipairs(gates) do
    if trackDistance(progress, gate.progress) < minGap then return false end
  end
  return true
end

local function autoPlace(cfg, gates, count)
  -- Never on the first straight after the start line, where every run begins anyway.
  local firstEnd = Checkpoints.firstStraightEnd(cfg)
  local picked = {}
  for _, run in ipairs(findStraights(cfg)) do
    if #picked >= count then break end
    for _, f in ipairs(STRAIGHT_FRACTIONS) do
      local progress = run.from + f * run.length / sim.trackLengthM
      local farEnough = progress > firstEnd
      for _, other in ipairs(picked) do
        if trackDistance(progress, other.progress) < cfg.SPEED_BONUS_MIN_GAP_M then
          farEnough = false
          break
        end
      end
      if farEnough and clearOfGates(progress, gates, cfg) then
        picked[#picked + 1] = { progress = progress, straightM = run.length }
        break
      end
    end
  end
  return picked
end

function SpeedBonuses.new(cfg, timer, hud, audio)
  local self = {
    cfg = cfg,
    list = {},
    collected = 0,
  }

  -- (Re)builds the bonuses for a track config, after its checkpoints (mode.lua configure()).
  function self:build(override, gates)
    local defs
    if override and type(override.speedBonuses) == 'table' then
      defs = override.speedBonuses
    else
      local count = (override and override.speedBonusCount)
        or math.clamp(math.floor(sim.trackLengthM / 1000 / cfg.SPEED_BONUS_KM_PER_BONUS + 0.5), 1, cfg.SPEED_BONUS_MAX)
      defs = autoPlace(cfg, gates, math.max(0, math.floor(count)))
    end

    self.list = {}
    local where = {}
    for i, def in ipairs(defs) do
      if type(def.progress) == 'number' then
        local bonus = Checkpoints.buildGate(def.progress, nil, cfg)
        bonus.minSpeedKmh = def.minSpeedKmh or cfg.SPEED_BONUS_MIN_KMH
        self.list[#self.list + 1] = bonus
        where[#where + 1] = string.format('%.3f%s', def.progress, def.straightM and string.format(' (%.0f m straight)', def.straightM) or '')
      else
        ac.warn(string.format('Time Rally: speedBonuses entry %d has no progress, skipped', i))
      end
    end
    table.sort(self.list, function (a, b) return a.progress < b.progress end)
    self.collected = 0
    ac.log(string.format('Time Rally: %d speed bonus(es)%s', #self.list, #where > 0 and (' at ' .. table.concat(where, ', ')) or ''))
  end

  function self:resetLap()
    Checkpoints.resetLap(self.list)
  end

  function self:update(dt, car)
    for i, bonus in ipairs(self.list) do
      if Checkpoints.checkCrossing(bonus, car.position, dt) then
        if car.speedKmh >= bonus.minSpeedKmh then
          timer:addTime(cfg.SPEED_BONUS_TIME)
          hud.addMessage('Speed Bonus', 1, string.format('+%g', cfg.SPEED_BONUS_TIME))
          audio.announce('SpeedBonus')
          self.collected = self.collected + 1
          ac.log(string.format('Time Rally: Speed Bonus %d at %.0f km/h, +%gs', i, car.speedKmh, cfg.SPEED_BONUS_TIME))
        else
          ac.log(string.format('Time Rally: Speed Bonus %d missed: %.0f km/h < %.0f', i, car.speedKmh, bonus.minSpeedKmh))
        end
      end
    end
  end

  return self
end

return SpeedBonuses
