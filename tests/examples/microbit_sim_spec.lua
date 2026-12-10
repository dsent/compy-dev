--- The micro:bit simulator runs a script as the board's
--- firmware runs it (source/lua-events.c and source/main.cpp in
--- microbit-lua): one call at a time, events waiting for the
--- call's sleeps or its end, the port's event kept apart. The
--- clock here is the test's, moved a frame at a time.

package.path = "./src/examples/microbit/?.lua;" .. package.path
-- Compy runs LuaJIT with the compiler off; a compiled loop
-- would never reach the hook that stops it
if jit then
  jit.off()
end

describe("micro:bit simulator #microbit", function()
  local events, script, clock, said, failed

  -- one frame, in seconds
  local FRAME = 0.016
  local PORT = { source = 12, value = 2, timestamp = 0 }
  -- what the simulator says when it stops a stuck loop
  local STOPPED = "Lua error! busy for 1 s without calling"
    .. " the board: stopped by the simulator"

  --- a handler's mistake, as the simulator says it
  local function say(text)
    said[#said + 1] = text
  end

  --- why the script stopped, as the simulator says it
  local function fail(title, err)
    failed[#failed + 1] = title .. " " .. tostring(err)
  end

  --- the script, started as simulator.lua starts it
  local function boot(source)
    local env = script.open({
      microbit = require("sim_microbit"),
      ["microbit.display"] = { show = function() end },
      ["microbit.audio"] = require("sim_microbit_audio")
    })
    events.open(env, { source = PORT.source, value = PORT.value,
      timestamp = 0 }, say)
    script.boot(source, fail)
    return env
  end

  --- ms of frames, the call stepped in each
  local function run(ms)
    local stop_at = clock + ms / 1000
    while clock < stop_at do
      events.step()
      clock = clock + FRAME
    end
  end

  local function event(source, value)
    events.arrived({ source = source, value = value,
      timestamp = 0 })
  end

  --- the clock goes on while a loop runs, a ms each look
  local function ticking()
    love.timer.getTime = function()
      clock = clock + 0.001
      return clock
    end
  end

  before_each(function()
    clock, said, failed = 0, { }, { }
    _G.love = {
      timer = { getTime = function() return clock end }
    }
    for _, name in ipairs({ "sim_events", "sim_script",
      "sim_microbit", "sim_random", "sim_microbit_audio" }) do
      package.loaded[name] = nil
    end
    events = require("sim_events")
    script = require("sim_script")
  end)

  it("runs the script, its sleeps letting frames by", function()
    local env = boot([[
      local mb = require("microbit")
      steps = 0
      for i = 1, 5 do
        steps = i
        mb.sleep(100)
      end
    ]])
    run(250)
    assert.is_true(env.steps >= 2 and env.steps <= 3)
    run(400)
    assert.are.equal(5, env.steps)
  end)

  it("handles an event at a sleep, not between", function()
    local env = boot([[
      local mb = require("microbit")
      log = { }
      function on_event(source, value)
        table.insert(log, "event " .. value)
      end
      mb.sleep(50)
      table.insert(log, "slept")
      mb.sleep(1000)
    ]])
    run(20)
    event(1, 7)
    assert.are.same({ }, env.log)
    run(100)
    assert.are.same({ "event 7", "slept" }, env.log)
  end)

  it("handles waiting events when the call ends", function()
    local env = boot([[
      log = { }
      function on_event(source, value)
        table.insert(log, value)
      end
      require("microbit").sleep(0)
    ]])
    event(1, 1)
    event(1, 2)
    run(50)
    assert.are.same({ 1, 2 }, env.log)
  end)

  it("drops events past sixteen waiting", function()
    local env = boot([[
      count = 0
      function on_event() count = count + 1 end
    ]])
    for i = 1, 20 do
      event(1, i)
    end
    run(50)
    assert.are.equal(16, env.count)
  end)

  it("keeps the port's event till the call ends", function()
    local env = boot([[
      local mb = require("microbit")
      log = { }
      function on_event(source, value)
        table.insert(log, source)
      end
      mb.sleep(100)
      table.insert(log, "end")
    ]])
    event(PORT.source, PORT.value)
    event(1, 1)
    event(PORT.source, PORT.value)
    run(200)
    assert.are.same({ 1, "end", 12 }, env.log)
  end)

  it("handles an event at once when no call runs", function()
    local env = boot([[
      log = { }
      function on_event(source, value)
        table.insert(log, value)
        require("microbit").sleep(100)
        table.insert(log, "after " .. value)
      end
    ]])
    run(50)
    event(1, 1)
    run(20)
    event(1, 2)
    assert.are.same({ 1 }, env.log)
    run(200)
    assert.are.same({ 1, "after 1", 2, "after 2" }, env.log)
  end)

  it("says a handler's mistake and goes on", function()
    local env = boot([[
      done = false
      function on_event() error("bad button", 0) end
      require("microbit").sleep(50)
      done = true
    ]])
    event(1, 1)
    run(100)
    assert.are.same({ "bad button" }, said)
    assert.is_true(env.done)
  end)

  it("says why the script stopped", function()
    boot("x = = 1")
    run(20)
    assert.are.equal(1, #failed)
    assert.truthy(failed[1]:find("^Compile error: "))
    boot("error('oops', 0)")
    run(20)
    assert.are.equal("Lua error! oops", failed[2])
  end)

  it("stops a loop that never calls the board", function()
    boot("while true do end")
    ticking()
    run(20)
    assert.are.equal(STOPPED, failed[1])
  end)

  it("draws frames while a loop waits on the board", function()
    local env = boot([[
      local mb = require("microbit")
      while mb.systemTime() < 200 do end
      done = true
    ]])
    ticking()
    run(100)
    assert.is_nil(env.done)
    run(300)
    assert.is_true(env.done)
    assert.are.same({ }, failed)
  end)

  it("checks sleep's argument as the board does", function()
    boot([[require("microbit").sleep("soon")]])
    run(20)
    assert.are.equal("Lua error! bad argument #1 to 'sleep'"
      .. " (number expected, got string)", failed[1])
  end)

  it("makes modules where require puts them", function()
    local env = boot([[
      d = require("microbit.display")
      mb = require("microbit")
      again = require("microbit")
    ]])
    run(20)
    assert.are.equal(env.d, env.microbit.display)
    assert.are.equal(env.mb, env.microbit)
    assert.are.equal(env.mb, env.again)
    assert.are.equal("microbit.display", env.d._NAME)
    assert.are.equal("microbit.", env.d._PACKAGE)
    assert.is_function(env.mb.sleep)
    assert.is_function(env.d.show)
  end)

  it("says a module the board does not have", function()
    boot([[require("camera")]])
    run(20)
    assert.are.equal("Lua error! module 'camera' not found",
      failed[1])
  end)

  it("keeps what the script loads in its globals", function()
    local env = boot([[
      f = loadstring("x = 42")
      f()
    ]])
    run(20)
    assert.are.equal(42, env.x)
    assert.is_nil(rawget(_G, "x"))
  end)

  it("gives the globals the board has, and no more", function()
    local env = boot("")
    assert.is_nil(env.print)
    assert.is_nil(env.dofile)
    assert.is_nil(env.io)
    assert.is_nil(env.love)
    assert.are.equal(env, env._G)
    assert.are_not.equal(string, env.string)
  end)

  it("leaves out what Compy adds to the libraries", function()
    string.split = function() end
    local env = boot("")
    string.split = nil
    assert.is_nil(env.string.split)
    assert.are.equal(string.format, env.string.format)
  end)

  it("stops a stuck loop that a pcall wraps", function()
    local env = boot([[
      for _ = 1, 3 do
        pcall(function() while true do end end)
      end
      done = true
    ]])
    ticking()
    run(20)
    assert.is_nil(env.done)
    assert.are.equal(STOPPED, failed[1])
  end)

  it("stops a stuck loop in the script's coroutine", function()
    local env = boot([[
      local stuck = function() while true do end end
      coroutine.resume(coroutine.create(stuck))
      done = true
    ]])
    ticking()
    run(20)
    assert.is_nil(env.done)
    assert.are.equal(STOPPED, failed[1])
  end)

  it("fills a module's table only as it is used", function()
    local env = boot([[
      microbit = { sleep = 5 }
      mb = require("microbit")
      before = rawget(mb, "systemTime")
      used = mb.systemTime
      after = rawget(mb, "systemTime")
    ]])
    run(20)
    assert.are.equal(5, env.mb.sleep)
    assert.is_nil(env.before)
    assert.are.equal(env.used, env.after)
  end)

  it("gives the script's globals as the thread's", function()
    local env = boot("same = getfenv(0) == _G")
    run(20)
    assert.is_true(env.same)
  end)

  it("gives strings the script's methods only", function()
    string.trim = function() return "compy" end
    local env = boot([[
      function string.shout(s) return s .. "!" end
      shout = ("hi"):shout()
      has_trim = ("x").trim ~= nil
    ]])
    run(20)
    string.trim = nil
    assert.are.equal("hi!", env.shout)
    assert.is_false(env.has_trim)
    assert.is_nil(string.shout)
  end)

  it("has Lua 5.1's old mod and gfind, load of a reader only",
    function()
      local env = boot([[
        mod = math.mod(7, 3)
        for w in string.gfind("a b", "%a") do last = w end
        ok, err = pcall(load, "x = 1")
        nothing = require("microbit")[nil]
      ]])
      run(20)
      assert.are.equal(1, env.mod)
      assert.are.equal("b", env.last)
      assert.is_false(env.ok)
      assert.are.equal("bad argument #1 to 'load'"
        .. " (function expected, got string)", env.err)
      assert.is_nil(env.nothing)
    end)

  it("gives each handler its own second", function()
    local env = boot([[
      n = 0
      function on_event(source)
        if source == 1 then while true do end end
        for _ = 1, 1000 do n = n + 1 end
      end
    ]])
    run(20)
    event(1, 1)
    event(2, 1)
    ticking()
    run(20)
    assert.are.equal(1000, env.n)
  end)

  it("takes a negative sleep as a uint32_t, long", function()
    local env = boot([[
      require("microbit").sleep(-1)
      done = true
    ]])
    run(100)
    assert.is_nil(env.done)
  end)

  it("draws the board's random numbers after a seed", function()
    local env = boot([[
      local mb = require("microbit")
      mb.seedRandom(42)
      drawn = { }
      for i = 1, 10 do
        drawn[i] = mb.random(10)
      end
      none = mb.random(0)
    ]])
    run(20)
    assert.are.same({ 8, 0, 0, 0, 0, 0, 1, 6, 8, 5 }, env.drawn)
    assert.are.equal(-1001, env.none)
  end)

  it("says what the board does not have, and the simulator",
    function()
      boot([[require("microbit.ble.uart")]])
      run(20)
      boot([[require("microbit").panic(20)]])
      run(20)
      assert.are.same({
        "Lua error! module 'microbit.ble.uart' not found",
        "Lua error! panic is not supported in the simulator"
      }, failed)
    end)

  it("plays the built-in sounds, and no other", function()
    local played = 0
    local giggle = function() played = played + 1 end
    _G.compy = { audio = { ubit_giggle = giggle } }
    local env = boot([[
      local audio = require("microbit.audio")
      audio.express("giggle")
      ok, err = pcall(audio.express, "010230988019008440044")
    ]])
    run(20)
    assert.are.equal(1, played)
    assert.are.equal("express takes only the built-in sounds in"
      .. " the simulator", env.err)
  end)

  it("asks for the board to start again on reset", function()
    local env = boot([[
      require("microbit").reset()
      after = true
    ]])
    run(50)
    assert.is_true(events.reset_asked)
    assert.is_nil(env.after)
  end)
end)
