-- Images as the board keeps them (codal-core's
-- source/types/Image.cpp): a width, a height, and a pixel for
-- each place, row by row, as bright as 0 to 255. A script gives
-- and gets images as tables, { width, height, data }, as the
-- board's Lua does (source/codal-lua.cpp in microbit-lua).

local args = require("sim_args")
local font = require("sim_font")

local image = { }

-- The biggest image a script may give, in pixels, and what
-- is said of a bigger one, and of data that is not an image's
local PIXELS_MAX = 4096
local TOO_BIG = "an image has at most 4096 pixels, width" ..
    " times height"
local BAD_DATA = "an image's data is a string, or a list of" ..
    " numbers, one for each pixel"
-- A pixel fully lit
image.LIT = 255
-- A character of the font: its size, and the codes it has
image.GLYPH_SIZE = 5
local FIRST_CHAR = (" "):byte()
local LAST_CHAR = ("~"):byte()
-- A lit pixel in the font's pictures
local LIT_MARK = ("#"):byte()

--- A dark image; an empty one when a size is below 0, as in
--- CODAL
--- @param width integer
--- @param height integer
--- @return table
function image.new(width, height)
  if width < 0 or height < 0 then
    width, height = 0, 0
  end
  local pixels = { }
  for i = 1, width * height do
    pixels[i] = 0
  end
  return {
    width = width,
    height = height,
    pixels = pixels
  }
end

--- A value as lua_tointeger reads it: a number, or a string
--- that reads as one, cut to a whole number; 0 otherwise
--- @param value any
--- @return integer
local function toInteger(value)
  local whole = math.modf(tonumber(value) or 0)
  return whole
end

-- An image's pixels from a script's data, by the data's type:
-- a string, a byte a pixel, or a list of numbers, one a pixel.
-- Pixels the data does not reach stay dark.
local FILL = {
  string = function(img, data)
    for i in ipairs(img.pixels) do
      img.pixels[i] = data:byte(i) or 0
    end
  end,
  table = function(img, data)
    for i in ipairs(img.pixels) do
      -- cut to a byte, as the board's C cast cuts it
      img.pixels[i] = toInteger(rawget(data, i)) % 256
    end
  end
}

--- An image's size, from a script's table, checked as
--- luaL_checkimage checks it
--- @param t any the script's argument
--- @param n integer which argument it is
--- @param fname string the function's name
--- @return integer width
--- @return integer height
local function sizeOf(t, n, fname)
  args.typed(t, "table", n, fname)
  local width = toInteger(t.width)
  local height = toInteger(t.height)
  args.check(width * height <= PIXELS_MAX, n, fname, TOO_BIG)
  return width, height
end

--- An image a script gave, checked as luaL_checkimage checks it
--- @param t any the script's argument
--- @param n integer which argument it is
--- @param fname string the function's name
--- @return table
function image.fromScript(t, n, fname)
  local width, height = sizeOf(t, n, fname)
  local fill = FILL[type(t.data)]
  args.check(fill, n, fname, BAD_DATA)
  local img = image.new(width, height)
  fill(img, t.data)
  return img
end

--- An image as a script gets it, its data a byte a pixel
--- @param img table
--- @return table
function image.toScript(img)
  return {
    width = img.width,
    height = img.height,
    data = string.char(unpack(img.pixels))
  }
end

--- @param img table
--- @param x integer from 0, left
--- @param y integer from 0, top
--- @return boolean inside
local function inside(img, x, y)
  return 0 <= x and x < img.width and 0 <= y and y < img.height
end

--- @param img table
--- @param x integer
--- @param y integer
--- @param value integer 0 to 255
--- @return boolean ok false when outside the image
function image.setPixel(img, x, y, value)
  if not inside(img, x, y) then
    return false
  end
  img.pixels[y * img.width + x + 1] = value
  return true
end

--- @param img table
--- @param x integer
--- @param y integer
--- @return integer? value none when outside the image
function image.getPixel(img, x, y)
  if inside(img, x, y) then
    return img.pixels[y * img.width + x + 1]
  end
end

--- Every pixel dark
--- @param img table
function image.clear(img)
  for i in ipairs(img.pixels) do
    img.pixels[i] = 0
  end
end

--- One pixel pasted: with alpha, a dark one is not
--- @return boolean written
local function pastePixel(img, x, y, value, alpha)
  if alpha and value == 0 then
    return false
  end
  return image.setPixel(img, x, y, value)
end

--- Another image's pixels, its top left at x, y; with alpha,
--- only its lit pixels
--- @param img table
--- @param other table
--- @param x integer
--- @param y integer
--- @param alpha boolean? only lit pixels, when true
--- @return integer written how many pixels were written
function image.paste(img, other, x, y, alpha)
  local written = 0
  for oy = 0, other.height - 1 do
    for ox = 0, other.width - 1 do
      local value = image.getPixel(other, ox, oy)
      if pastePixel(img, x + ox, y + oy, value, alpha) then
        written = written + 1
      end
    end
  end
  return written
end

--- @param char integer a character's code
--- @return boolean in the font
function image.inFont(char)
  return FIRST_CHAR <= char and char <= LAST_CHAR
end

--- A pixel of a character: lit or dark
--- @param char integer a character's code, in the font
--- @param col integer 0 to 4, left first
--- @param row integer 0 to 4, top first
--- @return integer value
function image.glyphPixel(char, col, row)
  local place = row * (image.GLYPH_SIZE + 1) + col + 1
  if font[char]:byte(place) == LIT_MARK then
    return image.LIT
  end
  return 0
end

--- A character of the font, at the top left: its pixels lit
--- or dark, the rest as they were (Image::print). A code not in
--- the font changes nothing.
--- @param img table
--- @param char integer a character's code
function image.print(img, char)
  if not image.inFont(char) then
    return
  end
  for row = 0, image.GLYPH_SIZE - 1 do
    for col = 0, image.GLYPH_SIZE - 1 do
      local value = image.glyphPixel(char, col, row)
      image.setPixel(img, col, row, value)
    end
  end
end

--- The pixels n places to the left, dark ones coming in on the
--- right; n of 0 or below changes nothing
--- @param img table
--- @param n integer
function image.shiftLeft(img, n)
  if n <= 0 then
    return
  end
  for y = 0, img.height - 1 do
    for x = 0, img.width - 1 do
      local right = image.getPixel(img, x + n, y) or 0
      image.setPixel(img, x, y, right)
    end
  end
end

return image
