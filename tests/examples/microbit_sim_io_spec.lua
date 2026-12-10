--- The simulated pins and buttons do what CODAL's do: a pin
--- takes the mode of the last call that used it, the mouse
--- drives the inputs, buttons A and B and the logo make their
--- events, alone and A with B, and a pin's events stop when its
--- mode changes. The clock is the test's, moved a frame at a
--- time.

package.path = "./src/examples/microbit/?.lua;" .. package.path
if jit then
  jit.off()
end

describe("micro:bit simulator pins #microbit", function()
  local events, script, pins, mouse, clock, env

  -- one frame, in seconds
  local FRAME = 0.016
  -- a place, as the board gives it for a click
  local function place(name)
    return { name = name }
  end

  -- what each script starts with: every event it gets kept as
  -- "source:value", and microbit.io
  local PRELUDE = [[
    got = { }
    function on_event(source, value)
      got[#got + 1] = source .. ":" .. value
    end
    io = require("microbit.io")
  ]]

  --- why the script stopped fails the test
  local function fail(title, err)
    error(title .. tostring(err))
  end

  local function boot(source)
    env = script.open({
      microbit = require("sim_microbit"),
      ["microbit.io"] = require("sim_microbit_io")
    })
    events.open(env, { source = 12, value = 2, timestamp = 0 },
      error)
    pins.open()
    script.boot(PRELUDE .. source, fail)
  end

  --- ms of frames: the pins looked at, then the call
  local function run(ms)
    local stop_at = clock + ms / 1000
    repeat
      pins.update()
      events.step()
      clock = clock + FRAME
    until stop_at <= clock
  end

  local function got()
    return table.concat(env.got, " ")
  end

  before_each(function()
    clock = 0
    _G.love = {
      timer = { getTime = function() return clock end }
    }
    for _, name in ipairs({ "sim_events", "sim_script",
      "sim_microbit", "sim_microbit_io", "sim_pins",
      "sim_buttons", "sim_mouse" }) do
      package.loaded[name] = nil
    end
    events = require("sim_events")
    script = require("sim_script")
    pins = require("sim_pins")
    mouse = require("sim_mouse")
  end)

  it("clicks button A", function()
    boot("")
    run(20)
    mouse.press(place("A"), 0.5)
    run(100)
    mouse.release()
    run(20)
    assert.are.equal("1:1 1:2 1:3", got())
  end)

  it("holds button B, then makes a long click", function()
    boot("")
    run(20)
    mouse.press(place("B"), 0.5)
    run(1600)
    mouse.release()
    run(20)
    assert.are.equal("2:1 2:5 2:2 2:4", got())
  end)

  it("makes a long click, not held, after a second", function()
    boot("")
    run(20)
    mouse.press(place("A"), 0.5)
    run(1200)
    mouse.release()
    run(20)
    assert.are.equal("1:1 1:2 1:4", got())
  end)

  it("tells of A and B pressed together", function()
    boot("")
    run(20)
    mouse.press(place("A"), 0.5)
    run(50)
    pins.drive(pins.by_name.P11, 0)
    run(50)
    mouse.release()
    run(50)
    pins.drive(pins.by_name.P11, nil)
    run(20)
    assert.are.equal("1:1 2:1 3:1 1:2 3:2 3:3 1:3 2:2 2:3",
      got())
  end)

  it("touches the logo", function()
    boot("")
    run(20)
    mouse.press(place("LOGO"), 0.5)
    run(50)
    mouse.release()
    run(20)
    assert.are.equal("121:1 121:2 121:3", got())
  end)

  it("reads button A's pin, which ends its events", function()
    boot("up = io.getDigitalValue(io.getPin(5))")
    run(20)
    mouse.press(place("A"), 0.5)
    run(50)
    local down = pins.getDigitalValue(pins.by_name.P5)
    mouse.release()
    run(20)
    assert.are.equal(1, env.up)
    assert.are.equal(0, down)
    assert.are.equal("", got())
  end)

  it("makes a pin a touch input", function()
    boot([[
      p0 = io.getPin(0)
      touched = io.isTouched(p0)
    ]])
    run(20)
    mouse.press(place("P0"), 0.5)
    run(50)
    mouse.release()
    run(20)
    assert.is_false(env.touched)
    assert.are.equal("100:1 100:2 100:3", got())
  end)

  it("drives a digital input by the half pressed", function()
    boot([[
      p1 = io.getPin(1)
      io.setPullDown(p1)
      before = io.getDigitalValue(p1)
      io.eventOnEdge(p1)
    ]])
    local p1 = pins.by_name.P1
    run(20)
    mouse.press(place("P1"), 0.8)
    run(50)
    local high = pins.getDigitalValue(p1)
    mouse.release()
    mouse.press(place("P1"), 0.2)
    run(50)
    local low = pins.getDigitalValue(p1)
    mouse.release()
    assert.are.equal(0, env.before)
    assert.are.equal(1, high)
    assert.are.equal(0, low)
    assert.are.equal("101:2 101:3", got())
  end)

  it("follows the pointer on an analog input", function()
    boot("io.getAnalogValue(io.getPin(2))")
    local p2 = pins.by_name.P2
    run(20)
    mouse.press(place("P2"), 0)
    local bottom = pins.getAnalogValue(p2)
    mouse.move(0.5)
    local middle = pins.getAnalogValue(p2)
    mouse.move(1)
    local top = pins.getAnalogValue(p2)
    mouse.release()
    assert.are.equal(0, bottom)
    assert.are.equal(512, middle)
    assert.are.equal(1023, top)
  end)

  it("takes no press on an output, nor on 3V", function()
    boot([[
      p8 = io.getPin(8)
      io.setDigitalValue(p8, 1)
    ]])
    run(20)
    mouse.press(place("P8"), 0.2)
    mouse.press(place("3V"), 0.2)
    assert.is_nil(pins.by_name.P8.outside)
  end)

  it("keeps the mode of the last call", function()
    boot([[
      p = io.getPin(12)
      none = io.isInput(p) or io.isOutput(p)
      io.setDigitalValue(p, 7)
      out = io.isOutput(p) and io.isDigital(p)
      io.setAnalogValue(p, 300)
      analog = io.isAnalog(p) and not io.isDigital(p)
      io.getAnalogValue(p)
      input = io.isInput(p) and not io.isOutput(p)
    ]])
    run(20)
    assert.is_false(env.none)
    assert.is_true(env.out)
    assert.is_true(env.analog)
    assert.is_true(env.input)
  end)

  it("puts out a level, and a PWM its value", function()
    boot([[
      io.setDigitalValue(io.getPin(3), 1)
      io.setAnalogValue(io.getPin(4), 256)
    ]])
    run(20)
    assert.are.equal(pins.FULL, pins.output(pins.by_name.P3))
    assert.are.equal(256, pins.output(pins.by_name.P4))
    assert.is_nil(pins.output(pins.by_name.P6))
  end)

  it("rounds the PWM's period as its clock does", function()
    boot([[
      p = io.getPin(4)
      unset = io.getAnalogPeriod(p)
      io.setAnalogValue(p, 512)
      io.setAnalogPeriodUs(p, 100003)
      period = io.getAnalogPeriodUs(p)
      io.setAnalogPeriod(p, 300)
      kept = io.getAnalogPeriodUs(p)
    ]])
    run(20)
    assert.are.equal(4294966, env.unset)
    assert.are.equal(100000, env.period)
    assert.are.equal(100000, env.kept)
  end)

  it("pulls the edge's pins down as the board does", function()
    boot([[
      digital = io.getDigitalValue(io.getPin(1))
      analog = io.getAnalogValue(io.getPin(12))
    ]])
    run(20)
    assert.are.equal(0, env.digital)
    assert.are.equal(0, env.analog)
    assert.are.equal("none", pins.by_name.LOGO.pull)
    assert.are.equal("none", pins.by_name.SPEAKER.pull)
  end)

  it("starts the matrix's pins as inputs, and IRQ1", function()
    boot([[
      local p3 = io.getPin(3)
      col = io.isInput(p3) and io.isDigital(p3)
      irq = io.getDigitalValue(io.getPin(32))
    ]])
    run(20)
    assert.is_true(env.col)
    assert.are.equal(1, env.irq)
    assert.are.equal("up", pins.by_name.IRQ1.pull)
  end)

  it("checks its arguments as the board does", function()
    boot([[
      ok_pin, pin_err = pcall(io.getPin, 33)
      ok_type, type_err = pcall(io.getDigitalValue, 5)
    ]])
    run(20)
    assert.is_false(env.ok_pin)
    assert.are.equal(
      "bad argument #1 to 'getPin' (from 0 to 32)", env.pin_err)
    assert.are.equal("bad argument #1 to 'getDigitalValue'"
      .. " (lightuserdata expected, got number)", env.type_err)
  end)
end)
