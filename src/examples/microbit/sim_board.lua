-- The simulated board as it is drawn: both sides of the PCB,
-- from the official SVG, and over them the parts whose look
-- follows the board: the LEDs of the matrix, the serial LED,
-- and the strips of the edge connector. The power LED, always
-- on, is the PCB's own. sim_pcb.lua draws the PCB, once, into a
-- canvas; sim_pcb_parts.lua draws each part, in the colour
-- given here. svg2love makes both from the SVG
-- (doc/examples/microbit). The board also knows where its
-- buttons, its logo and its pins are, for the mouse.

local draw_pcb = require("sim_pcb")
local parts = require("sim_pcb_parts")
local events = require("sim_events")
local serial = require("sim_serial")
local image = require("sim_image")
local pins = require("sim_pins")

local board = { }

-- The drawing's size: the SVG's, 1060 by 440, made 1024 wide
board.WIDTH = 1024
board.HEIGHT = 425

-- An LED off, and fully on, as the SVG has them
local LED_OFF = {
  0.302,
  0.302,
  0.302
}
local LED_ON = {
  1,
  0,
  0
}
-- A strip at 0 V and at 3 V: metallic blue and metallic red,
-- as deep as the SVG's metallic yellow of an input (#d4aa00)
local LOW = {
  0,
  0.333,
  0.831
}
local HIGH = {
  0.831,
  0,
  0
}
-- The strips of the power connector, always at their voltage
local POWER_CONNECTOR = {
  ["3V"] = HIGH,
  GND = LOW
}
-- The pin a sound goes out on, besides the speaker
-- (MicroBitAudio's, on from the start), and what it shows
-- while one plays: a PWM about half its period high. Compy
-- keeps its sounds' sources to itself, so the board goes by
-- whether any plays; while the simulator runs, only the
-- script's do.
local AUDIO_PIN = "P0"
local SOUND = pins.FULL / 2
-- How long the serial LED stays lit after a byte, in ms
local SERIAL_LIT = 100

-- The LEDs of the matrix, by row, top first, and by column,
-- left first, as the front shows them
local MATRIX = { }
local SERIAL_LED = "rect653"
-- The strips of the edge connector, each part with its strip's
-- name: front and back, left to right as the front shows them.
-- The big pads of the front are not here, but in PADS.
local STRIPS = { }
-- The big pads of the front share one path. Each is drawn on
-- its own, cut to its box: its left edge, x, here; the rest of
-- the box is the same for all.
local PAD_PATH = "path1295"
local PADS = { }

--- A row of the matrix: its LEDs' parts, left to right
local function addRow(...)
  table.insert(MATRIX, { ... })
end

addRow(
  "rect1029",
  "rect1035",
  "rect1043",
  "rect1049",
  "rect1057"
)
addRow(
  "rect1063",
  "rect1071",
  "rect1079",
  "rect1087",
  "rect1095"
)
addRow(
  "rect1103",
  "rect1111",
  "rect1119",
  "rect1127",
  "rect1135"
)
addRow(
  "rect1143",
  "rect1149",
  "rect1157",
  "rect1165",
  "rect1173"
)
addRow(
  "rect1179",
  "rect1185",
  "rect1191",
  "rect1199",
  "rect1205"
)

--- Parts of a strip of the edge connector
--- @param name string the strip's
local function addStrip(name, ...)
  for _, id in ipairs({ ... }) do
    table.insert(STRIPS, {
      name = name,
      id = id
    })
  end
end

addStrip("P3", "path1293", "path869")
addStrip("P0", "path909", "path859")
addStrip("P4", "path1291", "path871")
addStrip("P5", "path1289", "path873")
addStrip("P6", "path1287", "path875")
addStrip("P7", "path1285", "path877")
addStrip("P1", "path911", "path861")
addStrip("P8", "path1283", "path879")
addStrip("P9", "path1281", "path881")
addStrip("P10", "path1279", "path883")
addStrip("P11", "path1277", "path885")
addStrip("P12", "path1275", "path887")
addStrip("P2", "path913", "path863")
addStrip("P13", "path1273", "path889")
addStrip("P14", "path1271", "path891")
addStrip("P15", "path1269", "path893")
addStrip("P16", "path1267", "path895")
addStrip("3V", "path1265", "path897", "path915")
addStrip("3V", "path865", "path1263", "path899")
addStrip("P19", "path1261", "path901")
addStrip("P20", "path1259", "path903")
addStrip("GND", "path1257", "path905", "path917")
addStrip("GND", "path867", "path1255", "path907")

--- A big pad of the front
--- @param name string
--- @param x number its left edge
local function addPad(name, x)
  table.insert(PADS, {
    name = name,
    x = x
  })
end

addPad("P0", 39.61)
addPad("P1", 133.46)
addPad("P2", 239.38)
addPad("3V", 345.31)
addPad("GND", 439.16)

local PAD_Y = 324.75
local PAD_WIDTH = 47.82
local PAD_HEIGHT = 85.82
-- The narrow strips: where they are, and their size
local STRIP_Y = 362.31
local STRIP_WIDTH = 8.37
local STRIP_HEIGHT = 48.25
-- What a click reaches: each a box on the drawing, with the
-- name of what is there: "A", "B", "LOGO", "RESET", or the
-- name of a strip
local PLACES = { }

--- @param name string
--- @param x number the box's left edge
--- @param y number its top
--- @param width number
--- @param height number
local function addPlace(name, x, y, width, height)
  table.insert(PLACES, {
    name = name,
    left = x,
    top = y,
    right = x + width,
    bottom = y + height
  })
end

addPlace("A", 49.95, 199.95, 52.61, 52.75)
addPlace("B", 424.02, 199.95, 52.62, 52.75)
addPlace("LOGO", 225.4, 79.11, 83.3, 47.72)
addPlace("RESET", 824.41, 27.24, 52.62, 52.76)

for _, pad in ipairs(PADS) do
  addPlace(pad.name, pad.x, PAD_Y, PAD_WIDTH, PAD_HEIGHT)
end

--- A big pad of the back, the same size as the front's
--- @param name string
--- @param x number its left edge
local function addBackPad(name, x)
  addPlace(name, x, PAD_Y, PAD_WIDTH, PAD_HEIGHT)
end

addBackPad("P0", 935.48)
addBackPad("P1", 841.63)
addBackPad("P2", 735.7)
addBackPad("3V", 629.77)
addBackPad("GND", 535.92)

--- A pin's narrow strips, front and back
--- @param name string
--- @param front number the front one's left edge
--- @param back number the back one's
local function addPinStrips(name, front, back)
  addPlace(name, front, STRIP_Y, STRIP_WIDTH, STRIP_HEIGHT)
  addPlace(name, back, STRIP_Y, STRIP_WIDTH, STRIP_HEIGHT)
end

addPinStrips("P3", 30.51, 984.02)
addPinStrips("P4", 88.14, 926.4)
addPinStrips("P5", 100.22, 914.32)
addPinStrips("P6", 112.29, 902.25)
addPinStrips("P7", 124.37, 890.17)
addPinStrips("P8", 181.99, 832.54)
addPinStrips("P9", 194.07, 820.47)
addPinStrips("P10", 206.14, 808.39)
addPinStrips("P11", 218.22, 796.32)
addPinStrips("P12", 230.29, 784.25)
addPinStrips("P13", 287.92, 726.62)
addPinStrips("P14", 300, 714.54)
addPinStrips("P15", 312.07, 702.47)
addPinStrips("P16", 324.15, 690.39)
addPinStrips("P19", 405.92, 608.61)
addPinStrips("P20", 418, 596.54)

--- The PCB, drawn once
--- @return love.Canvas
local function pcbCanvas()
  local canvas = gfx.newCanvas(board.WIDTH, board.HEIGHT)
  gfx.setCanvas({
    canvas,
    stencil = true
  })
  draw_pcb()
  gfx.setCanvas()
  return canvas
end

local pcb = pcbCanvas()

--- The matrix, dark: by row and column, as MATRIX
--- @return table
local function darkMatrix()
  local leds = { }
  for row, ids in ipairs(MATRIX) do
    leds[row] = { }
    for col in ipairs(ids) do
      leds[row][col] = 0
    end
  end
  return leds
end

--- The board starts afresh: the matrix dark
function board.open()
  board.leds = darkMatrix()
end

--- How high y is up the edge connector's strips, which every
--- pin has: the same on a pin's pad, its bottom level with
--- theirs, as on its strip
--- @param y number
--- @return number 0 at the strips' bottom, 1 at their top, and
--- no further when y is past them
function board.heightAt(y)
  local up = (STRIP_Y + STRIP_HEIGHT - y) / STRIP_HEIGHT
  return math.min(math.max(up, 0), 1)
end

--- @param x number
--- @param y number
--- @return table? the place a click at x, y reaches
function board.placeAt(x, y)
  for _, place in ipairs(PLACES) do
    local across = place.left <= x and x <= place.right
    local down = place.top <= y and y <= place.bottom
    if across and down then
      return place
    end
  end
end

--- A colour t of the way from one to another
--- @param from table
--- @param to table
--- @param t number how far, 0 to 1
--- @return number r
--- @return number g
--- @return number b
local function blend(from, to, t)
  local r = from[1] + (to[1] - from[1]) * t
  local g = from[2] + (to[2] - from[2]) * t
  local b = from[3] + (to[3] - from[3]) * t
  return r, g, b
end

--- @param brightness number 0 to a fully lit pixel, image.LIT,
--- as the display gives it
local function setLedColor(brightness)
  gfx.setColor(blend(LED_OFF, LED_ON, brightness / image.LIT))
end

local function drawMatrix()
  for row, ids in ipairs(MATRIX) do
    for col, id in ipairs(ids) do
      setLedColor(board.leds[row][col])
      parts[id].draw()
    end
  end
end

--- @param id string
--- @param color table
local function drawPart(id, color)
  gfx.setColor(color)
  parts[id].draw()
end

--- The serial LED's colour: its own, lit, for a while after a
--- byte went through the port, otherwise an LED's off
--- @return table
local function serialColor()
  local last = serial.last_byte
  if last and events.now() - last < SERIAL_LIT then
    return parts[SERIAL_LED].color
  end
  return LED_OFF
end

--- A pin's voltage as a colour from 0 V's to 3 V's: a value
--- between them is a blend of the two
--- @param value number 0 to pins.FULL
--- @return table
local function voltageColor(value)
  return { blend(LOW, HIGH, value / pins.FULL) }
end

--- @param pin table
--- @return number? SOUND on the sound's pin while one plays
local function soundOn(pin)
  local sounding = pin.name == AUDIO_PIN
    and love.audio.getActiveSourceCount() > 0
  if sounding then
    return SOUND
  end
end

--- A pin's strip's colour: the sound's while one plays on it;
--- what it puts out when an output; what the mouse drives it
--- to while held; its own otherwise
--- @param pin table
--- @param id string a part of the strip
--- @return table
local function pinColor(pin, id)
  local value = soundOn(pin) or pins.output(pin)
    or pin.outside
  if value then
    return voltageColor(value)
  end
  return parts[id].color
end

--- A strip's colour: the power connector's at its voltage, a
--- pin's as the pin is
--- @param name string
--- @param id string a part of the strip
--- @return table
local function stripColor(name, id)
  local pin = pins.by_name[name]
  return POWER_CONNECTOR[name] or pinColor(pin, id)
end

local function drawStrips()
  for _, strip in ipairs(STRIPS) do
    drawPart(strip.id, stripColor(strip.name, strip.id))
  end
  for _, pad in ipairs(PADS) do
    gfx.setScissor(pad.x, PAD_Y, PAD_WIDTH, PAD_HEIGHT)
    drawPart(PAD_PATH, stripColor(pad.name, PAD_PATH))
  end
  gfx.setScissor()
end

--- The board as it is now
function board.draw()
  gfx.setColor(Color[Color.white + Color.bright])
  gfx.setBlendMode("alpha", "premultiplied")
  gfx.draw(pcb)
  gfx.setBlendMode("alpha")
  drawMatrix()
  drawPart(SERIAL_LED, serialColor())
  drawStrips()
end

return board
