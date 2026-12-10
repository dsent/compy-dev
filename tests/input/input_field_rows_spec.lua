-- The rows a program's field shows (doc/input_api.md, "The
-- rows the field shows"; the maintainer's ruling of November
-- 19, 2026: a program builds a field like the editor's, of 1
-- to 14 rows, its text longer than it and scrolled, with the
-- editor's continuation cue). A new spec file because
-- `max_rows` is a key of the compy.input contract, the seam
-- every program's typing goes through, and the field it
-- shapes is the one the editor and the console share: a
-- mistake here breaks every field. The keys and the mouse in
-- a field of one and of three rows are also run by
-- input_one_field_spec and input_selection_spec, which take
-- those fields as owners of their own.

local F = require("tests.helpers.input_fixture")
local K = require("tests.helpers.editor_keys")
local C = require("tests.helpers.screen_cues")
local Layout = require("view.layout")

local function cfg()
  return K.cc.view.cfg.view
end

--- A program run and its field shown with `opts`; returns
--- the project's compy.input and the field, which has the
--- view a run gives it.
--- @param opts table?
local function program(opts)
  F.activate_project()
  local input = F.compy_input()
  input.show(opts or { })
  local w = love.state.user_input_controller
  w:init_view(UserInputView(cfg(), w))
  return input, w
end

--- `n` lines: "line 1" to "line n"
local function lines(n)
  local out = { }
  for i = 1, n do out[i] = "line " .. i end
  return out
end

--- The rows the field takes under its status line.
local function rows(w)
  return w.view:get_rows(w:get_input())
end

--- The draft's wrapped rows the field shows, first and last.
local function shown(w)
  local r = w.model.visible:get_range()
  return { r.start, r.fin }
end

--- The draw of the screen with the field `w` drawn over it,
--- as love.draw draws a program's field.
local function screen(w)
  return K.screen(function()
    w:update_view()
    w.view:draw()
  end)
end

--- The row of the field the cursor is drawn on, 1 the first:
--- its block, or beside a selection its bar; nil when none
--- is drawn.
local function cursor_row(s)
  local c = cfg()
  local colour = c.colors.input.cursor
  local top = Layout(c).status_h
  local row
  for _, e in ipairs(s.field_log) do
    local own = e.colour and C.is(e.colour, colour, 1)
    local shape = e.w == c.fw or e.w == 4
    if e.fill and own and shape and e.h == c.fh then
      row = (e.y - top) / c.fh + 1
    end
  end
  return row
end

--- The cursor is drawn on a row the field shows.
local function cursor_in_view(w, what)
  local s = screen(w)
  local r = cursor_row(s)
  assert.is_number(r, "no cursor drawn: " .. what)
  assert.is_true(1 <= r and r <= rows(w),
    "the cursor drawn off the field's rows: " .. what)
end

--- The field shows rows of its draft, as many as it takes,
--- the cursor's among them.
local function whole(w, what)
  local r = shown(w)
  assert.is_true(r[1] <= r[2], "an empty window: " .. what)
  assert.same(rows(w), r[2] - r[1] + 1, what)
  cursor_in_view(w, what)
end

