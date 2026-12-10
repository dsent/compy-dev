--- The simulated serial port does what CODAL's does: bytes out
--- leave at the baud rate through a ring of 20, bytes in wait
--- in a ring of 254, the script waits for them or not, and the
--- port's events reach on_event. The hex dump shows what left.
--- The clock is the test's, moved a frame at a time.

package.path = "./src/examples/microbit/?.lua;" .. package.path
require("util.color")
if jit then
  jit.off()
end

describe("micro:bit simulator serial #microbit", function()
  local events, script, serial, clock, env

  -- one frame, in seconds
  local FRAME = 0.016

  -- what each script starts with: every event it gets kept as
  -- "source:value", and microbit.serial
  local PRELUDE = [[
    got = { }
    function on_event(source, value)
      got[#got + 1] = source .. ":" .. value
    end
    serial = require("microbit.serial")
  ]]

  --- why the script stopped fails the test
  local function fail(title, err)
    error(title .. tostring(err))
  end

  local function boot(source)
    env = script.open({
      microbit = require("sim_microbit"),
      ["microbit.serial"] = require("sim_microbit_serial")
    })
    events.open(env, { source = 12, value = 2, timestamp = 0 },
      error)
    serial.open()
    script.boot(PRELUDE .. source, fail)
  end

  --- ms of frames: the call, then the port
  local function run(ms)
    local stop_at = clock + ms / 1000
    repeat
      events.step()
      serial.update()
      clock = clock + FRAME
    until stop_at <= clock
  end

  --- what has left the board, as a string
  local function left()
    local chars = { }
    for n = 0, serial.count - 1 do
      local byte = serial.left[n % serial.HISTORY]
      chars[#chars + 1] = string.char(byte)
    end
    return table.concat(chars)
  end

  before_each(function()
    clock = 0
    _G.love = {
      timer = { getTime = function() return clock end }
    }
    for _, name in ipairs({ "sim_events", "sim_script",
      "sim_microbit", "sim_microbit_serial", "sim_serial",
      "sim_hexdump", "sim_lines" }) do
      package.loaded[name] = nil
    end
    events = require("sim_events")
    script = require("sim_script")
    serial = require("sim_serial")
  end)

  it("sends at 115200 baud, about 11 bytes a ms", function()
    boot([[sent = serial.send(("x"):rep(50))]])
    run(20)
    local early = serial.count
    run(200)
    assert.are.equal(50, env.sent)
    assert.are.equal(20, early)
    assert.are.equal(("x"):rep(50), left())
  end)

  it("sends async only what the ring out takes", function()
    boot([[
      sent = serial.sendAsync(("y"):rep(30))
      nothing = serial.send("")
    ]])
    run(20)
    assert.are.equal(20, env.sent)
    assert.is_nil(env.nothing)
    assert.are.equal(("y"):rep(20), left())
  end)

  it("sends slower at a lower baud rate", function()
    boot([[
      ok = serial.setBaud(9600)
      serial.sendAsync(("s"):rep(20))
    ]])
    -- in a frame of 16 ms, 15 bytes at 9600 baud
    run(20)
    assert.is_true(env.ok)
    assert.are.equal(15, serial.count)
  end)

  it("tells when the bytes waited for came", function()
    boot([[serial.eventAfterAsync(3)]])
    run(20)
    serial.receive("ab")
    run(20)
    local before = #env.got
    serial.receive("c")
    run(20)
    assert.are.equal(0, before)
    assert.are.equal("12:2", table.concat(env.got, " "))
  end)

  it("waits for good after a place never reached", function()
    boot([[
      serial.eventAfter(-1)
      done = true
    ]])
    run(20)
    serial.receive(("w"):rep(10))
    run(20)
    assert.is_nil(env.done)
  end)

  it("waits in getChar until a byte comes", function()
    boot([[
      c = serial.getChar()
      b = serial.getByteAsync()
      done = true
    ]])
    run(50)
    local waited = not env.done
    serial.receive("Q")
    run(20)
    assert.is_true(waited)
    assert.are.equal("Q", env.c)
    assert.is_nil(env.b)
  end)

  it("reads up to a delimiter, which goes too", function()
    boot([[
      line = serial.readUntil("\r")
      rest = serial.readAsync(10)
    ]])
    run(20)
    serial.receive("hello\rworld")
    run(20)
    assert.are.equal("hello", env.line)
    assert.are.equal("world", env.rest)
  end)

  it("waits in read for all of the bytes", function()
    boot([[data = serial.read(4)]])
    run(20)
    serial.receive("ab")
    run(20)
    local early = env.data
    serial.receive("cdef")
    run(20)
    assert.is_nil(early)
    assert.are.equal("abcd", env.data)
  end)

  it("tells of each delimiter that comes", function()
    boot([[serial.eventOnAsync(",;")]])
    run(20)
    serial.receive("a,b;c")
    run(20)
    assert.are.equal("12:1 12:1", table.concat(env.got, " "))
  end)

  it("keeps 254 bytes in, and drops the rest", function()
    boot([[size = serial.getRxBufferSize()]])
    run(20)
    serial.receive(("z"):rep(300))
    assert.are.equal(255, env.size)
    assert.are.equal(254, serial.rxBufferedSize())
  end)

  it("checks read's size as the board does", function()
    boot([[ok, err = pcall(serial.read, 300)]])
    run(20)
    assert.are.equal(
      "bad argument #1 to 'read' (0 to 256 bytes)", env.err)
  end)

  --- The screen, as far as the dump and the lines draw on it:
  --- 4 characters wide, what is printed going into printed
  --- @param printed string[]
  local function screen(printed)
    local font = {
      getWidth = function() return 16 end,
      getHeight = function() return 32 end
    }
    _G.gfx = setmetatable({
      getFont = function() return font end,
      getWidth = function() return 64 end,
      print = function(text) printed[#printed + 1] = text end
    }, { __index = function() return function() end end })
  end

  it("shows bytes in hex and as characters", function()
    local printed = { }
    screen(printed)
    boot("")
    serial.send("A\0\127\200", false)
    run(20)
    require("sim_hexdump").draw(0, 0, 0)
    local sq = "\226\150\161"
    assert.are.same({ "41", "A", "00", sq, "7F", sq, "C8", sq },
      printed)
  end)

  it("scrolls the dump back as far as the bytes kept", function()
    local printed = { }
    screen(printed)
    boot([[serial.send(("A"):rep(16) .. ("B"):rep(1024))]])
    run(2000)
    local back = require("sim_hexdump").draw(0, 0, 100)
    assert.are.equal(61, back)
    assert.are.equal("42", printed[1])
  end)

  it("shows the last rows as lines of text", function()
    local printed = { }
    screen(printed)
    boot("")
    serial.send("one\r\ntwo\r\nthree\0\r\n> ", false)
    run(20)
    require("sim_lines").draw(0, 0, 0)
    local sq = "\226\150\161"
    assert.are.same({ "thre", "e" .. sq, "> " }, printed)
  end)

  it("scrolls the lines back as far as the first", function()
    local printed = { }
    screen(printed)
    boot("")
    serial.send("one\ntwo\nthree\nfour", false)
    run(20)
    local back = require("sim_lines").draw(0, 0, 5)
    assert.are.equal(2, back)
    assert.are.same({ "one", "two", "thre" }, printed)
  end)
end)
