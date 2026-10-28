--[[
  Checkpoint/gate system for Time Rally.

  Gates are generated as lines across the track at fixed intervals along the AI spline
  (or loaded from an optional per-track JSON override), and crossing detection reuses the
  signed-distance-to-line technique from rally/mode.lua's timingLine() helper.
]]

local Checkpoints = {}

local sim = ac.getSim()

local function distanceToLine(p, a, ba)
  local pax, paz = p.x - a.x, p.z - a.z
  local h = math.saturateN((pax * ba.x + paz * ba.z) / (ba.x * ba.x + ba.z * ba.z))
  local rx, rz = pax - ba.x * h, paz - ba.z * h
  return math.sqrt(rx * rx + rz * rz)
end

-- Estimates a turn-aware reference speed (m/s) for the segment between two spline
-- progress values by sampling points and summing heading changes (peak turn angle).
local function segmentReferenceSpeedMs(progressA, progressB, cfg)
  local samples = 8
  local prevPos, prevDir
  local maxTurnAngle = 0
  for i = 0, samples do
    local p = math.lerp(progressA, progressB, i / samples)
    local pos = ac.trackProgressToWorldCoordinate(p)
    if prevPos then
      local dir = (pos - prevPos):normalize()
      if prevDir then
        local turnAngle = math.acos(math.saturateN(math.dot(dir, prevDir)))
        if turnAngle > maxTurnAngle then maxTurnAngle = turnAngle end
      end
      prevDir = dir
    end
    prevPos = pos
  end
  local maxExpectedTurnRad = math.rad(cfg.MAX_EXPECTED_TURN_DEG)
  local turnFactor = math.saturateN(maxExpectedTurnRad > 0 and (maxTurnAngle / maxExpectedTurnRad) or 0)
  local straightMs = cfg.STRAIGHT_SPEED_KMH / 3.6
  local cornerMs = cfg.CORNER_SPEED_KMH / 3.6
  return math.lerp(straightMs, cornerMs, turnFactor), math.deg(maxTurnAngle)
end

local function buildGate(progress, prevProgress, cfg, extra)
  local p1 = ac.trackProgressToWorldCoordinate(progress)
  local p2 = ac.trackProgressToWorldCoordinate(progress + 1 / sim.trackLengthM)
  local side = (p2 - p1):cross(vec3(0, 1, 0)):normalize()
  local startPos = p1 - side * 10
  local startDelta = side:scale(20)

  local distanceFromPrev, referenceSpeedMs, maxTurnAngleDeg
  if prevProgress then
    local prevWorldPos = ac.trackProgressToWorldCoordinate(prevProgress)
    distanceFromPrev = prevWorldPos:distance(p1)
    referenceSpeedMs, maxTurnAngleDeg = segmentReferenceSpeedMs(prevProgress, progress, cfg)
  else
    -- First gate: distance from the start line (progress 0).
    distanceFromPrev = sim.trackLengthM * progress
    referenceSpeedMs, maxTurnAngleDeg = segmentReferenceSpeedMs(0, progress, cfg)
  end

  return {
    progress = progress,
    worldPos = p1,
    startPos = startPos,
    startDelta = startDelta,
    distanceFromPrev = distanceFromPrev,
    referenceSpeedMs = referenceSpeedMs,
    maxTurnAngleDeg = maxTurnAngleDeg,
    events = extra and { extra } or {},
    prevSignedDistance = 4,
    crossed = false,
  }
end

Checkpoints.buildGate = buildGate

local STRAIGHT_SAMPLE_M = 20
local STRAIGHT_TURN_WINDOW_M = 80

-- Progress where the straight right after the start line ends (0 if the line sits in a
-- corner): walks the AI spline until the heading over STRAIGHT_TURN_WINDOW_M turns by more
-- than SPEED_BONUS_STRAIGHT_MAX_TURN_DEG, the same test speedbonuses.lua uses for straights.
-- Checked up to half a lap.
function Checkpoints.firstStraightEnd(cfg)
  local step = STRAIGHT_SAMPLE_M / sim.trackLengthM
  local window = STRAIGHT_TURN_WINDOW_M / sim.trackLengthM
  local maxTurn = math.rad(cfg.SPEED_BONUS_STRAIGHT_MAX_TURN_DEG)
  local function dirAt(p)
    local d = ac.trackProgressToWorldCoordinate(p + step) - ac.trackProgressToWorldCoordinate(p)
    d.y = 0
    return d:normalize()
  end
  local p = 0
  while p < 0.5 do
    local turn = math.acos(math.clamp(math.dot(dirAt(p), dirAt(p + window)), -1, 1))
    if turn >= maxTurn then return p + window * 0.5 end
    p = p + step
  end
  return 0.5
end

-- Clearance past the end of the first straight for a checkpoint moved off it.
local FIRST_STRAIGHT_CLEARANCE_M = 50

-- Splits the lap into `count` equal sections; the last gate sits just before the line so
-- it doesn't land exactly on progress 1.0 (where 0 and 1 meet on a circuit). A checkpoint
-- that would fall on the first straight after the start line is moved to just past its end
-- (the last one, on the finish line, always stays), as long as it stays before the next one.
local function generateCount(count, cfg)
  local firstEnd = Checkpoints.firstStraightEnd(cfg) + FIRST_STRAIGHT_CLEARANCE_M / sim.trackLengthM
  local gates = {}
  local prevProgress = nil
  for i = 1, count do
    local progress = math.min(i / count, 1 - 2 / sim.trackLengthM)
    if i < count and progress < firstEnd and firstEnd < (i + 1) / count then
      ac.log(string.format('Time Rally: checkpoint %d moved off the first straight, %.3f -> %.3f', i, progress, firstEnd))
      progress = firstEnd
    end
    gates[i] = buildGate(progress, prevProgress, cfg)
    prevProgress = progress
  end
  return gates
