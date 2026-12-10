-- Events into the simulated script, one call at a time, as the
-- board takes them (source/lua-events.c in microbit-lua).
--
-- The script at boot and every handler run in one coroutine,
-- the call. Where the board's fiber would sleep, the call
-- yields, and the simulator draws its frames meanwhile; once
-- the time has come, the call goes on. An event that comes
-- while the call runs waits, in the order the events came, and
-- is handled in one of two places:
--
-- - at a safe point: when the running call enters
--   microbit.sleep, it runs the handlers of the events waiting
--   then itself, each to its end, and again every 10 ms while
--   it sleeps. A handler's own sleep handles nothing, so
--   handlers never nest deeper than one;
-- - when the running call is over.
--
-- At most 16 events wait; one that comes when they are full is
-- dropped. The port's event, which brings the REPL its line,
-- is kept apart in a flag: it is handled first when the call
-- is over, and never at a sleep.
--
-- The simulator draws, and takes the mouse and the keys, only
-- while the call waits. A call that calls the board, waiting in
-- a loop for a button or for the time, waits a frame now and
-- then for it. One that runs STALL seconds without calling the
-- board at all is stopped.
--
-- The script and its handlers run under pcall, and a sleep
-- inside yields the call through it: LuaJIT, which Compy runs,
-- allows that; plain Lua 5.1 does not.

local events = { }

-- Where an event's timestamp, in microseconds, wraps: 2^32
local STAMP_WRAP = 4294967296
-- How long a sleep that handles events sleeps at a time, in ms
local SLICE = 10
-- How many events wait at most
local LINE = 16
-- How long the call runs before a call to the board gives the
-- simulator a frame, in seconds
local FRAME = 1 / 60
-- How many instructions run between looks at a long run
local WATCH = 100000
-- How long the call may run without calling the board, in
-- seconds: Compy cannot draw or take a key meanwhile
local STALL = 1
-- What stops a call that ran that long
events.STALLED = ("busy for %d s without calling the board:" ..
    " stopped by the simulator"):format(STALL)

local env, port, mistake, line, started
local running, sleep_handles, port_waiting
local call, wake, resumed
-- What waits to be called at a time of its own (events.after)
local timers

--- Start afresh: the script's globals, the port's event, and
--- what to do with a handler's mistake
--- @param script_env table
--- @param port_event table source, value, timestamp
--- @param on_mistake function takes the error's text
function events.open(script_env, port_event, on_mistake)
  env = script_env
  port = port_event
  mistake = on_mistake
  line = { }
  timers = { }
  running = false
  sleep_handles = false
  port_waiting = false
  started = love.timer.getTime()
  call = nil
  events.reset_asked = false
end

--- Milliseconds since the board started
--- @return integer
function events.now()
  return math.floor((love.timer.getTime() - started) * 1000)
end

--- The call waits ms; the simulator draws meanwhile
--- @param ms integer
local function pause(ms)
  coroutine.yield(ms)
end

--- The call waits, a frame at a time, while busy() holds,
--- handling no events, as a blocking call of the board's
--- display waits
--- @param busy function
function events.waitWhile(busy)
  while busy() do
    pause(0)
  end
end

--- @return boolean asked whether microbit.reset was called
local function resetAsked()
  return events.reset_asked
end

--- microbit.reset: the call waits for good, and the simulator
--- starts the board again (simulator.lua)
function events.reset()
  events.reset_asked = true
  events.waitWhile(resetAsked)
end

--- A call to the board, past a frame's time since the call last
--- waited: the simulator draws a frame and takes the mouse and
--- the keys, so that a loop waiting on the board sees them.
--- Events are not handled here: only a sleep handles them.
function events.breathe()
  if FRAME < love.timer.getTime() - resumed then
    pause(0)
  end
end

--- @param e table
--- @return boolean
local function isPort(e)
  return e.source == port.source and e.value == port.value
end

--- The event that has waited longest
--- @return table
local function take()
  return table.remove(line, 1)
end

--- An error's text, as lua_tostring gives it: a string or a
--- number, nothing else
--- @param err any
--- @return string?
function events.textOf(err)
  local kind = type(err)
  if kind == "string" or kind == "number" then
    return tostring(err)
  end
end

--- A handler's mistake is said, when it has words
--- @param err any
local function report(err)
  local text = events.textOf(err)
  if text then
    mistake(text)
  end
end

--- on_event called for the event, protected: a mistake is said,
--- and the running call goes on
--- @param on_event function
--- @param e table
local function callHandler(on_event, e)
  local ok, err = pcall(
    on_event,
    e.source,
    e.value,
    e.timestamp
  )
  if not ok then
    report(err)
  end
end

