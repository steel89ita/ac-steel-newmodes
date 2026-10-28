--[[
  Time Rally: drive a route, cross checkpoints before a countdown hits zero, each
  checkpoint extends the timer and adds score, chain checkpoints fast for a combo
  multiplier, overtake traffic for bonus points. Modeled on GT6's "Sierra Time Rally".

  See the implementation plan for full design rationale and references to the bundled
  example modes (rally/mode.lua, overtake/mode.lua, sky-trial/mode.lua) this adapts from.
]]

local Checkpoints = require('checkpoints')
local Timer = require('timer')
local Scoring = require('scoring')
local Overtakes = require('overtakes')
local Jumps = require('jumps')
local Audio = require('audio')
local Effects = require('effects')
local Hud = require('hud')
local Results = require('results')
local Markers = require('markers')
local Format = require('format')
local Targets = require('targets')
local StartMenu = require('startmenu')
local SpeedBonuses = require('speedbonuses')
local Presets = require('presets')

-- Defaults for every setting. settings.ini only lists the essentials Content Manager shows
-- to the player; anything else here can still be overridden by adding it to settings.ini.
local cfg = ac.INIConfig.scriptSettings():mapSection('SETTINGS', {
  DIFFICULTY_MULTIPLIER = 1.2,
  POWER_PENALTY_PER_100BHP = 1,
  POWER_PENALTY_MAX = 25,
  LAPS = 1,
  ALLOW_TIME_CHANGE = true,
  ALLOW_WEATHER_CHANGE = true,
  -- Calibrated so a mostly-straight 2500m gate (the 30km/12-section example: 30000/12 =
  -- 2500m) lands close to a ~50s bonus: 2500 / (190/3.6) + 2 =~ 49.4s.
  STRAIGHT_SPEED_KMH = 190,
  CORNER_SPEED_KMH = 95,
  MAX_EXPECTED_TURN_DEG = 60,
  FIXED_TIME_BUFFER = 2,
  GATE_INTERVAL_M = 2500,
  -- Generated checkpoint spacing grows by this % at difficulty 2 and shrinks by it at 0.5
  -- (linear either side of 1), so harder runs also have to cover more road per extension.
  GATE_SPACING_DIFFICULTY_PCT = 10,
  STARTING_TIME = 45,
  BASE_SCORE_PER_METER = 10,
  ENABLE_OVERTAKE_BONUS = 1,
  OVERTAKE_TIME_BONUS = 1,
  -- A pass counts anywhere on the road plus this many meters beyond either track edge.
  OVERTAKE_EDGE_MARGIN_M = 10,
  -- Speed Bonuses (speedbonuses.lua): seconds for crossing one at SPEED_BONUS_MIN_KMH or more;
  -- one per SPEED_BONUS_KM_PER_BONUS of track (1 to SPEED_BONUS_MAX), on straights of at
  -- least SPEED_BONUS_MIN_STRAIGHT_M, SPEED_BONUS_MIN_GAP_M apart.
  SPEED_BONUS_TIME = 1,
  SPEED_BONUS_MIN_KMH = 150,
  SPEED_BONUS_KM_PER_BONUS = 10,
  SPEED_BONUS_MAX = 3,
  SPEED_BONUS_MIN_STRAIGHT_M = 300,
  SPEED_BONUS_MIN_GAP_M = 2000,
  -- Automatic bonuses closer than this to a checkpoint or the start line are left out.
  SPEED_BONUS_MIN_CHECKPOINT_GAP_M = 500,
  SPEED_BONUS_STRAIGHT_MAX_TURN_DEG = 4,
  TIME_REMAINING_POINTS = 10000,
  OVERTAKE_COUNT_POINTS = 5000,
  MAX_COMBO_POINTS = 2000,
  PERFECT_RUN_BONUS = 200000,
  TARGET_BRONZE = 700000,
  TARGET_SILVER = 1000000,
  TARGET_GOLD = 1200000,
  -- Auto targets (targets.lua): par pace as a fraction of reference speed x difficulty,
  -- expected overtakes (~26 over Sierra's 27 km in GT6 footage), GT6's Sierra tier ratios.
  AUTO_TARGETS = true,
  PAR_PACE = 1,
  PAR_OVERTAKES_PER_KM = 1,
  SILVER_RATIO = 0.83,
  BRONZE_RATIO = 0.58,
  TARGET_ROUND = 10000,
  -- Infinite: endless laps, no targets, checkpoint time extensions shrink by
  -- INFINITE_DECAY_PCT per minute (overtake/jump seconds stay as usual).
  INFINITE = false,
  INFINITE_DECAY_PCT = 3,
  MAX_RUN_TIME_SECONDS = 1200,
  -- On by default: AI_LEVEL_PCT/AI_AGGRESSION_PCT win over the launcher's and AI Flood's values.
  AI_OVERRIDE = true,
  AI_LEVEL_PCT = 90,
  AI_AGGRESSION_PCT = 30,
  AI_GRACE_SECONDS = 5,
  START_MENU = true,
  COLLISION_TIME_PENALTY = 1,
  COLLISION_SCORE_PENALTY = 100,
  OFFTRACK_TIME_PENALTY = 0,
  OFFTRACK_PENALTY_COOLDOWN = 3,
  OFFTRACK_MIN_WHEELS = 3,
  OFFTRACK_MIN_DURATION = 0.2,
  JUMP_MIN_AIRTIME = 0.3,
  JUMP_BASE_SCORE = 50,
  JUMP_SCORE_PER_SECOND_AIRTIME = 100,
  JUMP_TIME_BONUS = 1,
  JUMP_TIME_INTERVAL = 0.5,
  ANNOUNCER_VOLUME = 1,
})
Audio.volume = cfg.ANNOUNCER_VOLUME

local storage = ac.storage({
  showHud = true,
  showPopups = true,
  showMarkers = true,
})

local car = ac.getCar(0) or error()
local sim = ac.getSim()
-- Track and layout, for per-track storage keys ("st_sierra", "gt_dragontrail/3").
local trackId = ac.getTrackFullID('/') or 'unknown'

-- No fuel consumption: long and infinite runs must never end on an empty tank.
physics.setAssists({ fuelRate = 0 })

-- Presets the start menu (startmenu.lua) picks from: Custom (generated checkpoints) first,
-- then the track's own presets from its extension/time-rally/ folder (presets.lua).
local presets = Presets.load()

-- Best score per track, preset and Standard/Infinite, and best Standard medal per track and
-- preset (shown on the preset's tile). Single-value storages, created on first use.
local storedValues = {}
local function stored(key, default)
  if not storedValues[key] then storedValues[key] = ac.storage(key, default) end
  return storedValues[key]
end

local MEDAL_RANK = { Bronze = 1, Silver = 2, Gold = 3 }
for _, preset in ipairs(presets) do
  preset.medal = stored('bestMedal:' .. trackId .. '/' .. preset.id, ''):get()
end

-- The player's own Mode, Laps and Difficulty: used wherever the selected preset doesn't set
-- them, and kept while browsing presets that do.
local free = {
  infinite = cfg.INFINITE,
  laps = math.max(1, math.floor(cfg.LAPS)),
  difficulty = cfg.DIFFICULTY_MULTIPLIER,
}

-- Fills a start menu choice's mode, laps and difficulty from its preset where the preset
-- sets them (those rows are locked in the menu), and from the player's own values otherwise.
local function resolveChoice(choice)
  local config = presets[choice.preset].config or {}
  -- A preset with laps is always a Standard run (Presets.locks locks Mode too).
  if config.laps then
    choice.infinite = false
  elseif config.infinite ~= nil then
    choice.infinite = config.infinite == true
  else
    choice.infinite = free.infinite
  end
  choice.laps = config.laps and math.max(1, math.floor(config.laps)) or free.laps
  choice.difficulty = config.difficultyMultiplier or free.difficulty
end

-- Everything below is (re)set by configure() before the run, from the start menu's choices.
-- The run finishes at the last checkpoint (on the finish line) of the final lap. Infinite
-- mode ignores laps and keeps going until the clock runs out, with no medal targets.
local preset, gates, infinite, laps, targets, bestScore
local lap = 1

-- Car power as Content Manager shows it: the "bhp" spec in the car's ui/ui_car.json, which
-- comes in many shapes ("570bhp", "1274 bhp", "500hp", "350+ bhp", "773 PS", "300 kW").
local function readCarBhp()
  local path = ac.getFolder(ac.FolderID.ContentCars) .. '/' .. ac.getCarID(0) .. '/ui/ui_car.json'
  local raw = io.fileExists(path) and io.load(path) or nil
  local spec = raw and raw:match('"bhp"%s*:%s*"([^"]*)"')
  local value = spec and tonumber(spec:match('%d+%.?%d*'))
  if not value then
    ac.warn('Time Rally: no bhp spec found for ' .. ac.getCarID(0) .. ', power penalty disabled')
    return 0
  end
  local unit = spec:lower()
  if unit:find('kw') then
    value = value * 1.341
  elseif unit:find('ps') or unit:find('cv') then
    value = value * 0.986
  end
  return value
end

-- Powerful cars get less time: POWER_PENALTY_PER_100BHP seconds per 100 bhp, capped at
-- POWER_PENALTY_MAX, then scaled by difficulty. Taken off the starting time and off every
-- checkpoint's time extension (timer.lua).
local carBhp = readCarBhp()
local function computePowerPenalty()
  return math.min(cfg.POWER_PENALTY_MAX, cfg.POWER_PENALTY_PER_100BHP * carBhp / 100)
    * math.max(0.1, cfg.DIFFICULTY_MULTIPLIER)
end
local powerPenalty = computePowerPenalty()

local hud = Hud.new(cfg, storage)
local timer = Timer.new(cfg, Audio, powerPenalty)
local scoring = Scoring.new(cfg, Audio, hud)
local overtakes = Overtakes.new(cfg, scoring, timer, hud, Audio)
local jumps = Jumps.new(cfg, scoring, timer, hud, Audio)
local effects = Effects.new(nil, cfg) -- replaced by configure()
local results = Results.new(cfg)
local markers = Markers.new(Markers.CHECKPOINT)
local speedBonuses = SpeedBonuses.new(cfg, timer, hud, Audio)
local speedMarkers = Markers.new(Markers.SPEED_BONUS)
local startMenu = StartMenu.new()

local gateIndex = 1
local appliedStartConditions = false

-- Sets the run up for a start menu choice ({ preset, infinite, laps, difficulty }), or for
-- settings.ini alone without the menu. Runs before START only: checkpoints, targets,
-- difficulty (and the power penalty with it) and track weather/time all follow live.
local function configure(choice)
  preset = presets[choice.preset]
  local config = preset.config
  infinite = choice.infinite
  laps = choice.laps
  cfg.DIFFICULTY_MULTIPLIER = choice.difficulty
  powerPenalty = computePowerPenalty()
  timer:setPowerPenalty(powerPenalty)
  gates = Checkpoints.build(cfg, config)
  speedBonuses:build(config, gates)
  gateIndex = 1
  lap = 1
  targets = not infinite and Targets.resolve(cfg, gates, laps, config, #speedBonuses.list) or nil
  bestScore = stored('bestScore:' .. trackId .. '/' .. preset.id .. '/' .. (infinite and 'infinite' or 'standard'), 0)

  -- Start conditions apply from the first frame on (holdOnGrid); after that, a preset switch
  -- hands the old preset's conditions back and applies the new ones right away.
  if appliedStartConditions then effects:release() end
  effects = Effects.new(config, cfg)
  if appliedStartConditions then effects:applyStartConditions() end

  ac.log(string.format('Time Rally: %s, %s, %d checkpoints, difficulty %.2f, %s, %.0f bhp, power penalty %.1fs',
    preset.name, infinite and 'infinite' or (laps .. ' lap(s)'), #gates, cfg.DIFFICULTY_MULTIPLIER,
    ac.getCarID(0), carBhp, powerPenalty))
end

-- Starts on the preset last picked on this track, else the track's first preset, else Custom.
local lastPreset = stored('lastPreset:' .. trackId, '')
local menuChoice = { preset = math.min(2, #presets) }
for i, p in ipairs(presets) do
  if p.id == lastPreset:get() then menuChoice.preset = i end
end
resolveChoice(menuChoice)
configure(menuChoice)

local offtrackCooldown = 0
local offtrackSustainTime = 0
local started = false
local ended = false
local lastPos = nil
local distanceDriven = 0

-- CSP shows its "start message" bar for as long as script.prepare returns false, so the mode
-- activates on the very first frame and the 3-2-1 countdown below takes the bar's place.
function script.prepare(dt)
  return true
end

-- TRACK_DAY (needed for AI traffic/overtake bonus) ignores manifest START_TYPE=START and
-- always spawns the player in the pits, unlike HOTLAP/RACE. Teleport to the START_FROM spawn
-- set right at script load, before the first frame (as Revenant does), so the car is never
-- seen in the pits. Requires [RULES] ALLOW_PHYSICS_ALTERATIONS=1 in manifest.ini.
-- CSP's script-settings parser tokenizes INI values on `_`, so `HOTLAP_START` arrives as
-- `HOTLAP`; map it back to the full spawn-set name.
local startFrom = ac.INIConfig.scriptSettings():get('SETTINGS', 'START_FROM', 'START')
if startFrom == 'HOTLAP' then startFrom = ac.SpawnSet.HotlapStart end

-- `physics.teleportCarTo(0, 'HOTLAP_START')` drops the car at garbage coordinates in
-- TRACK_DAY-based modes on some tracks, so place it on the track's hotlap locator directly.
local HOTLAP_LOCATOR_NAMES = { 'AC_HOTLAP_START_0', 'AC_HOTLAP_0', 'AC_HOTLAP_START' }
local function teleportToHotlapStart()
  for _, name in ipairs(HOTLAP_LOCATOR_NAMES) do
    local node = ac.findNodes(name)
    local t = node and #node > 0 and node:getWorldTransformationRaw()
    if t then
      local pos = vec3(t.row4.x, t.row4.y, t.row4.z)
      local fwd = vec3(-t.row3.x, -t.row3.y, -t.row3.z)
      -- Some locators float a few meters above the road; snap to the surface so AC doesn't
      -- bail the car out to the pits.
      local hit = vec3()
      if physics.raycastTrack(pos + vec3(0, 5, 0), vec3(0, -1, 0), 20, hit) > 0 then pos = hit end
      physics.setCarPosition(0, pos, fwd)
      ac.log('Time Rally: start from hotlap locator ' .. name)
      return true
    end
  end
  ac.warn('Time Rally: no hotlap locator found, starting from the grid')
  return false
end

if startFrom ~= ac.SpawnSet.HotlapStart or not teleportToHotlapStart() then
  physics.teleportCarTo(0, ac.SpawnSet.Start)
end

-- GT6-style launch: "Get Ready" and a short settle on the grid, then "3", "2", "1" one second
-- apart, then "START". The car is held with forced brakes until START (you can still rev), so
-- a jump start is impossible; on START the brakes release and the clock starts.
-- The settle is long enough for "Get Ready" (~1.9 s of voice) to finish before "3".
local COUNTDOWN_SETTLE = 2.3
local COUNTDOWN_STEP = 1
local START_SHOW_SECONDS = 1
local launchTime = 0
local lastCountdownStep = nil
local countdown = nil -- { label = '3'|'2'|'1'|'START', age = seconds shown, duration }

-- Runs every frame before START, in the start menu and during the countdown.
local function holdOnGrid(dt)
  if not appliedStartConditions then
    appliedStartConditions = true
    -- Track weather/time apply from the first frame of the session and are kept applied
    -- (effects:update) while waiting on the grid.
    effects:applyStartConditions()
  end
  effects:update(dt)
  -- AI cars are ghosted from the grid on, so nothing can ram the car while it stands still.
  overtakes:holdGhosts()
  overtakes:tuneAI()
end

-- Start menu (startmenu.lua), before the countdown: the car is held on the brakes and every
-- change is set up live through configure(). Paddles shift gears while browsing, so the
-- gear the car stood in is put back when it closes.
local menuOpen = cfg.START_MENU
local menuHook = nil
local menuGear = nil

local function openMenu()
  menuGear = car.gear
  startMenu:show(menuChoice, presets, function (choice, key)
    if key == 'preset' then
      resolveChoice(choice)
    elseif key == 'mode' then
      free.infinite = choice.infinite
    elseif key == 'laps' then
      free.laps = choice.laps
    elseif key == 'difficulty' then
      free.difficulty = choice.difficulty
    end
    configure(choice)
  end, function (choice)
    return Presets.locks(presets[choice.preset])
  end)
  menuHook = ui.onExclusiveHUD(function (mode)
    if mode ~= 'game' or startMenu.done then return end
    startMenu:draw({
      trackName = ac.getTrackName(),
      gateCount = #gates,
      routeKm = gates[#gates].progress * sim.trackLengthM / 1000,
      startingTime = timer.startingTime,
      targets = targets,
      bestScore = bestScore:get(),
    })
    return true
  end, true)
end

local function updateMenu(dt)
  holdOnGrid(dt)
  physics.forceUserBrakesFor(0.25, 1)
  if not menuHook then openMenu() end
  if not startMenu.done then return end
  menuHook()
  menuHook = nil
  menuOpen = false
  lastPreset:set(preset.id)
  if menuGear and car.gear ~= menuGear then physics.engageGear(0, menuGear) end
  ac.log(string.format('Time Rally: start menu closed (%s, %s)', preset.name,
    infinite and 'infinite' or (laps .. ' lap(s)')))
end

-- Forced brakes only act on the player's own input, so if the AI drives the player's car
-- (autopilot) during the countdown it's held with the AI's own stop counter and a zero
-- throttle limit too, both released at START.
local aiHeldAtLaunch = false

local function holdCarForLaunch()
  -- Short windows refreshed every frame, so nothing can stay stuck on.
  physics.forceUserBrakesFor(0.25, 1)
  if car.isAIControlled then
    physics.setAIStopCounter(0, 0.25)
    physics.setAIThrottleLimit(0, 0)
    aiHeldAtLaunch = true
  end
end

local function releaseCarForLaunch()
  physics.forceUserBrakesFor(0)
  if aiHeldAtLaunch then
    physics.setAIStopCounter(0, 0)
    physics.setAIThrottleLimit(0, 1)
    aiHeldAtLaunch = false
  end
end

-- Runs every frame before the start; returns true on the frame the run launches.
local function updateLaunch(dt)
  holdOnGrid(dt)

  if launchTime == 0 then Audio.announce('GetReady') end
  launchTime = launchTime + dt
  local t = launchTime - COUNTDOWN_SETTLE
  if t >= 3 * COUNTDOWN_STEP then
    releaseCarForLaunch()
    countdown = { label = 'START', age = 0, duration = START_SHOW_SECONDS }
    Audio.announce('Start')
    return true
  end

  holdCarForLaunch()
  if t >= 0 then
    local step = math.floor(t / COUNTDOWN_STEP)
    if step ~= lastCountdownStep then
      lastCountdownStep = step
      Audio.announce('Countdown' .. (3 - step))
    end
    countdown = { label = tostring(3 - step), age = t - step * COUNTDOWN_STEP, duration = COUNTDOWN_STEP }
  end
  return false
end

-- Set by any teleport/reset of the player's car (back to pits, recovery, the start-grid
-- teleport); checkRunEnd uses it to tell a respawn into the pits apart from driving through.
local carJumped = false
ac.onCarJumped(0, function ()
  carJumped = true
end)

local function checkRunEnd()
  -- Going back to the pits (respawn there, or parking in the pit box) ends the run.
  local jumped = carJumped
  carJumped = false
  if car.isInPit or (jumped and car.isInPitlane) then
    ac.log('Time Rally: ending run, car returned to the pits')
    return 'pits', false
  end
  -- Infinite runs have no length cap and no finish: shrinking time extensions end them.
  if not infinite and timer.elapsedRunTime >= cfg.MAX_RUN_TIME_SECONDS then
    return 'maxDuration', false
  end
  if timer.timeRemaining <= 0 then
    return 'timeout', false
  end
  -- Crashing into traffic (overtakes.lua) only costs score/time and never ends the run by
  -- itself -- only catastrophic engine damage, however it happened, does.
  if car.engineLifeLeft <= 0 then
    ac.log(string.format('Time Rally: ending run, engineLifeLeft reached %.2f', car.engineLifeLeft))
    return 'crashed', false
  end
  if not infinite and gateIndex > #gates then
    return 'finished', true
  end
  return nil, false
end

-- Infinite mode: every time bonus shrinks by INFINITE_DECAY_PCT per minute driven.
local function infiniteBonusScale()
  return (1 - math.saturateN(cfg.INFINITE_DECAY_PCT / 100)) ^ (timer.elapsedRunTime / 60)
end

-- Final total, summed exactly like GT6's results screen:
--   Score + Time Remaining x10,000 + Overtake Count x5,000 + Max. Combo x2,000 + Perfect
-- Time Remaining is whole seconds, matching what the countdown showed. Perfect requires
-- finishing the route without a single Hit Car or Course Out (in GT6's own breakdown
-- Overtake Count == Max. Combo, i.e. the combo was never broken).
-- Infinite runs never finish, so they never score Time Remaining or Perfect. Neither do
-- lost runs (back to the pits, wrecked car), which also get no medal.
local LOST_REASONS = { pits = true, crashed = true }

local function computeResults(finished, lost)
  local timeLeft = (infinite or lost) and 0 or math.ceil(math.max(0, timer.timeRemaining))
  local perfect = finished and scoring.penaltyCount == 0
  local r = {
    score = math.floor(scoring.score),
    timeLeft = timeLeft,
    timeLeftPoints = timeLeft * cfg.TIME_REMAINING_POINTS,
    overtakes = scoring.overtakeCount,
    overtakePoints = scoring.overtakeCount * cfg.OVERTAKE_COUNT_POINTS,
    maxCombo = scoring.maxCombo,
    maxComboPoints = scoring.maxCombo * cfg.MAX_COMBO_POINTS,
    perfect = perfect,
    perfectPoints = perfect and cfg.PERFECT_RUN_BONUS or 0,
  }
  r.total = r.score + r.timeLeftPoints + r.overtakePoints + r.maxComboPoints + r.perfectPoints
  return r
end

-- Set while the GT6-style results screen (results.lua) is up: the ac.endSession call that
-- hands over to CSP's own results screen once it's dismissed, plus the exclusive HUD hook.
local pendingEnd = nil

local function endRun(reason, finished)
  ended = true
  overtakes:releaseGhosts()
  local lost = LOST_REASONS[reason] or false
  local r = computeResults(finished, lost)

  local tierLabel = 'No Medal'
  if infinite then
    tierLabel = 'Infinite'
  elseif lost then
    tierLabel = 'No Medal'
  elseif r.total >= targets.gold then
    tierLabel = 'Gold'
  elseif r.total >= targets.silver then
    tierLabel = 'Silver'
  elseif r.total >= targets.bronze then
    tierLabel = 'Bronze'
  end

  local isNewBest = r.total > (bestScore:get() or 0)
  if isNewBest then
    bestScore:set(r.total)
  end
  if MEDAL_RANK[tierLabel] and MEDAL_RANK[tierLabel] > (MEDAL_RANK[preset.medal] or 0) then
    preset.medal = tierLabel
    stored('bestMedal:' .. trackId .. '/' .. preset.id, ''):set(tierLabel)
  end

  -- Infinite and lost runs skip Time Remaining (always 0); infinite runs add how far they got.
  local message = 'Score: ' .. Format.thousands(r.score)
    .. ((infinite or lost) and '' or string.format('\nTime Remaining: %d x%s = %s', r.timeLeft, Format.thousands(cfg.TIME_REMAINING_POINTS), Format.thousands(r.timeLeftPoints)))
    .. string.format('\nOvertake Count: %d x%s = %s', r.overtakes, Format.thousands(cfg.OVERTAKE_COUNT_POINTS), Format.thousands(r.overtakePoints))
    .. string.format('\nMax. Combo: %d x%s = %s', r.maxCombo, Format.thousands(cfg.MAX_COMBO_POINTS), Format.thousands(r.maxComboPoints))
    .. (r.perfect and ('\nPerfect: ' .. Format.thousands(r.perfectPoints)) or '')
    .. '\nTotal: ' .. Format.thousands(r.total)
  if infinite then
    message = message .. string.format('\n\nLaps completed: %d\nDistance: %.1f km\nTime: %s',
      lap - 1, distanceDriven / 1000, ac.lapTimeToString(timer.elapsedRunTime * 1e3))
  end

  ac.log(string.format('Time Rally run ended: %s, total %s (score %s, time %d, overtakes %d, max combo %d, speed bonuses %d, penalties %d, perfect %s)',
    reason, Format.thousands(r.total), Format.thousands(r.score), r.timeLeft, r.overtakes, r.maxCombo, speedBonuses.collected, scoring.penaltyCount, tostring(r.perfect)))

  results:show(r, {
    reason = reason,
    tierLabel = tierLabel,
    infinite = infinite,
    lost = lost,
    isNewBest = isNewBest,
    laps = lap - 1,
    distanceKm = distanceDriven / 1000,
    elapsed = timer.elapsedRunTime,
  })
  -- Returning true hides the rest of the UI (race HUD, apps) while the results are up; the
  -- pause menu and replays still draw as usual.
  local hook = ui.onExclusiveHUD(function (mode)
    if mode ~= 'game' or results.done then return end
    results:draw()
    return true
  end, true)
  pendingEnd = {
    hook = hook,
    title = 'Time Rally -- ' .. tierLabel,
    sessionResults = {
      summary = infinite
        and string.format('Total: %s (Score: %s)', Format.thousands(r.total), Format.thousands(r.score))
        or 'Total: ' .. Format.thousands(r.total),
      message = message,
    },
  }
end

function script.update(dt)
  if ended then
    -- Results screen: car held on the brakes, track conditions kept applied, then CSP's own
    -- results screen once the player dismisses it.
    if pendingEnd then
      physics.forceUserBrakesFor(0.25, 1)
      effects:update(dt)
      results:update()
      if results.done then
        pendingEnd.hook()
        ac.endSession(pendingEnd.title, true, pendingEnd.sessionResults)
        pendingEnd = nil
      end
    end
    return
  end

  if menuOpen then
    updateMenu(dt)
    return
  end

  if not started then
    if not updateLaunch(dt) then return end
    started = true
    -- The start-grid teleport also counts as a jump; don't let it linger into the run.
    carJumped = false
    timer:start()
    lastPos = vec3(car.position.x, car.position.y, car.position.z)
    ac.log('Time Rally: START, race begins')
  end

  if countdown then
    countdown.age = countdown.age + dt
    if countdown.age > START_SHOW_SECONDS then
      countdown = nil
    end
  end

  timer:update(dt)
  if infinite then
    timer:setBonusScale(infiniteBonusScale())
  end
  effects:update(dt)
  overtakes:update(dt, car)
  jumps:update(dt, car)
  speedBonuses:update(dt, car)

  -- Continuous base score: confirmed from GT6 footage (score climbs steadily while
  -- driving, independent of checkpoints/overtakes -- roughly 10 points per meter, measured
  -- directly from GT6_TimeRally.mp4 at 1:10-1:16: Score 239->474 over ~24.3m driven).
  if lastPos then
    local distanceDelta = car.position:distance(lastPos)
    scoring:accumulateDrivingScore(distanceDelta)
    if distanceDelta < 50 then distanceDriven = distanceDriven + distanceDelta end
  end
  lastPos = vec3(car.position.x, car.position.y, car.position.z)

  -- Course Out requires at least OFFTRACK_MIN_WHEELS off the valid surface, sustained for
  -- OFFTRACK_MIN_DURATION -- a single tyre briefly grazing the kerb should not fire this,
  -- only something closer to AC's own notion of a track-limits cut.
  if car.wheelsOutside >= cfg.OFFTRACK_MIN_WHEELS then
    offtrackSustainTime = offtrackSustainTime + dt
  else
    offtrackSustainTime = 0
  end

  if offtrackSustainTime >= cfg.OFFTRACK_MIN_DURATION and offtrackCooldown <= 0 then
    scoring:onEvent('offtrack', 0, 0, true)
    timer:applyPenalty(cfg.OFFTRACK_TIME_PENALTY)
    offtrackCooldown = cfg.OFFTRACK_PENALTY_COOLDOWN
    hud.addMessage('Course Out', -1)
    ac.log(string.format('Time Rally: Course Out (wheelsOutside=%d), timeRemaining now %.1f', car.wheelsOutside, timer.timeRemaining))
  end
  offtrackCooldown = math.max(0, offtrackCooldown - dt)

  if gateIndex <= #gates then
    local gate = gates[gateIndex]
    if Checkpoints.checkCrossing(gate, car.position, dt) then
      local bonus = timer:onGateCrossed(gate)
      -- Checkpoints score using the current combo multiplier but don't grow or reset the
      -- streak themselves -- only overtakes do that (comboDelta=0 here).
      scoring:onEvent('checkpoint', math.ceil(10 * scoring:multiplier()), 0, false)
      hud.addMessage('Time Extended', 1, string.format('+%.0f', bonus))
      effects:onGateCrossed(gate, gateIndex, lap)
      gateIndex = gateIndex + 1
      ac.log(string.format('Time Rally: lap %d/%d gate %d/%d crossed, +%.1fs', lap, laps, gateIndex - 1, #gates, bonus))

      -- Last checkpoint of a lap that isn't the final one (or any lap in infinite mode):
      -- start the next lap on the same checkpoints. On the final lap gateIndex stays past
      -- the end and checkRunEnd finishes.
      if gateIndex > #gates and (infinite or lap < laps) then
        lap = lap + 1
        gateIndex = 1
        Checkpoints.resetLap(gates)
        speedBonuses:resetLap()
        hud.addMessage((not infinite and lap == laps) and 'Final Lap' or string.format('Lap %d', lap), 1)
        ac.log(string.format('Time Rally: lap %d begins%s', lap, infinite and string.format(', bonus scale %.2f', timer.bonusScale) or ('/' .. laps)))
      end
    end
  end

  local reason, clean = checkRunEnd()
  if reason then
    endRun(reason, clean)
  end
end

-- 0..1 along the spline from the previous checkpoint (or the start line) to the next one.
-- On the grid the car sits just before the line at ~0.99, so a position more than half a lap
-- past the target is read as "just behind the start" instead.
local function gateProgress()
  if not started then return 0 end
  local target = gates[gateIndex]
  if not target then return 1 end
  local prev = gateIndex > 1 and gates[gateIndex - 1].progress or 0
  local p = car.splinePosition
  if p > target.progress + 0.5 then p = p - 1 end
  return math.saturateN((p - prev) / math.max(1e-6, target.progress - prev))
end

function script.draw3D()
  if ended or not storage.showMarkers then return end
  markers:draw(gates[gateIndex], car.position)
  -- Every Speed Bonus not yet crossed this lap; draw() fades them in by distance.
  for _, bonus in ipairs(speedBonuses.list) do
    if not bonus.crossed then speedMarkers:draw(bonus, car.position) end
  end
end

function script.drawUI()
  if ended or menuOpen then return end
  hud:draw({
    gateProgress = gateProgress(),
    cfg = cfg,
    timer = timer,
    scoring = scoring,
    gateIndex = math.min(gateIndex, #gates),
    gateCount = #gates,
    lap = lap,
    laps = laps,
    infinite = infinite,
    bestScore = bestScore:get(),
    targets = targets,
    countdown = countdown,
  })
end

ui.addSettings({ icon = 'res/settings-icon.png', name = 'Time Rally', size = { automatic = true } }, function()
  storage.showHud = ui.checkbox('Show HUD', storage.showHud)
  storage.showPopups = ui.checkbox('Show popups', storage.showPopups)
  storage.showMarkers = ui.checkbox('Show checkpoint and speed bonus markers', storage.showMarkers)
  ui.separator()
  ui.text(string.format('Difficulty multiplier: %.2f', cfg.DIFFICULTY_MULTIPLIER))
  ui.text(string.format('Car power: %.0f bhp, penalty %.1fs per checkpoint', carBhp, powerPenalty))
  ui.text(string.format('Starting time: %.0fs', timer.startingTime))
  if infinite then
    ui.text(string.format('Infinite: %d checkpoints per lap, time extensions -%g%%/min (now %.0f%%)',
      #gates, cfg.INFINITE_DECAY_PCT, timer.bonusScale * 100))
  else
    ui.text(string.format('Checkpoints: %d per lap, %d lap(s)', #gates, laps))
    ui.text(string.format('Targets (%s): %s / %s / %s', targets.source,
      Format.thousands(targets.bronze), Format.thousands(targets.silver), Format.thousands(targets.gold)))
  end
  ui.text(string.format('Preset: %s', preset.name))
  ui.text('(preset, mode, laps and difficulty are picked in the start menu)')
  ui.separator()
  ui.text('Start menu confirm button (e.g. a wheel button):')
  StartMenu.confirmButton:control(vec2(240, 0))
end)
