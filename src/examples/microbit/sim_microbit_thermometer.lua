-- The microbit.thermometer module of the simulated board: the
-- temperature simboard.lua gives (sim_sensors.lua)

local sensors = require("sim_sensors")

local m = { }

--- @return integer degrees Celsius
function m.getTemperature()
  return sensors.temperature
end

return m
