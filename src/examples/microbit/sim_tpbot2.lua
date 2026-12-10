-- The tpbot2 module of the simulated board: the TPBot Edu's
-- commands, as source/tpbot.c in microbit-lua has them, check
-- their arguments, then find no robot (sim_robots.lua). A
-- distance or a turn under 1 sends nothing, and so finds none.
-- The sonar and the line sensors are the board's.

local robots = require("sim_robots")

local m = { }

-- The wheels' speeds by the Edu's own control, and the speed of
-- its distances and turns, in mm/s
local WHEEL_SPEED = {
  low = -65535,
  high = 65535
}
local MOVE_SPEED = {
  low = 0,
  high = 65535
}
-- What the Edu's two bytes carry: a distance or a turn under
-- this, a pivot under half of it, its outer wheel turning twice
local TWO_BYTES = 65536

m.set_car_light = robots.setCarLight
m.set_motors_speed = robots.setMotorsSpeed

function m.speed_control(left, right)
  robots.checkWhole(left, 1, "speed_control", WHEEL_SPEED)
  robots.checkWhole(right, 2, "speed_control", WHEEL_SPEED)
  robots.noAnswer()
end

function m.set_speed(speed)
  robots.checkWhole(speed, 1, "set_speed", MOVE_SPEED)
  robots.noAnswer()
end

function m.run_distance(mm)
  if robots.moves(mm, "run_distance", TWO_BYTES) then
    robots.noAnswer()
  end
end

function m.turn(degrees)
  if robots.moves(degrees, "turn", TWO_BYTES) then
    robots.noAnswer()
  end
end

function m.pivot(degrees)
  if robots.moves(degrees, "pivot", TWO_BYTES / 2) then
    robots.noAnswer()
  end
end

m.busy = robots.noAnswer
m.set_servo = robots.setServo
m.adjust_motor_speed = robots.noAnswer
m.reset_motor_adjust = robots.noAnswer
m.info = robots.info
m.get_distance = robots.getDistance
m.echo = robots.echo
m.getLine = robots.getLine

function m.watchLine(on)
  robots.watchLine("tpbot2", on)
end

return m
