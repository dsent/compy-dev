-- Buttons as CODAL keeps them (codal-core's
-- source/drivers/Button.cpp, TouchButton.cpp and
-- MultiButton.cpp): a button on a pin is pressed while the pin
-- reads 0, and its presses make events. A touch button is the
-- same: a finger on the pin, or on the logo, takes it to 0.
-- Buttons A and B pressed together make events of their own.
--
-- CODAL believes a change only after it has seen it for a few
-- ticks in a row, as a real button bounces; the mouse does not,
-- so here a change counts when it is seen.

local events = require("sim_events")
local microbit = require("sim_microbit")

local buttons = { }

-- A button's events
local EVT_DOWN = microbit.DEVICE_BUTTON_EVT_DOWN
local EVT_UP = microbit.DEVICE_BUTTON_EVT_UP
local EVT_CLICK = microbit.DEVICE_BUTTON_EVT_CLICK
local EVT_LONG_CLICK = microbit.DEVICE_BUTTON_EVT_LONG_CLICK
local EVT_HOLD = microbit.DEVICE_BUTTON_EVT_HOLD
-- A press at least this long, in ms, is a long click
local LONG_CLICK_TIME = 1000
-- A press this long, in ms, is held
local HOLD_TIME = 1500
-- A and B together
local ID_AB = microbit.DEVICE_ID_BUTTON_AB

--- A button, up
--- @param id integer the source of its events
--- @return table
function buttons.new(id)
  return {
    id = id,
    down = false,
    held = false,
    down_time = 0
  }
end

--- A and B: each is the other's partner, for the events they
--- make together
--- @param a table
--- @param b table
function buttons.pair(a, b)
  a.partner = b
  b.partner = a
end

--- @param long boolean
--- @return integer the click's event, long or not
local function click(long)
  if long then
    return EVT_LONG_CLICK
  end
  return EVT_CLICK
end

--- What A and B make together when one of them goes down, is
--- held or comes up while the other is down
--- (MultiButton::onButtonEvent). Their own clicks stay theirs:
--- CODAL gives them to the pair only when a program listens
--- for the pair alone, and the board's Lua listens for all
--- events at once.
--- @param b table
--- @param value integer b's event
local function together(b, value)
  local partner = b.partner
  if value == EVT_DOWN and partner.down then
    events.raise(ID_AB, EVT_DOWN)
  elseif value == EVT_HOLD and partner.held then
    events.raise(ID_AB, EVT_HOLD)
  elseif value == EVT_UP and partner.down then
    events.raise(ID_AB, EVT_UP)
    events.raise(ID_AB, click(b.held and partner.held))
  end
end

--- An event of the button's, then what it makes with its
--- partner, as CODAL's pair hears it at once
--- @param b table
--- @param value integer
local function send(b, value)
  events.raise(b.id, value)
  if b.partner then
    together(b, value)
  end
end

--- The button goes down
--- @param b table
--- @param now integer
local function press(b, now)
  b.down = true
  b.down_time = now
  send(b, EVT_DOWN)
end

--- The button comes up: a click, long when it was down long
--- enough. It is no longer held once its pair has heard it.
--- @param b table
--- @param now integer
local function release(b, now)
  b.down = false
  send(b, EVT_UP)
  send(b, click(LONG_CLICK_TIME <= now - b.down_time))
  b.held = false
end

--- @param b table
--- @param now integer
--- @return boolean due the button has been down long enough to
--- be held, and is not yet
local function holdDue(b, now)
  return b.down and not b.held
       and HOLD_TIME <= now - b.down_time
end

--- The button looked at, pressed or not: its changes, and a
--- press that has lasted, make its events
--- (Button::periodicCallback)
--- @param b table
--- @param pressed boolean
function buttons.look(b, pressed)
  local now = events.now()
  if pressed ~= b.down then
    if pressed then
      press(b, now)
    else
      release(b, now)
    end
  end
  if holdDue(b, now) then
    b.held = true
    send(b, EVT_HOLD)
  end
end

return buttons
