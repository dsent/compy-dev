-- The neopixel module of the simulated board, as
-- source/codal-lua.cpp in microbit-lua has it, with no strip on
-- the pin: what is sent leaves the pin low, as the board's
-- leaves it, and goes nowhere. color is the board's own
-- arithmetic.

local args = require("sim_args")
local pins = require("sim_pins")

local m = { }

-- How many LEDs clear clears unless given, and how bright color
-- makes a colour unless given
local LEDS = 10
local BRIGHTNESS = 64
-- The bits of a colour number for green, red and blue, and
-- the number with all three, white
local GREEN = 4
local RED = 2
local BLUE = 1
local WHITE = GREEN + RED + BLUE
-- The brightest a colour is: a byte's most
local BRIGHTEST = 255

--- send(pin, data): the bytes go out on the pin
function m.send(handle, data)
  local pin = pins.arg(handle, "send")
  args.string(data, 2, "send")
  pins.setDigitalValue(pin, 0)
end

--- clear(pin, n): n LEDs' worth of zeros go out on the pin
function m.clear(handle, n)
  local pin = pins.arg(handle, "clear")
  local leds = args.optInteger(n, LEDS, 2, "clear")
  args.check(0 <= leds, 2, "clear", "negative")
  pins.setDigitalValue(pin, 0)
end

--- One colour's byte: the brightness when the colour number
--- has the colour's bit, else 0
--- @param c integer the colour number
--- @param bit integer the colour's
--- @param b integer the brightness
--- @return integer
local function part(c, bit, b)
  return (math.floor(c / bit) % 2) * b
end

--- color's argument n, from 0 to most
--- @param value integer
--- @param most integer
--- @param n integer
--- @param message string what is wrong otherwise
local function checkUpTo(value, most, n, message)
  args.check(0 <= value and value <= most, n, "color", message)
end

--- color's colour number and brightness, both read before
--- either is checked, as the board's are
--- @return integer c
--- @return integer b
local function colorArgs(c, b)
  c = args.integer(c, 1, "color")
  b = args.optInteger(b, BRIGHTNESS, 2, "color")
  checkUpTo(c, WHITE, 1, "color from 0 to 7")
  checkUpTo(b, BRIGHTEST, 2, "brightness from 0 to 255")
  return c, b
end

--- color(c, b): the bytes of one LED, green, red and blue
--- @return string
function m.color(c, b)
  c, b = colorArgs(c, b)
  return string.char(
    part(c, GREEN, b),
    part(c, RED, b),
    part(c, BLUE, b)
  )
end

return m
