-- The simulated board's random numbers, as codal-core makes
-- them (codal::random): a 32-bit linear feedback shift
-- register, Bruce Schneier's, gives a number a bit a step, and
-- the number is drawn again while it is past the largest asked
-- for. After the same seed, the numbers are the board's.

local bit = require("bit")

local random = { }

-- The seed the board takes when it has none: 0xC0DA1
local DEFAULT_SEED = 789921

-- The register, 0 before a seed
local register = 0

--- @param seed integer from 0 to 2^32 - 1; 0 for none yet
function random.seed(seed)
  register = seed
end

--- The register goes a step: the bit the taps give comes in at
--- the top, and the lowest goes out
--- @return integer the register's lowest bit now
local function step()
  local r = register
  local taps = bit.bxor(
    bit.rshift(r, 31),
    bit.rshift(r, 6),
    bit.rshift(r, 4),
    bit.rshift(r, 2),
    bit.rshift(r, 1),
    r
  )
  local top = bit.lshift(bit.band(taps, 1), 31)
  register = bit.bor(top, bit.rshift(r, 1))
  return bit.band(register, 1)
end

--- A draw: as many bits as largest has
--- @param largest integer
--- @return integer
local function draw(largest)
  local number = 0
  local bits = largest
  repeat
    number = number * 2 + step()
    bits = math.floor(bits / 2)
  until bits == 0
  return number
end

--- A number from 0 to max - 1, drawn again while it is past it
--- @param max integer above 0
--- @return integer
function random.below(max)
  if register == 0 then
    register = DEFAULT_SEED
  end
  local number
  repeat
    number = draw(max - 1)
  until number < max
  return number
end

return random
