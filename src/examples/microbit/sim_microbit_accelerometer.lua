-- The microbit.accelerometer module of the simulated board:
-- its sample is the acceleration simboard.lua gives, in milli-g
-- (sim_sensors.lua), and its gesture the posture CODAL's
-- Accelerometer finds in it. The board does not move, so the
-- gesture's event comes once, when the script first reads the
-- accelerometer, as the board's comes once it samples. The rest
-- of the module the simulator does not have.

local events = require("sim_events")
local microbit = require("sim_microbit")
local sensors = require("sim_sensors")
local unsupported = require("sim_unsupported")

local m = { }

-- An axis past this many milli-g, either way, makes a posture
-- (1000 less ACCELEROMETER_TILT_TOLERANCE)
local TILT = 800
-- Under this force, squared, the board falls
-- (ACCELEROMETER_FREEFALL_THRESHOLD)
local FREEFALL = 400 * 400
-- The accelerometer's period, in ms, as the board starts it,
-- and how many periods vertical() takes
local PERIOD = 20
local VERTICAL_SAMPLES = 16
-- The postures, in the order CODAL looks for them: an axis, its
-- direction, the gesture
local POSTURES = { }

--- @param axis string
--- @param sign integer
--- @param gesture integer
local function posture(axis, sign, gesture)
  table.insert(POSTURES, {
    axis = axis,
    sign = sign,
    gesture = gesture
  })
end

posture("x", -1, microbit.ACCELEROMETER_EVT_TILT_LEFT)
posture("x", 1, microbit.ACCELEROMETER_EVT_TILT_RIGHT)
posture("y", -1, microbit.ACCELEROMETER_EVT_TILT_DOWN)
posture("y", 1, microbit.ACCELEROMETER_EVT_TILT_UP)
posture("z", -1, microbit.ACCELEROMETER_EVT_FACE_UP)
posture("z", 1, microbit.ACCELEROMETER_EVT_FACE_DOWN)

--- @return number the acceleration's force, squared
local function forceSquared()
  local a = sensors.acceleration
  return a.x * a.x + a.y * a.y + a.z * a.z
end

--- The posture (Accelerometer::instantaneousPosture)
--- @return integer
local function gesture()
  if forceSquared() < FREEFALL then
    return microbit.ACCELEROMETER_EVT_FREEFALL
  end
  for _, p in ipairs(POSTURES) do
    if sensors.acceleration[p.axis] * p.sign > TILT then
      return p.gesture
    end
  end
  return microbit.ACCELEROMETER_EVT_NONE
end

--- The first read tells the script of the gesture
local function sampled()
  if sensors.gesture_told then
    return
  end
  sensors.gesture_told = true
  local g = gesture()
  if g ~= microbit.ACCELEROMETER_EVT_NONE then
    events.raise(microbit.DEVICE_ID_GESTURE, g)
  end
end

--- @return integer x
--- @return integer y
--- @return integer z
function m.getSample()
  sampled()
  local a = sensors.acceleration
  return a.x, a.y, a.z
end

--- @return integer the gesture
function m.getGesture()
  sampled()
  return gesture()
end

-- When vertical() has taken its samples, in ms
local wake

--- @return boolean sampling whether vertical() still samples
local function sampling()
  return events.now() < wake
end

--- The unit vector up, after the samples the board takes for it
--- (vertical in source/codal-lua.cpp)
--- @return number x
--- @return number y
--- @return number z
function m.vertical()
  sampled()
  wake = events.now() + VERTICAL_SAMPLES * PERIOD
  events.waitWhile(sampling)
  local a = sensors.acceleration
  local scale = -1 / math.sqrt(forceSquared())
  return a.x * scale, a.y * scale, a.z * scale
end

unsupported.add(m, "setPeriod getPeriod setRange getRange" ..
    " configure requestUpdate")

return m