end

-- Spacing multiplier for the difficulty: 1 at difficulty 1, +GATE_SPACING_DIFFICULTY_PCT at
-- 2 and -GATE_SPACING_DIFFICULTY_PCT at 0.5, linear in between (clamped outside that range).
local function difficultySpacingScale(cfg)
  local d = cfg.DIFFICULTY_MULTIPLIER
  local k = d >= 1 and math.min(1, d - 1) or -math.min(1, (1 - d) / 0.5)
  return 1 + k * cfg.GATE_SPACING_DIFFICULTY_PCT / 100
end

-- Spacing-based generation rounds to a whole number of equal sections, so the last gate is
-- always at the finish line instead of up to one interval short of it.
local function generateByInterval(intervalM, cfg)
  intervalM = intervalM * difficultySpacingScale(cfg)
  return generateCount(math.max(1, math.floor(sim.trackLengthM / intervalM + 0.5)), cfg)
end

-- Clears crossing state so the same gates can be driven again on the next lap.
function Checkpoints.resetLap(gates)
  for _, gate in ipairs(gates) do
    gate.crossed = false
    gate.prevSignedDistance = 4
  end
end

-- The track's time-rally.json (parsed), or nil when there is none or it's broken.
function Checkpoints.loadOverride()
  local trackId = ac.getTrackID()
  if not trackId then return nil end
  local path = ac.getFolder(ac.FolderID.ContentTracks) .. '/' .. trackId .. '/extension/time-rally.json'
  if not io.fileExists(path) then return nil end

  -- A present-but-broken file (e.g. a missing comma) must not be skipped silently: the run
  -- would quietly fall back to default checkpoints with no weather/time changes.
  local ok, result = pcall(function() return JSON.parse(io.load(path) or '') end)
  if not ok or type(result) ~= 'table' then
    ac.warn('Time Rally: ' .. path .. ' could not be parsed (check JSON syntax), using defaults')
    return nil
  end
  ac.log('Time Rally: loaded track config ' .. path)
  return result
end

-- Returns the ordered list of gates for a track config (Checkpoints.loadOverride), or for
-- the generated default checkpoints when override is nil. Called again whenever the start
-- menu switches preset.
function Checkpoints.build(cfg, override)
  local gates

  if override and override.checkpoints and #override.checkpoints > 0 then
    gates = {}
    local prevProgress = nil
    for i, cp in ipairs(override.checkpoints) do
      gates[i] = buildGate(cp.progress, prevProgress, cfg, cp)
      prevProgress = cp.progress
    end
  elseif override and override.checkpointCount then
    gates = generateCount(math.max(1, math.floor(override.checkpointCount)), cfg)
  else
    local intervalM = (override and override.gateIntervalM) or cfg.GATE_INTERVAL_M
    gates = generateByInterval(intervalM, cfg)
  end

  -- Events keyed by checkpoint number (1-based), for when positions aren't hand-placed.
  for _, ev in ipairs(override and override.checkpointEvents or {}) do
    local gate = gates[ev.checkpoint]
    if gate then
      table.insert(gate.events, ev)
    else
      ac.warn(string.format('Time Rally: checkpointEvents entry for checkpoint %s, but there are only %d', tostring(ev.checkpoint), #gates))
    end
  end

  return gates
end

-- Updates the signed distance for a gate and returns true exactly once, the frame the
-- car crosses it front-to-back. Guards against reversing through it, driving wildly off
-- the gate's midpoint, or implausibly fast sign flips (same bound style as rally's
-- timingLine().updateCrossed).
function Checkpoints.checkCrossing(gate, carPos, dt)
  local o = (carPos.z - gate.startPos.z) * gate.startDelta.x - (carPos.x - gate.startPos.x) * gate.startDelta.z
  local signedDistance = distanceToLine(carPos, gate.startPos, gate.startDelta) * math.sign(o)
  local prevSignedDistance = gate.prevSignedDistance
  gate.prevSignedDistance = signedDistance

  if gate.crossed then return false end

  if signedDistance < 0 and prevSignedDistance > 0
      and dt > 0 and (prevSignedDistance - signedDistance) / dt < 400
      and carPos:closerToThan(gate.worldPos, 50) then
    gate.crossed = true
    return true
  end

  return false
end

-- Same as checkCrossing but fires on a sign flip in EITHER direction. Used for the start
-- line only: what matters there is simply "the car reached the other side", and relying
-- on the strict forward-only direction risks never firing if the gate's side/cross-product
-- convention happens to be inverted relative to the actual spawn heading on a given track.
function Checkpoints.checkCrossingAnyDirection(gate, carPos, dt)
  local o = (carPos.z - gate.startPos.z) * gate.startDelta.x - (carPos.x - gate.startPos.x) * gate.startDelta.z
  local signedDistance = distanceToLine(carPos, gate.startPos, gate.startDelta) * math.sign(o)
  local prevSignedDistance = gate.prevSignedDistance
  gate.prevSignedDistance = signedDistance

  if gate.crossed then return false end

  if math.sign(signedDistance) ~= math.sign(prevSignedDistance)
      and dt > 0 and math.abs(prevSignedDistance - signedDistance) / dt < 400
      and carPos:closerToThan(gate.worldPos, 50) then
    gate.crossed = true
    return true
  end

  return false
end

return Checkpoints
