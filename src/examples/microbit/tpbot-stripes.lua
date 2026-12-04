-- A TPBot drives straight at a given speed and turns on the
-- spot by a given angle on the page of stripes that
-- tpbot-speed.lua uses, in any direction. It starts with the
-- powers tpbot-speed.lua found, and its two line sensors
-- correct them as they cross the stripes.
--
-- Put the powers tpbot-speed.lua printed below. Put the robot
-- on the page, its wheels on the top stripes and its nose down
-- the page, and press A. It drives 10 cm, turns round, drives
-- back and turns round again the other way, all on the
-- stripes. Then it goes on with what it learnt when you type,
-- say, turn(90) or straight(50).
--
-- This is what one TPBot did.
--
-- Put at 24, -30 and -4 degrees to the stripes, it drove 20 cm
-- and stayed within 1.5 degrees of the angle it started at.
-- It started at 185 to 195 mm a second and was at 200 within
-- half a second, with a little more power than tpbot-speed.lua
-- had found two days before.
--
-- Turning, its sensors' pairs told it turned 165 to 207
-- degrees a second, slower than the 208 the powers should
-- give. Stopped at full speed, linked by radio with no cable,
-- it turned about 20 degrees too far in a turn by 180. Once
-- turning, it went on at 11 and -19 at 43 to 44 degrees a
-- second, either way. With the last 15 degrees of a turn that
-- slow, turns by 180 and 90 degrees both ways ended within a
-- few degrees. Ten pairs each way told 173 degrees a second
-- clockwise and 166 anticlockwise. With a rate of its own each
-- way, ten times there and back it ended once square and the
-- other times some 5 degrees off, always the same way. By the
-- compass, read standing still, turns by 180 either way ended
-- 1 to 9 degrees anticlockwise of where they should.
--
-- At 20 to 30 degrees two ways of pairing the stripes give
-- speeds only about 8% apart, and starting slow the robot once
-- took the wrong one. So after a turn it takes the pair that
-- fits the angle it had and the turn.

require("microbit.display")
require("tpbot")

-- The speed tpbot-speed.lua found the powers for, in mm a
-- second, and the powers it printed
speed = 200
left_ahead, right_ahead = 33, 34
left_back, right_back = -49, -51

-- A stripe comes every 12 mm, and the line sensors are 15 mm
-- apart. The wheels are 110 mm apart, middle to middle.
pitch = 12
sensors = 15
wheels = 110

-- Turning on the spot, the line sensors go round a circle one
-- after the other, 23 degrees apart. The last near degrees of
-- a turn go some four times slower, at crawl degrees a second,
-- so that the robot stops where it should: slow_ahead and
-- slow_back are the powers then for the wheel going forward
-- and the one going back, which needs more, as it does going
-- straight. It turns that slowly only once it is going, going
-- seconds after it starts.
apart = 23
near = 15
slow_ahead, slow_back = 11, -19
crawl = 44
going = 0.1

-- What the robot learns: level, the power of both wheels going
-- straight, bias, how much more the right one gets, and rate,
-- how fast it turns, in degrees a second, from count pairs of
-- the sensors that took total seconds, each way on its own:
-- clockwise (1) and anticlockwise (-1) the powers differ. last
-- is the angle to the stripes it measured last, once it has
-- measured one.
level = (left_ahead + right_ahead) / 2
bias = (right_ahead - left_ahead) / 2
rate, count, total = { }, { }, { }
rate[1] = math.deg(2 * speed / wheels)
rate[-1] = rate[1]
count[1], count[-1], total[1], total[-1] = 0, 0, 0, 0

-- The times the sensors came onto stripes, in microseconds:
-- times[1] the left one's, times[2] the right one's
function ready()
  local state = tpbot.getLine()
  on, since, times = { }, { }, { }
  on[1], on[2] = state % 2, math.floor(state / 2)
  since[1], since[2] = 0, 0
  times[1], times[2] = { }, { }
end

-- How far the robot is turned from straight across the
-- stripes, in radians, and how fast it goes, in mm a second, if
-- the right sensor comes onto a stripe late microseconds after
-- the left one, and stripes come took microseconds apart.
-- At an angle the robot goes further from stripe to stripe,
-- and the right sensor is later by the 15 mm between them.
-- Steeper than about 50 degrees the right sensor is late by
-- nearly a stripe, and the robot does not correct.
function heading(late, took)
  local sine = pitch * late / (sensors * took)
  if math.abs(sine) < 0.75 then
    local angle = math.asin(sine)
    return angle, 1000000 * pitch / (took * math.cos(angle))
  end
end

-- How much later the right sensor came onto the last stripe
-- than the left one, and the time from the stripe before, of
-- both sensors
function timing()
  local lefts, rights = times[1], times[2]
  local stripe = #lefts
  local left = lefts[stripe] - lefts[stripe - 1]
  local right = rights[stripe] - rights[stripe - 1]
  return rights[stripe] - lefts[stripe], (left + right) / 2
end

-- How far off an angle and a speed are: at first from the
-- speed the robot should go, then from the angle it had, going
-- straight or turned
function off(angle, now)
  if last then
    return math.abs(angle - last)
  end
  return math.abs(now - speed) / speed
end

-- The right sensor's last stripe can be the left one's last,
-- the one before or the one after. The robot takes the one
-- least off, if it is off by less than 0.3: two of them are
-- 40 degrees apart and more.
function measure()
  local late, took = timing()
  local best, angle, now = 0.3, nil, nil
  for shift = -1, 1 do
    local tried, pace = heading(late + shift * took, took)
    if tried then
      local miss = off(tried, pace)
      if miss < best then
        best, angle, now = miss, tried, pace
      end
    end
  end
  return angle, now
