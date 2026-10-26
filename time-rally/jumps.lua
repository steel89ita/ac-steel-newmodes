--[[
  Jump bonus: tracks continuous airtime and, on landing, awards score plus countdown time
  (JUMP_TIME_BONUS seconds for every full JUMP_TIME_INTERVAL seconds in the air, minimum one --
  by default 1s per 0.5s, at least 1s). Time is exact, not scaled by difficulty, same as the
  overtake time bonus.

  Airborne = all four tyres carrying (almost) no load. This replaced a downward raycast with
  a fixed ride-height guess, which only ever fired while bouncing over grass.
]]

local Jumps = {}

local AIRBORNE_LOAD_N = 50

local function isAirborne(car)
  for i = 0, 3 do
    if car.wheels[i].load > AIRBORNE_LOAD_N then
      return false
    end
  end
  return true
end

function Jumps.new(cfg, scoring, timer, hud, audio)
  local self = {
    cfg = cfg,
    airTime = 0,
  }

  function self:update(dt, car)
    if isAirborne(car) then
      self.airTime = self.airTime + dt
    elseif self.airTime > 0 then
      if self.airTime >= self.cfg.JUMP_MIN_AIRTIME then
        local points = self.cfg.JUMP_BASE_SCORE + self.airTime * self.cfg.JUMP_SCORE_PER_SECOND_AIRTIME
        -- Every scored jump earns at least one JUMP_TIME_BONUS (1s by default); setting it to 0
        -- still disables the time bonus entirely.
        local seconds = math.max(1, math.floor(self.airTime / self.cfg.JUMP_TIME_INTERVAL)) * self.cfg.JUMP_TIME_BONUS
        -- Only overtakes grow the combo streak (per GT6's confirmed formula).
        scoring:onEvent('jump', points, 0, false)
        if seconds > 0 then
          timer:addTime(seconds)
        end
        audio.announce('JumpBonus')
        hud.addMessage('Jump Bonus', 1, seconds > 0 and string.format('+%g', seconds) or nil)
        ac.log(string.format('Time Rally: Jump Bonus, %.2fs airtime, +%g s, +%.0f points', self.airTime, seconds, points))
      end
      self.airTime = 0
    end
  end

  return self
end

return Jumps
