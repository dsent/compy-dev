require("model.input.inputText")
require("model.input.selection")
require("model.input.history")
require("model.input.editHistory")
require("model.lang.lua.error")
require("view.editor.visibleContent")

local class = require('util.class')
local End = require('util.program_end')
local cursor_map = require('model.input.cursorMap')
require("util.wrapped_text")
require("util.dequeue")
require("util.string.string")
require("util.debug")
require("util.lua")

--- @class UserInputModel
--- @field entered InputText
--- @field history History
--- @field edit_history EditHistory
--- @field evaluator Evaluator
--- @field cursor Cursor
--- @field error string[]?
--- @field message_band boolean --- its messages show as
--- notices in a band above the status line (IS3.14)
--- @field visible VisibleContent
--- @field selection InputSelection
--- @field cfg Config
--- @field custom_status CustomStatus?
--- @field custom_label PromptLabel?
--- @field max_rows integer? --- the most rows a program's
--- field shows, nil for the IDE's limit (set_max_rows)
--- @field _memo table
--- methods
--- @field new function
--- @field get_label fun(self): PromptLabel?
--- @field init_visible function
--- @field add_text fun(self, string)
--- @field set_text fun(self, string, boolean)
--- @field line_feed fun(self)
--- @field get_text fun(self): InputText
--- @field get_text_line fun(self, integer): string
--- @field get_n_text_lines fun(self): integer
--- @field get_wrapped_text fun(self): VisibleContent
--- @field get_wrapped_error fun(self): string[]?
--- @field swap_lines function
UserInputModel = class.create()


--- @param cfg Config
--- @param eval Evaluator
--- @param custom_label PromptLabel?
--- @param editing boolean? --- the file editor's field: its
--- height (half the rows it shares with the document view),
--- Up on its first row and Down on its last going to the
--- draft's ends (IS3.8), and its messages in the notice band.
--- The keys are every field's (fieldKeys.lua).
function UserInputModel.new(cfg, eval, custom_label, editing)
  local self = setmetatable({
    editing = editing or false,
    message_band = editing or false,
    entered = InputText(),
    history = History(cfg.input_history),
    edit_history = EditHistory(),
    evaluator = eval,
    cursor = Cursor(),
    selection = InputSelection(),
    custom_status = nil,
    custom_label = custom_label,
    --- @private
    _memo = {},

    cfg = cfg,
  }, UserInputModel)

  UserInputModel.init_visible(self, { '' })

  return self
end

--- @return PromptLabel?
function UserInputModel:get_label()
  local cl = self.custom_label
  if cl then return cl end

  local eval = self.evaluator
  if eval and eval.label then return eval.label end
end

