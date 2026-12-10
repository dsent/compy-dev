--- The simulated board's sensors, name and version read what
--- simboard.lua gives, or the defaults; the gesture is the
--- posture CODAL finds in the acceleration.

package.path = "./src/examples/microbit/?.lua;" .. package.path
if jit then
  jit.off()
end

describe("micro:bit simulator sensors #microbit", function()
  local events, script, sensors, env, file

  -- what each script starts with: the modules
  local PRELUDE = [[
    mb = require("microbit")
    acc = require("microbit.accelerometer")
    compass = require("microbit.compass")
  ]]

  --- why the script stopped fails the test
  local function fail(title, err)
    error(title .. tostring(err))
  end

  --- the script, run to its end
  local function run(source)
    env = script.open({
      microbit = require("sim_microbit"),
      ["microbit.accelerometer"] = require(
        "sim_microbit_accelerometer"),
      ["microbit.compass"] = require("sim_microbit_compass")
    })
    events.open(env, { source = 12, value = 2, timestamp = 0 },
      error)
    sensors.open()
    script.boot(PRELUDE .. source, fail)
    events.step()
  end

  before_each(function()
    file = nil
    _G.love = { timer = { getTime = function() return 0 end } }
    _G.readfile = function() return file end
    for _, name in ipairs({ "sim_events", "sim_script",
      "sim_microbit", "sim_sensors", "sim_microbit_compass",
      "sim_microbit_accelerometer" }) do
      package.loaded[name] = nil
    end
    events = require("sim_events")
    script = require("sim_script")
    sensors = require("sim_sensors")
  end)

  it("reads the defaults when there is no file", function()
    run([[
      x, y, z = acc.getSample()
      gesture = acc.getGesture()
      name, version = mb.friendlyName(), mb.version()
    ]])
    assert.are.same({ 0, 1024, 0 }, { env.x, env.y, env.z })
    assert.are.equal(1, env.gesture)
    assert.are.same({ "sim00", "simulator" },
      { env.name, env.version })
  end)

  it("reads the file, the rest by default", function()
    file = [[return {
      acceleration = { x = 0, y = 0, z = -1024 },
      magnetic = { x = 30, y = 40, z = 0 },
      name = "zuvip"
    }]]
    run([[
      gesture = acc.getGesture()
      strength = compass.getFieldStrength()
      name, version = mb.friendlyName(), mb.version()
    ]])
    assert.are.equal(5, env.gesture)
    assert.are.equal(50, env.strength)
    assert.are.same({ "zuvip", "simulator" },
      { env.name, env.version })
  end)

  it("stops on a value of another type", function()
    file = [[return { temperature = "warm" }]]
    assert.has_error(sensors.open,
      "simboard.lua: temperature is a number")
    file = [[return { magnetic = { x = 1, y = 2 } }]]
    assert.has_error(sensors.open,
      "simboard.lua: magnetic.z is a number")
  end)
end)