--- on_event for one event. Its sleeps handle the events that
--- wait only when it is the port's, a line at the REPL.
--- on_event is looked up raw, as on the board: a metatable on
--- the globals plays no part. Each handler has its own STALL
--- seconds.
--- @param e table
local function handle(e)
  resumed = love.timer.getTime()
  local outer = sleep_handles
  sleep_handles = isPort(e)
  local on_event = rawget(env, "on_event")
  if type(on_event) == "function" then
    callHandler(on_event, e)
  end
  sleep_handles = outer
end

--- A call begins: its sleeps handle events
function events.callBegin()
  running = true
  sleep_handles = true
end

--- What waits, each handled to its end, the port's first; then
--- the script is free
function events.callEnd()
  sleep_handles = false
  while port_waiting or #line > 0 do
    if port_waiting then
      port_waiting = false
      handle(port)
    else
      handle(take())
    end
  end
  running = false
end

--- f becomes the call, to run from the next frame on, its
--- globals the script's, as getfenv(0) finds them on the board
--- @param f function
function events.start(f)
  call = coroutine.create(f)
  debug.setfenv(call, env)
  wake = events.now()
end

--- An event of the board's own comes now, stamped in
--- microseconds, as CODAL stamps it, cut to 32 bits
--- @param source integer
--- @param value integer
function events.raise(source, value)
  events.arrived({
    source = source,
    value = value,
    timestamp = events.now() * 1000 % STAMP_WRAP
  })
end

--- An event comes: handled at once in a call of its own when
--- none runs; otherwise it waits, or is dropped when the line
--- is full
--- @param e table source, value, timestamp
function events.arrived(e)
  if not running then
    running = true
    events.start(function()
      handle(e)
      events.callEnd()
    end)
  elseif isPort(e) then
    port.timestamp = e.timestamp
    port_waiting = true
  elseif #line < LINE then
    table.insert(line, e)
  end
end

--- Whether an event of source and value waits to be handled
--- (lua_event_waits)
--- @param source integer
--- @param value integer
--- @return boolean
function events.waits(source, value)
  for _, e in ipairs(line) do
    if e.source == source and e.value == value then
      return true
    end
  end
  return false
end

--- The events that wait now, each handled to its end: those
--- that come while their handlers run wait for the next look,
--- so events that keep coming cannot hold a sleep
local function handleWaiting()
  for _ = 1, #line do
    handle(take())
  end
end

--- microbit.sleep: the call waits ms. When its sleeps handle
--- events, it handles those that wait, then sleeps a slice, and
--- again, until ms have passed. sleep(0), or a sleep its
--- handlers outlasted, still lets the simulator draw a frame.
--- @param ms integer
function events.sleep(ms)
  if not sleep_handles then
    return pause(ms)
  end
  local start = events.now()
  handleWaiting()
  if ms <= events.now() - start then
    return pause(0)
  end
  repeat
    pause(math.min(ms - (events.now() - start), SLICE))
    handleWaiting()
  until ms <= events.now() - start
end

--- The call yielded, ended, or failed with an error that is not
--- the script's own: that one goes on up
--- @param ok boolean
--- @param result any how long it waits, or the error
local function settle(ok, result)
  if not ok then
    error(result, 0)
  end
  if coroutine.status(call) == "dead" then
    call = nil
  else
    wake = events.now() + result
  end
end

--- Every WATCH instructions of the call: once it has run STALL
--- seconds without calling the board, it is stopped. Compy
--- cannot take a key meanwhile, so Esc could not stop it: a
--- program may not pump events while its canvas is bound.
--- LuaJIT has one hook for all coroutines: the script's own
--- coroutines are watched too, Compy's main one is not.
local function watch()
  if not coroutine.running() then
    return
  end
  if STALL < love.timer.getTime() - resumed then
    error(events.STALLED, 0)
  end
end

--- f is called once ms have passed, whatever the script does
--- meanwhile, as the board's after() calls it from a fiber of
--- its own
--- @param ms integer
--- @param f function
function events.after(ms, f)
  table.insert(timers, {
    at = events.now() + ms,
    f = f
  })
end

--- The timers whose time has come, each called once
function events.ring()
  for i = #timers, 1, -1 do
    if timers[i].at <= events.now() then
      table.remove(timers, i).f()
    end
  end
end

--- Go on with the call, if there is one and its time has come.
--- Meanwhile a string's methods are the script's string
--- library, as on the board, not Compy's, which has more.
function events.step()
  if not call or events.now() < wake then
    return
  end
  resumed = love.timer.getTime()
  local strings = getmetatable("")
  local compy_string = strings.__index
  strings.__index = env.string
  debug.sethook(watch, "", WATCH)
  local ok, result = coroutine.resume(call)
  debug.sethook()
  strings.__index = compy_string
  settle(ok, result)
end

return events
