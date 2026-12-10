-- The tpbot module of the simulated board: the TPBot Classic's
-- commands, as source/tpbot.c in microbit-lua has them, check
-- their arguments, then find no robot (sim_robots.lua). The
-- sonar and the line sensors are the board's.

local robots = require("sim_robots")

local m = { }

m.set_car_light = robots.setCarLight
m.set_motors_speed = robots.setMotorsSpeed
m.set_servo = robots.setServo
m.info = robots.info
m.get_distance = robots.getDistance
m.echo = robots.echo
m.getLine = robots.getLine

function m.watchLine(on)
  robots.watchLine("tpbot", on)
end

return m
