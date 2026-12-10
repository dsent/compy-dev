-- The board's pins as CODAL keeps them (codal-nrf52's
-- source/NRF52Pin.cpp): a pin is in the mode the last call
-- that used it set, an input, an output or a touch input; an
-- output puts out a level, or a PWM; an input reads what
-- drives it from outside, the mouse here, or else its pull. A
-- button may be attached to a pin: A and B are on P5 and P11,
-- the logo touches its own pin, and any pin made a touch input
-- gets one. Changing a pin's mode lets go of its button, and of
-- its events, as on the board.

local args = require("sim_args")
local events = require("sim_events")
local buttons = require("sim_buttons")
local microbit = require("sim_microbit")

local pins = { }

-- The highest value a pin puts out or reads: 3 V
-- (DEVICE_PIN_MAX_OUTPUT)
pins.FULL = 1023
-- From this value up, an input reads 1
local THRESHOLD = 512
-- The pins of the matrix's columns and rows
local MATRIX_PINS = {
  "P3",
  "P4",
  "P6",
  "P7",
  "P10",
  "ROW1",
  "ROW2",
  "ROW3",
  "ROW4",
  "ROW5"
}
-- The pins that are only digital
local DIGITAL_ONLY = {
  USBTX = true,
  USBRX = true
}
-- A pin's pull as the board starts it (DEVICE_DEFAULT_PULLMODE
-- in codal-microbit-v2's target.json); the pins inside the
-- board, from getPin's 19, the logo, on, have none
local DEFAULT_PULL = "down"
local FIRST_INSIDE = 19
-- A pin's edges (DEVICE_PIN_EVT_RISE, DEVICE_PIN_EVT_FALL),
-- and which one comes by the level the pin went to
local EVT_RISE = 2
local EVT_FALL = 3
local EDGE = {
  [0] = EVT_FALL,
  [1] = EVT_RISE
}
-- The nRF52's PWM: its clock in MHz, the most its counter
-- counts, and by how much at most it may divide the clock down
local PWM_CLOCK = 16
local PWM_COUNTER = 32768
local PWM_SCALE_MAX = 128
-- The PWM's period at the start, in microseconds: 50 Hz
local PWM_PERIOD = 20000

-- The pins as MicroBitIO lists them, getPin's 0 first: each
-- one's name, and the source of its events (ID_PIN_*)
local LIST = { }

--- @param name string
--- @param id integer
local function addToList(name, id)
  table.insert(LIST, {
    name = name,
    id = id
  })
end

addToList("P0", 100)
addToList("P1", 101)
addToList("P2", 102)
addToList("P3", 103)
addToList("P4", 104)
addToList("P5", 105)
addToList("P6", 106)
addToList("P7", 107)
addToList("P8", 108)
addToList("P9", 109)
addToList("P10", 110)
addToList("P11", 111)
addToList("P12", 112)
addToList("P13", 113)
addToList("P14", 114)
addToList("P15", 115)
addToList("P16", 116)
addToList("P19", 119)
addToList("P20", 120)
addToList("LOGO", 121)
addToList("SPEAKER", 122)
addToList("RUNMIC", 123)
addToList("MIC", 134)
addToList("SDA", 124)
addToList("SCL", 125)
addToList("ROW1", 126)
addToList("ROW2", 127)
addToList("ROW3", 128)
addToList("ROW4", 129)
addToList("ROW5", 130)
addToList("USBTX", 131)
addToList("USBRX", 132)
addToList("IRQ1", 133)

local pwm_period

--- A pin as the board starts it: no mode, its pull the
--- default, active low
--- @param entry table name and id
--- @return table
local function newPin(entry)
  return {
    name = entry.name,
    id = entry.id,
    analog = not DIGITAL_ONLY[entry.name],
    handle = newproxy(false),
    pull = DEFAULT_PULL,
    active_hi = false,
    edges = false,
    touch = false,
    level = 0,
    duty = 0
  }
end

--- A button on the pin, as a Button or a TouchButton takes it:
--- a digital input with no pull
--- @param pin table
--- @param id integer the source of the button's events
--- @return table the button
local function attach(pin, id)
  pin.mode = "digital_in"
  pin.pull = "none"
  pin.button = buttons.new(id)
  return pin.button
end

--- The matrix's pins let go by the display: inputs, high
--- impedance, their pulls as they were
-- (NRF52LEDMatrix::disable)
function pins.freeMatrixPins()
  for _, name in ipairs(MATRIX_PINS) do
    pins.getDigitalValue(pins.by_name[name])
  end
end

