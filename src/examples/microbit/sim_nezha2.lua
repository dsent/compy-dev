-- The nezha2 module of the simulated board: the Nezha 2's motor
-- commands, as source/codal-lua.cpp in microbit-lua has them,
-- check their arguments, then find no robot (sim_robots.lua).
-- Where the board's C leaves the order of two checks open, here
-- the earlier argument is checked first.

local args = require("sim_args")
local robots = require("sim_robots")

local m = { }

-- The modes motor_turn and motor_goto take
m.TURNS = 1
m.DEGREES = 2
m.SECONDS = 3
m.SHORTESTARC = 1
m.CLOCKWISE = 2
m.COUNTERCLOCKWISE = 3

-- What a byte of a command counts up to, one over its highest
local BYTE = 256

--- A command to the motor at 1, a byte (nezha2_send)
--- @param motor any
--- @param fname string
local function send(motor, fname)
  robots.checkByte(args.integer(motor, 1, fname), 1, fname)
  robots.noAnswer()
end

function m.motor_turn(motor, amount, mode)
  local size = math.abs(args.integer(amount, 2, "motor_turn"))
  robots.checkByte(math.floor(size / BYTE), 2, "motor_turn")
  local way = args.integer(mode, 3, "motor_turn")
  robots.checkByte(way, 3, "motor_turn")
  send(motor, "motor_turn")
end

function m.motor_goto(motor, mode, angle)
  local way = args.integer(mode, 2, "motor_goto")
  robots.checkByte(way, 2, "motor_goto")
  args.integer(angle, 3, "motor_goto")
  send(motor, "motor_goto")
end

function m.motor_reset(motor)
  send(motor, "motor_reset")
end

function m.motor_spin(motor, speed)
  local size = math.abs(args.integer(speed, 2, "motor_spin"))
  robots.checkByte(size, 2, "motor_spin")
  send(motor, "motor_spin")
end

function m.motor_travel(motor)
  send(motor, "motor_travel")
end

function m.motor_position(motor)
  send(motor, "motor_position")
end

function m.motor_speed(motor)
  send(motor, "motor_speed")
end

return m
