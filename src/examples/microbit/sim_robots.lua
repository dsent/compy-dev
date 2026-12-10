-- What the robots' modules share, as source/tpbot.c and
-- source/codal-lua.cpp in microbit-lua have it, on a board
-- with no robot: a command finds nobody on the I2C bus and
-- stops the script with the robots' words, and the sonar's echo
-- never comes. The line sensors are the board's own P13 and
-- P14, which the mouse drives.

local args = require("sim_args")
local events = require("sim_events")
local pins = require("sim_pins")

local robots = { }

-- What a command says when no robot answers (robot_no_answer)
local NO_ANSWER = "The robot does not answer. Check that it" ..
    " is switched on, or switch it off and on again."
-- How long the sonar waits for its echo to rise, and how long
-- an echo with nothing in front lasts, echo's interval unless
-- given, in ms (pulse_width's timeout, ECHO_LONGEST_US)
local ECHO_TIMEOUT = 25
local ECHO_LONGEST = 60
-- The most echoes echo takes: SIZE_MAX / sizeof(int) on the
-- board
local ECHOES_MOST = 1073741823
-- The most a byte holds
local BYTE_MOST = 255
-- The speed of sound in m/s, get_distance's unless given
local SOUND = 343
-- The source of the line sensors' events (DEVICE_ID_LINE)
local LINE_EVENTS = 3102

-- The ranges the commands take, low to high: a light's
-- brightness, a wheel's speed, a servo of S1 to S4, its angle
local LIGHT = {
  low = 0,
  high = 255
}
local SPEED = {
  low = -255,
  high = 255
}
local SERVO = {
  low = 1,
  high = 4
}
local ANGLE = {
  low = 0,
  high = 180
}

-- Whether the line sensors are watched, their state when last
-- looked at, since when they are watched, in ms, and which
-- module's onLineChange their events call
local watching, line_state, line_start, line_module

--- The board starts: nothing is watched
function robots.open()
  watching = false
end

--- A command that reached the bus, which nobody answers
function robots.noAnswer()
  error(NO_ANSWER, 0)
end

--- A number in range, low to high, once its fraction is
--- dropped toward 0 (whole_at)
--- @param value any
--- @param n integer which argument
--- @param fname string
--- @param range table
function robots.checkWhole(value, n, fname, range)
  local x = args.number(value, n, fname)
  args.check(
    range.low - 1 < x and x < range.high + 1,
    n,
    fname,
    "out of range"
  )
end

--- A byte a robot takes, 0 to 255 (robot_byte)
--- @param value integer
--- @param n integer which argument
--- @param fname string
function robots.checkByte(value, n, fname)
  args.check(
    0 <= value and value <= BYTE_MOST,
    n,
    fname,
    "out of range"
  )
end

--- set_car_light(red, green, blue), as both robots take it
--- (lights_at)
function robots.setCarLight(red, green, blue)
  robots.checkWhole(red, 1, "set_car_light", LIGHT)
  robots.checkWhole(green, 2, "set_car_light", LIGHT)
  robots.checkWhole(blue, 3, "set_car_light", LIGHT)
  robots.noAnswer()
end

--- set_motors_speed(left, right), as both robots take it
--- (speeds_at)
function robots.setMotorsSpeed(left, right)
  robots.checkWhole(left, 1, "set_motors_speed", SPEED)
  robots.checkWhole(right, 2, "set_motors_speed", SPEED)
  robots.noAnswer()
end

--- set_servo(servo, angle), as both robots take it
function robots.setServo(servo, angle)
  robots.checkWhole(servo, 1, "set_servo", SERVO)
  robots.checkWhole(angle, 2, "set_servo", ANGLE)
  robots.noAnswer()
end

--- A distance or a turn at 1, its size under most: whether it
--- is sent, which one under 1 is not (edu_move)
--- @param value any
--- @param fname string
--- @param most integer
--- @return boolean
function robots.moves(value, fname, most)
  local size = math.abs(args.number(value, 1, fname))
  args.check(size < most, 1, fname, "out of range")
  return 1 <= size
end

--- Whether a robot answers: none does
--- @return boolean
function robots.info()
  return false
end

--- The call waits ms, handling no events, as the board's C code
--- waits
--- @param ms integer
local function wait(ms)
  local until_ms = events.now() + ms
  events.waitWhile(function()
    return events.now() < until_ms
  end)
end

--- The sonar's echo, which never comes: nothing here sends one
--- back. As on the board, the trigger on P16 pulses, and the
--- echo on P15 is read, its rise waited for (tpbot_echo_us).
local function ping()
  pins.setDigitalValue(pins.by_name.P16, 1)
  pins.setDigitalValue(pins.by_name.P16, 0)
  pins.getDigitalValue(pins.by_name.P15)
  wait(ECHO_TIMEOUT)
end

--- get_distance(speed): no echo, no distance
--- @param speed any m/s, 343 unless given
--- @return nil
function robots.getDistance(speed)
  ping()
  args.optNumber(speed, SOUND, 1, "get_distance")
  return nil
end

--- echo's n and interval, checked as the board checks them
--- @return integer n
--- @return integer interval
local function echoArgs(n, interval)
  n = args.integer(n, 1, "echo")
  interval = args.optInteger(interval, ECHO_LONGEST, 2, "echo")
  args.check(
    0 < n and n <= ECHOES_MOST,
    1,
    "echo",
    "out of range"
  )
  args.check(0 <= interval, 2, "echo", "out of range")
  return n, interval
end

--- n pings, one every interval ms
--- @param n integer
--- @param interval integer
local function pings(n, interval)
  local next_ms = events.now()
  for _ = 1, n do
    ping()
    next_ms = next_ms + interval
    wait(next_ms - events.now())
  end
end

--- echo(n, interval): n echoes, one every interval ms, none of
--- which comes; with no n, one
--- @return nil
function robots.echo(n, interval)
  if n == nil then
    ping()
  else
    pings(echoArgs(n, interval))
  end
  return nil
end

--- The line sensors, each over a line reading 0: 1 for a line
--- under the left, P13, 2 under the right, P14 (tpbot_line)
--- @param level function the pin's level, 0 or 1
--- @return integer 0 to 3
local function lineOf(level)
  local left = 1 - level(pins.by_name.P13)
  local right = 1 - level(pins.by_name.P14)
  return left + 2 * right
end

--- getLine(): the sensors read as digital inputs
--- @return integer 0 to 3
function robots.getLine()
  return lineOf(pins.getDigitalValue)
end

--- A line event, routed to the handler: onLineChange(state,
--- time) of the module watching, if it has one (line_event)
--- @param state integer
--- @param time integer microseconds since watching began
local function lineEvent(state, time)
  local on_change = getfenv(0)[line_module].onLineChange
  if type(on_change) == "function" then
    on_change(state, time)
  end
end

--- watchLine(on) of the module named: from now on, or no more,
--- each change of the sensors raises a line event, which the
--- script's handler table routes to lineEvent
--- (tpbot_line_events)
--- @param module string
--- @param on any
function robots.watchLine(module, on)
  line_module = module
  rawset(getfenv(0).microbit.handler, LINE_EVENTS, lineEvent)
  line_start = events.now()
  line_state = robots.getLine()
  watching = on
end

--- A line event: the sensors' new state, stamped with the
--- microseconds since watching began (line_edge)
--- @param state integer
local function raiseLine(state)
  line_state = state
  local us = (events.now() - line_start) * 1000
  events.arrived({
    source = LINE_EVENTS,
    value = state,
    timestamp = us % args.UINT32
  })
end

--- The watched sensors, looked at each frame as the pins are,
--- their modes left as they are: a change raises a line event
function robots.update()
  if watching then
    local state = lineOf(pins.level)
    if state ~= line_state then
      raiseLine(state)
    end
  end
end

return robots