--- The matrix's pins taken by the display: inputs with no pull,
--- which the display drives on its own (NRF52LEDMatrix::enable)
function pins.takeMatrixPins()
  for _, name in ipairs(MATRIX_PINS) do
    pins.setPull(pins.by_name[name], "none")
  end
  pins.freeMatrixPins()
end

--- The pins inside the board with no pull, as MicroBitIO leaves
--- them
local function insideWithoutPull()
  for i = FIRST_INSIDE + 1, #(pins.list) do
    pins.setPull(pins.list[i], "none")
  end
end

--- The pins as the board's start leaves them: those inside
--- with no pull, A and B on P5 and P11, the logo a touch input,
--- the matrix's pins taken by the display, which starts on, and
--- IRQ1 an input pulled up
local function asTheBoardStarts()
  insideWithoutPull()
  buttons.pair(
    attach(pins.by_name.P5, microbit.DEVICE_ID_BUTTON_A),
    attach(pins.by_name.P11, microbit.DEVICE_ID_BUTTON_B)
  )
  local logo = pins.by_name.LOGO
  attach(logo, logo.id)
  logo.touch = true
  pins.takeMatrixPins()
  local irq1 = pins.by_name.IRQ1
  pins.getDigitalValue(irq1)
  pins.setPull(irq1, "up")
end

--- The pins start afresh, as the board starts them.
--- pins.list has them in getPin's order, pins.by_name by name,
--- pins.by_handle by the handle a script holds for one.
function pins.open()
  pins.list = { }
  pins.by_name = { }
  pins.by_handle = { }
  for i, entry in ipairs(LIST) do
    local pin = newPin(entry)
    pins.list[i] = pin
    pins.by_name[pin.name] = pin
    pins.by_handle[pin.handle] = pin
  end
  asTheBoardStarts()
  pwm_period = PWM_PERIOD
end

--- The pin a handle at argument 1 stands for, checked as
--- luaL_checkPin checks it
--- @param handle any
--- @param fname string
--- @return table
function pins.arg(handle, fname)
  local pin = pins.by_handle[handle]
  args.check(
    pin ~= nil,
    1,
    fname,
    "lightuserdata expected, got " .. type(handle)
  )
  return pin
end

--- What the pin reads as a number: what drives it from outside,
--- or else its pull. With no pull it reads high: a touch input,
--- which has none, must, for a finger to take it low.
--- @param pin table
--- @return integer 0 to FULL
local function reading(pin)
  if pin.outside then
    return pin.outside
  end
  if pin.pull == "down" then
    return 0
  end
  return pins.FULL
end

--- What the pin reads as a digital input, its mode left as it
--- is
--- @param pin table
--- @return integer 0 or 1
function pins.level(pin)
  if reading(pin) < THRESHOLD then
    return 0
  end
  return 1
end

--- From outside, the pin is driven to value; nil lets it go
--- @param pin table
--- @param value integer? 0 to FULL
function pins.drive(pin, value)
  pin.outside = value
end

--- The pin lets go of its button and its events, and has no
--- mode; its pull and polarity stay (NRF52Pin::disconnect)
--- @param pin table
function pins.disconnect(pin)
  pin.mode = nil
  pin.button = nil
  pin.touch = false
  pin.edges = false
end

--- The pin goes into mode, when it is not in it yet, and lets
--- go of what it had in the mode before
--- @param pin table
--- @param mode string
local function enterMode(pin, mode)
  if pin.mode ~= mode then
    pins.disconnect(pin)
    pin.mode = mode
  end
end

--- @param pin table
--- @param value integer 0 is low, any other high
--- @return boolean ok
function pins.setDigitalValue(pin, value)
  enterMode(pin, "digital_out")
  if value == 0 then
    pin.level = 0
  else
    pin.level = 1
  end
  return true
end

--- A digital input keeps its events; a button lets go of it
--- @param pin table
--- @return integer 0 or 1
function pins.getDigitalValue(pin)
  if pin.button then
    pins.disconnect(pin)
  end
  enterMode(pin, "digital_in")
  return pins.level(pin)
end

--- @param pin table
--- @param value integer 0 to FULL: how much of each period the
--- PWM is high
--- @return boolean ok false when the pin is not analog, or the
--- value is out of range
function pins.setAnalogValue(pin, value)
  if not pin.analog or value < 0 or value > pins.FULL then
    return false
  end
  enterMode(pin, "analog_out")
  pin.duty = value
  return true
end