end

-- Both wheels get level, the right one steer more and the
-- left one steer less
function drive(steer)
  tpbot.set_motors_speed(level - steer, level + steer)
end

-- At each stripe the power changes by half of how far the
-- speed is off, and the robot steers back to the angle it
-- started at, as tpbot-speed.lua does to straight across
function correct()
  local angle, now = measure()
  if angle then
    last = angle
    start = start or angle
    local tilt = angle - start
    level = level + (speed - now) / 10
    bias = bias + 3 * tilt
    drive(bias + 30 * tilt)
  end
end

-- Turning, the sensor in front comes onto the edge of a stripe
-- first, and the other one comes onto the same edge once the
-- robot has turned by apart. The time it took is the latest of
-- the leader's times within a third of what the rate tells:
-- the others are the edges of other stripes.
function took(time)
  local expect, found = apart / rate[way], nil
  for _, lead in ipairs(times[leader]) do
    local seconds = (time - lead) / 1000000
    if math.abs(seconds - expect) < expect / 3 then
      found = seconds
    end
  end
  return found
end

-- Turning, when the sensor behind comes onto a stripe, the
-- rate the way the robot turns is the angle between the
-- sensors over the time the pairs took, all its pairs so far
function paired(sensor, time)
  if sensor ~= leader then
    local seconds = took(time)
    if seconds then
      count[way] = count[way] + 1
      total[way] = total[way] + seconds
      rate[way] = apart * count[way] / total[way]
    end
  end
end

-- Going straight, the robot corrects once both sensors have
-- passed the same stripe, from the third on
function crossed()
  local lefts, rights = times[1], times[2]
  local both = 2 < #lefts and #lefts == #rights
  if both then
    correct()
  end
end

-- A sensor came onto a stripe at time
function entered(sensor, time)
  local list = times[sensor]
  list[#list + 1] = time
  if leader then
    paired(sensor, time)
  else
    crossed()
  end
end

-- A sensor, 1 left or 2 right, is now over black, 1, or white,
-- 0: on holds what it was over and since when. It came onto a
-- stripe if it is over black now after more than 5 ms over
-- white: on the edge of a stripe it flickers for less than a
-- millisecond.
function changed(sensor, black, time)
  if black ~= on[sensor] then
    local onto = black == 1 and 5000 < time - since[sensor]
    if onto then
      entered(sensor, time)
    end
    on[sensor], since[sensor] = black, time
  end
end

function tpbot.onLineChange(state, time)
  changed(1, state % 2, time)
  changed(2, math.floor(state / 2), time)
end

-- Drives mm straight ahead at speed. Going straight there is
-- no leader.
function straight(mm)
  ready()
  leader, start = nil, nil
  tpbot.watchLine(true)
  drive(bias)
  microbit.sleep(1000 * mm / speed)
  halt()
end

-- The wheels stop, and the line sensors are no longer watched
function halt()
  tpbot.set_motors_speed(0, 0)
  tpbot.watchLine(false)
end

-- Clockwise, right, way 1, the left wheel goes forward and
-- the right one back, and the right sensor is in front.
-- Anticlockwise, way -1, all the other way round.
function spin(degrees)
  if 0 < degrees then
    leader, way = 2, 1
    tpbot.set_motors_speed(left_ahead, right_back)
  else
    leader, way = 1, -1
    tpbot.set_motors_speed(left_back, right_ahead)
  end
end

-- The same, slowly
function creep(degrees)
  if 0 < degrees then
    tpbot.set_motors_speed(slow_ahead, slow_back)
  else
    tpbot.set_motors_speed(slow_back, slow_ahead)
  end
end

-- After a turn by degrees the angle to the stripes is the one
-- before and the turn, within a quarter turn either way
function rotate(degrees)
  if last then
    last = (last + math.rad(degrees) + math.pi / 2) % math.pi
    last = last - math.pi / 2
  end
end

-- How far the robot has turned seconds after the start: at
-- its rate the way it turns, and from shifted seconds on at
-- crawl
function turned(seconds)
  if not shifted then
    return rate[way] * seconds
  end
  return rate[way] * shifted + crawl * (seconds - shifted)
end

-- Once the turn is near its end, and the robot is going, it
-- goes on slowly. Its sensors' times start anew: a pair takes
-- a turn by apart, more than near, so no pair fits in the slow
-- part, and none may be half fast.
function shift(degrees, seconds)
  local rest = math.abs(degrees) - turned(seconds)
  local due = not shifted and going <= seconds and rest <= near
  if due then
    shifted = seconds
    ready()
    creep(degrees)
  end
end

-- Turns by degrees, clockwise if they are more than 0. Every
-- pair corrects the rate that way, and with it all the turn so
-- far.
function turn(degrees)
  ready()
  tpbot.watchLine(true)
  shifted = nil
  spin(degrees)
  local began = microbit.systemTime()
  repeat
    microbit.sleep(5)
    local seconds = (microbit.systemTime() - began) / 1000
    shift(degrees, seconds)
  until math.abs(degrees) <= turned(seconds)
  halt()
  rotate(degrees)
end

-- There and back on the page, the second turn the other way
function show()
  straight(100)
  microbit.sleep(500)
  turn(180)
  microbit.sleep(500)
  straight(100)
  microbit.sleep(500)
  turn(-180)
end

-- The script waits for A itself, sleeping: a button's handler
-- that drove would hold every other event, the line sensors'
-- too, until it ended.
go = false
microbit.handler[microbit.DEVICE_ID_BUTTON_A] = function(value)
  if value == microbit.DEVICE_BUTTON_EVT_CLICK then
    go = true
  end
end

microbit.display.printAsync("A")
repeat
  microbit.sleep(20)
until go
show()
