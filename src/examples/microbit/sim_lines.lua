-- The bytes that left the simulated board through its USB
-- serial port, as lines of text under the board, as a terminal
-- shows them: a line ends at LF and goes on in the next row
-- when longer than the screen is wide. CR shows nothing, any
-- other byte shows as in the dump (sim_hexdump.lua).

local serial = require("sim_serial")
local dump = require("sim_hexdump")

local lines = { }

-- The byte that ends a line, and the one that shows nothing
local LF = 10
local CR = 13
-- The text's colour
local COLOR = Color[Color.black]

--- A character at the end of the last row, or of a new one when
--- the last is full
--- @param rows string[][]
--- @param char string
--- @param columns integer how many characters a row has
local function add(rows, char, columns)
  if #(rows[#rows]) == columns then
    table.insert(rows, { })
  end
  table.insert(rows[#rows], char)
end

--- The bytes kept, as rows of characters
--- @param columns integer how many characters a row has
--- @return string[][]
local function rowsOf(columns)
  local rows = { { } }
  for n = serial.oldest(), serial.count - 1 do
    local byte = serial.left[n % serial.HISTORY]
    if byte == LF then
      table.insert(rows, { })
    elseif byte ~= CR then
      add(rows, dump.GLYPH[byte], columns)
    end
  end
  return rows
end

--- The rows dump.window shows, the first at x, y
--- @param x number
--- @param y number
--- @param back integer how far back from the last, in rows
--- @return integer back how far back they are
function lines.draw(x, y, back)
  local font = gfx.getFont()
  local width = font:getWidth("0")
  local rows = rowsOf(math.floor(gfx.getWidth() / width))
  local first, shown = dump.window(#rows, back)
  gfx.setColor(COLOR)
  for row = first, math.min(first + dump.ROWS, #rows) - 1 do
    local row_y = y + (row - first) * font:getHeight()
    gfx.print(table.concat(rows[row + 1]), x, row_y)
  end
  return shown
end

return lines
