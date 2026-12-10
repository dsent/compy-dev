-- What the simulated board's sensors read, and the board's
-- name, serial number and version, from simboard.lua in the
-- project: a Lua file that returns a table of them. What it
-- does not give, or all of it when there is no file, is the
-- default: 1 g up, from the edge connector to the USB socket,
-- no magnetic field, no light, 25 degrees Celsius. The file is
-- read each time the board starts.

local sensors = { }

-- The file
local FILE = "simboard.lua"
-- Each value, when the file does not give it
local DEFAULTS = { }

--- @param x number
--- @param y number
--- @param z number
--- @return table
local function vector(x, y, z)
  return {
    x = x,
    y = y,
    z = z
  }
end

DEFAULTS.acceleration = vector(0, 1024, 0)
DEFAULTS.magnetic = vector(0, 0, 0)
DEFAULTS.heading = 0
DEFAULTS.light = 0
DEFAULTS.temperature = 25
DEFAULTS.name = "sim00"
DEFAULTS.serial = 0
DEFAULTS.version = "simulator"

--- @return table values what the file gives; nothing when there
--- is no file
local function given()
  local text = readfile(FILE, true)
  if not text then
    return { }
  end
  local chunk = assert(loadstring(text, FILE))
  setfenv(chunk, { })
  local values = chunk()
  if type(values) ~= "table" then
    error(FILE .. " returns no table", 0)
  end
  return values
end

--- A value of another type than its default stops the
--- simulator; a vector, of each of its axes
--- @param key string
--- @param value any
--- @param default any
local function check(key, value, default)
  if type(value) ~= type(default) then
    error(FILE .. ": " .. key .. " is a " .. type(default), 0)
  end
  if type(default) == "table" then
    for axis, number in pairs(default) do
      check(key .. "." .. axis, value[axis], number)
    end
  end
end

--- The file read again: each value the file's, or its default.
--- The gesture is yet to be told (sim_microbit_accelerometer).
function sensors.open()
  local values = given()
  for key, default in pairs(DEFAULTS) do
    local value = values[key]
    if value == nil then
      value = default
    end
    check(key, value, default)
    sensors[key] = value
  end
  sensors.gesture_told = false
end

return sensors
