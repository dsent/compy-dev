-- The bytes that left the simulated board through its USB
-- serial port, as a hex dump under the board: rows of 16
-- bytes, each byte as two hex digits, then each as a
-- character. A byte from 32 to 126 is itself, any other a
-- square, U+25A1: Compy's fonts do not have the control
-- characters' pictures, U+2400 on, yet. Odd and even columns
-- have colours of their own, the same in both halves.

local serial = require("sim_serial")

local dump = { }

-- How many rows are shown, here and as lines (sim_lines.lua),
-- and how many bytes a row has
dump.ROWS = 3
local PER_ROW = 16
-- How many characters a byte takes in hex: two digits, a space
local HEX_WIDTH = 3
-- The columns' colours: the even ones', then the odd ones'
local COLORS = {
  Color[Color.black],
  Color[Color.blue]
}
-- The first and the last character shown as itself
local SPACE = 32
local TILDE = 126
-- What any other byte shows as: a square, U+25A1, in UTF-8
local SQUARE = string.char(226, 150, 161)
-- Each byte in hex
local HEX = { }
-- Each byte as a character, in UTF-8: here and as lines
dump.GLYPH = { }

for byte = 0, 255 do
  HEX[byte] = ("%02X"):format(byte)
  dump.GLYPH[byte] = SQUARE
end
for byte = SPACE, TILDE do
  dump.GLYPH[byte] = string.char(byte)
end

--- One row of the dump: its bytes that have left
--- @param row integer the row's number, counted from the first
--- byte that ever left
--- @param x number
--- @param y number
--- @param width number a character's
local function drawRow(row, x, y, width)
  local first = row * PER_ROW
  for n = first, math.min(first + PER_ROW, serial.count) - 1 do
    local col = n - first
    local byte = serial.left[n % serial.HISTORY]
    local char_x = x + (PER_ROW * HEX_WIDTH + col) * width
    gfx.setColor(COLORS[col % 2 + 1])
    gfx.print(HEX[byte], x + col * HEX_WIDTH * width, y)
    gfx.print(dump.GLYPH[byte], char_x, y)
  end
end

--- Which rows show: ROWS of them, scrolled back from the last
--- by back, but no further than the first
--- @param count integer how many rows there are
--- @param back integer
--- @return integer first the first shown, counted from 0
--- @return integer back how far back they are scrolled
function dump.window(count, back)
  local most = math.max(0, count - dump.ROWS)
  back = math.min(back, most)
  return most - back, back
end

--- The rows of the dump the window shows, the first at x, y
--- @param x number
--- @param y number
--- @param back integer how far back from the last, in rows
--- @return integer back how far back they are
function dump.draw(x, y, back)
  local font = gfx.getFont()
  local width = font:getWidth("0")
  local oldest = math.ceil(serial.oldest() / PER_ROW)
  local rows = math.ceil(serial.count / PER_ROW) - oldest
  local first, shown = dump.window(rows, back)
  for row = first, math.min(first + dump.ROWS, rows) - 1 do
    local row_y = y + (row - first) * font:getHeight()
    drawRow(oldest + row, x, row_y, width)
  end
  return shown
end

return dump
