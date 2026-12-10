local h = love.harmony.utils or error()
local P = require('harmony.probe')
local D = require('harmony.drive')

--- One text field, the same everywhere (the ruling of November
--- 14, 2026): the file editor's, the console's and a running
--- program's field take the same field keys and the same word
--- deletions, a click places the text cursor, Shift with a
--- movement key selects and typing replaces the selection (the
--- ruling of November 17, 2026), and a chord nothing binds does
--- nothing, Ctrl+Enter first.

local PROJECT = 'h-fields'
--- a program that shows a field and counts its submissions
local PROMPT = [[
submitted = 0
compy.input.show{
  prompt = 'say:',
  on_text_entered = function() submitted = submitted + 1 end,
}
]]

--- @param which string
--- @return string
local function col_of(which)
  local l, c = P.field_cursor(which)
  return l .. ':' .. c
end

--- The field keys, in field `which`, starting empty
--- @param wait function
--- @param which 'editor'|'console'|'program'
local function field_keys(wait, which)
  local function text() return P.text(which) end
  D.type(wait, 'one two')
  D.key(wait, 'C-backspace')
  D.eq(text(), 'one ', 'Ctrl+Backspace deletes a word in ' .. which)
  D.type(wait, 'three')
  D.key(wait, 'S-return')
  D.type(wait, 'four')
  D.eq(text(), 'one three\nfour', 'the draft in ' .. which)
  D.key(wait, 'A-S-up')
  D.eq(text(), 'four\none three', 'Alt+Shift+Up moves the line in '
    .. which)
  D.key(wait, 'A-S-down')
  D.eq(text(), 'one three\nfour', 'Alt+Shift+Down moves it back in '
    .. which)
  D.key(wait, 'home')
  D.eq(col_of(which), '2:1', 'Home in ' .. which)
  D.key(wait, 'end')
  D.eq(col_of(which), '2:5', 'End in ' .. which)
  D.key(wait, 'C-home')
  D.press(wait, 'right', 3)
  D.key(wait, 'C-k')
  D.eq(text(), 'one\nfour', 'Ctrl+K deletes to the line end in '
    .. which)
  D.key(wait, 'C-z')
  D.eq(text(), 'one three\nfour', 'Ctrl+Z undoes it in ' .. which)
  D.key(wait, 'C-y')
  D.eq(text(), 'one\nfour', 'Ctrl+Y redoes it in ' .. which)
end

--- The word deletions, in field `which`, starting empty:
--- Ctrl+Backspace and Ctrl+W remove exactly
--- what Ctrl+Left moves over (IS3.8, the ruling on word
--- deletion), the non-word characters before the cursor, then
--- the word; at the start of a line, the line break and the
--- word before it (the ruling of November 14, late).
--- `clear` empties the field again.
--- @param wait function
--- @param which 'editor'|'console'|'program'
--- @param clear function
local function word_keys(wait, which, clear)
  local cases = {
    { 'q = 9', 'q = ' },
    { 'f(x)', 'f(' },
    { 'a.b', 'a.' },
  }
  for _, k in ipairs({ 'C-backspace', 'C-w' }) do
    for _, c in ipairs(cases) do
      D.type(wait, c[1])
      D.key(wait, k)
      D.eq(P.text(which), c[2], k .. ' after ' .. c[1] .. ' in ' .. which)
      clear()
    end
    D.type(wait, 'ab')
    D.key(wait, 'S-return')
    D.type(wait, 'cd')
    D.key(wait, 'home')
    D.key(wait, k)
    -- what Ctrl+Left moves over: the break and the word
    -- before it (the ruling of November 14, late)
    D.eq(P.text(which), 'cd', k .. ' at a line\'s start in ' .. which)
    clear()
  end
end

--- Chords nothing binds in a field: the draft and the cursor
--- stay
--- @param wait function
--- @param which 'editor'|'console'|'program'
--- @param chords string[]
local function unbound(wait, which, chords)
  local text, at = P.text(which), col_of(which)
  for _, k in ipairs(chords) do
    D.key(wait, k)
    D.eq(P.text(which), text, k .. ' changes the draft in ' .. which)
    D.eq(col_of(which), at, k .. ' moves the cursor in ' .. which)
  end
