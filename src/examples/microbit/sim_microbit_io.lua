-- The microbit.io module of the simulated board: each function
-- as source/codal-lua.cpp in microbit-lua has it, its arguments
-- read in the same order. A pin is a handle a script gets from
-- getPin; sim_pins.lua does what CODAL does with the pin.
-- Servos and pulses the simulator does not have.

local args = require("sim_args")
local pins = require("sim_pins")
local unsupported = require("sim_unsupported")

local m = { }

-- What getAnalogPeriodUs gives a pin that is not an analog
-- output, cut to a uint32_t: DEVICE_NOT_SUPPORTED, -1002
local NOT_SUPPORTED_US = 4294966294

--- @param n integer from 0 to 32, as MicroBitIO lists the pins
function m.getPin(n)
  n = args.integer(n, 1, "getPin")
  args.check(
    0 <= n and n < #(pins.list),
    1,
    "getPin",
    "from 0 to 32"
  )
  return pins.list[n + 1].handle
end

function m.setDigitalValue(handle, value)
  local pin = pins.arg(handle, "setDigitalValue")
  value = args.integer(value, 2, "setDigitalValue")
  return pins.setDigitalValue(pin, value)
end

function m.getDigitalValue(handle)
  local pin = pins.arg(handle, "getDigitalValue")
  return pins.getDigitalValue(pin)
end

function m.setAnalogValue(handle, value)
  local pin = pins.arg(handle, "setAnalogValue")
  value = args.integer(value, 2, "setAnalogValue")
  return pins.setAnalogValue(pin, value)
end

function m.getAnalogValue(handle)
  return pins.getAnalogValue(pins.arg(handle, "getAnalogValue"))
end

function m.isInput(handle)
  return pins.isInput(pins.arg(handle, "isInput"))
end

function m.isOutput(handle)
  return pins.isOutput(pins.arg(handle, "isOutput"))
end

function m.isDigital(handle)
  return pins.isDigital(pins.arg(handle, "isDigital"))
end

function m.isAnalog(handle)
  return pins.isAnalog(pins.arg(handle, "isAnalog"))
end

function m.isTouched(handle)
  return pins.isTouched(pins.arg(handle, "isTouched"))
end

function m.setAnalogPeriod(handle, ms)
  local pin = pins.arg(handle, "setAnalogPeriod")
  ms = args.integer(ms, 2, "setAnalogPeriod")
  return pins.setAnalogPeriodUs(pin, ms * 1000 % args.UINT32)
end

function m.setAnalogPeriodUs(handle, us)
  local pin = pins.arg(handle, "setAnalogPeriodUs")
  us = args.uint32(us, 2, "setAnalogPeriodUs")
  return pins.setAnalogPeriodUs(pin, us)
end

function m.getAnalogPeriodUs(handle)
  return pins.getAnalogPeriodUs(
    pins.arg(handle, "getAnalogPeriodUs")
  )
end

--- As on the board: CODAL divides getAnalogPeriodUs by 1000
--- before it looks, so a pin that is not an analog output gives
--- DEVICE_NOT_SUPPORTED, read as a uint32_t, divided by 1000
function m.getAnalogPeriod(handle)
  local pin = pins.arg(handle, "getAnalogPeriod")
  local us = pins.getAnalogPeriodUs(pin) or NOT_SUPPORTED_US
  return math.floor(us / 1000)
end

function m.setPullUp(handle)
  pins.setPull(pins.arg(handle, "setPullUp"), "up")
  return true
end

function m.setPullDown(handle)
  pins.setPull(pins.arg(handle, "setPullDown"), "down")
  return true
end

function m.setPullNone(handle)
  pins.setPull(pins.arg(handle, "setPullNone"), "none")
  return true
end

--- The board's pins do not have it: DEVICE_NOT_IMPLEMENTED
function m.drainPin(handle)
  pins.arg(handle, "drainPin")
  return false
end

function m.eventOnEdge(handle)
  pins.eventOnEdge(pins.arg(handle, "eventOnEdge"))
  return true
end

function m.eventOnTouch(handle)
  pins.isTouched(pins.arg(handle, "eventOnTouch"))
  return true
end

function m.eventNone(handle)
  pins.eventNone(pins.arg(handle, "eventNone"))
  return true
end

function m.isActive(handle)
  return pins.isActive(pins.arg(handle, "isActive"))
end

function m.setPolarity(handle, polarity)
  local pin = pins.arg(handle, "setPolarity")
  polarity = args.integer(polarity, 2, "setPolarity")
  pins.setActiveHi(pin, polarity ~= 0)
end

function m.getPolarity(handle)
  return pins.getPolarity(pins.arg(handle, "getPolarity"))
end

function m.setActiveHi(handle)
  pins.setActiveHi(pins.arg(handle, "setActiveHi"), true)
end

function m.setActiveLo(handle)
  pins.setActiveHi(pins.arg(handle, "setActiveLo"), false)
end

function m.disconnect(handle)
  pins.disconnect(pins.arg(handle, "disconnect"))
end

unsupported.add(m, "setServoValue setServoPulseUs pulseUs" ..
    " getPulseUs eventOnPulse")

return m