--- The cues' glyphs drawn in the field, and where.
local function marks(s)
  local out = { }
  for _, e in ipairs(s.field_log) do
    if e.text == "^" or e.text == "v" then
      out[#out + 1] = { e.text, e.x, e.y }
    end
  end
  return out
end

--- The fade's bands drawn in the field.
local function bands(s)
  local n = 0
  for _, e in ipairs(s.field_log) do
    local a = e.colour and e.colour[4] or 1
    if e.fill and a < 1 and e.h < cfg().fh / 4 then
      n = n + 1
    end
  end
  return n
end

describe("the rows a program's field shows #input", function()
  setup(K.setup)
  teardown(K.teardown)
  after_each(K.cleanup)
  before_each(function() K.reset() end)

  it("submits exactly what was typed at a wrap boundary", function()
    local line = string.rep("a", cfg().drawableChars)
    for _, hard_break in ipairs({false, true}) do
      local result
      local _, w = program({on_text_entered = function(text) result = text end})
      K.type(line)
      assert.same({line}, w:get_text())
      assert.same(2, cursor_row(screen(w)))
      if hard_break then
        K.keys("lshift", "return")
        assert.same(3, cursor_row(screen(w)))
      end
      K.keys("return")
      assert.same(hard_break and line .. "\n" or line, result)
    end
  end)

  it("keeps a clicked edge still while the button jitters", function()
    local _, w = program({max_rows = 3, text = lines(5)})
    K.keys("lctrl", "home")
    local v = cfg()
    local x = v.fw * 15
    local y = love.graphics.getHeight() - Layout(v).bottom - .5 * v.fh
    F.set_mouse_down(true)
    F.session.mousepressed(x, y, 1, false, 1)
    assert.same({2, 4}, shown(w))
    F.session.mousemoved(x + 1, y, 1, 0, false)
    F.session.mousemoved(x + 2, y, 1, 0, false)
    F.set_mouse_down(false)
    F.session.mousereleased(x + 2, y, 1, false, 1)
    assert.same({3, 7}, {w:get_cursor_pos()})
    assert.is_false(w.model:has_selection())
    assert.same({2, 4}, shown(w))
  end)

  it("extends a deliberate drag into the newly visible row", function()
    local _, w = program({max_rows = 3, text = lines(5)})
    K.keys("lctrl", "home")
    local v = cfg()
    local bottom = love.graphics.getHeight() - Layout(v).bottom - .5 * v.fh
    F.set_mouse_down(true)
    F.session.mousepressed(0, bottom - 2 * v.fh, 1, false, 1)
    F.session.mousemoved(v.fw * 15, bottom, v.fw * 15, 2 * v.fh, false)
    assert.same({2, 4}, shown(w))
    F.session.mousemoved(v.fw * 2, bottom, -13 * v.fw, 0, false)
    F.set_mouse_down(false)
    F.session.mousereleased(v.fw * 2, bottom, 1, false, 1)
    assert.same({4, 3}, {w:get_cursor_pos()})
    assert.is_true(w.model:has_selection())
  end)

  it("keeps the clicked line when leaving a 64-column insertion row", function()
    local _, w = program({max_rows = 3,
      text = {string.rep("a", 64), "bravo", "charlie", "delta"}})
    K.keys("lctrl", "home")
    K.keys("end")
    local v = cfg()
    local y = love.graphics.getHeight() - Layout(v).bottom - .5 * v.fh
    F.set_mouse_down(true)
    F.session.mousepressed(v.fw, y, 1, false, 1)
    F.session.mousemoved(v.fw + 1, y, 1, 0, false)
    F.set_mouse_down(false)
    F.session.mousereleased(v.fw + 1, y, 1, false, 1)
    assert.same({2, 2}, {w:get_cursor_pos()})
    assert.is_false(w.model:has_selection())
  end)

  it("allows a short drag from the top row with a full line below", function()
    local _, w = program({max_rows = 4,
      text = {"abcdef", string.rep("a", 64), "three", "four", "five"}})
    K.keys("lctrl", "home")
    w:set_cursor_pos(2, 65)
    local v = cfg()
    local y = love.graphics.getHeight() - Layout(v).bottom - 3.5 * v.fh
    local x = v.fw * 1.5 - 1
    F.set_mouse_down(true)
    F.session.mousepressed(x, y, 1, false, 1)
    F.session.mousemoved(x + 2, y, 2, 0, false)
    F.set_mouse_down(false)
    F.session.mousereleased(x + 2, y, 1, false, 1)
    assert.same({1, 3}, {w:get_cursor_pos()})
    assert.is_true(w.model:has_selection())
  end)

  it("keeps joined text visible after deleting a line break", function()
    local long = string.rep("b", 65)
    local _, w = program({max_rows = 2, text = {"p", "a", long}})
    w:set_cursor_pos(2, 2)
    assert.same({2, 3}, shown(w))
    K.keys("delete")
    assert.same({"p", "a" .. long}, w:get_text())
    assert.same({2, 3}, shown(w))
  end)

  it("shows the row following the end of a multiline paste", function()
    local _, w = program({max_rows = 2, text = {string.rep("a", 129), "B"}})
    K.keys("lctrl", "home")
    F.session.type("x\ny")
    assert.same({2, 2}, {w:get_cursor_pos()})
    assert.same({2, 3}, shown(w))
  end)

  it("inserts a hard break below a full line's permanent insertion row", function()
    for height = 1, 3 do
      local line = string.rep("x", cfg().drawableChars)
      local _, w = program({max_rows = height, text = {"above", line, "below"}})
      w:set_cursor_pos(2, #line + 1)
      local before = shown(w)
      K.keys("lshift", "return")
      assert.same({"above", line, "", "below"}, w:get_text())
      assert.same({3, 1}, {w:get_cursor_pos()})
      assert.same({before[1] + 1, before[2] + 1}, shown(w))
      cursor_in_view(w, "Shift+Enter at height " .. height)
    end
  end)

  it("places the cursor at line end when clicking an insertion row", function()
    local width = cfg().drawableChars
    local v = cfg()
    local bottom = love.graphics.getHeight() - Layout(v).bottom
    local _, w = program({max_rows = 4,
      text = {string.rep("a", width), "after"}})
    -- rows: 1 = a*64, 2 = insertion row of line 1, 3 = "after"
    w:set_cursor_pos(2, 3)
    local y = bottom - 1.5 * v.fh
    F.session.mousepressed(v.fw * 10, y, 1, false, 1)
    F.session.mousereleased(v.fw * 10, y, 1, false, 1)
    K.frame()
    assert.same({1, width + 1}, {w:get_cursor_pos()})
    assert.same(2, cursor_row(screen(w)))
    assert.is_false(w.model:has_selection())
  end)

  it("shows the next row at height two, and the previous row at the end", function()
    local input, w = program({max_rows = 2, text = {"one", "", "three", "four"}})
    for _, origin in ipairs({1, 4}) do
      input.set_cursor(origin, 1)
      input.set_cursor(2, 1)
      assert.same({2, 3}, shown(w))
    end
    input.set_cursor(1, 1)
    input.set_cursor(4, 2)
    assert.same({3, 4}, shown(w))
  end)

  it("scrolls only as far as the active end and its neighbors need", function()
    local _, w = program({max_rows = 5, text = lines(9)})
    K.keys("lctrl", "home")
    K.keys("right")
    for row = 2, 6 do
      K.keys("lshift", "down")
      assert.same({row, 2}, {w:get_cursor_pos()})
      local first = math.max(1, row - 3)
      assert.same({first, first + 4}, shown(w))
    end
    for row = 5, 2, -1 do
      K.keys("lshift", "up")
      local first = math.min(3, row - 1)
      assert.same({first, first + 4}, shown(w))
    end
    assert.is_true(w.model:has_selection())
  end)

  it("counts wrapped rows even in the middle of a hard line", function()
    local width = cfg().drawableChars
    local input, w = program({max_rows = 3, text = string.rep("x", 5 * width)})
    input.set_cursor(1, 1)
    for _, col in ipairs({3, width, 1}) do
      input.set_cursor(1, 2 * width + col)
      assert.same({2, 4}, shown(w))
      assert.same(2, cursor_row(screen(w)))
    end
    K.keys("lctrl", "end")
    assert.same({4, 6}, shown(w))
    K.keys("left")
    assert.same({4, 6}, shown(w))
  end)

  describe("without max_rows", function()
    -- what the brief asked to establish: past 14 lines a
    -- program's field goes on taking text, shows 14 rows and
    -- scrolls; nothing is refused or lost
    it("takes a 20th line, shows 14 rows, the last 14, and "
        .. "marks the rows above", function()
      local _, w = program()
      K.type_lines(lines(20))
      assert.same(lines(20), w:get_text())
      assert.same({ 20, 8 }, { w:get_cursor_pos() })
      assert.same(14, rows(w))
      assert.same({ 7, 20 }, shown(w))
      local s = screen(w)
      local c = C.field_cues(s)
      assert.is_table(c.top)
      assert.is_nil(c.bottom)
      K.keys("lctrl", "home")
      assert.same({ 1, 14 }, shown(w))
      c = C.field_cues(screen(w))
      assert.is_nil(c.top)
      assert.is_table(c.bottom)
    end)

    it("is the console's 14 rows, where the editor's field "
        .. "takes 8", function()
      K.type_lines(lines(20))
      assert.same(14, K.cc.input.model.visible.size_max)
      K.reset({ ["notes.txt"] = "" })
      K.open("notes.txt")
      K.type_lines(lines(20))
      assert.same(20, #K.ed.input:get_text())
      assert.same(8, rows(K.ed.input))
    end)
  end)

  describe("max_rows", function()
    it("caps the field: it grows with its text up to the "
        .. "rows, then keeps its height and scrolls", function()
      local _, w = program({ max_rows = 3 })
      assert.same(1, rows(w))
      K.type_lines(lines(2))
      assert.same(2, rows(w))
      K.keys("lshift", "return")
      K.type("line 3")
      K.keys("lshift", "return")
      K.type("line 4")
      assert.same(3, rows(w))
      assert.same({ 2, 4 }, shown(w))
      assert.same(lines(4), w:get_text())
    end)

    it("keeps the cursor's row in view under every key that "
        .. "moves it over hidden lines", function()
      local keys = {
        { "up" }, { "up" }, { "up" }, { "lctrl", "home" },
        { "down" }, { "down" }, { "lctrl", "end" },
        { "pageup" }, { "pagedown" }, { "home" },
        { "left" }, { "right" }, { "lctrl", "left" },
        { "lalt", "lshift", "up" },
      }
      for _, n in ipairs({ 1, 3 }) do
        local _, w = program({ max_rows = n })
        K.type_lines(lines(8))
        for _, k in ipairs(keys) do
          K.keys(unpack(k))
          cursor_in_view(w, n .. " rows, " .. table.concat(k, "+"))
          assert.same(math.min(n, 8), rows(w))
        end
        K.reset()
      end
    end)

    it("edits a hidden line when the cursor reaches it: "
        .. "typing, Backspace across a line break, Ctrl+K",
      function()
        local _, w = program({ max_rows = 1,
          text = lines(4) })
        K.keys("lctrl", "home")
        K.keys("end")
        K.type("!")
        K.keys("down")
        K.keys("home")
        K.keys("backspace")
        assert.same({ "line 1!line 2", "line 3", "line 4" },
          w:get_text())
        assert.same({ 1, 1 }, shown(w))
        K.keys("lctrl", "end")
        K.keys("up")
        K.keys("home")
        K.keys("lctrl", "k")
        assert.same({ "line 1!line 2", "", "line 4" },
          w:get_text())
        cursor_in_view(w, "after Ctrl+K")
      end)

    it("selects across hidden lines with Shift and the "
        .. "arrows, and typing replaces all of it", function()
      local _, w = program({ max_rows = 1, text = lines(3) })
      K.keys("lctrl", "home")
      K.keys("lshift", "down")
      K.keys("lshift", "down")
      K.keys("lshift", "end")
      assert.same({ 3, 3 }, shown(w))
      assert.same("line 1\nline 2\nline 3",
        table.concat(w.model:get_selection().text, "\n"))
      K.type("x")
      assert.same({ "x" }, w:get_text())
      assert.same(1, rows(w))
    end)

    describe("and the mouse in a field of one row", function()
      local function at_row(col)
        local v = cfg()
        local bottom = love.graphics.getHeight()
            - Layout(v).bottom
        return v.fw * (col - 1 + 0.2), bottom - v.fh * 0.5
      end
      local function click(col, presses)
        local x, y = at_row(col)
        F.session.mousepressed(x, y, 1, false, presses or 1)
        F.session.mousereleased(x, y, 1, false, presses or 1)
        K.frame()
      end

      it("a click lands on the line the row shows, a "
          .. "Shift+click selects from a hidden line to it, and "
          .. "a double click selects its word", function()
        local _, w = program({ max_rows = 1,
          text = { "one two", "three four" } })
        assert.same({ 2, 2 }, shown(w))
        click(3)
        assert.same({ 2, 3 }, { w:get_cursor_pos() })
        K.keys("up")
        assert.same({ 1, 1 }, shown(w))
        K.keys("home")
        K.keys("lshift", "down")
        assert.same({ 2, 2 }, shown(w))
        F.session.press("lshift")
        click(9)
        F.session.release("lshift")
        assert.same({ 2, 9 }, { w:get_cursor_pos() })
        assert.same("one two\nthree fo",
          table.concat(w.model:get_selection().text, "\n"))
        local x, y = at_row(8)
        F.session.mousepressed(x, y, 1, false, 2)
        F.session.mousereleased(x, y, 1, false, 2)
        K.frame()
        assert.same("four",
          table.concat(w.model:get_selection().text, "\n"))
      end)

      it("the wheel scrolls nothing: the field takes no wheel",
        function()
          local _, w = program({ max_rows = 1, text = lines(3) })
          local before = shown(w)
          w:wheelmoved(0, 1)
          w:wheelmoved(0, -1)
          assert.same(before, shown(w))
        end)
    end)

    it("is kept by set_text, by hide and show, and by "
        .. "clear", function()
      local input, w = program({ max_rows = 2 })
      input.set_text(lines(6))
      assert.same(2, rows(w))
      assert.same({ 5, 6 }, shown(w))
      input.hide()
      input.show()
      assert.same(2, rows(w))
      input.clear()
      input.set_text(lines(4))
      assert.same(2, rows(w))
    end)

    it("leaves a validator's message its rows, more than "
        .. "the field's one", function()
      local _, w = program({ max_rows = 1, text = "x",
        validator = function()
          return false, { Error("a"), Error("b"), Error("c") }
        end })
      K.keys("return")
      assert.is_true(w:has_error())
      local message = w:get_wrapped_error()
      assert.is_true(3 <= #message)
      assert.same(#message, rows(w))
    end)

    it("is the run's: the next run's field has 14 rows",
      function()
        program({ max_rows = 2 })
        local _, w = program()
        w:set_text(lines(20))
        assert.same(14, rows(w))
      end)

    it("is the run's: Ctrl+R runs the program anew with a "
        .. "field of 14 rows", function()
      K.reset({ ["main.lua"] =
        "compy.input.show({ max_rows = 2, text = ('x\\n'):rep(9) })\n"
          .. "function love.update() end\n" })
      K.start()
      local w = love.state.user_input_controller
      assert.same(2, rows(w))
      K.write_outside("main.lua",
        "compy.input.show({ text = ('x\\n'):rep(19) })\n"
          .. "function love.update() end\n")
      K.keys("lctrl", "r")
      assert.same("running", K.app_state())
      w = love.state.user_input_controller
      assert.same(20, #w:get_text())
      assert.same(14, rows(w))
    end)
  end)

  describe("the continuation cue", function()
    it("in a field of three rows is the editor's: the top "
        .. "row marked and faded while lines lie above, the "
        .. "bottom row while lines lie below", function()
      local v = cfg()
      local _, w = program({ max_rows = 3, text = lines(6) })
      local top = Layout(v).status_h
      local c = C.field_cues(screen(w))
      C.check(c.top, "top", top, { v.colors.input.user.bg })
      assert.is_nil(c.bottom)
      K.keys("up")
      K.keys("up")
      K.keys("up")
      c = C.field_cues(screen(w))
      C.check(c.top, "top", top, { v.colors.input.user.bg })
      C.check(c.bottom, "bottom", top + 2 * v.fh,
        { v.colors.input.user.bg })
      K.keys("lctrl", "home")
      c = C.field_cues(screen(w))
      assert.is_nil(c.top)
      C.check(c.bottom, "bottom", top + 2 * v.fh,
        { v.colors.input.user.bg })
    end)

    it("in a field of one row fades the edges with text above, "
        .. "below or on both sides", function()
      local _, w = program({ max_rows = 1, text = lines(3) })
      for i, k in ipairs({ { "end" }, { "up" }, { "up" } }) do
        K.keys(unpack(k))
        local s = screen(w)
        assert.same({ }, marks(s))
        assert.same(i == 2 and 32 or 16, bands(s))
      end
    end)

    it("in a field of one row with text on both sides leaves "
        .. "the row whole: every character drawn, the cursor "
        .. "drawn", function()
      local v = cfg()
      local top = Layout(v).status_h
      local _, w = program({ max_rows = 1, text = lines(3) })
      K.keys("up")
      local s = screen(w)
      assert.same(32, bands(s))
      local drawn = { }
      for _, e in ipairs(s.field_log) do
        if e.text and e.y == top and #e.text == 1
            and C.is(e.colour, v.colors.input.user.fg, 1) then
          drawn[#drawn + 1] = e.text
        end
      end
      assert.same("line 2", table.concat(drawn))
      assert.same(1, cursor_row(s))
    end)
  end)

  describe("configure while the field is in use", function()
    it("shrinking keeps the cursor in view, growing shows "
        .. "more, and the status line says the same", function()
      local input, w = program({ prompt = "cmd", text = lines(10),
        cursor = { 2, 3 } })
      K.keys("lctrl", "home")
      K.keys("down")
      assert.same({ 1, 10 }, shown(w))
      local status = w:get_status()
      local label = w.model:get_label()
      input.configure({ max_rows = 1 })
      assert.same(1, rows(w))
      assert.same({ 2, 2 }, shown(w))
      cursor_in_view(w, "shrunk to 1")
      K.keys("lctrl", "end")
      input.configure({ max_rows = 4 })
      assert.same(4, rows(w))
      assert.same({ 7, 10 }, shown(w))
      cursor_in_view(w, "grown to 4")
      input.configure({ max_rows = false })
      assert.same(10, rows(w))
      assert.same({ 1, 10 }, shown(w))
      K.keys("lctrl", "home")
      K.keys("down")
      assert.same(status, w:get_status())
      assert.same(label, w.model:get_label())
    end)

    it("shrinking follows a cursor on a wrapped line's second "
        .. "row and keeps the selection", function()
      local W = cfg().drawableChars
      local long = string.rep("a", 2 * W + 20)
      local input, w = program({ text = { "one", long, "two" } })
      w:set_cursor_pos(2, 1)
      K.keys("lshift", "down")
      assert.same({ 2, W + 1 }, { w:get_cursor_pos() })
      local selected = w.model:get_selection().text
      assert.is_true(w.model:has_selection())
      input.configure({ max_rows = 1 })
      -- "one" is row 1, the long line rows 2 to 4
      assert.same({ 3, 3 }, shown(w))
      cursor_in_view(w, "shrunk to 1")
      assert.same(selected, w.model:get_selection().text)
      input.configure({ max_rows = 2 })
      assert.same({ 3, 4 }, shown(w))
      cursor_in_view(w, "grown to 2")
    end)

    it("growing past the text shows the whole of it",
      function()
        local input, w = program({ max_rows = 2,
          text = lines(3) })
        assert.same({ 2, 3 }, shown(w))
        input.configure({ max_rows = 5 })
        assert.same(3, rows(w))
        assert.same({ 1, 3 }, shown(w))
      end)

    it("is taken while the field is hidden and applies at "
        .. "the next show", function()
      local input, w = program({ text = lines(5) })
      input.hide()
      input.configure({ max_rows = 2 })
      input.show()
      assert.same(2, rows(w))
      cursor_in_view(w, "after show")
    end)
  end)

  describe("new text in a field scrolled down", function()
    local SHORT = { "alpha", "beta", "gamma" }
    --- a field of `n` rows holding ten lines, its cursor on
    --- the last
    local function scrolled(n)
      local input, w = program({ max_rows = n, text = lines(10) })
      K.keys("lctrl", "end")
      return input, w
    end

    for _, n in ipairs({ 1, 3, 14 }) do
      local at = " at " .. n .. (n == 1 and " row" or " rows")
      it("set_text keeping the cursor shows the cursor's row"
          .. at, function()
        local input, w = scrolled(n)
        input.set_text(SHORT, true)
        assert.same({ 3, 6 }, { w:get_cursor_pos() })
        whole(w, "set_text kept" .. at)
      end)

      it("set_text shows the end of the new text" .. at,
        function()
          local input, w = scrolled(n)
          input.set_text(SHORT)
          assert.same({ 3, 6 }, { w:get_cursor_pos() })
          whole(w, "set_text" .. at)
        end)

      it("clear shows the empty field with its cursor" .. at,
        function()
          local input, w = scrolled(n)
          input.clear()
          assert.same({ 1, 1 }, { w:get_cursor_pos() })
          whole(w, "clear" .. at)
        end)

      it("a submit from the last line empties it, the cursor "
          .. "shown" .. at, function()
        local _, w = scrolled(n)
        K.keys("return")
        assert.same({ "" }, w:get_text())
        whole(w, "submit" .. at)
      end)

      it("an undo and a redo that shorten the text show the "
          .. "cursor's row" .. at, function()
        local _, w = scrolled(n)
        K.keys("lctrl", "home")
        K.keys("lctrl", "lshift", "end")
        K.type("x")
        whole(w, "typed over" .. at)
        K.keys("lctrl", "z")
        whole(w, "undone" .. at)
        K.keys("lctrl", "y")
        assert.same({ "x" }, w:get_text())
        whole(w, "redone" .. at)
      end)

      it("a show with text over the hidden field shows the "
          .. "new text" .. at, function()
        local input, w = scrolled(n)
        input.hide()
        input.show({ text = SHORT })
        whole(w, "show" .. at)
      end)
    end
  end)

  -- Codex's review, round 2: an edit that shortens the text
  -- scrolled by the caret's old place before it took its new
  describe("an edit that shortens the text", function()
    for _, n in ipairs({ 1, 2, 3 }) do
      local at = " at " .. n .. (n == 1 and " row" or " rows")

      it("Ctrl+K over a selection to the end keeps the caret "
          .. "in view" .. at, function()
        local _, w = program({ max_rows = n, text = lines(10) })
        w:set_cursor_pos(5, 1)
        K.keys("lctrl", "lshift", "end")
        K.keys("lctrl", "k")
        assert.same(5, #w:get_text())
        assert.same({ 5, 1 }, { w:get_cursor_pos() })
        whole(w, "Ctrl+K" .. at)
      end)

      it("Delete over a selection, its undo and its redo keep "
          .. "the caret in view" .. at, function()
        local _, w = program({ max_rows = n, text = lines(10) })
        w:set_cursor_pos(5, 1)
        K.keys("lctrl", "lshift", "end")
        K.keys("delete")
        whole(w, "Delete" .. at)
        K.keys("lctrl", "z")
        assert.same(lines(10), w:get_text())
        whole(w, "undone" .. at)
        K.keys("lctrl", "y")
        assert.same({ 5, 1 }, { w:get_cursor_pos() })
        whole(w, "redone" .. at)
      end)

      it("the undo of lines added keeps the caret in view" .. at,
        function()
          local _, w = program({ max_rows = n, text = lines(5) })
          w:set_cursor_pos(3, 7)
          F.session.type("a\nb\nc\nd\ne")
          K.frame()
          assert.same(9, #w:get_text())
          whole(w, "lines added" .. at)
          K.keys("lctrl", "z")
          assert.same(lines(5), w:get_text())
          assert.same({ 3, 7 }, { w:get_cursor_pos() })
          whole(w, "undone" .. at)
        end)

      it("Ctrl+Backspace at the last line's start keeps the "
          .. "caret in view" .. at, function()
        local _, w = program({ max_rows = n, text = lines(10) })
        w:set_cursor_pos(10, 1)
        K.keys("lctrl", "backspace")
        assert.same(9, #w:get_text())
        whole(w, "Ctrl+Backspace" .. at)
      end)

      it("a deletion that leaves fewer lines than the field's "
          .. "rows shows all of them" .. at, function()
        local _, w = program({ max_rows = n, text = lines(10) })
        w:set_cursor_pos(2, 7)
        K.keys("lctrl", "lshift", "end")
        K.keys("delete")
        assert.same({ "line 1", "line 2" }, w:get_text())
        whole(w, "two lines left" .. at)
      end)
    end
  end)

  -- Codex's review, round 2: a program's set_cursor scrolled
  -- the field's window and left the old row on the screen
  it("a program's set_cursor shows the cursor's row in the "
      .. "next frame", function()
    local v = cfg()
    local top = Layout(v).status_h
    local input, w = program({ max_rows = 1, text = lines(3) })
    input.set_cursor(1, 1)
    w:update_view()
    local s = K.screen(function()
      input.set_cursor(2, 1)
      w.view:draw()
    end)
    --- each cell's character once: the cursor's block prints
    --- the one under it again
    local at, drawn = { }, { }
    for _, e in ipairs(s.field_log) do
      if e.text and e.y == top and #e.text == 1 and not at[e.x]
          and C.is(e.colour, v.colors.input.user.fg, 1) then
        at[e.x] = true
        drawn[#drawn + 1] = e.text
      end
    end
    assert.same("line 2", table.concat(drawn))
  end)

  describe("a bad value", function()
    local BAD ={ 0, 15, -1, 2.5, 0 / 0, 1 / 0, "3", true, { } }

    it("raises from show and configure, naming the key and "
        .. "the range, and changes nothing", function()
      local input, w = program({ max_rows = 3, text = lines(5) })
      for _, bad in ipairs(BAD) do
        for _, name in ipairs({ "show", "configure" }) do
          local ok, err = pcall(input[name], { max_rows = bad })
          assert.is_false(ok, name .. " " .. tostring(bad))
          assert.matches("compy.input." .. name
            .. ": max_rows must be a whole number from 1 to 14",
            err, 1, true)
          assert.same(3, rows(w))
        end
      end
    end)

    it("refused, sets none of the keys beside it", function()
      local input, w = program({ max_rows = 3, text = lines(5) })
      local fn = function() end
      for _, name in ipairs({ "show", "configure" }) do
        assert.is_false(pcall(input[name], { max_rows = 0,
          prompt = "new", on_text_entered = fn,
          validator = fn, hide_on_submit = true }))
        assert.is_not.equal(fn, w.callbacks.on_text_entered, name)
        assert.is_not.equal(fn, w.callbacks.validator, name)
        assert.is_not.equal("new", w.model:get_label(), name)
        assert.is_not_true(w.hide_on_submit, name)
      end
    end)

    it("refused, leaves the caller's table as it was",
      function()
        local input = program()
        local cfg = { max_rows = 15, text = false, cursor = false }
        assert.is_false(pcall(input.show, cfg))
        assert.same({ max_rows = 15, text = false, cursor = false },
          cfg)
        cfg = { max_rows = 15 }
        assert.is_false(pcall(input.configure, cfg))
        assert.same({ max_rows = 15 }, cfg)
      end)

    -- Codex's review, round 2: a show over a shown field
    -- without force warns and does nothing, and nothing means
    -- neither its keys nor the caller's table
    it("an unforced show over the shown field sets none of "
        .. "its keys and leaves the caller's table alone",
      function()
        local got = { }
        local first = function(t) got[#got + 1] = "first " .. t end
        local input, w = program({ max_rows = 3, text = "x",
          on_text_entered = first })
        local later = function(t) got[#got + 1] = "later " .. t end
        local cfg = { text = false, cursor = false, max_rows = 1,
          on_text_entered = later, prompt = "new" }
        input.show(cfg)
        assert.same({ text = false, cursor = false, max_rows = 1,
          on_text_entered = later, prompt = "new" }, cfg)
        assert.same(3, w.model.visible.size_max)
        assert.is_not.equal("new", w.model:get_label())
        K.keys("return")
        assert.same({ "first x" }, got)
      end)

    it("1 and 14 are taken; nil leaves the rows as they are",
      function()
        local input, w = program({ max_rows = 1,
          text = lines(20) })
        assert.same(1, rows(w))
        input.configure({ max_rows = 14 })
        assert.same(14, rows(w))
        input.configure({ prompt = "x" })
        assert.same(14, rows(w))
        input.configure({ max_rows = 1 })
        input.configure({ })
        assert.same(1, rows(w))
      end)
  end)
end)
