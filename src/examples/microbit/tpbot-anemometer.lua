-- A TPBot measures the wind with its sonar and a reflector
-- right in front of its eyes. One eye clicks and the other
-- hears the click come back off the reflector. Wind from one
-- side to the other carries the click along the way between
-- the eyes, so it comes back sooner or later. The robot turns
-- on the spot by the compass, 10 degrees at a time, and
-- measures the wind each time.
--
-- Put it on the floor away from metal and magnets, the
-- hairdryer off, and run this. It turns in place until the
-- compass has found its circle and shows 0. Press A: it
-- measures the echo in still air. Then it shows W: put the
-- hairdryer 30 cm away, cold, aimed at the robot's middle at
-- the height of its eyes, turn it on and press A. The robot
-- turns to each direction 10 degrees apart, 36 times, and
-- prints the wind speed in each, more than 0 for wind from its
-- left. At the end it prints where the wind was fastest one
-- way and the other, and which way it comes from, in degrees
-- east of north. Put it on a rug: on a smooth floor its wheels
-- slip as it turns, and it creeps out of the hairdryer's
-- narrow stream.
--
-- The display shows C while the compass calibrates, ? if no
-- echo came back, P at the end and X while the compass has
-- lost its circle: the robot turns until it finds it again and
-- goes on.
--
-- The reflector: on each side of the body, by the eyes, an
-- L-shaped beam pinned into the two holes holds a beam that
-- reaches forward past them. Across their ends stands a wall
-- of beams laid one on another, upright, about 3 cm in front
-- of the eyes, facing them. The wind blows through the gap
-- between the eyes and the wall.
--
-- This is what one TPBot did.
--
-- tpbot-tune.lua found the gains below with the reflector on,
-- and (174.6, 397.8, 19.16) without it.
--
-- Standing still, a hairdryer held 30 to 50 cm away and aimed
-- into the gap gave 7.5 m/s from one side, -8.0 from the other
-- and 3.3 from the front. In still air measurements in a row
-- differed by up to 4 m/s, and in five minutes still air moved
-- by 1 m/s.
--
-- Turning without the hairdryer, the robot read -2.0 to 1.9
-- m/s. With it, in three runs on a rug, the wind was fastest
-- one way at 20 to 40 degrees, 5 to 8 m/s, and 13.5 and 19.6
-- at 40 degrees in two runs. The other way it was only up to
-- 3.4 m/s, somewhere between 220 and 290 degrees: roughly
-- opposite, but much weaker, though held by hand into the
-- gap both sides were as fast. The robot jerked and crept as
-- it turned, and the hairdryer was moved and turned a little
-- to keep it in the stream, so the angles are good to some ten
-- degrees.

require("microbit.accelerometer")
require("microbit.audio")
require("microbit.compass")
require("microbit.display")
require("tpbot")
require("robot")

-- The air's temperature in degrees
air = 20

-- How far apart the eyes are, centre to centre, in metres
eyes = 0.04

-- How many clicks to listen to for one measurement, 60 ms each
echoes = 100

-- How far the compass may be off, 0.15 rad or 9 degrees
noise = 0.15

-- The gains tpbot-tune.lua found with the reflector on: it
-- makes the robot's nose heavier, and the gains without it
-- swing it too far
robot.pid(139.7, 287.8, 16.95)

-- In air sound goes 20.0469 metres a second times the square
-- root of the temperature in kelvin, which is degrees plus
-- 273.15
sound = 20.0469 * math.sqrt(air + 273.15)

-- How many directions are measured so far, and the wind speed
-- in each, in metres a second, by its degrees
step = 0
speeds = { }

function robot.drive(left, right)
  tpbot.set_motors_speed(left, right)
end

-- The time a click takes to the reflector and back, in
-- seconds, or nothing if none came back
function echo()
  local time = tpbot.echo(echoes)
  if time then
    return time / 1000000
  end
  microbit.display.printAsync("?")
end

