--[[
  Bronze/Silver/Gold medal targets. A track preset's targetScores always win; otherwise, with
  AUTO_TARGETS on, they're estimated from the route; otherwise the TARGET_* settings apply.

  The estimate simulates a "par" run over the real checkpoints and sums it like the results
  screen (mode.lua computeResults):
  - every section is driven at its reference speed x difficulty x PAR_PACE (higher
    difficulty divides the time extensions, so the mode expects a faster pace);
  - no power penalty: targets don't depend on the car, so a powerful car has to win its
    penalty back with speed;
  - every lap is driven, so distance, checkpoints, overtakes and Time Remaining grow with laps
    (the starting time and Perfect bonus don't, so targets grow less than proportionally);
  - PAR_OVERTAKES_PER_KM overtakes, all in one unbroken combo, plus the Perfect bonus;
  - every Speed Bonus collected on every lap (par is fast enough on the straights).
  Gold = that par total; Silver/Bronze are GT6's Sierra ratios of Gold (1.0M and 0.7M of 1.2M).
]]

local Timer = require('timer')

local Targets = {}

local sim = ac.getSim()

-- AI Flood only runs on tracks at least MIN_TRACK_LENGTH long (CSP new_behaviour.ini, the
-- user's copy overriding the system one). Without it, each AI car can be overtaken only once
-- per run (overtakes.lua), which caps the overtake count.
local function aiFloodActive()
  local enabled, minLength = 1, 7000
  for _, folder in ipairs({ ac.FolderID.ExtCfgSys, ac.FolderID.ExtCfgUser }) do
    local path = ac.getFolder(folder) .. '/new_behaviour.ini'
    if io.fileExists(path) then
      local ini = ac.INIConfig.load(path)
      local e = ini:get('AI_FLOOD', 'ENABLED', -1)
      local m = ini:get('AI_FLOOD', 'MIN_TRACK_LENGTH', -1)
      if e >= 0 then enabled = e end
      if m >= 0 then minLength = m end
    end
  end
  return enabled ~= 0 and sim.trackLengthM >= minLength
end

local function roundTo(value, step)
  return math.max(step, math.floor(value / step + 0.5) * step)
end

-- Seconds the par run keeps on the clock through a section too tight for par pace.
local PAR_MIN_MARGIN = 5

local function estimate(cfg, gates, laps, speedBonusCount)
  local difficulty = math.max(0.1, cfg.DIFFICULTY_MULTIPLIER)
  local timeLeft = cfg.STARTING_TIME
  -- Sections where par pace would run out of time (typically the first one, on the starting
  -- time alone): assume the driver goes just fast enough there to reach the checkpoint with
  -- PAR_MIN_MARGIN left, instead of dropping Time Remaining from the targets altogether.
  -- Raising the pace for the whole route instead would bank far too much time everywhere else.
  local tightSections = {}
  for lap = 1, laps do
    local prevProgress = 0
    for i, gate in ipairs(gates) do
      local sectionM = math.max(0, gate.progress - prevProgress) * sim.trackLengthM
      timeLeft = timeLeft - sectionM / (math.max(1, gate.referenceSpeedMs) * difficulty * cfg.PAR_PACE)
      if timeLeft < PAR_MIN_MARGIN then
        tightSections[#tightSections + 1] = string.format('lap %d checkpoint %d (%.0fs short)', lap, i, PAR_MIN_MARGIN - timeLeft)
        timeLeft = PAR_MIN_MARGIN
      end
      timeLeft = timeLeft + Timer.extension(cfg, gate, 0)
      prevProgress = gate.progress
    end
    timeLeft = timeLeft + speedBonusCount * cfg.SPEED_BONUS_TIME
  end

  local routeM = gates[#gates].progress * sim.trackLengthM * laps
  local flood = aiFloodActive()
  local overtakes = 0
  if cfg.ENABLE_OVERTAKE_BONUS == 1 then
    overtakes = math.floor(routeM / 1000 * cfg.PAR_OVERTAKES_PER_KM + 0.5)
    if not flood then overtakes = math.min(overtakes, sim.carsCount - 1) end
  end

  -- Overtake k scores ceil(10 x multiplier) with streak k-1; checkpoints score at the
  -- average multiplier over the run.
  local eventPoints = 10 * overtakes + overtakes * (overtakes - 1) / 2
    + #gates * laps * math.ceil(10 * (1 + 0.05 * overtakes))

  local par = {
    routeKm = routeM / 1000,
    laps = laps,
    tightSections = tightSections,
    aiFlood = flood,
    score = math.floor(routeM * cfg.BASE_SCORE_PER_METER + eventPoints),
    timeLeft = math.ceil(timeLeft),
    overtakes = overtakes,
  }
  par.total = par.score
    + par.timeLeft * cfg.TIME_REMAINING_POINTS
    + overtakes * (cfg.OVERTAKE_COUNT_POINTS + cfg.MAX_COMBO_POINTS)
    + cfg.PERFECT_RUN_BONUS
  return par
end

-- Returns { bronze, silver, gold, source = 'track'|'auto'|'settings', par = estimate or nil }
function Targets.resolve(cfg, gates, laps, config, speedBonusCount)
  local t = config and config.targetScores
  if t and (t.bronze or t.silver or t.gold) then
    return {
      bronze = t.bronze or cfg.TARGET_BRONZE,
      silver = t.silver or cfg.TARGET_SILVER,
      gold = t.gold or cfg.TARGET_GOLD,
      source = 'track',
    }
  end

  if cfg.AUTO_TARGETS and #gates > 0 then
    local par = estimate(cfg, gates, laps, speedBonusCount or 0)
    local step = cfg.TARGET_ROUND
    local result = {
      gold = roundTo(par.total, step),
      silver = roundTo(par.total * cfg.SILVER_RATIO, step),
      bronze = roundTo(par.total * cfg.BRONZE_RATIO, step),
      source = 'auto',
      par = par,
    }
    ac.log(string.format('Time Rally: auto targets %d/%d/%d from a par run of %d lap(s), %.1f km: score %d, %ds left, %d overtakes (AI flood %s)',
      result.bronze, result.silver, result.gold, par.laps, par.routeKm, par.score, par.timeLeft, par.overtakes, par.aiFlood and 'on' or 'off'))
    if #par.tightSections > 0 then
      ac.warn('Time Rally: too little time at par pace to reach ' .. table.concat(par.tightSections, ', ')
        .. ' -- consider a longer STARTING_TIME or more checkpoints')
    end
    return result
  end

  return { bronze = cfg.TARGET_BRONZE, silver = cfg.TARGET_SILVER, gold = cfg.TARGET_GOLD, source = 'settings' }
end

return Targets