end

--- a click on column 3 of the field's last row places the
--- cursor before its third character
--- @param wait function
--- @param which 'editor'|'console'|'program'
local function click(wait, which)
  local v = P.cc().cfg.view
  D.type(wait, 'abcdef')
  D.click(wait, 2 * v.fw + 4, v.h - v.fh / 2)
  D.eq(col_of(which), '1:3', 'a click places the cursor in ' .. which)
end

local FIELD_CHORDS = { 'C-return', 'C-kpenter',
  'C-e', 'C-S-up', 'A-left', 'A-home',
  -- removed on November 14, late
  'C-d', 'S-delete' }

scenario('editor', function(wait)
  local f = 'fields.lua'
  local text = 'a = 1\nb = 2\n'
  wait(.1)
  D.open(wait, PROJECT, f, { [f] = text })
  field_keys(wait, 'editor')
  D.key(wait, 'escape')
  word_keys(wait, 'editor', function() D.key(wait, 'escape') end)
  -- browsing: chords nothing binds change nothing at all
  for _, k in ipairs({ 'C-return', 'C-e', 'S-up', 'A-left',
    'A-pageup', 'A-end', 'C-S-s', 'S-f2' }) do
    D.key(wait, k)
    D.in_state('editor')
    D.eq(P.state(), 'browsing', k .. ' while browsing')
    D.eq(P.position(), 1, k .. ' keeps the position')
  end
  D.type(wait, 'c = 3')
  D.key(wait, 'left')
  unbound(wait, 'editor', FIELD_CHORDS)
  -- Shift+Left selects the space before the 3, drawn over it,
  -- and typing replaces it
  D.key(wait, 'S-left')
  D.shot(wait, 'selected')
  D.type(wait, '0')
  D.eq(P.draft(), 'c =03', 'typing replaced the selection')
  -- a double click selects the word under it, and Shift+click
  -- from the cursor to the click; typing replaces each
  local v = P.cc().cfg.view
  local y = v.h - v.fh / 2
  D.click(wait, 4, y)
  D.click(wait, 4, y, 2)
  D.shot(wait, 'word-selected')
  D.type(wait, 'x')
  D.eq(P.draft(), 'x =03', 'a double click selected the word')
  h.hold('lshift')
  wait(.02)
  D.click(wait, 4 * v.fw + 4, y)
  h.let_go('lshift')
  wait(.02)
  D.shot(wait, 'shift-clicked')
  D.type(wait, 'y')
  D.eq(P.draft(), 'xy3', 'a Shift+click selected to the click')
  D.key(wait, 'escape')
  click(wait, 'editor')
  D.shot(wait, 'clicked')
  -- a click on the document view browses nothing
  D.key(wait, 'escape')
  D.key(wait, 'down')
  D.click(wait, 40, 10)
  D.eq(P.position(), 2, 'a click on a block does not browse')
  D.eq(P.state(), 'browsing', 'a click on a block opens nothing')
  D.eq(P.stored(PROJECT, f), text, 'nothing was written')
  D.leave(wait)
  hm_done()
end)

scenario('console', function(wait)
  wait(.1)
  D.key(wait, 'escape')
  field_keys(wait, 'console')
  D.key(wait, 'escape')
  word_keys(wait, 'console', function() D.key(wait, 'escape') end)
  local out = P.console_text()
  D.type(wait, 'print("chord")')
  D.key(wait, 'left')
  unbound(wait, 'console', FIELD_CHORDS)
  unbound(wait, 'console', { 'C-up', 'C-down', 'S-insert',
    'C-insert', 'A-up' })
  D.eq(P.console_text(), out, 'no chord ran the line')
  D.key(wait, 'escape')
  click(wait, 'console')
  D.shot(wait, 'clicked')
  D.key(wait, 'escape')
  hm_done()
end)