--- @param pin table
--- @return integer? 0 to FULL; none when the pin is not analog
function pins.getAnalogValue(pin)
  if not pin.analog then
    return nil
  end
  enterMode(pin, "analog_in")
  return reading(pin)
end

--- @param pin table
--- @return boolean
function pins.isInput(pin)
  return pin.mode == "digital_in" or pin.mode == "analog_in"
end

--- @param pin table
--- @return boolean
function pins.isOutput(pin)
  return pin.mode == "digital_out" or pin.mode == "analog_out"
end

--- @param pin table
--- @return boolean
function pins.isDigital(pin)
  return pin.mode == "digital_in" or pin.mode == "digital_out"
end

--- @param pin table
--- @return boolean
function pins.isAnalog(pin)
  return pin.mode == "analog_in" or pin.mode == "analog_out"
end

--- The pin made a touch input, when it is not one yet: a
--- digital input, its button's events the pin's own
--- @param pin table
--- @return boolean touched
function pins.isTouched(pin)
  if not pin.touch then
    pins.disconnect(pin)
    attach(pin, pin.id)
    pin.touch = true
  end
  return pin.button.down
end

--- The pin made a digital input, when it is not one with
--- events yet, that tells of each rise and fall
--- (NRF52Pin::enableRiseFallEvents)
--- @param pin table
function pins.eventOnEdge(pin)
  if not pin.edges then
    pin.seen = pins.getDigitalValue(pin)
    pin.edges = true
  end
end

--- The pin's events stop, and so its mode
--- (NRF52Pin::disableEvents)
--- @param pin table
function pins.eventNone(pin)
  if pin.edges or pin.touch then
    pins.disconnect(pin)
  end
end

--- @param pin table
--- @param pull string "up", "down" or "none"
function pins.setPull(pin, pull)
  pin.pull = pull
end

--- @param pin table
--- @param hi boolean the pin is active when high, not low
function pins.setActiveHi(pin, hi)
  pin.active_hi = hi
end

--- @param pin table
--- @return integer 1 when the pin is active high, 0 when low
function pins.getPolarity(pin)
  if pin.active_hi then
    return 1
  end
  return 0
end

--- @param pin table
--- @return boolean active the pin reads 1 when active high, 0
--- when active low
function pins.isActive(pin)
  return pin.active_hi == (pins.getDigitalValue(pin) == 1)
end

--- The PWM's period as its hardware keeps it: in ticks of its
--- clock, which is halved until the period fits the counter;
--- none when even the slowest clock cannot count it
--- (NRF52PWM::setPeriodUs)
--- @param us integer
--- @return integer? microseconds
local function pwmPeriod(us)
  local counted = PWM_CLOCK * us
  local scale = 1
  while PWM_COUNTER <= counted do
    counted = math.floor(counted / 2)
    scale = scale * 2
  end
  if scale > PWM_SCALE_MAX then
    return nil
  end
  return math.floor(counted * scale / PWM_CLOCK)
end

--- The PWM's period, shared by every analog output; a period
--- the hardware cannot count leaves it as it was
--- @param pin table
--- @param us integer
--- @return boolean ok false when the pin is not an analog
--- output
function pins.setAnalogPeriodUs(pin, us)
  if pin.mode ~= "analog_out" then
    return false
  end
  local period = pwmPeriod(us)
  if period then
    pwm_period = period
  end
  return true
end

--- @param pin table
--- @return integer? the PWM's period in microseconds; none when
--- the pin is not an analog output
function pins.getAnalogPeriodUs(pin)
  if pin.mode ~= "analog_out" then
    return nil
  end
  return pwm_period
end

--- What an output puts out, 0 to FULL: a digital output its
--- level, a PWM its value, the part of each period it is high,
--- which is what an LED or a meter on the pin shows
--- @param pin table
--- @return integer? none when the pin is not an output
function pins.output(pin)
  if pin.mode == "digital_out" then
    return pin.level * pins.FULL
  end
  if pin.mode == "analog_out" then
    return pin.duty
  end
end

--- An input with events: a rise or a fall when its level has
--- changed since it was last looked at
--- @param pin table
local function lookForEdge(pin)
  local level = pins.level(pin)
  if level ~= pin.seen then
    pin.seen = level
    events.raise(pin.id, EDGE[level])
  end
end

--- Every pin with a button or with events is looked at, as
--- CODAL looks at them: a button pressed while its pin reads 0
function pins.update()
  for _, pin in ipairs(pins.list) do
    if pin.button then
      buttons.look(pin.button, pins.level(pin) == 0)
    end
    if pin.edges then
      lookForEdge(pin)
    end
  end
end

return pins
