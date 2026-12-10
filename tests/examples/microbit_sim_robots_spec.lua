--- The robots' modules on a simulated board with no robot: the
--- commands check their arguments as the board does, then find
--- no robot; the sonar's echo never comes; the line sensors are
--- the pins P13 and P14, watched as the board watches them. The
--- clock is the test's, moved a frame at a time.

package.path = "./src/examples/microbit/?.lua;" .. package.path
if jit then
  jit.off()
end

describe("micro:bit simulator robots #microbit", function()
  local events, script, pins, robots, clock, env

  -- one frame, in seconds
  local FRAME = 0.016
  local NO_ANSWER = "The robot does not answer. Check that it" ..
      " is switched on, or switch it off and on again."

  -- what each script starts with: the modules, the board's
  -- handler table, as its start-up script has it, every event
  -- kept as "source:value", and a call's error kept
  local PRELUDE = [[
    mb = require("microbit")
    tpbot = require("tpbot")
    tpbot2 = require("tpbot2")
    nezha2 = require("nezha2")
    robot = require("robot")
    mb.handler = { }
    got = { }
    function on_event(source, value, timestamp)
      got[#got + 1] = source .. ":" .. value
      local handle = mb.handler[source]
      if handle then
        handle(value, timestamp)
      end
    end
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
      tpbot = require("sim_tpbot"),
      tpbot2 = require("sim_tpbot2"),
      nezha2 = require("sim_nezha2"),
      robot = require("sim_robot")
    })
    events.open(env, { source = 12, value = 2, timestamp = 0 },
      error)
    pins.open()
    robots.open()
    script.boot(PRELUDE .. source, fail)
  end

  --- ms of frames: the pins and the sensors looked at, then the
  --- call
  local function run(ms)
    local stop_at = clock + ms / 1000
    repeat
      pins.update()
      robots.update()
      events.step()
      clock = clock + FRAME
    until stop_at <= clock
  end

  before_each(function()
    clock = 0
    _G.love = { timer = { getTime = function() return clock end } }
    for _, name in ipairs({ "sim_events", "sim_script",
      "sim_microbit", "sim_pins", "sim_buttons", "sim_robots",
      "sim_tpbot", "sim_tpbot2", "sim_nezha2",
      "sim_robot" }) do
      package.loaded[name] = nil
    end
    events = require("sim_events")
    script = require("sim_script")
    pins = require("sim_pins")
    robots = require("sim_robots")
  end)

  it("checks a command's arguments, then finds no robot",
    function()
      boot([[
        light = err(tpbot.set_car_light, 1, 2, 300)
        servo = err(tpbot2.set_servo, 5, 90)
        sent = err(tpbot.set_motors_speed, -255, 255.9)
        info = tpbot.info()
      ]])
      run(20)
      assert.are.equal(
        "bad argument #3 to 'set_car_light' (out of range)",
        env.light)
      assert.are.equal(
        "bad argument #1 to 'set_servo' (out of range)",
        env.servo)
      assert.are.equal(NO_ANSWER, env.sent)
      assert.is_false(env.info)
    end)

  it("sends no move under 1, and none too long to carry",
    function()
      boot([[
        small = err(tpbot2.run_distance, -0.9)
        far = err(tpbot2.pivot, 32768)
        turn = err(tpbot2.turn, 90)
      ]])
      run(20)
      assert.is_nil(env.small)
      assert.are.equal("bad argument #1 to 'pivot' (out of range)",
        env.far)
      assert.are.equal(NO_ANSWER, env.turn)
    end)

  it("pings for 25 ms and hears no echo", function()
    boot([[
      before = mb.systemTime()
      distance = tpbot.get_distance()
      after = mb.systemTime()
      echoes = tpbot2.echo(3, 10)
      last = mb.systemTime()
    ]])
    run(200)
    assert.is_nil(env.distance)
    assert.is_true(25 <= env.after - env.before)
    assert.is_nil(env.echoes)
    assert.is_true(30 <= env.last - env.after)
    assert.are.equal(0, pins.output(pins.by_name.P16))
  end)

  it("reads the line sensors from P13 and P14", function()
    boot([[
      both = tpbot.getLine()
    ]])
    pins.drive(pins.by_name.P13, pins.FULL)
    run(20)
    assert.are.equal(2, env.both)
  end)

  it("raises a line event at each change while watched",
    function()
      boot([[
        seen = { }
        function tpbot2.onLineChange(state, time)
          seen[#seen + 1] = state
        end
        tpbot2.watchLine(true)
        while #seen < 2 do
          mb.sleep(10)
        end
        tpbot2.watchLine(false)
      ]])
      run(20)
      pins.drive(pins.by_name.P14, pins.FULL)
      run(50)
      pins.drive(pins.by_name.P13, pins.FULL)
      run(50)
      pins.drive(pins.by_name.P13, nil)
      run(50)
      assert.are.same({ 1, 0 }, env.seen)
    end)

  it("checks the Nezha 2's arguments, then finds no robot",
    function()
      boot([[
        turn = err(nezha2.motor_turn, 1, 65536, nezha2.TURNS)
        motor = err(nezha2.motor_reset, 256)
        speed = err(nezha2.motor_speed, 1)
      ]])
      run(20)
      assert.are.equal(
        "bad argument #2 to 'motor_turn' (out of range)",
        env.turn)
      assert.are.equal(
        "bad argument #1 to 'motor_reset' (out of range)",
        env.motor)
      assert.are.equal(NO_ANSWER, env.speed)
    end)

  it("has no circle to hold by; a stop tells robot.drive once",
    function()
      boot([[
        held = err(robot.hold, 0, 1, 0, 1, 0, 50, 0)
        robot.stop()
        robot.stop()
        mb.sleep(10)
      ]])
      run(50)
      assert.are.equal("no circle", env.held)
      assert.are.same({ "3101:1" }, env.got)
    end)
end)
