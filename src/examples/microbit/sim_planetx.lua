-- The planetx module of the simulated board, as
-- source/codal-lua.cpp in microbit-lua has it, with no PlanetX
-- sensor plugged in: its RJ ports are the board's own pins, and
-- a trimpot on one reads as the pin reads, but the gesture and
-- the colour sensors on the I2C bus are not there, and say so.

local args = require("sim_args")
local pins = require("sim_pins")

local m = { }

-- Each RJ port's digital and analog pin, by getPin's number
-- (digitalRJ, analogRJ)
local DIGITAL_RJ = {
  8,
  12,
  14,
  16
}
local ANALOG_RJ = {
  1,
  2,
  13,
  15
}
-- What an analog reading counts up to, a trimpot turned fully
local FULL_TURN = 1024

--- The RJ port at 1, 1 to 4 (getPort)
--- @param port any
--- @param fname string
--- @return integer
local function portArg(port, fname)
  port = args.integer(port, 1, fname)
  args.check(
    1 <= port and port <= #DIGITAL_RJ,
    1,
    fname,
    "RJ port 1 to 4"
  )
  return port
end

function m.getDigitalPin(port)
  local n = DIGITAL_RJ[portArg(port, "getDigitalPin")]
  return pins.list[n + 1].handle
end

function m.getAnalogPin(port)
  local n = ANALOG_RJ[portArg(port, "getAnalogPin")]
  return pins.list[n + 1].handle
end

--- trimpot(pin): how far the trimpot on the pin is turned, 0 to
--- 1; nothing when the pin is not analog
--- @return number?
function m.trimpot(handle)
  local pin = pins.arg(handle, "trimpot")
  local reading = pins.getAnalogValue(pin)
  return reading and reading / FULL_TURN
end

function m.gesture()
  error("no gesture sensor", 0)
end

--- colorRGB, colorHSV and color: no colour sensor answers
local function noColorSensor()
  error("no color sensor", 0)
end

m.colorRGB = noColorSensor
m.colorHSV = noColorSensor
m.color = noColorSensor

return m