--- The most rows the field shows: the program's choice
--- (compy.input's max_rows) or the IDE's limit; the editor
--- field takes at most half the rows it shares with the
--- document view (IS3.13)
--- @private
--- @return integer
function UserInputModel:_rows_limit()
  if self.editing then
    return math.floor((self.cfg.view.lines + 1) / 2)
  end
  return self.max_rows or self.cfg.view.input_max
end

--- @param text string[]
function UserInputModel:init_visible(text)
  local w = self.cfg.view.drawableChars
  self.visible = VisibleContent(w, text, 1, self:_rows_limit())
  self.visible:set_default_range()
end

--- Set the most rows the field shows, nil for the IDE's
--- limit. The field keeps its first row where it can and
--- scrolls to keep the cursor's row in view.
--- @param n integer?
function UserInputModel:set_max_rows(n)
  self.max_rows = n
  local vis = self.visible
  vis.size_max = self:_rows_limit()
  local len = vis:get_content_length()
  local h = math.min(vis.size_max, len)
  local start = math.max(1,
    math.min(vis:get_range().start, len - h + 1))
  vis:set_range(Range(start, start + h - 1))
  self:_follow_cursor()
end

--- Drop bytes that do not form valid UTF-8
--- @param s string
--- @return string
local function sanitize_utf8(s)
  local r = s
  local n, pos = utf8.len(r)
  while not n do
    r = string.sub(r, 1, pos - 1) .. string.sub(r, pos + 1)
    n, pos = utf8.len(r)
  end
  return r
end

--- Text as it enters a field: valid UTF-8, its line breaks
--- each a newline, whichever spelling it came with (CRLF, or
--- a lone CR, as a program may pass), so that no line of a
--- draft holds a carriage return
--- @param s string
--- @return string
local function entered_text(s)
  return (sanitize_utf8(s):gsub('\r\n?', '\n'))
end

----------------
--  entered   --
----------------

--- @param text string
--- @private
--- @return table --- {text, cursor} for the edit history
function UserInputModel:_edit_snapshot()
  local cl, cc = self:get_cursor_pos()
  local sel = self.selection
  return {
    text = table.clone(self:get_text()),
    cursor = { l = cl, c = cc },
    --- the selection a step replaced comes back with its text
    selection = self:has_selection()
        and { sel.start.l, sel.start.c, sel.fin.l, sel.fin.c }
        or nil,
  }
end

--- @private
--- Record the pre-mutation state in the edit history
--- @param kind string
--- @param boundary boolean?
function UserInputModel:_record_edit(kind, boundary)
  self.edit_history:record(
    self:_edit_snapshot(), kind, boundary or false)
end

--- @private
--- Remember where the mutation left the cursor
function UserInputModel:_note_edit()
  local cl, cc = self:get_cursor_pos()
  self.edit_history:note_cursor(cl, cc)
end

--- Undo one edit step inside the open block (1.1)
--- @return boolean --- false when there is nothing to undo
function UserInputModel:undo_edit()
  local snap = self.edit_history:undo(self:_edit_snapshot())
  if not snap then return false end
  self:_apply_edit_snapshot(snap)
  return true
end

--- Redo one edit step
--- @return boolean --- false when there is nothing to redo
function UserInputModel:redo_edit()
  local snap = self.edit_history:redo(self:_edit_snapshot())
  if not snap then return false end
  self:_apply_edit_snapshot(snap)
  return true
end

--- @private
--- @param snap table
function UserInputModel:_apply_edit_snapshot(snap)
  self.entered = InputText(table.clone(snap.text))
  --- the caret in its place before the field scrolls to it
  self:set_cursor(Cursor(snap.cursor.l, snap.cursor.c))
  self:text_change()
  self:clear_selection()
  local s = snap.selection
  if s then self:_select(s[1], s[2], s[3], s[4]) end
end

function UserInputModel:add_text(text)
  if type(text) == 'string' then
    text = entered_text(text)
    --- nothing to add: no step (IS6.6)
    if text == '' then return end
    local single = string.ulen(text) == 1
    if self:has_selection() then
      --- typing over a selection is two steps: the selection's
      --- removal, then the typing, a run of its own from its
      --- first letter (the ruling of November 17, 2026, after
      --- that day's device run)
      self:delete_selection()
      self:_record_edit(single and 'insert' or 'text', true)
    elseif single then
      --- a whitespace starts a new step, so undo eats
      --- word by word, not letter by letter
      self:_record_edit('insert',
        string.match(text, '^%s$') ~= nil)
    else
      self:_record_edit('text', true)
    end
    self:pop_selected_text()
    local sl, cc    = self:get_cursor_pos()
    local cur_line  = self:get_text_line(sl)
    local pre, post = string.split_at(cur_line, cc)
    local lines     = string.lines(text)
    local n_added   = #lines
    if n_added == 1 then
      local nval = string.interleave(pre, text, post)
      self:_set_text_line(nval, sl, true)
      self:_advance_cursor(string.ulen(text))
    else
      local ent = self.entered
      local ins = table.clone(lines)
      local fl = ins[1]
      local ll = ins[n_added]
      ins[1] = pre .. fl
      ins[n_added] = ll .. post

      for k = n_added, 1, -1 do
        local line = ins[k]

        if k == 1 then
          ent:update(line, sl)
        else
          ent:insert(line, sl + 1)
        end
      end
      local last_line_i = sl + n_added - 1
      self:set_cursor(Cursor(last_line_i, string.ulen(ll) + 1))
    end
    self:text_change()
    self:_note_edit()
  end
end

--- Normalise either spelling of the content shape -- a string,
--- or a list of line strings -- to one list of lines, so the
--- caller has a single path. Sanitise for UTF-8 and the line
--- breaks (entered_text), then split on newlines;
--- string.lines takes either spelling, and over a
--- list it keeps empty elements, so a blank line survives.
--- Anything else yields nil, which leaves content standing.
--- @param text str
--- @return string[]?
local function normalized_lines(text)
  if type(text) == 'string' then
    return string.lines(entered_text(text))
  end
  if type(text) ~= 'table' then return end
  local clean = {}
  for i, l in ipairs(text) do
    clean[i] = entered_text(l)
  end
  return string.lines(clean)
end

--- @param a string[]
--- @param b string[]
--- @return boolean --- the same lines
local function same_lines(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do
    if a[i] ~= b[i] then return false end
  end
  return true
end

--- The draft as a syntax returns it, as one change to it:
--- what was typed before stays undoable. The cursor goes to
--- `at` when it is given, else it follows the text element
--- it stood at (IS3.9).
--- @param text str
--- @param at {l: integer, c: integer}?
function UserInputModel:reformat(text, at)
  local lines = normalized_lines(text)
  if not lines then return end
  --- the same text is no change, and no step (IS6.6)
  if same_lines(lines, self:get_text()) then
    if at then self:move_cursor(at.l, at.c) end
    return
  end
  self:_record_edit('format', true)
  --- whatever rewrites the text clears the selection
  self:clear_selection()
  local cl, cc = self:get_cursor_pos()
  local nl, nc = cursor_map.cursor(self:get_text(), lines, cl, cc)
  if at then
    nl, nc = at.l, at.c
  end
  self.entered = InputText(lines)
  --- the caret in its place before the field scrolls to it
  self:set_cursor(Cursor(nl, nc))
  self:_clamp_cursor_pos()
  self:text_change()
  self:_note_edit()
end

--- Remove the text from the cursor to the end of its line,
--- the line break excluded (IS3.12, Ctrl+K).
function UserInputModel:kill_to_line_end()
  if self:delete_selection() then return end
  local cl, cc = self:get_cursor_pos()
  local line = self:get_text_line(cl)
  if cc > string.ulen(line) then return end
  self:_record_edit('remove_line', true)
  self:clear_selection()
  self:_set_text_line(string.usub(line, 1, cc - 1), cl, true)
  self:text_change()
  self:_note_edit()
end

--- Both spellings normalise identically, so the cursor's
--- (line, column) address is unambiguous over whatever is
--- stored (doc/development/decisions/input.md, D-CONTENT-NORM).
--- @param text str
--- @param keep_cursor boolean
function UserInputModel:set_text(text, keep_cursor)
  --- programmatic content is a new baseline: the text
  --- level lives only inside one edit block (#45, spec 1.1).
  --- Whatever replaces or rewrites the text clears the
  --- selection.
  self.edit_history:reset()
  self:clear_selection()
  local lines = normalized_lines(text)
  if lines then
    self.entered = InputText(lines)
  end
  --- the cursor in its place in the new text before the
  --- field scrolls to it
  if keep_cursor then
    self:_clamp_cursor_pos()
    self:text_change()
    return
  end
  self:text_change()
  self:init_visible(self.entered)
  self:jump_end()
end

--- @private
--- @param text str
--- @param ln integer
--- @param keep_cursor boolean
function UserInputModel:_set_text_line(text, ln, keep_cursor)
  if type(text) == 'string' then
    local ent = self:get_text()
    if ent then
      local l = self:get_n_text_lines()
      if ln > l then
        ent:append(text)
      else
        ent:update(text, ln)
      end
      if not keep_cursor then
        self:_update_cursor(true)
      end
    elseif type(text) == 'table' and ln == 1 then
      self.entered = InputText(text)
    end
  end
end

--- The cursor's line swaps with the one above or below it,
--- the cursor going with it at its column (Alt+Up,
--- Alt+Down): one change to the draft, whose step holds the
--- field as the key found it. At the first or the last line
--- nothing moves.
--- @param dir VerticalDir
function UserInputModel:move_line(dir)
  self:clear_selection()
  local cl = self:get_cursor_y()
  local to = dir == 'up' and cl - 1 or cl + 1
  if to < 1 or to > self:get_n_text_lines() then return end
  self:swap_lines(to, cl)
end

--- Swap to lines of text, second param defaults to cursor line
--- @param ln_that integer
--- @param ln_this integer?
--- @return boolean success
function UserInputModel:swap_lines(ln_that, ln_this)
  if not ln_that then return false end

  if self:has_selection() then
    return false
  else
    local ln_this = ln_this or self:get_cursor_y()
    local this = self:get_text_line(ln_this)
    local that = self:get_text_line(ln_that)

    local n = self:get_n_text_lines()
    if n < 2 then return true end
    if ln_this > n or ln_that > n or
        ln_this < 1 or ln_that < 1 then
      return false
    end
    --- one change to the draft, unless the lines are the same
    if this ~= that then self:_record_edit('swap', true) end

    self:_set_text_line(that, ln_this, true)
    self:_set_text_line(this, ln_that, true)
    self:set_cursor(Cursor(ln_that, self:get_cursor_x()))
    self:text_change()
    self:_note_edit()
    return true
  end
end

function UserInputModel:line_feed()
  --- over a selection, two steps as typing: the removal, then
  --- the line break
  self:delete_selection()
  self:_record_edit('newline', true)
  local cl, cc = self:get_cursor_pos()
  local cur_line = self:get_text_line(cl)
  local pre, post = string.split_at(cur_line, cc)
  self:_set_text_line(pre, cl, true)
  self:get_text():insert(post, cl + 1)
  self:set_cursor(Cursor(cl + 1, 1))
  self:text_change()
  self:_note_edit()
end

--- @return InputText
function UserInputModel:get_text()
  return self.entered or InputText()
end

--- @param l integer
--- @return string
function UserInputModel:get_text_line(l)
  local ent = self:get_text()
  return ent:get(l) or ''
end

--- @return integer
function UserInputModel:get_n_text_lines()
  local ent = self:get_text()
  return ent:length()
end

--- @return VisibleContent
function UserInputModel:get_wrapped_text()
  return self.visible
end

--- @param l integer
--- @return string
function UserInputModel:get_wrapped_text_line(l)
  return self:get_wrapped_text():get_line(l)
end

--- @return string
function UserInputModel:get_current_line()
  local cl = self:get_cursor_y() or 1
  return self:get_text():get(cl)
end

function UserInputModel:backspace()
  if self:delete_selection() then return end
  --- nothing before the cursor: no change, and no step
  --- (IS6.6)
  local l0, c0 = self:get_cursor_pos()
  if l0 == 1 and c0 == 1 then return end
  self:_record_edit('remove')
  local line = self:get_current_line()
  local cl, cc = self:get_cursor_pos()
  local newcl = cl - 1
  local pre, post

  if cc == 1 then
    if cl == 1 then -- can't delete nothing
      return
    end
    -- line merge
    pre = self:get_text_line(newcl) or ''
    local pre_len = string.ulen(pre)
    post = line or ''
    local nval = pre .. post
    self:_set_text_line(nval, newcl, true)
    self:set_cursor(Cursor(newcl, pre_len + 1))
    self:get_text():remove(cl)
  else
    -- regular merge
    pre = string.usub(line, 1, cc - 2)
    post = string.usub(line, cc)
    local nval = pre .. post
    self:_set_text_line(nval, cl, true)
    self:set_cursor(Cursor(cl, cc - 1))
  end
  self:text_change()
  self:_note_edit()
end

--- Ctrl+Backspace and Ctrl+W: delete exactly
--- what Ctrl+Left moves over (IS3.8), as one change: one word
--- splitting for both (the maintainer's ruling of November
--- 14, 2026). At a line's start that is the line break and the
--- previous line's last word; at the draft's start, nothing.
function UserInputModel:backspace_word()
  if self:delete_selection() then return end
  local l, c = self:get_cursor_pos()
  local tl, tc = self:_word_left_of(l, c)
  if tl == l and tc == c then return end
  self:_record_edit('remove_word', true)
  self:clear_selection()
  local lines = { }
  for i = 1, tl - 1 do lines[i] = self:get_text_line(i) end
  lines[tl] = string.usub(self:get_text_line(tl), 1, tc - 1)
      .. string.usub(self:get_text_line(l), c)
  for i = l + 1, self:get_n_text_lines() do
    lines[#lines + 1] = self:get_text_line(i)
  end
  self.entered = InputText(lines)
  self:set_cursor(Cursor(tl, tc))
  self:text_change()
  self:_note_edit()
end

function UserInputModel:delete()
  if self:delete_selection() then return end
  --- nothing after the cursor: no change, and no step (IS6.6)
  local l0, c0 = self:get_cursor_pos()
  local last = string.ulen(self:get_current_line() or '') + 1
  if l0 == self:get_n_text_lines() and c0 == last then
    return
  end
  self:_record_edit('remove')
  local line = self:get_current_line()
  local cl, cc = self:get_cursor_pos()
  local pre, post

  local n = self:get_n_text_lines()

  local llen = string.ulen(line)
  if cc == llen + 1 then
    if cl == n then
      return
    end
    -- line merge
    post = self:get_text_line(cl + 1)
    pre = line
    self:get_text():remove(cl + 1)
  else
    -- regular merge
    pre = string.usub(line, 1, cc - 1)
    post = string.usub(line, cc + 1)
  end
  local nval = (pre or '') .. (post or '')
  self:_set_text_line(nval, cl, true)
  self:text_change()
  self:_note_edit()
end

function UserInputModel:clear_input()
  --- the text level lives only inside one edit block
  --- (#45, spec 1.1): clearing ends the block, and its
  --- undo with it
  self.edit_history:reset()
  self.entered = InputText()
  --- the empty text's one place, before the field scrolls to
  --- the cursor
  self:set_cursor(Cursor(1, 1))
  self:text_change()
  self:clear_selection()
  self.custom_status = nil
  self.history:reset_index()
end

--- @param history boolean?
function UserInputModel:reset(history)
  if history and self:keep_history() then
    self.history = History(self.cfg.input_history)
  end
  self:clear_input()
end

function UserInputModel:text_change()
  --- counts the text's changes: a drag begun before one ends
  self.text_changes = (self.text_changes or 0) + 1
  self:_follow_cursor(true)
  local ev = self.evaluator
  if ev then
    self:highlight()
  end
end

function UserInputModel:highlight()
  local ev = self.evaluator
  if not ev then return end
  local text = self:get_text()

  --- a program's parser or highlighter is program code, which
  --- the IDE calls here as it renders the field: a stop it asks
  --- for ends it and is made later (util.program_end)
  local p = ev.parser
  if p then
    local ok, p_err = End.counted(p.parse, text)
    --- a parser that ended gave no answer: nothing is marked
    if ok == nil and p_err == nil then ok = true end
    local parse_err
    if not ok then
      --- red starts at the failing character (IS3.4), where
      --- the parser's syntax places a failure, if it has one
      parse_err = p_err
      if p.unparsed then
        parse_err = p.unparsed(text, p_err).failure
      end
    end
    local hl
    if ev.highlighter then
      hl = End.counted(ev.highlighter, text)
    end

    -- hl stays indexable even with no highlighter (parser but
    -- no colouring): the view indexes highlight.hl
    -- unconditionally.
    self._memo.highlight = { hl = hl or {}, parse_err = parse_err }
  else
    if ev.highlighter then
      -- same invariant as the parser branch above: a
      -- highlighter that returns nil must not leave `.hl` nil
      -- for the view to index
      self._memo.highlight = {
        hl = End.counted(ev.highlighter, text) or {} }
    else
      self._memo.highlight = ev:validation_hl(text)
    end
  end
end

function UserInputModel:get_highlight()
  if not self._memo.highlight then
    self:highlight()
  end
  return self._memo.highlight
end

----------------
--  history   --
----------------

--- @return boolean
-- doc/development/internals/user_input.md, "Submit and cancel —
-- widget-owned callback sequences": oneshot is gone, so nothing
-- distinguishes a single-use solicitation from any other
-- model anymore. Only the (never-history-reading) project
-- widget set oneshot=true, so suppression here was already
-- inert; the flag's other job (submit-closing) is what
-- moved into the new submit chain (userInputController.lua).
function UserInputModel:keep_history()
  return true
end

--- Store the field's line in the history: called when the
--- line is accepted, before it runs. A line refused or gone
--- on with is not stored, and the walk stays as it was.
function UserInputModel:remember()
  if self:keep_history() then
    local ent = self.entered
    if string.is_non_empty_string_array(ent) then
      self.history:remember(ent)
    end
  end
end

--- A recalled line shows with the cursor at its end (FR1.5)
function UserInputModel:history_back()
  if self:keep_history() then
    local t = self:get_text()
    local ok, hist = self.history:history_back(t)
    if ok then
      self:set_text(hist)
      self:jump_end()
    end
  end
end

--- Past the newest entry is the line typed, and Down on it
--- does nothing
function UserInputModel:history_fwd()
  if self:keep_history() then
    local t = self:get_text()
    local ok, hist = self.history:history_fwd(t)
    if ok then
      self:set_text(hist)
      self:jump_end()
    end
  end
end

----------------
--   cursor   --
----------------

--- Keep the cursor and its neighboring screen rows visible.
function UserInputModel:_follow_cursor(text_changed)
  local cl, cc = self:get_cursor_pos()
  local vis = self.visible
  local w = vis.wrap_w
  local start = vis:get_range().start
  if text_changed then
    vis:wrap(self.entered)
  end
  local rows = vis.wrap_forward[cl]
  if not rows then return end
  local rank = math.floor((cc - 1) / w)
  local row = rows[rank + 1]
  if not row then return end
  local count = vis:get_content_length()
  local height = math.min(vis.size_max, count)
  local first = height >= 3 and math.max(1, row - 1) or row
  local last = height >= 2 and math.min(count, row + 1) or row
  -- Clamp the old start to the windows that contain the required rows.
  local earliest = math.max(1, last - height + 1)
  local latest = math.min(first, count - height + 1)
  start = math.max(earliest, math.min(start, latest))
  vis:set_range(Range(start, start + height - 1))
end

--- @private
--- @param replace_line boolean
function UserInputModel:_update_cursor(replace_line)
  local cl = self:get_cursor_y()
  local t = self:get_text()
  if replace_line then
    -- DEBT: c is measured on t[cl] while l is set to #t
    -- (doc/development/technical_debt/input.md,
    -- "_update_cursor measures the column on the wrong line").
    self.cursor.c = string.ulen(t[cl]) + 1
    self.cursor.l = #t
  else

  end
end

--- @private
--- @param x integer?
--- @param y integer?
function UserInputModel:_advance_cursor(x, y)
  local cur_l, cur_c = self:get_cursor_pos()
  local move_x = x or 1
  local move_y = y or 0
  if move_y == 0 then
    local next = cur_c + move_x
    self.cursor.c = next
  else
    self.cursor.l = cur_l + move_y
  end
end

--- @param c Cursor
function UserInputModel:set_cursor(c)
  self.cursor = c
end

--- @private
--- Clamp self.cursor into the current text's valid range,
--- counted in characters like every other cursor move —
--- set_text(t, true)'s landing when the
--- new content is shorter than the preserved cursor
--- position (doc/input_api.md, "Live changes").
function UserInputModel:_clamp_cursor_pos()
  local n = self:get_n_text_lines()
  local l = math.max(1, math.min(self.cursor.l, n))
  local llen = string.ulen(self:get_text_line(l))
  local c = math.max(1, math.min(self.cursor.c, llen + 1))
  self:set_cursor(Cursor(l, c))
end

--- @param y integer?
--- @param x integer?
--- @param selection 'keep'|'move'?
function UserInputModel:move_cursor(y, x, selection)
  local prev_l, prev_c = self:get_cursor_pos()
  local c, l
  local line_limit = self:get_n_text_lines() + 1 -- allow for line just being added
  if y and y >= 1 and y <= line_limit then
    l = y
  else
    l = prev_l
  end
  local llen = string.ulen(self:get_text_line(l))
  local char_limit = llen + 1
  if x and x >= 1 and x <= char_limit then
    c = x
  else
    c = prev_c
  end
  self:set_cursor(Cursor(l, c))


  if selection == 'keep' then
  elseif selection == 'move' then
  else
    self:clear_selection()
  end
  self:_follow_cursor()
end

--- @return integer l
--- @return integer c
function UserInputModel:get_cursor_pos()
  return self.cursor.l, self.cursor.c
end

--- @return CursorInfo
function UserInputModel:get_cursor_info()
  return {
    cursor = self.cursor,
  }
end

--- @return integer
function UserInputModel:get_cursor_x()
  return self.cursor.c
end

--- @return integer
function UserInputModel:get_cursor_y()
  return self.cursor.l
end

--- Whether the cursor sits on a text boundary.
--- 'up'/'down' (and nil, meaning either) compare the line
--- only. 'left'/'right' are two-dimensional: with scope
--- 'line' the column edge alone is the limit; with scope
--- 'input' (the default, forced for single-line text) the
--- line must be an edge too, so left at the very start
--- doubles as the 'up' limit and right at the very end as
--- the 'down' limit.
--- @param dir VerticalDir?
--- @param scope 'input'|'line'?
--- @return boolean
function UserInputModel:is_at_limit(dir, scope)
  local n = self:get_n_text_lines()
  local cl, cc = self:get_cursor_pos()
  
  if dir == 'up' then return cl == 1 end
  if dir == 'down' then return cl == n end
  if not dir then return cl == 1 or cl == n end
  
  local line = self:get_text_line(cl)
  local line_end = string.ulen(line) + 1
  local req = (n == 1) and 'input' or (scope or 'input')

  if dir == 'left' then
    return cc == 1 and (req == 'line' or cl == 1)
  elseif dir == 'right' then
    return cc == line_end and (req == 'line' or cl == n)
  end
  return false
end

--- @return InputDTO
function UserInputModel:get_input()
  return {
    text          = self:get_text(),
    highlight     = self:get_highlight(),
    selection     = self:get_ordered_selection(),
    visible       = self.visible,
    wrapped_error = self:get_wrapped_error(),
  }
end

--- @private
--- Display rows of this line, including a full line's insertion row.
--- @param l integer
--- @return integer last --- the last row, counted from 0
--- @return integer len --- the line's length in characters
function UserInputModel:_line_rows(l)
  local w = self.visible.wrap_w
  local len = string.ulen(self:get_text_line(l))
  return math.floor(len / w), len
end

--- @private
--- @param l integer
--- @param c integer
--- @return integer row --- the row of position l:c, from 0
function UserInputModel:_row_of(l, c)
  local w = self.visible.wrap_w
  return math.min(math.floor((c - 1) / w), (self:_line_rows(l)))
end

--- @private
--- The first and the last cursor position a row shows. The
--- position after a row's last character shows on the row
--- below, the line's end on its last row.
--- @param l integer
--- @param row integer
--- @return integer first
--- @return integer last
function UserInputModel:_row_bounds(l, row)
  local w = self.visible.wrap_w
  local last_row, len = self:_line_rows(l)
  local first = row * w + 1
  if row >= last_row then return first, len + 1 end
  return first, first + w - 1
end

--- @private
--- The row above or below the cursor's, a wrapped line's rows
--- included (IS3.8, IS3.13)
--- @param dir VerticalDir
--- @return integer? line --- nil at the draft's first or last row
--- @return integer? row --- counted from 0 within the line
function UserInputModel:_neighbor_row(dir)
  local cl, cc = self:get_cursor_pos()
  local row = self:_row_of(cl, cc)
  if dir == 'up' then
    if row > 0 then return cl, row - 1 end
    if cl == 1 then return nil end
    return cl - 1, (self:_line_rows(cl - 1))
  end
  if row < self:_line_rows(cl) then return cl, row + 1 end
  if cl < self:get_n_text_lines() then return cl + 1, 0 end
  return nil
end

--- Up and Down move the cursor by row, keeping its offset
--- from the row's first position where the target row is long
--- enough, at the row's last position otherwise (IS3.8).
--- @param dir VerticalDir
--- @return boolean? limit --- no row lies that way
function UserInputModel:cursor_vertical_move(dir)
  if dir ~= 'up' and dir ~= 'down' then return end
  --- a plain Up or Down clears the selection, at the draft's
  --- edge too, where the cursor may not move
  if not self.selection.held then self:clear_selection() end
  local nl, nrow = self:_neighbor_row(dir)
  if not nl then
    --- IS3.8: in the editor's field, Up on the first row
    --- goes to the draft's start and Down on the last row to
    --- its end
    if self.editing or self:is_selection_held() then
      if dir == 'up' then
        self:jump_home()
      else
        self:jump_end()
      end
    end
    return true
  end
  local cl, cc = self:get_cursor_pos()
  local offset = cc - self:_row_bounds(cl, self:_row_of(cl, cc))
  local first, last = self:_row_bounds(nl, nrow)
  local keep = self.selection:is_held() and 'keep' or nil
  self:move_cursor(nl, math.min(first + offset, last), keep)
  if keep then self:end_selection() end
  self:_follow_cursor()
end

function UserInputModel:cursor_left()
  local cl, cc = self:get_cursor_pos()
  local nl, nc = (function()
    if cc > 1 then
      local next = cc - 1
      return nil, next
    elseif cl > 1 then
      local cpl = cl - 1
      local pl = self:get_text_line(cpl)
      local cpc = 1 + string.ulen(pl)
      return cpl, cpc
    end
  end)()

  if self.selection:is_held() then
    self:move_cursor(nl, nc, 'keep')
    self:end_selection()
  else
    self:move_cursor(nl, nc)
  end
end

function UserInputModel:cursor_right()
  local cl, cc = self:get_cursor_pos()
  local line = self:get_text_line(cl)
  local len = string.ulen(line)
  local next = cc + 1
  local nl, nc = (function()
    if cc <= len then
      return nil, next
    elseif cl < self:get_n_text_lines() then
      return cl + 1, 1
    end
  end)()

  if self.selection:is_held() then
    self:end_selection(cl, cc + 1)
    self:move_cursor(nl, nc, 'keep')
  else
    self:move_cursor(nl, nc)
  end
end

function UserInputModel:jump_home()
  local keep = (function()
    if self.selection:is_held() then
      return 'keep'
    end
  end)()
  local nl, nc = 1, 1
  self:end_selection(nl, nc)
  self:move_cursor(nl, nc, keep)
  self:_follow_cursor()
end

function UserInputModel:jump_end()
  local ent = self:get_text()
  local last_line = #ent
  local last_char = string.ulen(ent[last_line]) + 1
  local keep = (function()
    if self.selection:is_held() then
      return 'keep'
    end
  end)()
  self:end_selection(last_line, last_char)
  self:move_cursor(last_line, last_char, keep)
  self.visible:to_end()
  self.visible:check_range()
end

-- Indexed by the runtime's latch bits, Caps = 1 and Num = 2.
local lock_symbols = { '󰘲', '󰲠', '󰲠󰘲' }

--- @return string? the single keyboard indicator field, Num then Caps
function UserInputModel:get_locks()
  if love._os == 'Android' then
    return lock_symbols[require('util.androidKeyboardLocks')()]
  end
  local active = love.keyboard.isModifierActive
  if active then
    return lock_symbols[(active('capslock') and 1 or 0)
        + (active('numlock') and 2 or 0)]
  end
end

--- A host that sets status_source (the file editor) has its
--- custom status read afresh each time; one that sets
--- project_source (the console) names the open project,
--- name_source its entry file, state_source what it is doing,
--- scroll_source how far its output is scrolled back, and
--- screen_source the screen's mode.
--- @return Status
function UserInputModel:get_status()
  local src = self.status_source
  local project = self.project_source
  local name = self.name_source
  local state = self.state_source
  local scroll = self.scroll_source
  local screen = self.screen_source
  return {
    label = self:get_label(),
    cursor = self.cursor,
    n_lines = self:get_n_text_lines(),
    custom = src and src() or self.custom_status,
    locks = self:get_locks(),
    project = project and project() or nil,
    name = name and name() or nil,
    state = state and state() or nil,
    back = scroll and scroll() or nil,
    mode = screen and screen() or nil,
  }
end

--- The cursor's row within its wrapped line (IS3.13): the
--- columns of the first and the last cursor position the row
--- shows.
--- @return integer first
--- @return integer last
function UserInputModel:get_row_span()
  local cl, cc = self:get_cursor_pos()
  return self:_row_bounds(cl, self:_row_of(cl, cc))
end

--- @private
--- @param l integer
--- @param c integer
function UserInputModel:_jump_to(l, c)
  local keep = (function()
    if self.selection:is_held() then
      return 'keep'
    end
  end)()
  self:end_selection(l, c)
  self:move_cursor(l, c, keep)
end

--- Home: the first cursor position shown on the cursor's row
--- (IS3.8), the line's start unless the line wraps
function UserInputModel:jump_line_start()
  local first = self:get_row_span()
  self:_jump_to(self.cursor.l, first)
end

--- End: the end of the line when the line's last character is on the
--- cursor's row, otherwise the last cursor position shown on the row.
function UserInputModel:jump_line_end()
  local cl, cc = self:get_cursor_pos()
  local w = self.visible.wrap_w
  local row = self:_row_of(cl, cc)
  local len = string.ulen(self:get_text_line(cl))
  if len > 0 and math.floor((len - 1) / w) == row then
    self:_jump_to(cl, len + 1)
    return
  end
  local _, last = self:_row_bounds(cl, row)
  self:_jump_to(cl, last)
end

--- Past ASCII, the punctuation, signs and symbols that
--- separate words, as code point ranges. LÖVE's utf8 module,
--- which the IDE runs on, has no character classes.
--- A number is a word's, as a letter is (², ½, ①).
--- In order, by script: Latin-1, Greek, Cyrillic, Armenian,
--- Hebrew, Arabic, Devanagari, then the shared blocks of
--- punctuation and symbols, fullwidth forms and pictographs.
local NON_WORD = {
  { 0xA0, 0xA9 }, { 0xAB, 0xB1 }, { 0xB4, 0xB4 },
  { 0xB6, 0xB8 }, { 0xBB, 0xBB }, { 0xBF, 0xBF },
  { 0xD7, 0xD7 }, { 0xF7, 0xF7 },
  { 0x37E, 0x37E }, { 0x387, 0x387 },
  { 0x482, 0x482 },
  { 0x55A, 0x55F }, { 0x589, 0x58A },
  { 0x5BE, 0x5BE }, { 0x5C0, 0x5C0 }, { 0x5C3, 0x5C3 },
  { 0x5C6, 0x5C6 }, { 0x5F3, 0x5F4 },
  { 0x600, 0x60F }, { 0x61B, 0x61F }, { 0x66A, 0x66D },
  { 0x6D4, 0x6D4 }, { 0x6DD, 0x6DE }, { 0x6E9, 0x6E9 },
  { 0x964, 0x965 },
  --- from U+2000 to U+2BFF, the letters and numbers among
  --- the signs are a word's: superscripts and subscripts,
  --- letterlike symbols (ℝ), number forms (Ⅻ) and circled
  --- numbers (①)
  { 0x2000, 0x206F }, { 0x207A, 0x207E }, { 0x208A, 0x208E },
  { 0x20A0, 0x2101 }, { 0x2103, 0x2106 }, { 0x2108, 0x2109 },
  { 0x2114, 0x2114 }, { 0x2116, 0x2118 }, { 0x211E, 0x2123 },
  { 0x2125, 0x2125 }, { 0x2127, 0x2127 }, { 0x2129, 0x2129 },
  { 0x212E, 0x212E }, { 0x213A, 0x213B }, { 0x2140, 0x2144 },
  { 0x214A, 0x214D }, { 0x214F, 0x214F }, { 0x218A, 0x245F },
  { 0x249C, 0x24E9 }, { 0x2500, 0x2775 }, { 0x2794, 0x2BFF },
  { 0x2E00, 0x2E7F }, { 0x3000, 0x303F },
  { 0xFE10, 0xFE1F }, { 0xFE30, 0xFE6F }, { 0xFF01, 0xFF0F },
  { 0xFF1A, 0xFF20 }, { 0xFF3B, 0xFF3E }, { 0xFF40, 0xFF40 },
  { 0xFF5B, 0xFF65 },
  { 0x1F000, 0x1FAFF },
}

--- @param ch string?
--- @return boolean --- a letter, a digit or an underscore
local function is_word_char(ch)
  if not ch or ch == '' then return false end
  if string.byte(ch) < 128 then
    return string.match(ch, '^[%w_]') ~= nil
  end
  local ok, cp = pcall(utf8.codepoint, ch)
  if not ok then return false end
  for _, r in ipairs(NON_WORD) do
    if cp < r[1] then return true end
    if cp <= r[2] then return false end
  end
  return true
end

--- Where Ctrl+Left lands from (l, c): the start of the word
--- under or before it (IS3.8); everything that is no letter,
--- digit or underscore separates words, line breaks included
--- @param l integer
--- @param c integer
--- @return integer l
--- @return integer c
function UserInputModel:_word_left_of(l, c)
  while true do
    local ch
    if c > 1 then
      ch = string.usub(self:get_text_line(l), c - 1, c - 1)
    end
    if ch and is_word_char(ch) then break end
    if ch then
      c = c - 1
    elseif l > 1 then
      l = l - 1
      c = string.ulen(self:get_text_line(l)) + 1
    else
      break
    end
  end
  local line = self:get_text_line(l)
  while c > 1 and is_word_char(string.usub(line, c - 1, c - 1)) do
    c = c - 1
  end
  return l, c
end

--- Ctrl+Left: to the start of the word under or before the
--- cursor (IS3.8)
function UserInputModel:cursor_word_left()
  self:_jump_to(self:_word_left_of(self:get_cursor_pos()))
end

--- Where Ctrl+Right lands from (l, c): the end of the word
--- under or after it (IS3.8)
--- @param l integer
--- @param c integer
--- @return integer l
--- @return integer c
function UserInputModel:_word_right_of(l, c)
  local n = self:get_n_text_lines()
  while true do
    local line = self:get_text_line(l)
    local len = string.ulen(line)
    local ch = c <= len and string.usub(line, c, c) or nil
    if ch and is_word_char(ch) then break end
    if ch then
      c = c + 1
    elseif l < n then
      l, c = l + 1, 1
    else
      break
    end
  end
  local line = self:get_text_line(l)
  local len = string.ulen(line)
  while c <= len and is_word_char(string.usub(line, c, c)) do
    c = c + 1
  end
  return l, c
end

--- Ctrl+Right: to the end of the word under or after the
--- cursor (IS3.8)
function UserInputModel:cursor_word_right()
  self:_jump_to(self:_word_right_of(self:get_cursor_pos()))
end

--- Select the word the character at (l, c) is in, as Ctrl+Left
--- and Ctrl+Right take words, the cursor at its end: a double
--- click. A character of no word changes nothing.
--- @param l integer
--- @param c integer
--- @return boolean --- whether it is a word's
function UserInputModel:select_word(l, c)
  local ch = string.usub(self:get_text_line(l), c, c)
  if not is_word_char(ch) then return false end
  local _, from = self:_word_left_of(l, c + 1)
  local _, to = self:_word_right_of(l, c)
  self:_select(l, from, l, to)
  return true
end

--- @param cs CustomStatus
function UserInputModel:set_custom_status(cs)
  if type(cs) == 'table' then
    self.custom_status = cs
  end
end

----------------
-- evaluation --
----------------

--- @return boolean
--- @return string[]
function UserInputModel:evaluate()
  return self:handle(true)
end

--- Clear the field; the history keeps nothing of it
function UserInputModel:cancel()
  self:reset()
end


--- The parser reports an error column as a BYTE offset, and
--- the cursor counts characters (doc/input_api.md, "Live
--- changes"), so the two need reconciling before the caret is
--- seated. An offset landing inside a character trims back to
--- that character's start, which is where the caret belongs
--- anyway. Same trim-and-retry shape as sanitize_utf8 above,
--- because utf8.len answers nil for a cut-short prefix.
--- @param line string
--- @param byte_c integer
--- @return integer
local function char_col(line, byte_c)
  if byte_c < 1 then return byte_c end
  local pre = string.sub(line, 1, byte_c - 1)
  local n = utf8.len(pre)
  while not n do
    pre = string.sub(pre, 1, -2)
    n = utf8.len(pre)
  end
  return n + 1
end

--- @private
--- @param ent InputText
--- @return Unparsed? --- what the text that fails to parse
--- comes to, when the evaluator's parser can say
function UserInputModel:_unparsed(ent)
  local p = self.evaluator.parser
  if not p or not p.unparsed then return nil end
  local parses, err = p.parse(ent)
  if parses then return nil end
  return p.unparsed(ent, err)
end

--- @private
--- On a reject, seat the cursor on the error position.
--- @param ent InputText
--- @return boolean ok
--- @return string[]|Error[]|InputText result
function UserInputModel:_apply_eval(ent)
  local ok, result = self.evaluator:apply(ent)
  if ok then return ok, result end
  local perr = result[1]
  if not perr or not perr.c then return ok, result end
  --- the parser's syntax says what the draft comes to: a
  --- failure seats the cursor before the failing character
  --- (IS3.4); any other answer is shown as it is, with no
  --- error (IS3.5)
  local said = self:_unparsed(ent)
  local failure = said and said.failure
  if failure then
    self:move_cursor(failure.l, failure.c)
    return ok, { failure }
  end
  if said then
    self:reformat(said.lines, said.cursor)
    return false, nil
  end
  local c = char_col(self:get_text_line(perr.l), perr.c)
  if c > 1 then c = c + 1 end
  self:move_cursor(perr.l, c)
  return ok, result
end

--- @param eval boolean
--- @return boolean
--- @return string[]|Error[]
-- on_text_entered (userInputController.lua submit chain) is
-- the "value ready" signal. See
-- doc/development/internals/user_input.md,
-- "Submit and cancel — widget-owned callback sequences".
function UserInputModel:handle(eval)
  local ent = self:get_text()
  local ok, result
  if ent:non_empty() then
    if eval then
      ok, result = self:_apply_eval(ent)
      if not ok then return false, result end
    else
      ok = true
    end
  end

  return ok, (result or ent)
end

----------------
--   error    --
----------------
function UserInputModel:clear_error()
  self.error = nil
end

--- One entry per screen row: a message's own line breaks
--- (\n, \r\n or \r) split it before wrapping (a failed
--- require lists a path per line), a tab becomes two
--- spaces, and bytes that are not UTF-8 show as U+FFFD.
--- @return string[]?
function UserInputModel:get_wrapped_error()
  if self.error then
    local e = { }
    for _, er in ipairs(self.error) do
      local s = string.scrub(tostring(er))
        :gsub('\r\n?', '\n')
        :gsub('\t', '  ')
      for _, l in ipairs(string.lines(s)) do
        table.insert(e, l)
      end
    end
    local we = string.wrap_array(
      e,
      self.visible.wrap_w)
    --- a notice (IS3.14) is its own one line
    if not self.error.notice then
      table.insert(we, 1, 'Errors:')
    end
    return we
  end
end

--- An error as the text it shows. A project's validator may
--- give a plain { msg = ... } table, which has no __tostring
--- of its own: it shows its message, with its line (and
--- column) when it has them.
--- @param e Error|string|{ msg: string }
--- @return string
local function position(e)
  if not e.l then return "" end
  return "L" .. e.l .. ":" .. (e.c and e.c .. ":" or "")
end

local function error_text(e)
  local mt = type(e) == "table" and getmetatable(e)
  local plain = type(e) == "table" and not (mt and mt.__tostring)
  if not (plain and e.msg ~= nil) then return tostring(e) end
  return position(e) .. tostring(e.msg)
end

--- @TODO support error[] and string[]
--- @param errors Error[]?
function UserInputModel:set_error(errors)
  self.error = nil
  if errors == nil then return end
  --- one error alone, not in a list, is a list of one
  local one = type(errors) ~= "table" or errors.msg ~= nil
  if one then errors = { errors } end
  self.error = {}
  for _, e in ipairs(errors) do
    table.insert(self.error, error_text(e))
  end
end

--- What a message is in the notice band: a notice says why an
--- action was refused and what would work; an error is a
--- parser's or a run's message. The band draws each in its
--- own colour.
--- @alias MessageKind 'notice'|'error'

--- Show a message in the notice band (IS3.14): a notice,
--- unless `kind` says it is an error. Each line of it breaks
--- between words at the field's width (the ruling "A notice
--- too long for one row wraps between words"). It changes no
--- state; the next key dismisses it.
--- @param msg any|any[] --- a text, an error, or a list
--- @param kind MessageKind?
function UserInputModel:set_notice(msg, kind)
  local w = self.visible and self.visible.wrap_w or 64
  local parts = msg
  if type(msg) ~= 'table' or msg.msg ~= nil then
    parts = { msg }
  end
  local rows = { }
  for _, part in ipairs(parts) do
    local s = error_text(part):gsub('\r\n?', '\n')
    local lines = string.lines(s)
    --- a message that ends in a line break has no row after it
    if #lines > 1 and lines[#lines] == '' then
      lines[#lines] = nil
    end
    for _, line in ipairs(lines) do
      --- a word wider than a row is left to the field's wrap
      for _, row in ipairs(string.wrap_words(line, w)) do
        rows[#rows + 1] = row
      end
    end
  end
  self.error = rows
  rows.notice = true
  rows.kind = kind or 'notice'
end

--- The kind of the message shown, nil when none shows. A
--- message shown another way than through `set_notice` is an
--- error.
--- @return MessageKind?
function UserInputModel:message_kind()
  local e = self.error
  if type(e) ~= 'table' or #e == 0 then return nil end
  return e.kind or 'error'
end

--- @return boolean
function UserInputModel:has_error()
  if self.error and #(self.error) > 0 then
    return true
  end
  return false
end

--- @param eval Evaluator
function UserInputModel:set_eval(eval)
  self.evaluator = eval
  self.label = eval.label or ''
end

----------------
-- selection  --
----------------
--- The draft's line and column of a cell on its wrapped row
--- `l`, column `c`: the row's place in its own line counts,
--- not the rows the lines before it wrap to
--- @param l integer
--- @param c integer
--- @return integer li
--- @return integer ci
function UserInputModel:translate_grid_to_cursor(l, c)
  local vis = self.visible
  local wt = vis.wrap_reverse
  if not wt[l] then l = #wt end
  local li = wt[l]
  local rank = vis.wrap_rank[l] or 0
  local len = string.ulen(self:get_wrapped_text_line(l))
  return li, rank * vis.wrap_w + math.min(len + 1, c)
end

--- @param c1 Cursor?
--- @param c2 Cursor?
--- @return Cursor?
--- @return Cursor?
function UserInputModel:diff_cursors(c1, c2)
  if c1 and c2 then
    local d = c1:compare(c2)
    if d > 0 then
      return c1, c2
    else
      return c2, c1
    end
  end
end

--- @param from Cursor?
--- @param to Cursor?
function UserInputModel:text_between_cursors(from, to)
  if from and to then
    return self:get_text():traverse(from, to)
  else
    return { '' }
  end
end

--- @param l integer?
--- @param c integer?
function UserInputModel:start_selection(l, c)
  local start = (function()
    if l and c then
      return Cursor(l, c)
    else -- default to current cursor position
      return Cursor(self:get_cursor_pos())
    end
  end)()
  self.selection.start = start
end

--- @param l integer?
--- @param c integer?
function UserInputModel:end_selection(l, c)
  local start         = self.selection.start
  local fin           = (function()
    if l and c then
      return Cursor(l, c)
    else -- default to current cursor position
      return Cursor(self:get_cursor_pos())
    end
  end)()
  local from, to      = self:diff_cursors(start, fin)
  local sel           = self:text_between_cursors(from, to)
  self.selection.fin  = fin
  self.selection.text = sel
end

function UserInputModel:release_selection()
  self.selection.held = false
end

--- @return InputSelection
function UserInputModel:get_selection()
  return self.selection
end

--- @return boolean
function UserInputModel:is_selection_held()
  return self.selection.held
end

--- @return InputSelection
function UserInputModel:get_ordered_selection()
  local sel = self.selection
  local s, e = self:diff_cursors(sel.start, sel.fin)
  local ret = InputSelection()
  ret.start = s
  ret.fin = e
  ret.text = sel.text
  ret.held = sel.held
  return ret
end

--- @return string[]?
function UserInputModel:pop_selected_text()
  local t = self.selection.text
  local start = self.selection.start
  local fin = self.selection.fin
  if start and fin then
    local from, to = self:diff_cursors(start, fin)
    if from and to then
      self:get_text():traverse(from, to, { delete = true })
      self:set_cursor(Cursor(from.l, from.c))
      self:text_change()
      self:clear_selection()
      return t
    end
  end
end

function UserInputModel:clear_selection()
  self.selection = InputSelection()
  self:release_selection()
end

--- Select from (al, ac) to (l, c), the cursor at (l, c); an
--- empty span selects nothing
--- @private
function UserInputModel:_select(al, ac, l, c)
  self.selection = InputSelection()
  if al == l and ac == c then
    self:move_cursor(l, c)
    return
  end
  self:start_selection(al, ac)
  self:move_cursor(l, c, 'keep')
  self:end_selection(l, c)
end

--- A movement with Shift held (the maintainer's ruling of
--- November 17, 2026): `move` moves the cursor as its plain
--- key does, and the selection runs from where it began, or
--- from the cursor, to where the cursor lands. While it moves
--- the selection is held, so that Up on the first row and Down
--- on the last go to the draft's ends.
--- @param move function
function UserInputModel:select_by(move)
  local sel = self.selection
  local al, ac
  if self:has_selection() then
    al, ac = sel.start.l, sel.start.c
  else
    al, ac = self:get_cursor_pos()
  end
  self.selection = InputSelection()
  self:start_selection(al, ac)
  self.selection.held = true
  move()
  local l, c = self:get_cursor_pos()
  self:_select(al, ac, l, c)
end

--- Select from the anchor (al, ac) to (l, c): a drag
--- @param al integer
--- @param ac integer
--- @param l integer
--- @param c integer
function UserInputModel:select_to(al, ac, l, c)
  self:_select(al, ac, l, c)
end

--- Remove the selection, as one step (IS6.6)
--- @return boolean --- there was one to remove
function UserInputModel:delete_selection()
  if not self:has_selection() then return false end
  --- a kind of its own: the deletion after it is a new step
  self:_record_edit('remove_selection', true)
  self:pop_selected_text()
  self:_note_edit()
  return true
end

--- @return boolean
function UserInputModel:has_selection()
  local s = self.selection
  return s:is_defined()
end