scenario('program', function(wait)
  wait(.1)
  D.enter(wait, string.format('project(%q)', PROJECT))
  P.put(PROJECT, 'main.lua', PROMPT)
  D.enter(wait, 'run_project()')
  wait(.2)
  assert(P.field('program'), 'the program shows no field')
  local env = P.cc():get_project_env()
  field_keys(wait, 'program')
  D.key(wait, 'C-home')
  D.key(wait, 'C-k')
  D.key(wait, 'delete')
  D.key(wait, 'C-k')
  D.eq(P.text('program'), '', 'the field emptied')
  -- Escape does not empty a program's field: its draft goes
  -- with Ctrl+Home, Ctrl+K, Delete and Ctrl+K
  word_keys(wait, 'program', function()
    D.key(wait, 'C-home')
    D.key(wait, 'C-k')
    D.key(wait, 'delete')
    D.key(wait, 'C-k')
  end)
  D.eq(P.text('program'), '', 'the field emptied again')
  D.type(wait, 'hello')
  D.key(wait, 'left')
  unbound(wait, 'program', FIELD_CHORDS)
  unbound(wait, 'program', { 'A-up', 'C-insert', 'S-insert' })
  D.eq(env.submitted, 0, 'no chord submitted the field')
  D.key(wait, 'return')
  D.eq(env.submitted, 1, 'Enter submits it')
  click(wait, 'program')
  D.shot(wait, 'clicked')
  D.key(wait, 'C-q')
  D.in_state('ready')
  hm_done()
end)

scenario('insertion-row', function(wait)
  local f = 'wrap.txt'
  local line64 = ('0123456789'):rep(6) .. 'abcd'
  local line128 = ('0123456789'):rep(12) .. 'abcdefgh'
  local v = P.cc().cfg.view
  local t = v.colors
  local right = v.drawableChars * v.fw
  local mark = t.editor.wrap_mark.color
  local function px(img, x, y)
    local r, g, b = img:getPixel(x, y)
    return { r, g, b }
  end
  wait(.1)
  D.open(wait, PROJECT, f, { [f] = 'hello\n' })

  -- 64-char line with cursor on a second line: line 1 keeps its insertion row
  -- and both the full row and the insertion row carry continuation wrap marks
  D.type(wait, line64)
  D.key(wait, 'S-return')
  D.type(wait, 'second line')
  D.eq(P.field('editor').model.visible:get_content_length(), 3,
    '64-char line keeps insertion row while cursor is on line 2')
  D.eq(col_of('editor'), '2:12', 'cursor on second line')
  local img = P.capture(wait)
  local _, bottom = P.band(img, t.statusline.editor.bg)
  local first = bottom + 1
  assert(P.near(px(img, right - 1, first), mark),
    '64-char row carries top-right continuation mark')
  assert(P.near(px(img, 0, first + 2 * v.fh - 1), mark),
    'insertion row carries bottom-left continuation mark')
  D.shot(wait, '64-cursor-other-line')

  -- Same 64-char line with cursor at its end (on the insertion row)
  D.key(wait, 'up')
  D.eq(col_of('editor'), '1:65', 'Up reaches line 1 insertion row')
  D.shot(wait, '64-cursor-at-end')

  -- 128-char line after End from row 1: lands at 129 on row 2
  D.key(wait, 'escape')
  D.type(wait, line128)
  D.key(wait, 'C-home')
  D.key(wait, 'down')
  D.eq(col_of('editor'), '1:65', 'Down reaches row 1 of 128-char line')
  D.key(wait, 'end')
  D.eq(col_of('editor'), '1:129', 'End from row 1 lands at 129 on row 2')
  D.eq(P.field('editor').model.visible:get_content_length(), 3,
    '128-char line takes three rows')
  img = P.capture(wait)
  _, bottom = P.band(img, t.statusline.editor.bg)
  first = bottom + 1
  assert(P.near(px(img, right - 1, first), mark),
    '128-char row 1 carries top-right mark')
  assert(P.near(px(img, right - 1, first + v.fh), mark),
    '128-char row 2 carries top-right mark into insertion row')
  D.shot(wait, '128-after-end-row-1')

  D.leave(wait)
  hm_done()
end)
