-- The micro:bit simulator. sim(file) in the tools runs it as
-- run(nil, "simulator.lua", file): the script in the file,
-- or the one a firmware file keeps, runs here as on the board.
-- The mouse presses the board's buttons and drives its pins;
-- the reset button on the back starts the board again. What
-- the board sends out through its USB serial port shows under
-- it, as a hex dump or as lines of text, Tab switching them,
-- the wheel and PageUp and PageDown scrolling them; what is
-- typed in the field goes in. Esc ends the simulation.

local events = require("sim_events")
local script = require("sim_script")
local serial = require("sim_serial")
local board = require("sim_board")
local display = require("sim_display")
local pins = require("sim_pins")
local mouse = require("sim_mouse")
local dump = require("sim_hexdump")
local lines = require("sim_lines")
local microbit = require("sim_microbit")
local sensors = require("sim_sensors")
local robots = require("sim_robots")
local hex = require("hex")

local filename = ...

-- The board's modules, by name
local MODULES = { }
MODULES.microbit = microbit
MODULES["microbit.display"] = require("sim_microbit_display")
MODULES["microbit.io"] = require("sim_microbit_io")
MODULES["microbit.serial"] = require("sim_microbit_serial")
MODULES["microbit.audio"] = require("sim_microbit_audio")
MODULES["microbit.accelerometer"] = require(
  "sim_microbit_accelerometer"
)
MODULES["microbit.compass"] = require("sim_microbit_compass")
MODULES["microbit.thermometer"] = require(
  "sim_microbit_thermometer"
)
MODULES["microbit.radio"] = require("sim_microbit_radio")
MODULES.tpbot = require("sim_tpbot")
MODULES.tpbot2 = require("sim_tpbot2")
MODULES.nezha2 = require("sim_nezha2")
MODULES.robot = require("sim_robot")
MODULES["microbit.i2c"] = require("sim_microbit_i2c")
MODULES.planetx = require("sim_planetx")
MODULES.neopixel = require("sim_neopixel")
MODULES.joystick = require("sim_joystick")
-- The mouse button that presses: the primary one
local PRESS = 1
-- How many of the lines typed are kept to walk back through,
-- and which way up and down past the field's edge walk them
local RECALL = 100
local STEP = {
  up = -1,
  down = 1
}
-- What shows under the board: the dump, or the lines; and how
-- far back from their last it is scrolled, in rows
local view = dump
local back = 0
-- The lines typed, newest last, and where the walk through
-- them is: past the newest is the line being typed, kept as
-- it was left while the walk is away from it
local typed_lines = { }
local at = 1
local draft = ""

--- A handler's mistake, said on the port and scrolled by on
--- the display (lua_events_mistake)
--- @param text string
local function mistake(text)
  serial.send("\r\nRuntime error: " .. text .. "\r\n", true)
  display.scrollAsync(text, display.DEFAULT_SCROLL_SPEED)
end

--- What stopped the script, scrolled by on the display, as
--- source/main.cpp does
--- @param title string
--- @param err any
local function fail(title, err)
  display.scroll(title, display.DEFAULT_SCROLL_SPEED)
  local text = events.textOf(err)
  if text then
    display.scroll(text, display.DEFAULT_SCROLL_SPEED)
  end
end

-- The script: a Lua file as it is, or the one a firmware file
-- keeps. Without the file there is nothing to run: readfile has
-- said so, and the simulation ends before it starts.
local content = readfile(filename)
if not content then
  return
end
local source = content
if filename:lower():match("%.hex$") then
  source = hex.script(hex.parse(content))
end

--- The board's parts as it starts them: simboard.lua read
--- again, and a new seed for the random numbers
local function openBoard()
  board.open()
  display.open()
  pins.open()
  serial.open()
  sensors.open()
  robots.open()
  microbit.seedRandom()
end

--- The board starts, or starts again: everything afresh, its
--- sound cut off, and the script from its beginning. What it
--- sent through the port stays sent.
local function start()
  love.audio.stop()
  openBoard()
  local env = script.open(MODULES)
  events.open(env, {
    source = microbit.DEVICE_ID_SERIAL,
    value = microbit.CODAL_SERIAL_EVT_HEAD_MATCH,
    timestamp = 0
  }, mistake)
  script.boot(source, fail)
end

function love.update()
  display.update()
  pins.update()
  robots.update()
  events.ring()
  events.step()
  if events.reset_asked then
    start()
  end
  serial.update()
end

function love.mousepressed(x, y, button)
  local place = board.placeAt(x, y)
  if button ~= PRESS or not place then
    return
  end
  if place.name == "RESET" then
    start()
  else
    mouse.press(place, board.heightAt(y))
  end
end

function love.mousemoved(_, y)
  mouse.move(board.heightAt(y))
end

function love.mousereleased(_, _, button)
  if button == PRESS then
    mouse.release()
  end
end

--- Rows further back, or nearer the last when by is less than 0
--- @param by integer
local function scroll(by)
  back = math.max(0, back + by)
end

function love.wheelmoved(_, dy)
  scroll(dy)
end

-- What the keys taken from the field do
local KEYS = { }

KEYS.escape = stop

function KEYS.tab()
  view = view == dump and lines or dump
  back = 0
end

function KEYS.pageup()
  scroll(dump.ROWS)
end

function KEYS.pagedown()
  scroll(-dump.ROWS)
end

--- The keys in KEYS are taken; every other key is the field's
--- @param key string
--- @return boolean taken
function compy.input.hooks.keypressed(key)
  local act = KEYS[key]
  if act then
    act()
  end
  return act ~= nil
end

--- However the simulator stops, its picture goes with it: the
--- canvas keeps a stopped program's last frame otherwise
function compy.before_exit()
  gfx.clear()
end

--- A line typed in the field goes in through the port, as a
--- terminal sends it: its lines ended with CR. It is kept for
--- the walk back, unless it is the newest kept again.
--- @param text string
local function typed(text)
  if text ~= typed_lines[#typed_lines] then
    table.insert(typed_lines, text)
    if #typed_lines > RECALL then
      table.remove(typed_lines, 1)
    end
  end
  at = #typed_lines + 1
  serial.receive(text:gsub("\n", "\r") .. "\r")
end

--- Up and down past the field's edge walk through the lines
--- typed, as in the terminal project: up to the oldest, down
--- past the newest back to the line being typed; left and
--- right do not
--- @param dir string
local function walk(dir)
  local step = STEP[dir]
  if step then
    if at > #typed_lines then
      draft = compy.input.get_text()
    end
    at = math.max(1, math.min(at + step, #typed_lines + 1))
    compy.input.set_text(typed_lines[at] or draft)
  end
end

function love.draw()
  display.render(board.leds)
  board.draw()
  back = view.draw(0, board.HEIGHT, back)
end

compy.input.show({
  prompt = "serial",
  on_text_entered = typed,
  on_limit_reached = walk
})
start()
