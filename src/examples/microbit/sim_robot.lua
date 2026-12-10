-- The robot module of the simulated board: the heading hold, as
-- source/codal-lua.cpp in microbit-lua has it. A hold needs the
-- compass's circle, which compass.track finds and which the
-- simulator does not have: hold stops with the board's words
-- for it. stop stops the wheels, and says so to robot.drive by
-- an event, as on the board.

local args = require("sim_args")
local events = require("sim_events")

local m = { }

-- The robot's events (DEVICE_ID_ROBOT), and the one that drives
-- the wheels (ROBOT_EVT_DRIVE)
local ROBOT_EVENTS = 3101
local DRIVE = 1

--- pid(kp, ki, kd): the gains of a hold that never starts
function m.pid(kp, ki, kd)
  args.number(kp, 1, "pid")
  args.number(ki, 2, "pid")
  args.number(kd, 3, "pid")
end

--- hold(fx, fy, fz, c, s, speed, ms): its arguments checked,
--- then no circle to hold by
function m.hold(...)
  for n = 1, 6 do
    args.number(select(n, ...), n, "hold")
  end
  args.integer(select(7, ...), 7, "hold")
  error("no circle", 0)
end

--- stop(): the wheels stand, which a drive event tells, unless
--- one waits already (drive)
function m.stop()
  if not events.waits(ROBOT_EVENTS, DRIVE) then
    events.raise(ROBOT_EVENTS, DRIVE)
  end
end

return m
