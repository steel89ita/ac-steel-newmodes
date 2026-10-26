--[[
  Score + combo, shared by checkpoints, overtakes, jumps, collisions and off-track events
  through a single onEvent() entry point.

  Combo matches the confirmed GT6 formula exactly: a streak counter that only grows on
  overtakes (+1 per overtake, no time decay), displayed as a 1.0-based multiplier
  (multiplier = 1 + streak * 0.1, e.g. 26 overtakes -> "x3.6"), hidden until the streak
  reaches 1. Checkpoints and jumps score using the current multiplier but don't grow or
  reset the streak themselves; only a collision/off-track event resets it to 0.
]]

local Scoring = {}

function Scoring.new(cfg, audio, hud)
  local self = {
    cfg = cfg,
    score = 0,
    comboStreak = 0,
    maxCombo = 0,
    overtakeCount = 0,
    jumpCount = 0,
    penaltyCount = 0,
  }

  function self:multiplier()
    return 1 + self.comboStreak * 0.1
  end

  -- Continuous base score for distance driven -- confirmed from GT6 footage: Score climbs
  -- steadily while driving even between checkpoints/overtakes, at roughly BASE_SCORE_PER_METER
  -- points per meter (measured ~10 pts/m directly from GT6_TimeRally.mp4). Not affected by
  -- the combo multiplier -- only the discrete checkpoint/overtake/jump bonuses are.
  function self:accumulateDrivingScore(distanceMeters)
    -- Guards against a single-frame spike from a teleport/recovery reset being
    -- misread as 50+ meters of "driving" and awarding a huge score jump.
    if distanceMeters <= 0 or distanceMeters > 50 then return end
    self.score = self.score + distanceMeters * self.cfg.BASE_SCORE_PER_METER
  end

  -- kind: 'checkpoint' | 'overtake' | 'jump' | 'collision' | 'offtrack'
  -- comboDelta: streak units to add (0 for events that don't grow the combo)
  function self:onEvent(kind, points, comboDelta, resetCombo)
    if resetCombo then
      self.penaltyCount = self.penaltyCount + 1
      if self.comboStreak > 0 then
        audio.announce('ComboLost')
        hud.addMessage('Combo Lost', -1)
      end
      self.comboStreak = 0
    else
      self.comboStreak = self.comboStreak + (comboDelta or 0)
    end

    self.score = math.max(0, self.score + points)
    if self.comboStreak > self.maxCombo then
      self.maxCombo = self.comboStreak
    end

    if kind == 'overtake' then
      self.overtakeCount = self.overtakeCount + 1
    elseif kind == 'jump' then
      self.jumpCount = self.jumpCount + 1
    end
  end

  return self
end

return Scoring
