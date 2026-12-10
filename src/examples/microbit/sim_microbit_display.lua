-- The microbit.display module of the simulated board: each
-- function as source/codal-lua.cpp in microbit-lua has it, its
-- arguments read in the same order, with the same defaults.
-- sim_display.lua does what CODAL does with them. The light
-- level is the one simboard.lua gives (sim_sensors.lua).

local args = require("sim_args")
local image = require("sim_image")
local display = require("sim_display")
local sensors = require("sim_sensors")

local m = { }

-- CODAL's defaults: how long a character is shown and a column
-- of a scroll takes, in ms; by how much a pan moves; where
-- animate starts, and that it clears the display after the
-- last frame
local PRINT_SPEED = 400
local SCROLL_SPEED = display.DEFAULT_SCROLL_SPEED
local STRIDE = -1
local START = display.ANIMATE_DEFAULT_POS
local AUTOCLEAR = 1

function m.getWidth()
  return display.WIDTH
end

function m.getHeight()
  return display.HEIGHT
end

function m.setBrightness(b)
  return display.setBrightness(
    args.integer(b, 1, "setBrightness")
  )
end

function m.getBrightness()
  return display.brightness
end

m.enable = display.enable
m.disable = display.disable

function m.screenShot()
  return image.toScript(display.image)
end

function m.setDisplayMode(mode)
  display.mode = args.integer(mode, 1, "setDisplayMode")
end

function m.getDisplayMode()
  return display.mode
end

function m.clear()
  image.clear(display.image)
end

--- @return integer the light level, 0 to 255
function m.readLightLevel()
  return sensors.light
end

function m.setSleep(...)
  args.check(
    select("#", ...) > 0,
    1,
    "setSleep",
    "value expected"
  )
  local sleep = ...
  display.setSleep(sleep)
end

m.busy = display.busy
m.stopAnimation = display.stopAnimation

--- A text function's arguments: the text, and the delay, the
--- given default when none
--- @return string text
--- @return integer delay
local function textArgs(fname, text, delay, default)
  return args.string(text, 1, fname), args.optInteger(
    delay,
    default,
    2,
    fname
  )
end

function m.printAsync(text, delay)
  return display.printAsync(
    textArgs("printAsync", text, delay, PRINT_SPEED)
  )
end

function m.print(text, delay)
  return display.print(
    textArgs("print", text, delay, PRINT_SPEED)
  )
end

function m.scrollAsync(text, delay)
  return display.scrollAsync(
    textArgs("scrollAsync", text, delay, SCROLL_SPEED)
  )
end

function m.scroll(text, delay)
  return display.scroll(
    textArgs("scroll", text, delay, SCROLL_SPEED)
  )
end

--- animate's arguments, read as the board reads them: the
--- numbers first, the image last
local function animArgs(fname, img, delay, stride, pos, clear)
  delay = args.integer(delay, 2, fname)
  stride = args.integer(stride, 3, fname)
  pos = args.optInteger(pos, START, 4, fname)
  clear = args.optInteger(clear, AUTOCLEAR, 5, fname)
  img = image.fromScript(img, 1, fname)
  return img, delay, stride, pos, clear
end

function m.animateAsync(img, delay, stride, pos, clear)
  return display.animateAsync(
    animArgs("animateAsync", img, delay, stride, pos, clear)
  )
end

function m.animate(img, delay, stride, pos, clear)
  return display.animate(
    animArgs("animate", img, delay, stride, pos, clear)
  )
end

--- show's arguments: the place, alpha and the delay, the given
--- default when none, then the image
local function showArgs(fname, img, x, y, alpha, delay, default)
  x = args.optInteger(x, 0, 2, fname)
  y = args.optInteger(y, 0, 3, fname)
  alpha = args.optInteger(alpha, 0, 4, fname)
  delay = args.optInteger(delay, default, 5, fname)
  return image.fromScript(img, 1, fname), x, y, alpha, delay
end

function m.show(img, x, y, alpha, delay)
  return display.printImage(
    showArgs("show", img, x, y, alpha, delay, 0)
  )
end

function m.showAsync(img, x, y, alpha, delay)
  return display.printImageAsync(
    showArgs("showAsync", img, x, y, alpha, delay, PRINT_SPEED)
  )
end

--- pan's arguments: the delay and the stride, then the image
local function panArgs(fname, img, delay, stride)
  delay = args.optInteger(delay, SCROLL_SPEED, 2, fname)
  stride = args.optInteger(stride, STRIDE, 3, fname)
  return image.fromScript(img, 1, fname), delay, stride
end

function m.pan(img, delay, stride)
  return display.scrollImage(panArgs("pan", img, delay, stride))
end

function m.panAsync(img, delay, stride)
  return display.scrollImageAsync(
    panArgs("panAsync", img, delay, stride)
  )
end

-- The rotations, CODAL's MATRIX_DISPLAY_ROTATION_0 to _270
function m.rotateUp()
  display.rotation = 0
end

function m.rotateRight()
  display.rotation = 1
end

function m.rotateDown()
  display.rotation = 2
end

function m.rotateLeft()
  display.rotation = 3
end

function m.setPixelValue(x, y, value)
  x = args.integer(x, 1, "setPixelValue")
  y = args.integer(y, 2, "setPixelValue")
  value = args.integer(value, 3, "setPixelValue") % 256
  return image.setPixel(display.image, x, y, value)
end

function m.getPixelValue(x, y)
  x = args.integer(x, 1, "getPixelValue")
  y = args.integer(y, 2, "getPixelValue")
  return image.getPixel(display.image, x, y)
end

return m