-- In still air the click goes from one eye to the reflector
-- and back to the other eye, the two long sides of a triangle
-- with the eyes at its base. gap is its height times two,
-- twice how far the reflector is.
function calm()
  local time = echo()
  if time then
    local way = sound * time
    gap = math.sqrt(way * way - eyes * eyes)
    print(string.format("still %.1f us", time * 1000000))
    microbit.display.printAsync("W")
  end
end

-- Wind from the clicking eye towards the hearing one carries
-- the click along: while it flies for time seconds, the eyes
-- are speed times time nearer in the air. Solved for the
-- speed, by Pythagoras:
--   speed = eyes / time - sqrt(sound^2 - (gap / time)^2)
function airspeed(time)
  local down = gap / time
  return eyes / time - math.sqrt(sound * sound - down * down)
end

-- Turn on the spot to face the step's direction, step times
-- 10 degrees east of north, in small turns: turning half round
-- at once, the board restarted now and then. The TPBot's nose
-- is -z in the board's axes.
function face()
  local angle = math.rad(10 * step)
  local north, east = math.cos(angle), math.sin(angle)
  robot.hold(0, 0, -1, north, east, 0, 2000)
end

-- The wind where the robot faces, by its degrees; a step with
-- no echo is left out
function measure()
  local time = echo()
  if time then
    local degrees = 10 * step
    speeds[degrees] = airspeed(time)
    print(string.format(
      "%3d degrees %.1f us %5.1f m/s",
      degrees,
      time * 1000000,
      speeds[degrees]
    ))
  end
  step = step + 1
end

-- The directions where the wind was fastest one way and the
-- other
function fastest()
  local high = next(speeds)
  local low = high
  for i, speed in pairs(speeds) do
    if speeds[high] < speed then
      high = i
    elseif speed < speeds[low] then
      low = i
    end
  end
  return high, low
end

-- How many degrees apart they are: about 180 if opposite. The
-- speed is more than 0 for wind from the robot's left, so
-- where it is fastest the wind comes from a quarter turn
-- anticlockwise of where the robot faces.
function report()
  local high, low = fastest()
  print(string.format(
    "fastest %d and %d degrees, %d apart, wind from %d",
    high,
    low,
    (high - low) % 360,
    (high - 90) % 360
  ))
  microbit.display.printAsync("P")
end

-- Without its circle the compass cannot tell where the robot
-- faces: the robot turns in place, as at the start, until the
-- compass finds it again
function pause()
  waiting = true
  microbit.display.printAsync("X")
  tpbot.set_motors_speed(50, -50)
end

-- Turn to the next direction, or say where the wind was
-- fastest after the last one
function onward()
  if step == 36 then
    report()
  elseif microbit.compass.north() then
    face()
  else
    pause()
  end
end

-- After a turn the robot measures where it faces. A turn the
-- compass lost its circle in is made again.
function robot.done(lost)
  if lost then
    pause()
  else
    measure()
    onward()
  end
end

-- A, after the compass found its circle: the first time it
-- measures still air, the second time it starts the turns
function pressed()
  if ready then
    if not gap then
      calm()
    elseif step == 0 then
      onward()
    end
  end
end

microbit.handler[microbit.DEVICE_ID_BUTTON_A] = function(value)
  if value == microbit.DEVICE_BUTTON_EVT_CLICK then
    pressed()
  end
end

-- The compass says found again after a short loss. The first
-- time the robot stops turning; later it goes on if it waited.
function microbit.compass.found()
  if not ready then
    ready = true
    tpbot.set_motors_speed(0, 0)
    microbit.display.printAsync("0")
  elseif waiting then
    waiting = false
    face()
  end
end

-- The board stands upright in a TPBot, so a robot on its
-- wheels has up mostly along the board's -y
function upright()
  return math.abs(up_x) < -up_y and math.abs(up_z) < -up_y
end

-- Turn in place, so that the compass sees the field go round
-- and finds its circle
function calibrate()
  microbit.compass.track(up_x, up_y, up_z, noise)
  microbit.display.printAsync("C")
  tpbot.set_motors_speed(50, -50)
end

-- Wait until the robot stands still, to know which way is up
repeat
  up_x, up_y, up_z = microbit.accelerometer.vertical()
until up_x

if upright() then
  calibrate()
else
  microbit.audio.express("sad")
end
