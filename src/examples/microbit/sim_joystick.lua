-- The joystick module of the simulated board, as
-- source/codal-lua.cpp in microbit-lua has it for the
-- joystick:bit. Everything it does is on the board's own pins,
-- so with no joystick:bit the mouse plays it: its buttons are
-- P5 and P11 to P15, its stick P1 and P2, its vibration motor
-- P16, on while the pin is low.

local args = require("sim_args")
local events = require("sim_events")
local pins = require("sim_pins")

local m = { }

-- The buttons' pins, by the letter on each (joystick_pin)
local BUTTON_PINS = {
  A = "P5",
  B = "P11",
  C = "P12",
  D = "P13",
  E = "P14",
  F = "P15"
}
-- What a stick's reading is at its middle, and at either end
-- from there
local MIDDLE = 512
-- How long a vibration lasts unless given, in ms
local VIBRATION = 1000

--- The button named at 1, one letter of A to F in either case;
--- none for any other name
--- @param name any
--- @param fname string
--- @return table? its pin
local function buttonArg(name, fname)
  local letter = args.string(name, 1, fname):upper()
  return pins.by_name[BUTTON_PINS[letter]]
end

--- vibrate(ms): the motor on now, off ms later
function m.vibrate(ms)
  ms = args.optInteger(ms, VIBRATION, 1, "vibrate")
  pins.setDigitalValue(pins.by_name.P16, 0)
  events.after(ms % args.UINT32, function()
    pins.setDigitalValue(pins.by_name.P16, 1)
  end)
end

--- getButtonPin(name): the button's pin, or nothing
function m.getButtonPin(name)
  local pin = buttonArg(name, "getButtonPin")
  if pin then
    return pin.handle
  end
end

--- isDown(name): whether the button is pressed, its pin low, or
--- nothing
function m.isDown(name)
  local pin = buttonArg(name, "isDown")
  if pin then
    return pins.getDigitalValue(pin) == 0
  end
end

--- position(): where the stick is, x and y, each -1 to 1
--- @return number x
--- @return number y
function m.position()
  local x = pins.getAnalogValue(pins.by_name.P1) - MIDDLE
  local y = pins.getAnalogValue(pins.by_name.P2) - MIDDLE
  return x / MIDDLE, y / MIDDLE
end

return m
