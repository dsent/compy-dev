--- The modules of devices plugged into the board, on a simulated
--- board with none: what is on the board's own pins works, the
--- mouse playing the device; what is on the I2C bus checks its
--- arguments, then fails as the board's does. The clock is the
--- test's, moved a frame at a time.

package.path = "./src/examples/microbit/?.lua;" .. package.path
if jit then
  jit.off()
end

describe("micro:bit simulator devices #microbit", function()
  local events, script, pins, clock, env

  -- one frame, in seconds
  local FRAME = 0.016

  -- what each script starts with: the modules, and a call's
  -- error kept
  local PRELUDE = [[
    io = require("microbit.io")
    i2c = require("microbit.i2c")
    planetx = require("planetx")
    neopixel = require("neopixel")
    joystick = require("joystick")
    function err(f, ...)
      local _, e = pcall(f, ...)
      return e
    end
  ]]

  --- why the script stopped fails the test
  local function fail(title, e)
    error(title .. tostring(e))
  end

  local function boot(source)
    env = script.open({
      microbit = require("sim_microbit"),
      ["microbit.io"] = require("sim_microbit_io"),
      ["microbit.i2c"] = require("sim_microbit_i2c"),
      planetx = require("sim_planetx"),
      neopixel = require("sim_neopixel"),
      joystick = require("sim_joystick")
    })
    events.open(env, { source = 12, value = 2, timestamp = 0 },
      error)
    pins.open()
    script.boot(PRELUDE .. source, fail)
  end

  --- ms of frames: the pins looked at, the timers, then the
  --- call
  local function run(ms)
    local stop_at = clock + ms / 1000
    repeat
      pins.update()
      events.ring()
      events.step()
      clock = clock + FRAME
    until stop_at <= clock
  end

  before_each(function()
    clock = 0
    _G.love = { timer = { getTime = function() return clock end } }
    for _, name in ipairs({ "sim_events", "sim_script",
      "sim_microbit", "sim_pins", "sim_buttons", "sim_microbit_io",
      "sim_microbit_i2c", "sim_planetx", "sim_neopixel",
      "sim_joystick" }) do
      package.loaded[name] = nil
    end
    events = require("sim_events")
    script = require("sim_script")
    pins = require("sim_pins")
  end)

  it("fails on the I2C bus, its arguments checked first",
    function()
      boot([[
        long = err(i2c.read, 16, 257)
        read = err(i2c.read, 16, 4)
        wrote = err(i2c.write, 16, "ab")
      ]])
      run(20)
      assert.are.equal(
        "bad argument #2 to 'read' (0 to 256 bytes)", env.long)
      assert.are.equal("i2c read error", env.read)
      assert.are.equal("i2c write error", env.wrote)
    end)

  it("gives PlanetX ports as pins; its sensors are not there",
    function()
      boot([[
        same = planetx.getAnalogPin(3) == io.getPin(13)
        port = err(planetx.getDigitalPin, 5)
        turned = planetx.trimpot(planetx.getAnalogPin(1))
        gesture = err(planetx.gesture)
        color = err(planetx.colorRGB)
      ]])
      pins.drive(pins.by_name.P1, 256)
      run(20)
      assert.is_true(env.same)
      assert.are.equal(
        "bad argument #1 to 'getDigitalPin' (RJ port 1 to 4)",
        env.port)
      assert.are.equal(0.25, env.turned)
      assert.are.equal("no gesture sensor", env.gesture)
      assert.are.equal("no color sensor", env.color)
    end)

  it("makes NeoPixel colours, and sends them on the pin",
    function()
      boot([[
        yellow = neopixel.color(6, 10)
        dark = err(neopixel.color, 8)
        neopixel.clear(io.getPin(0), 3)
      ]])
      run(20)
      assert.are.equal(string.char(10, 10, 0), env.yellow)
      assert.are.equal(
        "bad argument #1 to 'color' (color from 0 to 7)", env.dark)
      assert.are.equal(0, pins.output(pins.by_name.P0))
    end)

  it("plays the joystick on the board's pins", function()
    boot([[
      pin = joystick.getButtonPin("c") == io.getPin(12)
      none = select("#", joystick.isDown("G"))
      down = joystick.isDown("D")
      x, y = joystick.position()
      joystick.vibrate(100)
    ]])
    pins.drive(pins.by_name.P2, 1023)
    run(20)
    assert.is_true(env.pin)
    assert.are.equal(0, env.none)
    assert.is_true(env.down)
    assert.are.same({ -1, 511 / 512 }, { env.x, env.y })
    assert.are.equal(0, pins.output(pins.by_name.P16))
    run(100)
    assert.are.equal(pins.FULL, pins.output(pins.by_name.P16))
  end)
end)
