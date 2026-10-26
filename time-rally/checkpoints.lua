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

-- Splits the lap into `count` equal sections; the last gate sits just before the line so
-- it doesn't land exactly on progress 1.0 (where 0 and 1 meet on a circuit).
local function generateCount(count, cfg)
  local gates = {}
  local prevProgress = nil
  for i = 1, count do
    local progress = math.min(i / count, 1 - 2 / sim.trackLengthM)
    gates[i] = buildGate(progress, prevProgress, cfg)
    prevProgress = progress
  end
  return gates
end

-- Spacing-based generation rounds to a whole number of equal sections, so the last gate is
-- always at the finish line instead of up to one interval short of it.
local function generateByInterval(intervalM, cfg)
  return generateCount(math.max(1, math.floor(sim.trackLengthM / intervalM + 0.5)), cfg)
end

-- Clears crossing state so the same gates can be driven again on the next lap.
function Checkpoints.resetLap(gates)
  for _, gate in ipairs(gates) do
    gate.crossed = false
    gate.prevSignedDistance = 4
  end
end

local function loadTrackOverrideJSON()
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

-- Returns: gates (ordered list), override (parsed JSON or nil, for start/targetScores/...)
function Checkpoints.load(cfg)
  local override = loadTrackOverrideJSON()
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

  return gates, override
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
