-- The microbit.compass module of the simulated board: the
-- magnetic field and the heading simboard.lua gives
-- (sim_sensors.lua). Calibration, tracking and the rest of the
-- module the simulator does not have.

local sensors = require("sim_sensors")
local unsupported = require("sim_unsupported")

local m = { }

--- @return integer x
--- @return integer y
--- @return integer z
function m.getSample()
  local f = sensors.magnetic
  return f.x, f.y, f.z
end

--- The field's strength, cut to a whole number
--- (Compass::getFieldStrength)
--- @return integer
function m.getFieldStrength()
  local f = sensors.magnetic
  local strength = math.sqrt(f.x * f.x + f.y * f.y + f.z * f.z)
  return math.floor(strength)
end

--- @return integer degrees from magnetic north
function m.heading()
  return sensors.heading
end

unsupported.add(m, "calibrate setCalibration getCalibration" ..
    " isCalibrated isCalibrating clearCalibration configure" ..
    " setPeriod getPeriod requestUpdate update track north")

return m
