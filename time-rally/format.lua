--[[
  Shared number formatting, e.g. 999999999 -> "999,999,999".
]]

local Format = {}

function Format.thousands(n)
  n = math.floor(n)
  local sign = n < 0 and '-' or ''
  n = math.abs(n)
  local s = tostring(n)
  local result = s:reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', '')
  return sign .. result
end

return Format
