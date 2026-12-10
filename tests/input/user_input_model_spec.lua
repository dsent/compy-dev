-- Availability: the input model predates the Compy input API
-- (introduced in 1.0.0-rc20260712); the set_text keep_cursor
-- group is the one addition it brought.

require("model.input.userInputModel")
require("model.interpreter.eval.evaluator")
require("util.string.string")

if not orig_print then
  --- @diagnostic disable: duplicate-set-field
  _G.orig_print = function() end
end

describe("input model spec #input", function()
  local w        = 64
  local mockConf = {
    view = {
      drawableChars = w,
      lines = 16,
      input_max = 14
    },
  }
  local luaEval  = LuaEval()

  mock           = require("tests.mock")
  local love     = {
    state = {
      --- @type AppState
      app_state = 'ready',
    },
  }
  mock.mock_love(love)

  describe('the draft history', function()
    --- every field keeps its draft's undo (D-UNDO-KEYS), the
    --- console's and a project's too
    it('is recorded without the editing flag', function()
      local model = UserInputModel(mockConf, luaEval)
      model:add_text('one two three')
      model:add_text(' four')
      assert.is_true(#model.edit_history.steps > 0)
      assert.is_true(model:undo_edit())
      assert.same({ 'one two three' }, model:get_text())
    end)

    it('is wiped when the text is cleared or replaced',
      function()
        local model = UserInputModel(mockConf, luaEval)
        model:add_text('one')
        model:set_text('two')
        assert.same({}, model.edit_history.steps)
        model:add_text(' three')
        model:clear_input()
        assert.same({}, model.edit_history.steps)
      end)

    it('records with the editing flag on', function()
      local model = UserInputModel(
        mockConf, luaEval, nil, true)
      model:add_text('one ')
      model:add_text('two')
      assert.is_true(#model.edit_history.steps > 0)
    end)
  end)

  -----------------
  --   ASCII     --
  -----------------
  describe('errors', function()
    it('converts non-string errors', function()
      local model = UserInputModel(mockConf, luaEval)
      --- @diagnostic disable-next-line: invisible
      model:set_error({ 42 })
      --- @diagnostic disable-next-line: invisible
      assert.same({ '42' }, model.error)
    end)

    -- The parser reports the error column as a BYTE offset,
    -- while the cursor counts characters, so a line with
    -- multi-byte content needs the two reconciled before the
    -- caret is seated. Without it the byte column overshoots
    -- the line's character bound and the caret does not move
    -- at all.
    it('seats the caret in characters on a multi-byte line',
      function()
        local model = UserInputModel(mockConf, luaEval)
        model:set_text({ 'x = "привет" = 1' })
        model:move_cursor(1, 1)
        model:handle(true)
        --- before the failing character, the second "="
        --- (editor principles, IS3.4)
        assert.same({ 1, 14 }, { model:get_cursor_pos() })
      end)

    -- A draft that fails only at its end is unfinished: Enter
    -- continues it on a new line and reports no error (editor
    -- principles, IS3.5).
    it('continues a draft unfinished at its end', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'x = "привет" +' })
      model:move_cursor(1, 1)
      local ok, errors = model:handle(true)
      assert.is_false(ok)
      assert.is_nil(errors)
      assert.same({ 'x = "привет" +', '' }, model:get_text())
      assert.same({ 2, 1 }, { model:get_cursor_pos() })
    end)
  end)

  -- The editor principles' IS3.8, IS3.12 and IS3.13: the
  -- cursor moves by word and by wrapped row, and Ctrl+K
  -- removes to the end of the line.
  describe('the cursor in a draft', function()
    local long = string.rep('abcdefghij', 7)

    local function at(model)
      return { model:get_cursor_pos() }
    end

    it('Home and End reach the ends of the wrapped row',
      function()
        local model = UserInputModel(mockConf, luaEval)
        model:set_text({ long })
        model:jump_line_start()
        assert.same({ 1, w + 1 }, at(model))
        model:jump_line_end()
        assert.same({ 1, 71 }, at(model))
        model:move_cursor(1, 3)
        model:jump_line_end()
        --- the position after the row's last character shows
        --- on the row below
        assert.same({ 1, w }, at(model))
        model:jump_line_start()
        assert.same({ 1, 1 }, at(model))
      end)

    it('Up and Down keep the offset within the row', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'abc', long, 'abcdef' })
      model:move_cursor(2, 3)
      model:cursor_vertical_move('down')
      assert.same({ 2, w + 3 }, at(model))
      model:cursor_vertical_move('down')
      assert.same({ 3, 3 }, at(model))
      model:cursor_vertical_move('up')
      assert.same({ 2, w + 3 }, at(model))
      model:cursor_vertical_move('up')
      assert.same({ 2, 3 }, at(model))
      model:cursor_vertical_move('up')
      assert.same({ 1, 3 }, at(model))
    end)

    it('Up and Down stop at a shorter row\'s end', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'abc', long })
      --- the last position of the long line's first row
      model:move_cursor(2, w)
      model:cursor_vertical_move('up')
      assert.same({ 1, 4 }, at(model))
      model:move_cursor(2, 40)
      model:cursor_vertical_move('down')
      assert.same({ 2, 71 }, at(model))
    end)

    it('reports the limit on the first and the last row',
      function()
        local model = UserInputModel(mockConf, luaEval)
        model:set_text({ 'ab', 'cd' })
        assert.is_true(model:cursor_vertical_move('down'))
        assert.same({ 2, 3 }, at(model))
        model:move_cursor(1, 2)
        assert.is_true(model:cursor_vertical_move('up'))
        --- the plain widget leaves the cursor where it is
        assert.same({ 1, 2 }, at(model))
      end)

    it('goes to the draft\'s start and end in the editor',
      function()
        local model = UserInputModel(mockConf, luaEval, nil, true)
        model:set_text({ 'ab', 'cd' })
        model:move_cursor(1, 2)
        model:cursor_vertical_move('up')
        assert.same({ 1, 1 }, at(model))
        model:move_cursor(2, 1)
        model:cursor_vertical_move('down')
        assert.same({ 2, 3 }, at(model))
      end)

    it('moves by word across punctuation and lines', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'foo.bar_1(x)', '  baz' })
      model:cursor_word_left()
      assert.same({ 2, 3 }, at(model))
      model:cursor_word_left()
      assert.same({ 1, 11 }, at(model))
      model:cursor_word_left()
      assert.same({ 1, 5 }, at(model))
      model:cursor_word_right()
      assert.same({ 1, 10 }, at(model))
      model:cursor_word_right()
      model:cursor_word_right()
      assert.same({ 2, 6 }, at(model))
      model:cursor_word_right()
      assert.same({ 2, 6 }, at(model))
    end)

    it('takes a dash or an ellipsis for no word', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'a — b… é' })
      model:move_cursor(1, 1)
      model:cursor_word_right()
      assert.same({ 1, 2 }, at(model))
      model:cursor_word_right()
      assert.same({ 1, 6 }, at(model))
      model:cursor_word_right()
      assert.same({ 1, 9 }, at(model))
    end)

    it('Up from a full row lands inside a shorter line',
      function()
        local model = UserInputModel(mockConf, luaEval)
        model:set_text({ 'abc', string.rep('a', w) })
        model:move_cursor(2, w)
        model:cursor_vertical_move('up')
        assert.same({ 1, 4 }, at(model))
        model:add_text('Z')
        assert.same('abcZ', model:get_text()[1])
        assert.same({ 1, 5 }, at(model))
      end)

    it('provides a permanent insertion row after every full line', function()
      for _, n in ipairs({ w, 2 * w }) do
        local m = UserInputModel(mockConf, luaEval, nil, true)
        local line = string.rep('ä', n)
        local expected_rows = n / w + 1
        m:set_text({ line, 'following' })
        -- cursor is on line 2; line 1 already has its insertion row
        assert.same(2, m:get_cursor_y())
        assert.same(expected_rows, #m.visible.wrap_forward[1])
        assert.same(expected_rows + 1, m.visible:get_content_length())
        m:move_cursor(1, n)
        assert.same(expected_rows + 1, m.visible:get_content_length())
        m:jump_line_end()
        assert.same({ 1, n + 1 }, at(m))
        assert.same(expected_rows + 1, m.visible:get_content_length())
        assert.same(line, m:get_text_line(1))
        m:jump_line_start()
        assert.same({ 1, n + 1 }, at(m))
        m:cursor_vertical_move('up')
        assert.same({ 1, n - w + 1 }, at(m))
        assert.same(expected_rows + 1, m.visible:get_content_length())
      end
    end)

    it('End reaches line end from the last text row of a full line', function()
      local m = UserInputModel(mockConf, luaEval)
      m:set_text({ string.rep('a', w) })
      m:move_cursor(1, 1)
      m:jump_line_end()
      assert.same({ 1, w + 1 }, at(m))

      m:set_text({ string.rep('a', 2 * w) })
      m:move_cursor(1, 5)
      m:jump_line_end()
      assert.same({ 1, w }, at(m))
      m:move_cursor(1, w + 5)
      m:jump_line_end()
      assert.same({ 1, 2 * w + 1 }, at(m))
    end)

    it('Down reaches a 128-char insertion row and Up leaves it', function()
      local m = UserInputModel(mockConf, luaEval)
      m:set_text({ string.rep('a', 2 * w) })
      m:move_cursor(1, w + 10)
      m:cursor_vertical_move('down')
      assert.same({ 1, 2 * w + 1 }, at(m))
      m:cursor_vertical_move('up')
      assert.same({ 1, w + 1 }, at(m))
    end)

    it('gives each of two full lines its own insertion row', function()
      local m = UserInputModel(mockConf, luaEval)
      local l1 = string.rep('a', w)
      local l2 = string.rep('b', w)
      m:set_text({ l1, l2 })
      assert.same(4, m.visible:get_content_length())
      assert.same({ 1, 2 }, m.visible.wrap_forward[1])
      assert.same({ 3, 4 }, m.visible.wrap_forward[2])
      m:move_cursor(1, 1)
      m:cursor_vertical_move('down')
      assert.same({ 1, w + 1 }, at(m))
      m:cursor_vertical_move('down')
      assert.same({ 2, 1 }, at(m))
      m:cursor_vertical_move('down')
      assert.same({ 2, w + 1 }, at(m))
      m:cursor_vertical_move('up')
      assert.same({ 2, 1 }, at(m))
      m:cursor_vertical_move('up')
      assert.same({ 1, w + 1 }, at(m))
      assert.same(4, m.visible:get_content_length())
    end)

    it('removes to the end of the line, the break kept',
      function()
        local model = UserInputModel(mockConf, luaEval)
        model:set_text({ 'abc def', 'gh' })
        model:move_cursor(1, 4)
        model:kill_to_line_end()
        assert.same({ 'abc', 'gh' }, model:get_text())
        assert.same({ 1, 4 }, at(model))
        model:kill_to_line_end()
        assert.same({ 'abc', 'gh' }, model:get_text())
      end)
  end)

  describe('invalid UTF-8', function()
    local invalid = 'abc\195('

    it('add_text drops invalid bytes', function()
      local model = UserInputModel(mockConf, luaEval)
      model:add_text(invalid)
      assert.same({ 'abc(' }, model:get_text())
    end)

    it('add_text drops invalid bytes across lines', function()
      local model = UserInputModel(mockConf, luaEval)
      model:add_text('abc\ndef' .. invalid)
      assert.same({ 'abc', 'defabc(' }, model:get_text())
    end)

    it('set_text drops invalid bytes', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text(invalid)
      assert.same({ 'abc(' }, model:get_text())
    end)

    it('set_text drops invalid bytes in tables', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'ok', invalid })
      assert.same({ 'ok', 'abc(' }, model:get_text())
    end)
  end)

  -- Sibling of the group above, and for the same reason: the
  -- cursor addresses content as (line, column), so content
  -- that is not normalised makes that address ambiguous.
  -- Invalid bytes leave a column's LENGTH undefined; a newline
  -- inside a line leaves its POSITION undefined -- the caret
  -- can sit past a line terminator. Both spellings of the one
  -- documented shape therefore normalise the same way.
  -- doc/development/internals/user_input.md, "Multiline input".
  describe('embedded newlines', function()
    it('set_text splits them in tables', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'a\nb' })
      assert.same({ 'a', 'b' }, model:get_text())
    end)

    -- string.split_array keeps an empty element rather than
    -- dropping it, and a blank line is content.
    it('set_text keeps empty lines while splitting', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'a\nb', '', 'c' })
      assert.same({ 'a', 'b', '', 'c' }, model:get_text())
    end)

    -- A program may spell a break CRLF or a lone CR: each is
    -- a break, and no line keeps a CR.
    it('take CRLF and a lone CR as line breaks', function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text('a\r\nb\rc')
      assert.same({ 'a', 'b', 'c' }, model:get_text())
      model:set_text({ 'a\r\nb', 'c\r' })
      assert.same({ 'a', 'b', 'c', '' }, model:get_text())
      model:set_text('')
      model:add_text('x\r\ny')
      assert.same({ 'x', 'y' }, model:get_text())
      model:reformat({ 'p\rq' })
      assert.same({ 'p', 'q' }, model:get_text())
    end)

    it('both spellings agree on the cursor', function()
      local listed = UserInputModel(mockConf, luaEval)
      listed:set_text({ 'a\nb' })
      local strung = UserInputModel(mockConf, luaEval)
      strung:set_text('a\nb')
      assert.same({ strung:get_cursor_pos() },
        { listed:get_cursor_pos() })
    end)

    -- The case a replaced content path gets wrong most easily:
    -- the caret is parked past where the new content ends, so
    -- a stale line index would seat it on a line that is gone.
    -- Both spellings land at the end of the new content.
    it('both land at the end of shorter content', function()
      for _, replacement in ipairs({ 'x', { 'x' } }) do
        local model = UserInputModel(mockConf, luaEval)
        model:set_text({ 'one', 'two', 'three' })
        model:move_cursor(3, 2)
        model:set_text(replacement)
        assert.same({ 1, 2 }, { model:get_cursor_pos() })
      end
    end)

    -- Normalising to one path must not start accepting shapes
    -- the two branches never did: content stands unchanged.
    it('leaves content standing for a non-text value',
      function()
      local model = UserInputModel(mockConf, luaEval)
      model:set_text({ 'kept' })
      --- @diagnostic disable-next-line: param-type-mismatch
      model:set_text(42)
      assert.same({ 'kept' }, model:get_text())
    end)
  end)

  describe('basics', function()
    local model = UserInputModel(mockConf, luaEval)

    it('initializes', function()
      assert.are.equal(getmetatable(model), UserInputModel)
    end)

    it('preserves plain prompt labels', function()
      local prompt_model = UserInputModel(
        mockConf, luaEval, 'console')
      assert.same('console', prompt_model:get_status().label)
    end)

    it('preserves styled prompt labels', function()
      local label = {
        text = '[no sd card] console',
        tone = 'warning',
      }
      local prompt_model = UserInputModel(
        mockConf, luaEval, label)
      assert.same(label, prompt_model:get_status().label)
    end)
    local test1 = 'asdf'
    local test_char1 = 'd'
    local test_char2 = 'n'

    it('is empty at first', function()
      assert.same({ '' }, model:get_text())
    end)

    it('sets text', function()
      model:set_text(test1)
      local t = model:get_text()
      assert.same({ test1 }, t)
    end)

    it('clears text', function()
      model:clear_input()
      assert.same({ '' }, model:get_text())
    end)

    it('appends text', function()
      model:set_text(test1)
      assert.same({ test1 }, model:get_text())
    end)

    it('appends characters', function()
      model:add_text(test_char1)
      assert.same(test1 .. test_char1, model:get_current_line())
      model:clear_input()
      model:add_text(test_char1)
      assert.are_equal(test_char1, model:get_current_line())
      model:add_text(test_char2)
      assert.are_equal(test_char1 .. test_char2,
        model:get_current_line())
    end)
  end)

  -----------------
  --   cursor    --
  -----------------
  describe('cursor', function()
    local model = UserInputModel(mockConf, luaEval)
    local test1 = 'text'
    local test_char1 = 'x'

    it('is at base', function()
      assert.same({ '' }, model:get_text())
    end)

    it('advances by one', function()
      model:add_text(test_char1)
      local cl, cc = model:get_cursor_pos()
      assert.same(2, cc)
      assert.same(1, cl)
    end)

    it('returns on backspace', function()
      model:backspace()
      assert.are_equal(1, model:get_cursor_x())
    end)

    it('advances by multiple', function()
      model:add_text(test1)
      assert.are_equal(1 + #test1, model:get_cursor_x())
    end)

    it('moves forward', function()
      model:cursor_right()
      model:cursor_right()
      assert.same(1 + #test1, model:get_cursor_x())
    end)

    it("doesn't move forward at the end", function()
      model:cursor_right()
      model:cursor_right()
      assert.same(1 + #test1, model:get_cursor_x())
    end)

    it("jumps to start on Home", function()
      model:jump_home()
      local cl, cc = model:get_cursor_pos()
      assert.same(1, cl)
      assert.same(1, cc)
    end)

    it("doesn't move back at the start", function()
      model:cursor_left()
      model:cursor_left()
      assert.same(1, model:get_cursor_x())
    end)

    it("jumps to the end on End", function()
      model:jump_end()
      local cl, cc = model:get_cursor_pos()
      local ent = model:get_text()
      local ll = #(ent[cl]) -- first line length
      local len = #ent      -- number of lines
      assert.same(1 + ll, 1 + string.ulen(test1))
      assert.same(1 + ll, cc)
      assert.same(cl, len)
    end)
  end)

  -------------------------------
  --  set_text keep_cursor     --
  -------------------------------
  -- Model fix: set_text's tail
  -- jump_end() used to run unconditionally, making a
  -- truthy keep_cursor silently ineffective.
  -- doc/input_api.md, "Live changes": set_text(t) jumps
  -- to end; set_text(t, true) preserves the cursor,
  -- clamped if the new text is shorter than the old
  -- cursor position.
  describe('set_text keep_cursor', function()
    local model = UserInputModel(mockConf, luaEval)

    it('jumps to end when keep_cursor is falsy', function()
      model:set_text('abcdef')
      model:move_cursor(1, 2)
      model:set_text('xyz')
      local cl, cc = model:get_cursor_pos()
      assert.same(1, cl)
      assert.same(4, cc)
    end)

    it('preserves the cursor when keep_cursor is true',
      function()
        model:set_text('abcdef')
        model:move_cursor(1, 3)
        model:set_text('xyz', true)
        local cl, cc = model:get_cursor_pos()
        assert.same(1, cl)
        assert.same(3, cc)
      end)

    it('clamps the preserved cursor when text shrinks',
      function()
        model:set_text('abcdef')
        model:set_text('xy', true)
        local cl, cc = model:get_cursor_pos()
        assert.same(1, cl)
        assert.same(3, cc)
      end)
  end)

  describe('swaps lines', function()
    local model = UserInputModel(mockConf, luaEval)
    local test_t = {
      'function x()',
      '  y = 2',
      '  z = 3',
      'end',
    }
    model:set_text(test_t)
    it('init', function()
      assert.same(test_t, model:get_text())
      model:jump_home()
      local cl, cc = model:get_cursor_pos()
      assert.same(1, cl)
      assert.same(1, cc)
      model:cursor_vertical_move('down')
      cl, cc = model:get_cursor_pos()
      assert.same(2, cl)
      assert.same(1, cc)
      model:swap_lines(3)
      local after = {
        'function x()',
        '  z = 3',
        '  y = 2',
        'end',
      }
      assert.same(after, model:get_text())
      cl, cc = model:get_cursor_pos()
      assert.same(3, cl)
      assert.same(1, cc)
      model:swap_lines(2, 3)
      assert.same(test_t, model:get_text())
    end)
  end)

  describe('reports', function()
    it('whether cursor is at limit lines', function()
      local model = UserInputModel(mockConf, luaEval)
      assert.is_true(model:is_at_limit())
      assert.is_true(model:is_at_limit('up'))
      assert.is_true(model:is_at_limit('down'))
      model:line_feed()
      assert.is_true(model:is_at_limit())
      assert.is_false(model:is_at_limit('up'))
      assert.is_true(model:is_at_limit('down'))
      model:line_feed()
      assert.is_true(model:is_at_limit())
      assert.is_false(model:is_at_limit('up'))
      assert.is_true(model:is_at_limit('down'))
      model:cursor_vertical_move('up')
      assert.is_false(model:is_at_limit())
      assert.is_false(model:is_at_limit('up'))
      assert.is_false(model:is_at_limit('down'))
      model:cursor_vertical_move('up')
      assert.is_true(model:is_at_limit())
      assert.is_true(model:is_at_limit('up'))
      assert.is_false(model:is_at_limit('down'))
    end)
  end)

  -----------------
  --   UTF-8     --
  -----------------
  describe('handles UTF-8', function()
    local model = UserInputModel(mockConf, luaEval)

    local test1 = 'когда'
    local test2 = 'あいうえお'
    local test1_len = string.ulen(test1)
    local test2_len = string.ulen(test2)
    local test_char1 = 'd'
    local test_char2 = 'い'

    it('sets UTF-8 text', function()
      model:set_text(test1)
      assert.same({ test1 }, model:get_text())
      assert.are_equal(1 + test1_len, model:get_cursor_x())
    end)

    it('clears text', function()
      model:clear_input()
      assert.same({ '' }, model:get_text())
    end)

    it('appends text', function()
      model:add_text(test1)
      assert.same({ test1 }, model:get_text())
    end)

    describe('appends', function()
      model:add_text(test_char2)
      it('UTF-8 characters', function()
        assert.same({ test1 .. test_char2 }, model:get_text())
      end)

      it('ASCII characters', function()
        model:backspace()
        assert.same({ test1 }, model:get_text())
        model:add_text(test_char1)
        assert.same({ test1 .. test_char1 }, model:get_text())
      end)
    end)

    local line_end = 1 + string.ulen(test2)
    local base = line_end - string.ulen(test2)
    describe('moves cursor correctly', function()
      it('', function()
        model:clear_input()
        model:add_text(test2)
        assert.same({ test2 }, model:get_text())
        local cc = model:get_cursor_x()
        assert.are_equal(line_end, cc)
      end)

      describe('backwards', function()
        it('once', function()
          model:cursor_left()
          local _, cc = model:get_cursor_pos()
          assert.are_equal(line_end - 1, cc)
        end)

        it('once again', function()
          model:cursor_left()
          local _, cc = model:get_cursor_pos()
          assert.are_equal(line_end - 2, cc)
        end)

        it('three more times', function()
          model:cursor_left()
          model:cursor_left()
          model:cursor_left()
          local _, cc = model:get_cursor_pos()
          assert.are_equal(base, cc)
        end)

        it('then it stops', function()
          model:cursor_left()
          model:cursor_left()
          model:cursor_left()
          local _, cc = model:get_cursor_pos()
          assert.are_equal(base, cc)
        end)
      end)
    end)

    describe('forward', function()
      it('once', function()
        model:cursor_right()
        local cc = model:get_cursor_x()
        assert.are_equal(base + 1, cc)
      end)
      it('three more times', function()
        model:cursor_right()
        model:cursor_right()
        model:cursor_right()
        local cc = model:get_cursor_x()
        assert.are_equal(base + 4, cc)
      end)
    end)

    describe('jumps', function()
      it('to the end', function()
        model:jump_end()
        local cc = model:get_cursor_x()
        assert.are_equal(line_end, cc)
      end)

      it("then doesn't step more", function()
        model:cursor_right()
        model:cursor_right()
        model:cursor_right()
        local _, cc = model:get_cursor_pos()
        assert.are_equal(line_end, cc)
      end)

      it('to the start', function()
        model:jump_home()
        local cc = model:get_cursor_x()
        assert.are_equal(base, cc)
      end)
    end)
  end)

  -----------------
  --   Del/Bksp  --
  -----------------
  describe('delete and backspace', function()
    local model = UserInputModel(mockConf, luaEval)

    local test1 = 'когда'
    local test2 = 'asdf'
    local test1_len = string.ulen(test1)
    local test2_len = string.ulen(test2)

    describe('deletes', function()
      local line_end = 1 + string.ulen(test2)
      it('none at the end', function()
        model:set_text(test2)
        local cc = model:get_cursor_x()
        assert.are_equal(line_end, cc)
        model:delete()
        assert.same({ test2 }, model:get_text())
      end)

      it('one', function()
        model:cursor_left()
        model:delete()
        local cc = model:get_cursor_x()
        assert.are_equal(line_end - 1, cc)
        assert.same({ string.sub(test2, 1, line_end - 2) },
          model:get_text())
      end)

      it('all', function()
        local cl = model:get_cursor_y()
        local ll = #(model:get_text()[cl])
        for i = 1, ll do
          model:cursor_left()
        end
        local cc = model:get_cursor_x()
        assert.are_equal(1, cc)
        for i = 1, ll do
          model:delete()
        end
        assert.same({ '' }, model:get_text())
      end)
    end)

    describe('moves cursor correctly', function()
      it('', function()
        model:clear_input()
        model:add_text(test1)
        assert.same({ test1 }, model:get_text())
        model:cursor_left()
        model:cursor_left()
        local cc = model:get_cursor_x()
        assert.are_equal(1 + test1_len - 2, cc)
      end)

      describe('backwards', function()
        it('deletes', function()
          model:delete()
          assert.same({ 'кога' }, model:get_text())
        end)

        it('does backspace', function()
          model:backspace()
          assert.same({ 'коа' }, model:get_text())
        end)

        it('jumps home', function()
          model:jump_home()
          local cc = model:get_cursor_x()
          assert.are_equal(1, cc)
        end)

        it('deletes', function()
          model:delete()
          assert.same({ 'оа' }, model:get_text())
        end)

        it('jumps to the end', function()
          model:jump_end()
          local pos = string.ulen('оа') + 1
          local _, cc = model:get_cursor_pos()
          assert.are_equal(pos, cc)
        end)

        it('does backspace', function()
          model:backspace()
          assert.same({ 'о' }, model:get_text())
        end)
      end)
    end)
  end)

  -----------------
  --  Multiline  --
  -----------------
  describe('handles multiline', function()
    local model = UserInputModel(mockConf, luaEval)
    local test1 = 'first\nsecond'
    local test1_l1 = 'first'
    local test1_l2 = 'second'
    local test2 = 'когда\nброжу'
    local test2_l1 = 'когда'
    local test2_l2 = 'брожу'
    local char1 = 'a'
    local char2 = 'd'
    local test3 = '1st\n2nd\n3rd'
    local test3_l1 = '1st'
    local test3_l2 = '2nd'
    local test3_l3 = '3rd'

    it('pastes two', function()
      model:add_text(test1)
      assert.same({
        test1_l1,
        test1_l2,
      }, model:get_text())
      local cl, cc = model:get_cursor_pos()
      assert.same(2, cl)
      assert.same(1 + string.ulen(test1_l2), cc)
    end)

    it('pastes UTF-8', function()
      model:clear_input()
      model:add_text(test2)
      assert.same({
        test2_l1,
        test2_l2,
      }, model:get_text())
      local cl, cc = model:get_cursor_pos()
      assert.same(2, cl)
      assert.same(1 + string.ulen(test2_l2), cc)
    end)

    it('pastes into existing', function()
      model:clear_input()
      model:add_text(char1)
      model:add_text(char2)
      model:cursor_left()
      model:add_text(test2)
      assert.same({
        char1 .. test2_l1,
        test2_l2 .. char2,
      }, model:get_text())
      local cl, cc = model:get_cursor_pos()
      assert.same(2, cl)
      -- assert.same(1 + string.ulen(test2_l2), cc)
      --- multiline
      model:clear_input()
      model:add_text(test3)
      model:cursor_vertical_move('up')
      model:jump_line_end()
      model:add_text(test2)
      assert.same({
        test3_l1,
        test3_l2 .. test2_l1,
        test2_l2,
        test3_l3,
      }, model:get_text())
    end)

    it('pastes more than two lines', function()
      model:clear_input()
      model:add_text(char1)
      model:add_text(test3)
      assert.same({
        char1 .. test3_l1,
        test3_l2,
        test3_l3,
      }, model:get_text())
    end)

    it('enters newline', function()
      model:clear_input()
      model:add_text(char1)
      model:add_text(char2)
      model:cursor_left()
      model:line_feed()
      assert.same({
        char1,
        char2,
      }, model:get_text())
      model:line_feed()
      assert.same({
        char1,
        '',
        char2,
      }, model:get_text())
    end)
    it('enters newline in UTF-8 text', function()
      model:clear_input()
      model:add_text(test2_l1)
      model:cursor_left()
      model:cursor_left()
      model:line_feed()
      assert.same({
        'ког',
        'да',
      }, model:get_text())
    end)
  end)
  --   cursor    --
  describe('multiline cursor', function()
    local model = UserInputModel(mockConf, luaEval)
    local test1 = 'first\nsecond'
    local test1_l1 = 'first'
    local test1_l2 = 'second'

    local test2 = 'Вкусив историй тёмных вкус\nВ ночи слетающих из уст'
    local test2_len = 2
    local test2_l1 = 'Вкусив историй тёмных вкус'
    local test2_l2 = 'В ночи слетающих из уст'

    local test3 = 'Вселяя\nстрах'
    local test3_len = 2
    local test3_l1 = 'Вселяя'
    local test3_l2 = 'страх'

    local test4 = ''
    for _ = 1, w do
      test4 = test4 .. 'x'
    end

    it("jumps to start on [Home]", function()
      model:add_text(test1)
      model:jump_home()
      local cl, cc = model:get_cursor_pos()
      assert.same(1, cl)
      assert.same(1, cc)
    end)

    it("doesn't move back at the start", function()
      model:cursor_left()
      model:cursor_left()
      assert.same(1, model:get_cursor_x())
      assert.same(1, model:get_cursor_y())
    end)

    it("jumps to the end on [End]", function()
      model:jump_end()
      local cl, cc = model:get_cursor_pos()
      local ent = model:get_text()
      local len = #ent                 -- number of lines
      local ll = string.ulen(ent[len]) -- last line length
      assert.same(1 + ll, cc)
      assert.same(cl, len)
      assert.same(1 + ll, 1 + string.ulen(test1_l2))
      assert.same(cl, #string.lines(test1))
    end)

    -- UTF-8
    it("UTF-8 jumps to start on Home", function()
      model:clear_input()
      model:add_text(test2)
      model:jump_home()
      local cl, cc = model:get_cursor_pos()
      assert.same(1, cl)
      assert.same(1, cc)
    end)

    it("UTF-8 doesn't move back at the start", function()
      model:cursor_left()
      model:cursor_left()
      assert.same(1, model:get_cursor_x())
      assert.same(1, model:get_cursor_y())
    end)

    it("UTF-8 jumps to the end on End", function()
      model:jump_end()
      local cl, cc = model:get_cursor_pos()
      local ent = model:get_text()
      local len = #ent                 -- number of lines
      local ll = string.ulen(ent[len]) -- last line length
      assert.same(1 + ll, cc)
      assert.same(cl, len)
      assert.same(cl, test2_len)
      assert.same(cc, 1 + string.ulen(test2_l2))
      assert.same(1 + ll, 1 + string.ulen(test2_l2))
      assert.same(cl, #string.lines(test2))
    end)

    it('moves up', function()
      model:cursor_vertical_move('up')
      local cl, cc = model:get_cursor_pos()
      assert.same(cl, test2_len - 1) -- second last row ( in this case, first )
      assert.same(1 + math.min(
        string.ulen(test2_l2),
        string.ulen(test2_l1)
      ), cc)
    end)
    it('moves down', function()
      model:jump_home()
      model:cursor_vertical_move('down')
      local cl, cc = model:get_cursor_pos()
      assert.same(cl, 2)         -- second row
      assert.same(cl, test2_len) -- same as last
      assert.same(cc, 1)         -- first char
    end)

    it('traverses over line breaks', function()
      model:jump_home()
      model:cursor_vertical_move('down')
      local cl1, cc1 = model:get_cursor_pos()
      assert.same(cl1, 2)
      assert.same(cc1, 1)
      model:cursor_left()
      local cl2, cc2 = model:get_cursor_pos()
      assert.same(cl2, 1)
      assert.same(cc2, 1 + string.ulen(test2_l1))

      model:clear_input()
      model:add_text(test3)
      model:jump_end()
      local cl3, cc3 = model:get_cursor_pos()
      assert.same(cl3, test3_len)
      assert.same(cc3, 1 + string.ulen(test3_l2))
      model:cursor_vertical_move('up')
      local cl4, cc4 = model:get_cursor_pos()
      assert.same(cl4, test3_len - 1)
      assert.same(1 + math.min(
        string.ulen(test3_l2),
        string.ulen(test3_l1)
      ), cc4)
      model:cursor_right() -- to line end
      model:cursor_right() -- wrap to next line
      local cl5, cc5 = model:get_cursor_pos()
      assert.same(cl5, test3_len)
      assert.same(cc5, 1)
    end)

    it('visible range check', function()
      local m = UserInputModel(mockConf, luaEval)
      m:cancel()
      m:add_text(test4)
      local cl, cc = model:get_cursor_pos()
      assert.same(2, cl)
      local vc = m.visible
      local vis = vc:get_visible()
      assert.same({ test4, "" }, vis)
      assert.same(1, cc)
    end)
  end)

  --   Del/Bksp  --
  describe('multiline delete', function()
    local model = UserInputModel(mockConf, luaEval)
    local test1 = 'firstsecond'
    local test1_l1 = 'first'
    local test1_l2 = 'second'
    it('forward', function()
      model:add_text(test1_l1)
      model:line_feed()
      model:add_text(test1_l2)
      model:cursor_vertical_move('up')
      model:delete()
      local res = model:get_text()
      assert.same({ test1 }, res)
      model:jump_end()
      model:delete()
      model:delete()
      res = model:get_text()
      assert.same({ test1 }, res)
    end)
    it('backward', function()
      model:clear_input()
      model:add_text(test1_l1)
      model:line_feed()
      model:add_text(test1_l2)
      model:jump_home()
      model:cursor_vertical_move('down')
      model:backspace()
      local res = model:get_text()
      assert.same({ test1 }, res)
      model:jump_home()
      model:backspace()
      model:backspace()
      local res = model:get_text()
      assert.same({ test1 }, res)
    end)
  end)

  --- Handling what happens on the limits has been decoupled
  --- from the input model, so the tests that assumed history
  --- change are broken. This function is intended to simulate
  --- part of what happens in real usages with history
  --- @param m UserInputModel
  --- @param dir VerticalDir
  local history_wrapped_action = function(m, dir)
    local l = m:cursor_vertical_move(dir)
    if l then
      if dir == 'up' then
        m:history_back()
      end
      if dir == 'down' then
        m:history_fwd()
      end
    end
  end

  ----------------------
  -- Very long lines  --
  ----------------------
  describe('very long lines', function()
    local model = UserInputModel(mockConf, TextEval)
    local off = 4
    local n_char = w * 2 + off
    local char1 = 'щ'
    describe('cursor', function()
      setup(function()
        for _ = 1, n_char do
          model:add_text(char1)
        end
      end)
      it('moves up inside long line', function()
        local cl0, cc0 = model:get_cursor_pos()
        assert.same(1, cl0)
        assert.same(n_char + 1, cc0)
        history_wrapped_action(model, 'up')
        history_wrapped_action(model, 'up')
        local cl, cc = model:get_cursor_pos()
        assert.same(1, cl)
        assert.same(off + 1, cc)
        history_wrapped_action(model, 'up')
        cl, cc = model:get_cursor_pos()
        assert.same(1, cl)
      end)
      it('moves up inside long line', function()
        history_wrapped_action(model, 'down')
        model:jump_home()
        local cl, cc = model:get_cursor_pos()
        assert.same(1, cl)
        assert.same(1, cc)
        history_wrapped_action(model, 'down')
        cl, cc = model:get_cursor_pos()
        assert.same(1, cl)
        -- assert.same(w + 1, cc)
        history_wrapped_action(model, 'down')
        cl, cc = model:get_cursor_pos()
        assert.same(1, cl)
        -- assert.same(1 + w + w, cc)
      end)
      it('moves up in history on first line', function()
        model:cancel()
        assert.same({ '' }, model:get_text())
        local he = model.history:_get_entries()
        -- Log.debug(Debug.terse_t(he, nil, nil, true))
        history_wrapped_action(model, 'down')
        -- Log.info(Debug.text_table(model:get_text()))
        local cl, cc = model:get_cursor_pos()
        assert.same(1, cl)
        -- assert.same(n_char + 1, cc)
        model:cursor_vertical_move('up')
      end)
    end)
  end)
end)
