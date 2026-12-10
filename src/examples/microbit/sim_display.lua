-- The simulated board's display, as CODAL drives it: its image,
-- the animations that change it a tick at a time
-- (codal-core's source/drivers/AnimatedDisplay.cpp), and how
-- the LEDs show the image (codal-microbit-v2's
-- source/NRF52LedMatrix.cpp): by mode, brightness and rotation.
-- A function with the name of one of CODAL's does what it does.

local events = require("sim_events")
local image = require("sim_image")
local microbit = require("sim_microbit")
local pins = require("sim_pins")

local display = { }

-- The matrix's size
display.WIDTH = 5
display.HEIGHT = 5
-- How often CODAL moves an animation on, in ms: the board's
-- SCHEDULER_TICK_PERIOD_US (codal-microbit-v2's target.json)
local TICK = 4
-- The dark columns between two characters of scrolling text,
-- and so how many columns a character takes as it goes by
local SPACING = 1
local CHAR_COLUMNS = display.WIDTH + SPACING
-- How long a column of a scroll takes, in ms, when no delay is
-- given
display.DEFAULT_SCROLL_SPEED = 120
-- animate's starting position when none is given
display.ANIMATE_DEFAULT_POS = -255
-- The display modes in which a lit pixel is fully lit
local BLACK_AND_WHITE = {
  [0] = true,
  [2] = true
}
-- The display mode CODAL starts in: greyscale
local GREYSCALE = 1
-- The brightest the display gets
local BRIGHTEST = 255
-- What stands for a character not in the font, or past the text
local SPACE = (" "):byte()

local anim, next_tick, was_enabled

--- The display starts afresh: dark, in greyscale, fully
--- bright, upright, enabled, with no animation
function display.open()
  display.image = image.new(display.WIDTH, display.HEIGHT)
  display.mode = GREYSCALE
  display.brightness = BRIGHTEST
  display.rotation = 0
  display.enabled = true
  was_enabled = false
  anim = { mode = "none" }
  next_tick = 0
end

--- @return boolean busy an animation runs
function display.busy()
  return anim.mode ~= "none"
end

--- The animation is over: the display says so
local function sendAnimationCompleteEvent()
  anim.mode = "none"
  events.raise(
    microbit.DEVICE_ID_DISPLAY,
    microbit.DISPLAY_EVT_ANIMATION_COMPLETE
  )
end

--- A character's code, or a space's when it is not in the font
--- @param text string
--- @param i integer from 0
--- @return integer
local function charOrSpace(text, i)
  local char = text:byte(i + 1)
  if image.inFont(char) then
    return char
  end
  return SPACE
end

--- One column of the character scrolling in, at the right
--- edge; none in the spacing after it, or after the last
local function scrollColumnIn()
  local spacing = anim.position >= image.GLYPH_SIZE
  local past = anim.char >= #(anim.text)
  if spacing or past then
    return
  end
  local char = charOrSpace(anim.text, anim.char)
  local x = display.WIDTH - 1
  for y = 0, display.HEIGHT - 1 do
    local value = image.glyphPixel(char, anim.position, y)
    image.setPixel(display.image, x, y, value)
  end
end

--- Scrolling text: one column on; after a character and its
--- spacing, the next character, or the end
local function updateScrollText()
  image.shiftLeft(display.image, 1)
  scrollColumnIn()
  anim.position = (anim.position + 1) % CHAR_COLUMNS
  if anim.position > 0 then
    return
  end
  if anim.char >= #(anim.text) then
    return sendAnimationCompleteEvent()
  end
  anim.char = anim.char + 1
end

--- Printed text: the next character, and a space after the last
local function updatePrintText()
  local char = anim.text:byte(anim.char + 1) or SPACE
  image.print(display.image, char)
  if anim.char > #(anim.text) then
    return sendAnimationCompleteEvent()
  end
  anim.char = anim.char + 1
end

--- A scrolling image: one stride on, over until it has gone by
local function updateScrollImage()
  image.clear(display.image)
  local written = image.paste(
    display.image,
    anim.image,
    anim.position,
    0
  )
  if anim.stride == 0 or (written == 0 and anim.rendered) then
    return sendAnimationCompleteEvent()
  end
  anim.position = anim.position + anim.stride
  anim.rendered = true
end

--- @return boolean over the animated image has gone by
local function animationGoneBy()
  local last = -anim.image.width + display.WIDTH + anim.stride
  return anim.position <= last and anim.rendered
end

--- The animation is over, the display cleared when asked to
local function animationOver()
  if anim.clear then
    image.clear(display.image)
  end
  sendAnimationCompleteEvent()
end

--- An animated image: its next frame
local function updateAnimateImage()
  if animationGoneBy() then
    return animationOver()
  end
  if anim.position > 0 then
    image.shiftLeft(display.image, -anim.stride)
  end
  image.paste(display.image, anim.image, anim.position, 0)
  if anim.stride == 0 then
    sendAnimationCompleteEvent()
  end
  anim.rendered = true
  anim.position = anim.position + anim.stride
end

-- What a step does, by the animation running
local UPDATE = {
  scroll_text = updateScrollText,
  print_text = updatePrintText,
  scroll_image = updateScrollImage,
  animate_image = updateAnimateImage,
  print_character = sendAnimationCompleteEvent
}

--- One tick of the animation: a step once its delay is up
local function animationUpdate()
  if not display.busy() then
    return
  end
  anim.tick = anim.tick + TICK
  if anim.tick >= anim.delay then
    anim.tick = 0
    UPDATE[anim.mode]()
  end
end

--- The ticks that are due, at the board's time
function display.update()
  while next_tick <= events.now() do
    animationUpdate()
    next_tick = next_tick + TICK
  end
end

--- An animation begins
--- @param mode string a key of UPDATE
--- @param delay integer ms between its steps
local function start(mode, delay)
  anim.mode = mode
  anim.delay = delay
  anim.tick = 0
end

--- One character, at once, as printing a single character is
--- @return boolean ok false when busy
local function printCharAsync(char)
  if display.busy() then
    return false
  end
  image.print(display.image, char)
  return true
end

--- @param delay integer
--- @return boolean refused an animation cannot start: its delay
--- is 0 or below, or one runs already
local function refused(delay)
  return delay <= 0 or display.busy()
end

--- Text, a character every delay ms; a single character at once
--- @return boolean ok false when busy, or delay is 0 or below
function display.printAsync(text, delay)
  if #text == 1 then
    return printCharAsync(text:byte())
  end
  if refused(delay) then
    return false
  end
  anim.text = text
  anim.char = 0
  start("print_text", delay)
  return true
end

--- An image, at once, its top left at x, y; shown for delay ms
--- when delay is above 0
--- @return boolean ok false when busy, or delay is below 0
function display.printImageAsync(img, x, y, alpha, delay)
  if delay < 0 or display.busy() then
    return false
  end
  image.paste(display.image, img, x, y, alpha ~= 0)
  if delay > 0 then
    start("print_character", delay)
  end
  return true
end

--- Text scrolling by, a column every delay ms
--- @return boolean ok false when busy, or delay is 0 or below
function display.scrollAsync(text, delay)
  if refused(delay) then
    return false
  end
  anim.text = text
  anim.char = 0
  anim.position = 0
  start("scroll_text", delay)
  return true
end

--- An image begins to move: from position, stride columns a
--- step, a step every delay ms; all at once when stride is 0,
--- as in CODAL
--- @param mode string a key of UPDATE
--- @param img table
--- @param position integer
--- @param stride integer
--- @param delay integer
local function startMoving(mode, img, position, stride, delay)
  anim.image = img
  anim.position = position
  anim.stride = stride
  anim.rendered = false
  if stride == 0 then
    delay = 0
  end
  start(mode, delay)
end

--- An image scrolling by, stride columns every delay ms: from
--- the right when stride is below 0, from the left otherwise
--- @return boolean ok false when busy, or delay is 0 or below
function display.scrollImageAsync(img, delay, stride)
  if refused(delay) then
    return false
  end
  local position = -img.width
  if stride < 0 then
    position = display.WIDTH
  end
  startMoving("scroll_image", img, position, stride, delay)
  return true
end

--- An image animated: its frames side by side, stride columns
--- apart, a frame every delay ms, cleared after the last when
--- clear, CODAL's autoClear, is not 0. As in CODAL, the first
--- frame comes at the next tick.
--- @return boolean ok false when busy, or delay is 0 or below
function display.animateAsync(img, delay, stride, from, clear)
  if refused(delay) then
    return false
  end
  stride = -stride
  if from == display.ANIMATE_DEFAULT_POS then
    from = display.WIDTH + stride
  end
  anim.clear = clear ~= 0
  startMoving("animate_image", img, from, stride, delay)
  anim.tick = delay - 1
  return true
end

--- The call waits until no animation runs
local function waitForFreeDisplay()
  events.waitWhile(display.busy)
end

--- A blocking call: waiting for the display, then the async
--- one, then waiting for its animation
--- @param async function
--- @return boolean ok
local function waited(async, ...)
  waitForFreeDisplay()
  async(...)
  waitForFreeDisplay()
  return true
end

--- print: text, waiting until it has been shown
--- @return boolean ok
function display.print(text, delay)
  if delay <= 0 then
    return false
  end
  if #text == 1 then
    waitForFreeDisplay()
    return printCharAsync(text:byte())
  end
  return waited(display.printAsync, text, delay)
end

--- print for an image: waiting delay ms when delay is above 0
--- @return boolean ok
function display.printImage(img, x, y, alpha, delay)
  if delay < 0 then
    return false
  end
  return waited(
    display.printImageAsync,
    img,
    x,
    y,
    alpha,
    delay
  )
end

--- scroll: text, waiting until it has gone by
--- @return boolean ok
function display.scroll(text, delay)
  if delay <= 0 then
    return false
  end
  return waited(display.scrollAsync, text, delay)
end

--- scroll for an image: waiting until it has gone by
--- @return boolean ok
function display.scrollImage(img, delay, stride)
  if delay <= 0 then
    return false
  end
  return waited(display.scrollImageAsync, img, delay, stride)
end

--- animate: waiting until the last frame
--- @return boolean ok
function display.animate(img, delay, stride, from, clear)
  if delay <= 0 then
    return false
  end
  return waited(
    display.animateAsync,
    img,
    delay,
    stride,
    from,
    clear
  )
end

--- The animation stops, telling so if one ran; the display is
--- cleared
function display.stopAnimation()
  if display.busy() then
    sendAnimationCompleteEvent()
  end
  image.clear(display.image)
end

--- @param b integer 0 to BRIGHTEST
--- @return boolean ok false when out of range
function display.setBrightness(b)
  if b < 0 or b > BRIGHTEST then
    return false
  end
  display.brightness = b
  return true
end

--- The display drives the matrix again: it takes the matrix's
--- pins (NRF52LEDMatrix::enable)
function display.enable()
  if not display.enabled then
    pins.takeMatrixPins()
    display.enabled = true
  end
end

--- The display stops: it lets the matrix's pins go
--- (NRF52LEDMatrix::disable)
function display.disable()
  if display.enabled then
    pins.freeMatrixPins()
    display.enabled = false
  end
end

--- Asleep, the display is off; awake again, it is on when it
--- was on before it slept
--- @param sleep boolean
function display.setSleep(sleep)
  if sleep then
    was_enabled = display.enabled
    display.disable()
  elseif was_enabled then
    display.enable()
  end
end

-- Where each LED reads the image, by the rotation: 0, 90, 180
-- and 270 degrees. x, y are the LED's place, from the top left
-- of the front; the result is the place in the image.
local ROTATE = {
  [0] = function(x, y)
    return x, y
  end,
  [1] = function(x, y)
    return (display.WIDTH - 1) - y, x
  end,
  [2] = function(x, y)
    return (display.WIDTH - 1) - x, (display.HEIGHT - 1) - y
  end,
  [3] = function(x, y)
    return y, (display.HEIGHT - 1) - x
  end
}

--- How bright an LED is: its pixel, fully lit in black and
--- white, scaled by the brightness; dark when disabled
--- @return number 0 to 255
local function ledValue(x, y)
  if not display.enabled then
    return 0
  end
  local value = image.getPixel(
    display.image,
    ROTATE[display.rotation](x, y)
  )
  if BLACK_AND_WHITE[display.mode] and value > 0 then
    value = image.LIT
  end
  return value * display.brightness / BRIGHTEST
end

--- The LEDs as the display shows them now
--- @param leds table by row and column, from 1
function display.render(leds)
  for row, values in ipairs(leds) do
    for col in ipairs(values) do
      values[col] = ledValue(col - 1, row - 1)
    end
  end
end

return display
