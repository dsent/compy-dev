-- The mouse on the simulated board's buttons and pins. What a
-- press drives stays driven until the mouse button comes up,
-- wherever the pointer is then:
--
-- - button A or B: its pin goes to 0, pressed;
-- - the logo, or a pin, that is a touch input: it goes to 0,
--   touched;
-- - a pin that is a digital input: high or low, by the half of
--   the edge connector's strips pressed;
-- - a pin that is an analog input: the higher up the strips,
--   the higher the value; this one follows the pointer as it
--   moves.
--
-- The board says how high up the strips the pointer is, the
-- same on a pin's pad as on its strip.
--
-- A pin in any other mode, and the power connector, take no
-- press.

local pins = require("sim_pins")

local mouse = { }

-- The pins the buttons are on (MicroBitIO's buttonA and
-- buttonB)
local BUTTON_PINS = {
  A = "P5",
  B = "P11"
}

local held, dragged

--- @param height number 0 to 1, as board.heightAt gives it
--- @return integer high or low, by the half height is in
local function digitalAt(height)
  if height > 0.5 then
    return pins.FULL
  end
  return 0
end

--- @param height number 0 to 1, as board.heightAt gives it
--- @return integer as much of FULL as height
local function analogAt(height)
  return math.floor(height * pins.FULL + 0.5)
end

--- The pin is driven to value until the mouse button comes up
--- @param pin table
--- @param value integer
local function hold(pin, value)
  held = pin
  pins.drive(pin, value)
end

--- A pin pressed, by its mode
--- @param pin table
--- @param height number 0 to 1, as board.heightAt gives it
local function pressPin(pin, height)
  if pin.touch then
    hold(pin, 0)
  elseif pin.mode == "digital_in" then
    hold(pin, digitalAt(height))
  elseif pin.mode == "analog_in" then
    hold(pin, analogAt(height))
    dragged = true
  end
end

--- The mouse button goes down on a place of the board
--- @param place table as board.placeAt gives it
--- @param height number 0 to 1, as board.heightAt gives it
function mouse.press(place, height)
  local button_pin = BUTTON_PINS[place.name]
  if button_pin then
    hold(pins.by_name[button_pin], 0)
    return
  end
  local pin = pins.by_name[place.name]
  if pin then
    pressPin(pin, height)
  end
end

--- The pointer moves: an analog input held follows it
--- @param height number 0 to 1, as board.heightAt gives it
function mouse.move(height)
  if dragged then
    pins.drive(held, analogAt(height))
  end
end

--- The mouse button comes up: what it held is let go
function mouse.release()
  if held then
    pins.drive(held, nil)
  end
  held = nil
  dragged = nil
end

return mouse
