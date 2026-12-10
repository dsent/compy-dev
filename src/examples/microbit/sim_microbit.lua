-- The microbit module of the simulated board

local events = require("sim_events")
local args = require("sim_args")
local random = require("sim_random")
local sensors = require("sim_sensors")
local unsupported = require("sim_unsupported")

local microbit = { }

-- The sources and values of the board's events, as CODAL
-- numbers them (LUA_CODAL_CONSTANTS)
microbit.MICROBIT_ID_LOGO = 121
microbit.DEVICE_ID_BUTTON_A = 1
microbit.DEVICE_ID_BUTTON_B = 2
microbit.DEVICE_ID_BUTTON_AB = 3
microbit.DEVICE_ID_DISPLAY = 7
microbit.DEVICE_ID_SERIAL = 12
microbit.DEVICE_ID_ACCELEROMETER = 5
microbit.DEVICE_ID_COMPASS = 6
microbit.DEVICE_ID_GESTURE = 13
microbit.DEVICE_ID_RADIO = 9
microbit.DEVICE_ID_RADIO_DATA_READY = 10
microbit.ACCELEROMETER_EVT_DATA_UPDATE = 1
microbit.ACCELEROMETER_EVT_NONE = 0
microbit.ACCELEROMETER_EVT_TILT_UP = 1
microbit.ACCELEROMETER_EVT_TILT_DOWN = 2
microbit.ACCELEROMETER_EVT_TILT_LEFT = 3
microbit.ACCELEROMETER_EVT_TILT_RIGHT = 4
microbit.ACCELEROMETER_EVT_FACE_UP = 5
microbit.ACCELEROMETER_EVT_FACE_DOWN = 6
microbit.ACCELEROMETER_EVT_FREEFALL = 7
microbit.ACCELEROMETER_EVT_2G = 12
microbit.ACCELEROMETER_EVT_3G = 8
microbit.ACCELEROMETER_EVT_6G = 9
microbit.ACCELEROMETER_EVT_8G = 10
microbit.ACCELEROMETER_EVT_SHAKE = 11
microbit.COMPASS_EVT_DATA_UPDATE = 1
microbit.COMPASS_EVT_CONFIG_NEEDED = 2
microbit.COMPASS_EVT_CALIBRATE = 3
microbit.COMPASS_EVT_CALIBRATION_NEEDED = 4
microbit.DISPLAY_EVT_ANIMATION_COMPLETE = 1
microbit.DISPLAY_EVT_FREE = 1
microbit.LED_MATRIX_EVT_LIGHT_SENSE = 2
microbit.DEVICE_BUTTON_EVT_DOWN = 1
microbit.DEVICE_BUTTON_EVT_UP = 2
microbit.DEVICE_BUTTON_EVT_CLICK = 3
microbit.DEVICE_BUTTON_EVT_LONG_CLICK = 4
microbit.DEVICE_BUTTON_EVT_HOLD = 5
microbit.DEVICE_BUTTON_EVT_DOUBLE_CLICK = 6
microbit.MICROBIT_RADIO_EVT_DATAGRAM = 1
microbit.CODAL_SERIAL_EVT_HEAD_MATCH = 2

-- What codal::random gives when max is not above 0:
-- DEVICE_INVALID_PARAMETER
local INVALID_PARAMETER = -1001
-- The clock's seconds in microseconds, for a seed from it
local MICROSECONDS = 1000000

--- The script waits ms milliseconds, handling the events that
--- wait meanwhile, as on the board
--- @param ms integer
function microbit.sleep(ms)
  events.sleep(args.uint32(ms, 1, "sleep"))
end

--- Milliseconds since the board started
--- @return integer
function microbit.systemTime()
  return events.now()
end

--- The board starts again, the script from its beginning
--- (MicroBit::reset)
function microbit.reset()
  events.reset()
end

--- The random numbers' seed; with none, or 0, one from the
--- clock, as the board takes one from its hardware generator
--- @param seed integer?
function microbit.seedRandom(seed)
  seed = args.optInteger(seed, 0, 1, "seedRandom") % args.UINT32
  if seed == 0 then
    local now = math.floor(love.timer.getTime() * MICROSECONDS)
    seed = now % args.UINT32
  end
  random.seed(seed)
end

--- A number from 0 to max - 1 (codal::random)
--- @param max integer
--- @return integer
function microbit.random(max)
  max = args.integer(max, 1, "random")
  if max <= 0 then
    return INVALID_PARAMETER
  end
  return random.below(max)
end

--- @return string the serial number simboard.lua gives
function microbit.serialNumber()
  return ("%d"):format(sensors.serial)
end

--- @return string the name simboard.lua gives
function microbit.friendlyName()
  return sensors.name
end

--- @return string the firmware's version simboard.lua gives
function microbit.version()
  return sensors.version
end

unsupported.add(microbit, "panic stackUsage stackReset")

return microbit
