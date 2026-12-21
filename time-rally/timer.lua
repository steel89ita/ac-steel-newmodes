--[[
  Countdown timer state machine: timeRemaining is the actual "lose" condition (the HUD's
  big number), elapsedRunTime is a separate up-counter used only to enforce the hard
  MAX_RUN_TIME_SECONDS cap regardless of how much time has been stockpiled from gates.
]]

local Timer = {}

-- A strong power penalty must never leave the run with no starting clock or turn a
-- checkpoint into zero/negative time.
local MIN_STARTING_TIME = 10
local MIN_EXTENSION = 1

-- Turn-aware time-extended formula: distance since the previous gate divided by a segment
-- reference speed (lower through corners, higher on straights), plus a small fixed buffer,
-- all divided by the difficulty (higher difficulty = less time), minus the car's power
-- penalty. Pure, so targets.lua can estimate a par run with exactly the same numbers.
function Timer.extension(cfg, gate, powerPenalty)
  local referenceSpeedMs = math.max(1, gate.referenceSpeedMs)
  local difficulty = math.max(0.1, cfg.DIFFICULTY_MULTIPLIER)
  local bonus = (gate.distanceFromPrev / referenceSpeedMs + cfg.FIXED_TIME_BUFFER) / difficulty
  return math.max(MIN_EXTENSION, bonus - powerPenalty)
end

-- powerPenalty: seconds (already scaled by difficulty) taken off the starting time and off
-- every checkpoint extension, so powerful cars get less time.
function Timer.new(cfg, audio, powerPenalty)
  local startingTime = math.max(MIN_STARTING_TIME, cfg.STARTING_TIME - powerPenalty)
  local self = {
    cfg = cfg,
    powerPenalty = powerPenalty,
    startingTime = startingTime,
    timeRemaining = startingTime,
    elapsedRunTime = 0,
    running = false,
    -- Infinite mode shrinks checkpoint time extensions over the run; always 1 otherwise.
    bonusScale = 1,
  }

  -- The start menu (startmenu.lua) can change the difficulty, and with it the power penalty,
  -- before the run starts.
  function self:setPowerPenalty(penalty)
    self.powerPenalty = penalty
    self.startingTime = math.max(MIN_STARTING_TIME, cfg.STARTING_TIME - penalty)
    self.timeRemaining = self.startingTime
  end

  function self:start()
    self.running = true
    self.timeRemaining = self.startingTime
    self.elapsedRunTime = 0
  end

  function self:update(dt)
    if not self.running then return end
    self.timeRemaining = self.timeRemaining - dt
    self.elapsedRunTime = self.elapsedRunTime + dt
  end

  function self:setBonusScale(scale)
    self.bonusScale = scale
  end

  function self:onGateCrossed(gate)
    local bonus = math.max(MIN_EXTENSION, Timer.extension(self.cfg, gate, self.powerPenalty) * self.bonusScale)
    self.timeRemaining = self.timeRemaining + bonus
    audio.announce('TimeExtended')
    return bonus
  end

  -- Bonus time (overtakes, jumps). Not scaled by bonusScale: only checkpoint extensions
  -- shrink in infinite mode.
  function self:addTime(seconds)
    self.timeRemaining = self.timeRemaining + seconds
  end

  function self:applyPenalty(seconds)
    self.timeRemaining = math.max(0, self.timeRemaining - seconds)
  end

  return self
end

return Timer
