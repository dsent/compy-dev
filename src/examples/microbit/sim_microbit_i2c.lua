-- The microbit.i2c module of the simulated board, as
-- source/codal-lua.cpp in microbit-lua has it: the bus on the
-- edge connector, with nothing on it, so that a read or a write
-- checks its arguments, then fails as the board's does.

local args = require("sim_args")

local m = { }

-- The most bytes a read takes
local READ_MOST = 256

function m.read(address, length)
  args.integer(address, 1, "read")
  length = args.integer(length, 2, "read")
  args.check(
    0 <= length and length <= READ_MOST,
    2,
    "read",
    "0 to 256 bytes"
  )
  error("i2c read error", 0)
end

function m.write(address, data)
  args.integer(address, 1, "write")
  args.string(data, 2, "write")
  error("i2c write error", 0)
end

return m
