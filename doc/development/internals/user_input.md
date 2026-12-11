---
description: How text/keyboard and pointer input actually work — routing, the dispatch chain, and the mechanism behind each guarantee
status: active
audience: developer
authored: llm
reviewed: none
---

# User Input — Implementation Overview

Input handling in Compy has two mostly independent layers: **text/keyboard input** (the input widget instances used across console, editor, and projects) and **mouse/pointer input** (mouse/touch channels a project can hook, plus mouse interaction with the input widget itself). Both run through the same project-route dispatch chain (`ProjectInputController`, "Keyboard Handling" below) while a project runs; what differs per channel is only which argument names the combo trigger (see "Mouse Input" below). This doc covers both, with mode-specific notes where the behavior differs.

For the project-facing usage guide (examples, the `show()` config table, the submit lifecycle from a project author's point of view), see [Compy Input API](../../input_api.md). This doc is the "how it works under the hood" narrative — routing, the dispatch chain, and the mechanism behind each guarantee. For the two-layer `love.handlers.*` vs `love.<event>` wiring underneath the gateway (§"Dispatch chain" below), see [Event Dispatch Layers](event_dispatch_layers.md).

---

## Two surfaces, one widget

The project-facing API has **two named surfaces**, and a maintainer reading anything below should
know which one a symptom came from before reading further (`../decisions/input.md`,
`D-SIMPLE-SURFACE`).

- **The precise API** — `compy.input.*`: `show`/`configure`/`hide`, the callback table, the
  lifecycle flags, `shortcuts` and `hooks`. Everything else in this document describes it.
- **The simple API** — four names on `compy` itself:
  **`compy.ask(prompt, highlighter, text, cursor)`**,
  **`compy.on_answer`**, **`compy.on_key`** and **`compy.unask()`**. A program that only asks a
  question never touches the `compy.input` namespace.

**The simple surface is a wrapper, and that is the load-bearing fact.** `ask` drives **the same
widget** the precise API drives — there is no second widget, no second state and no second event
path, so every mechanism below applies unchanged to a question asked with `ask`. What `ask` does is
write the precise API's own fields on the project's behalf, remember what it overwrote, and put it
all back when the question ends. Implementation: `consoleController.lua`, `build_simple_surface`.

What one `ask` writes, and reverts:

| written | reverted to |
|---|---|
| the four lifecycle flags, all **on** — a question disposes of itself however it ends | whatever the project had seated |
| `callbacks.on_text_entered` — boilerplate that concludes with the text | the project's own callback |
| `callbacks.after_cancel` — boilerplate that concludes with `nil` | the project's own callback |
| `hooks.keypressed` — the key stub behind `on_key` | whatever was there (normally nothing) |

Content and prompt are **not** reverted: they are the user's, and restoring them would be `show`
undoing itself.

**Three details that are decisions rather than mechanics**, each with a failure mode worth
recognising:

1. **The stubs read `compy.on_answer` / `compy.on_key` when they fire; they never capture them.**
   The read goes through the **live project environment**, not through the namespace table the
   closure was built with — `table.clone` copies fields and shares the metatable, and the project
   env is cloned twice *after* `compy` is seated, so a captured table would be the pre-clone one.
   That is `compy.before_exit`'s shared-slot oddity, and this is the place it was not repeated.
2. **Whether a question is armed is read off the installed stub**, not off a boolean. A question can
   be lost without concluding — a project that calls `compy.input.hide()` itself never answers — and
   a flag that outlived it would restore a stale configuration over the *next* question.
3. **A collision raises rather than chains.** `ask` refuses if `hooks.keypressed` is already set or
   the project defines `love.keypressed`, and says so naming the precise API. Nothing is blocked by
   refusing: a program that wants both builds it with `show` and its own hook.

**`on_key`'s return value is the whole design.** The stub passes through everything that is not
reportable — a bare modifier, and any key arriving as text (a single-character key constant, or
`space`, with neither Ctrl nor Alt held) — and for everything else calls `on_key(key, scancode,
isrepeat)`, LÖVE's own argument list. **Truthy consumes; falsey falls through to the widget**, which
edits exactly as it always does. So `ask` holds no list of the keys editing owns: `backspace` still
deletes because the program declined it, not because the framework knew what `backspace` meant.
Repeats are delivered, like typing; `compy.input.fn.ignore_repeat` is the opt-out.

**`unask()` concludes nothing.** It disposes, restores and returns. `on_answer(nil)` means *the user
abandoned the question*, and a program withdrawing its own question already knows — a callback that
could not tell the two apart would loop for anything that re-asks from `on_answer`.

---

## Text Input Widget

> "What differs is the configuration: decoration (prompt), initial text and callbacks responsible for evaluation, highlighting, and actions on submit/cancel"

`UserInputModel` / `UserInputController` / `UserInputView` form a shared widget reused in three contexts: the console REPL, the editor input strip, and project-created widgets. The widget is always the same code; what differs is the host evaluator and the controller handling the submission.

### Data flow

```
LÖVE2D textinput event
  → love.handlers.textinput (gateway)
    → console/editor route (default handler):
        ConsoleController:textinput (dispatches by app_state)
          → editor mode: EditorController:textinput
          → console mode: UserInputController:textinput
            → UserInputModel:add_text
              → updates InputText (cursor-aware string)
                → view re-renders
    → project route (while a project is 'running'):
        ProjectInputController:textinput
          → the three-consumer walk ("Keyboard Handling" below);
            the terminal consumer is the same
            UserInputController:textinput/add_text path
```

A project hooks `textinput` either via `compy.input.shortcuts.textinput[combo]` /
`compy.input.hooks.textinput` (the shortcuts/hooks consumers of the chain) or by
defining its own `love.textinput` — the pre-API shape, kept working by a
compatibility path that reinstalls the captured function as the seeded hook when
no explicit `hooks.textinput` is set (see "Keyboard Handling" below) — reaching
the widget is what happens only when nothing upstream consumes the event.

Text characters arrive via `love.textinput` (OS-processed, handles IME and layout, fires only for character-producing keys). Raw key events arrive via `love.keypressed` — but `keypressed` is **not** restricted to non-character keys: LÖVE2D fires it for every physical key, textual or not. Pressing `q` fires both `keypressed('q')` and `textinput('q')`. (LÖVE2D does not guarantee the relative *order* the two arrive in for the same physical key.)

The "keypressed = control channel, textinput = character channel" split used throughout this doc is therefore **compy's own convention, not a LÖVE2D guarantee**. Nowhere does compy's `keypressed` code filter out or ignore textual keycodes — it simply never gives `k` a match that means "insert this character" (see `UserInputController:keypressed` below: every branch checks `k` against a fixed set of named control keys, or a modifier + letter combo used as a *shortcut*, e.g. Ctrl+K). A bare `keypressed('q')` with no modifier held matches nothing and falls through untouched. All literal character insertion (`UserInputModel:add_text`) is reachable only from `textinput` handlers; the editor's keys that move **existing** text (not the pressed key) into the field, F2 and Ctrl+Ins, set it whole. The field has no system clipboard.

Every channel carries LÖVE's own argument list end to end, unchanged. LÖVE calls `love.handlers.keypressed` with `(key, scancode, isrepeat)`; the gateway keeps all three, and the project route forwards all three to every consumer — shortcut, hook and widget alike. A handler written as `love.keypressed(key, scancode, isrepeat)` therefore behaves identically once it is seeded as a hook, which is the point (D-LOVE-ARGS).

The console/editor route passes all three to `CC:keypressed` and from there to `EditorController:keypressed`; neither reads `scancode`. `isrepeat` tells them a key's press from its repeats. Each acts on a repeat only for a key whose table entry repeats (`model/editor/editorKeys.lua`, `model/input/consoleKeys.lua`: every key that reaches a natural stop when held, the editor's Enter and Ctrl+Delete included; the editor's Escape, Shift+Ins, Ctrl+Ins and Ctrl+J and the console's Enter act once per press, as do the reserved Ctrl+T and Ctrl+R, `model/input/reservedKeys.lua`), and only where the press reached it: each records the keys whose press reached it, which the key card also follows. The route has no widget step to thread them to — see "Keyboard Handling".

Shortcuts dispatch (the `compy.input.shortcuts` combo tables) does not gate on `isrepeat` — see "Key state" below.

### Multiline input

The input is not single-line. `Shift+Enter` inserts a newline (`line_feed()`). The cursor model tracks both line and column. Lines are stored as a `Dequeue<string>` in `InputText`. The view wraps long lines at `drawableChars` width through `VisibleContent`, which gives every line whose length is a positive multiple of `drawableChars` a permanent empty insertion row below it, whether or not the cursor is on that line (so a line's last row is `floor(len / w)` for every line). Because that row belongs to the same logical line, `WrapMark.places` marks the full row above it and the insertion row itself as continuation rows like any other wrap. It draws the cursor as a block on the cell at the cursor's column, with the character under it redrawn in the text's colour so that it stays readable. After the last character of a full row, the cursor stands on the first cell of the next screen row, and `End` (`jump_line_end`) moves to `len + 1` when the line's last character is on the cursor's row (otherwise to the last cursor position shown on that row). The cursor blinks as `blink` in the view configuration says (`enable`, `period`, `duty`; `src/view/input/cursorBlink.lua`; `src/main.lua` sets a 1.2 s period at half duty, xterm's and VTE's): it shows for `duty` of each `period` and is hidden for the rest, and a key press, a typed character or a click restarts the cycle and keeps it shown for one whole period. The blink's clock is the frame time `ConsoleController:pass_time` passes, so a test steps it with the fixture's frames; the raw event entries in `controller.lua` restart it. The console's and the editor's fields render every frame; a project's field renders when it changes and when its blink turns over (`UserInputView:draw`).

LÖVE has no multiline-text concept of its own; it only delivers discrete `textinput`/`keypressed` events, one character or one key at a time. Assembly is entirely compy's own: `UserInputController:keypressed`'s `newline()` local (`userInputController.lua:568-574`) calls `input:line_feed()` whenever Shift+Enter is detected — **unconditionally**. There is also no separate "keystroke assembly" buffer: `textinput` mutates the model's persistent text immediately and continuously, and Enter (a `keypressed`, not a `textinput`) is a purely discrete control signal that reads whatever the *current* buffer state is (`get_text()`) at the moment it fires. Nothing replays or buffers a keystroke history to reconstruct the submitted text; the live model state *is* the submitted text. True uniformly for console, editor, and the project's input widget (all three read `get_text()` at submit time).

**`set_text` normalises both spellings, and the cursor is the reason.** `UserInputModel:set_text`
accepts a string or a list of line strings, which the project-facing guide documents as one shape
with two spellings, so both are normalised identically: `string.lines` is polymorphic over
`string | string[]` and delegates a list to `string.split_array`, which splits each element and
explicitly preserves empty ones. `set_text("a\nb")`, `set_text({"a\nb"})` and `set_text({"a","b"})`
all produce the same two lines and the same cursor.

**The rule is the same one the UTF-8 sanitisation on this path serves**, and it is ratified as
**D-CONTENT-NORM** (`../decisions/input.md`): the cursor addresses content as `(line, column)`, so
content that is not normalised makes that address ambiguous. Invalid bytes leave a column's *length*
undefined; a newline inside a line leaves its *position* undefined — the caret could sit past a line
terminator. Both are normalised at the same seam for the same reason, and neither is a convenience.

**Structurally this is one path, not two branches that agree.** `normalized_lines` takes either
spelling and returns the lines; `set_text` stores them and seats the cursor. The decision's
structural half is that per-spelling branches which each decide what to normalise **drift apart** —
which is precisely what had happened, UTF-8 being sanitised on both spellings and newlines on only
one. An unsupported value normalises to nothing and leaves content standing, as both branches did.

**A dead cursor call went with the unification.** The string branch called `_update_cursor(true)`
and the list branch did not, an asymmetry inherited from the commit that first wrote the function
(`472c6bba`) — where `jump_end()` already ran unconditionally afterwards. `_update_cursor` sets
`cursor.c` from the line at the *old* cursor index in the *new* text and `cursor.l` to `#t`, so its
result is incoherent by construction, and `init_visible` plus `jump_end` then overwrite both the
cursor and the visible range it moved. The call had **never** had an effect on this path, which is
why the branch lacking it behaved identically. Deleted at `BUG-02-01`, mutation-tested first.

**`_update_cursor` itself stays, and it is not sound** (corrected 2026-09-01, same day: an earlier
version of this paragraph said `_set_text_line` and `clear_input` "call it live, and there the line
it reads is the line it just wrote" — both halves are wrong). Its intent is *seat the caret at the
end of the content*, which it satisfied when the input was single-line and `self.entered` was a
string; the multiline migration made it index a list and measure `t[cl]` — the line the caret was
on — while setting `.l` to `#t`. `_set_text_line` writes line `ln`, which need not be either.
Today nothing observes this: `_set_text_line`'s call is guarded by `if not keep_cursor` and all
seven of its callers pass `true`, so it is unreachable, and `clear_input`'s content is empty, where
every line measures zero. Filed in `../technical_debt/input.md`, *"`_update_cursor` measures the
column on the wrong line"*, with the repair-vs-delete call left open.

**The list branch did not always split.** Until 2026-09-01 it stored each element verbatim, so
`set_text({"a\nb"})` produced one line holding a raw newline that the model counted as an ordinary
character — three characters long, caret positions `1..4`. The defect was **pre-existing** (at this
branch's base the list branch is `InputText(text)`, with no split and no sanitise) and unreachable
from in-tree code, every caller passing a raw string or `string.lines(…)`; what this feature added
was the per-element sanitise pass and the surface that let a project reach the branch at all. It is
recorded because a reader meeting the old shape in an older tree needs to know why the two branches
no longer differ. The `add_text` path never had the split, having normalised with `string.unlines`
at the controller before it reaches the model.

The console's input view is `input_max = 14` lines high; the editor's field shows at most 8 rows, half the rows it shares with the document view; a program's field shows at most 14, or the `max_rows` its program gave (`UserInputModel:set_max_rows`, applied by `configure_core`). All are display limits only — the model holds every line, and the field scrolls to its cursor. `input_max` is also the editor's block size limit, so a block at the limit is taller than the editor's field (see `editor.md` — *Three heights* and *Monster Blocks*).

### Selection

A field selects a part of its draft, without a clipboard (the maintainer's
ruling of 2026-11-17, which changes "Selection is off until the clipboard is
designed" in part). Shift with each movement key of the field's table
(`model/input/fieldKeys.lua`, the `select` entry: Left, Right, Ctrl+Left,
Ctrl+Right, Home, End, Ctrl+Home, Ctrl+End, Up, Down) runs that movement through
`UserInputModel:select_by`, which holds the selection from where it began, or
from the cursor, to where the cursor lands; Up on the first row and Down on the
last go to the draft's ends and recall no history. Ctrl+A (`select_all`, once
per press) clears any selection, jumps to the draft's start, and runs `jump_end`
through `select_by`, selecting the whole draft with the cursor at its end (and
selecting nothing on an empty field). A press in the field places
the cursor and clears the selection; a drag from it selects
(`UserInputController:mousemoved`, `select_to`) while the button is down, and
its release selects to where the last move went (see "Input widget mouse"
below). Shift+click selects from where the selection began, or from the cursor,
to the cell clicked, and a drag from that press goes on from the same place; a
Shift+click there leaves no selection. A double click selects the word under the
pointer, as Ctrl+Left and Ctrl+Right take words (`select_word`), the cursor at
its end; on a character of no word it is a click. No triple click, and no drag
by words. Backspace, Delete, Ctrl+Backspace, Ctrl+W and Ctrl+K remove the
selection alone (`delete_selection`), one step on the field's undo, whose
snapshot keeps the selection so that Ctrl+Z brings it back with the text. Typing
(`add_text`) and a line break replace it in two steps, the removal and then the
typing as a run of its own from its first letter, so that the first Ctrl+Z gives
back the draft without the typing and the second the selection. Whatever
replaces or rewrites the text clears it (`set_text`, `reformat`, history
recall); a plain movement clears it (`move_cursor`, and `cursor_vertical_move`
at the draft's edge too) and then moves as it always does, and Alt+Shift+Up/Down
clears it before it moves the cursor's line; Escape and Enter keep their
meaning. One key keeps one meaning with or without a selection, as the classic
text-mode editors do (the rulings of 2026-11-17). The view draws a selected cell
in the draft's own lines and columns (`render_input`, `is_selected`), over a
wrapped line's mark; beside a selection the cursor is a bar at its cell's left
edge, so that the selected cell it stands on stays seen. Nothing copies, cuts or
pastes.

A click on the input widget places the cursor, in every field: the console's, the file editor's and a project's (the project route passes `love.state.user_input_controller` as its widget, so there is no project-specific translation path). `UserInputController:_point` asks `UserInputView:cell_at` for the cell under the point: the draft's wrapped row, counted from 1 downward with the field's visible offset added, and the column, or nothing outside the rows the field shows; `UserInputModel:translate_grid_to_cursor` turns that cell into the cursor's line and column.

### Error state

An error or a notice is shown one of two ways, chosen per field by
`model.message_band`.

- **The notice band** (the file editor's field, `model.editing`, and the
  console's, seated by `UserInputController:messages_above()`): the message
  shows in a band directly above the status line, over the last rows of what
  is above it, which are not moved or laid out again (`UserInputView:draw_notice`,
  called by `EditorView:draw_message` on the document view's row grid and by
  `ConsoleView:draw` on the output's). The field and the status line stay as
  they are, the draft and its cursor shown, a syntax failure red from the
  failing character (IS3.4). `UserInputModel:set_notice(msg, kind)` stores it:
  each line of the message breaks between words at the field's width, and
  the band shows three rows at most, the last cut with `…`
  (`UserInputView:notice_rows`). Its kind is `'notice'` (a refusal or a hint,
  in the status line theme's `warning` colour) or `'error'` (a parser's or a
  load's message, in the error colour); `set_error` on such a field stores an
  error (`UserInputController:set_error`). In the console the band holds only
  what concerns the line being typed: why it was not taken, and the hint that
  an unfinished statement takes Enter as its next line; what a line that ran
  did is said in the output (`console.md`, "Console Input Evaluation"). The message blocks nothing: the
  next key or character dismisses it and does its usual work, Enter and
  Escape included; a modifier, a lock or a system key alone leaves it
  (`Key.is_lone`). A character that arrives before its key press dismisses it
  and is typed once. In the editor `EditorController:_held_back` applies
  this, and F1 leaves it too; in the console `ConsoleController:keypressed`
  and `:textinput` do (the ruling "The console shows an error as the editor
  does"). The key card covers the band while it shows.
- **In the field's place** (a project's widget): the message covers the
  input, under an `Errors:` header, and the input is locked — text input and
  most keys are ignored until the error is cleared. Cleared by: Enter, space,
  or arrow keys. Each line of a message is wrapped on its own, a tab shows as
  two spaces, and a message taller than the input area shows its first rows
  and ends in `...` (`UserInputModel:get_wrapped_error`,
  `UserInputView:render_error`).

### Evaluator and validation

Each `UserInputModel` has an `Evaluator` that runs on submit:
- **Console**: `LuaEval` — metalua parse, validates Lua syntax before accepting the submit
- **Editor input (Lua file)**: `LuaEditorEval` — same as LuaEval but adds 64-char line length validator
- **Project widgets**: the internal plain evaluator (`Evaluator.plain`, chosen at
  construction) plus project callbacks for validation and display

**A project supplies functions; it never supplies the evaluator.** The two are easy
to conflate and the distinction is enforced, not merely stated: there is no
`evaluator` key on `show`/`configure` — the config table is closed and would raise —
`set_eval` is not on the `compy.input` surface, and `consoleController` **withholds**
`InputEvalText`, `InputEvalLua`, `ValidatedTextEval` and `LuaEditorEval` from
`project_env`, which starts as a clone of the application environment carrying them.
What a project configures is the `validator` (runs at submit, receives `string[]`,
returns `true` or `false, Error[]`) and the `highlighter` (display only). The
evaluator decides what a submit *means* for the widget; those two are the project's
hooks into it. Both are handed the field's own lines to read. A callback that changes
that table in place goes around the model's change path (`text_change`: the rewrap of
the visible rows, the highlight memo, the count of changes a held drag checks) and the
edit history, and is unsupported.

Host evaluators can validate during editing. The project widget's public
validator runs at submit and receives `string[]`; it returns `true` or
`false, Error[]`. Each error may also be a string, or a plain `{ msg = ... }`
table (with `l` and `c` when it has a position), and shows by its message.
`LuaHighlighter`, `LuaSyntaxValidator`, and
`LineValidators` are the only evaluator-derived helpers exported to a project.

### Cursor manipulation and "reset" — three API layers, now all connected

Cursor access exists at three layers. **Model** (`UserInputModel`) has the full primitive surface
(`cursor_left/right`, `move_cursor`, `jump_home/end`, `jump_line_start/end`, `get/set_cursor_pos`,
`set_cursor(c)`) — used internally by the model's own `keypressed` handling in response to
arrow/Home/End. **Controller** (`UserInputController`) exposes a narrower passthrough plus a
clamped 2D mover: `get_cursor_info`/`get_cursor_pos`/`set_cursor(Cursor)`/`jump_home`/
`set_cursor_pos(line, col)` — the last one (`userInputController.lua`, `set_cursor_pos`) computes
its own clamp against line/text length rather than relying on `move_cursor`'s
fallback-to-previous-position behaviour. **`compy` (project-facing)** now has its own surface on the input widget:
`compy.input.get_cursor()` / `set_cursor(line, col)` / `get_text()` / `set_text(text[, keep_cursor])`
(`consoleController.lua`, `build_widget_api` — named rather than cited by line, which drifts) —
**the two reads return `nil` while hidden** (a plain "nothing to report" read, not a refusal, so
neither warns); `set_cursor`/`set_text` no-op **and warn** while hidden. `get_text` answers one
string with `\n` between lines — `on_text_entered`'s spelling, and the one `set_text` takes back
unchanged; `''` when the widget is shown and empty, which is how a project tells *nothing typed* from
*nothing to report*. **It is the only read of the content outside a submit**, and until it was added
(2026-09-03) there was none: the surface wrote content and never read it, so a project could not
save what the user had typed.

Several call sites manipulate the cursor programmatically (i.e., not as a direct
response to a cursor-movement keypress). The editor has the most, all through
**`input.model` directly, bypassing the controller**: `EditorController:_handle_submit`
(`move_cursor` to the position before the failing character when a submission does not parse, and
`reformat` with the syntax's cursor when the syntax returns the draft to show),
`edit_block` (`jump_end` after a block is loaded or reloaded), and in
`src/controller/editorReuse.lua` the undo timeline's restore of a saved draft and its cursor, the
copy and cut of a block into the draft, and the reformat of a kept draft, which maps the cursor
onto the formatted text (`model.input.cursorMap`). One more is in the model itself,
`_apply_eval`, which seats the caret on the error position when an evaluation is rejected, or
shows the draft and cursor its parser's syntax returns for a draft that goes on (`unparsed`), and
the last is the project-facing `compy.input.set_cursor`/`set_text` above. The console never
touches it programmatically.

The model also changes cursor coordinates in `_update_cursor` and
`_advance_cursor`. Shift+Enter splits the logical line and sets the new
cursor before refreshing the wrapped display.

**`_apply_eval` is the site that converts units, and it is the reason the census is worth keeping
accurate.** It is fed by the Lua parser, which reports an error column as a **byte** offset, while
every cursor position in the input subsystem is a character position — so it converts at the door
(`char_col`) rather than handing the raw value on. It was missed by a sweep that enumerated
everything *reading* the cursor bound and not everything *feeding* it; see
`text_encoding.md`, *"Byte offsets arrive from outside; convert them at the door"*, and the debt
register's error-highlight entry
for the other consumer of the same value. `UserInputModel:set_cursor(c)` is a raw, **unvalidated** assignment
(`self.cursor = c`) — safe because every caller supplies a pre-validated `Cursor`; the project path
instead routes through `UserInputController:set_cursor_pos`, which clamps rather than trusting the
raw model setter with an arbitrary project-supplied pair.

**An initial cursor position — one of the setup parameters the widget was required to accept,
alongside initial text, highlighter, validator and prompt label — is implemented at the controller
layer, not the model's.**
`UserInputModel.new(cfg, eval, custom_label)` (`userInputModel.lua:45-63`) still hardcodes
`cursor = Cursor()` — always `(1, 1)`, no cursor constructor parameter — but an activation
(`open_widget`) applies a `cfg.cursor = {line, col}` via `set_cursor_pos` after `text` is applied.
A forced `show` takes that same path, so it seats `cursor` like any other activation; repositioning
a session you are *not* re-activating is `compy.input.set_cursor`'s job.

"Reset the widget" is four bespoke, mutually inconsistent mechanisms, not one shared primitive:

- **console** — Escape empties the line, which the history does not keep (it
  holds only lines that ran), and Ctrl+L clears the terminal and the rows it
  keeps, and nothing of the field;
- **editor** — Escape during an edit (`cancel_edit`: the draft and the replacement target go),
  and `input:clear()` whenever a file is opened, stepped back to or closed;
- **a project** — no single call. `compy.input.clear()` empties content and cursor and
  `configure{ prompt = … }` sets the prompt, but nothing combines them into a session reset.

Carried as-is; not touched by this pass.

---

## Keyboard Handling

The project route runs a per-event chain, a dumb three-consumer walk,
each consumer tried only if the previous one returns falsey —
`shortcuts[event][combo]` → `hooks[event]` → the widget — stopping at
the first that consumes. Enter and Escape are ordinary participants in
that walk, shadowable like any other combo (see "Submit and cancel"
below); the widget's own participation is decided by its *shownness*,
not a return value, with the hidden-check *internal* to the widget
itself.

### Dispatch chain

```
love.handlers.keypressed (k, scancode, isrepeat)
  → global shortcuts — controller.lua
    → love.keypressed — the active route
      ├─ console/editor (the default handler):
      │    → input widget shown (except inspect):
      │        UserInputController:keypressed
      │          (k, scancode, isrepeat)
      │    → else ConsoleController:keypressed
      │        → if editor state: EditorController:keypressed
      │        → else: console key handling
      │          → history navigation (Up/Down at the
      │            field's first/last row)
      │          → UserInputController:keypressed
      │          → Enter → ConsoleController:evaluate_input
      └─ project run: ProjectInputController — the free function
           `dispatch(shortcuts, hooks, widget, event, trigger, ...)`
           (projectInputController.lua), same shape on
           keypressed/keyreleased/textinput:
           1. compy.input.shortcuts[event][combo]  (project
                shortcuts; per-event tables, normalising —
                D-COMBO-TABLES)
           2. compy.input.hooks[event]  (one hook per event,
                seeded once at activation with the project's
                captured love.* handler where unset — no
                per-event precedence re-resolution — D-HOOKS-SEEDED
                revised)
           3. the widget (UserInputController) — terminal;
                consumes whenever it is shown (its own internal
                `self.shown` flag via `is_shown()`), skipped
                (and reports not-consumed) when hidden
         Truthy at shortcuts/hooks, or shown at the widget,
         consumes (stop); falsey/hidden falls through — and a
         SEEDED hook (one captured from the project's own
         love.*) consumes unconditionally, D-HOOKS-SEEDED's
         2026-09-08 amendment.
           → nobody consumed: nowhere while the program can
             act (can_act), but the output's scrolling keys and
             the wheel, which scroll the console's output
             (ruling 1.1); once it can act no more, the route
             is released and the event is the console's
             (Controller._defaults[event]; the two derived
             clicks have no console default and go nowhere)
```

**The last line is a repair, not a tier.** The walk is still three consumers; what changed is that
its verdict is now read at the binding site instead of discarded, so a project that consumes nothing
leaves the prompt below it live — which is what the PR base did per channel. The gate, the
ten-against-twelve caveat and the one deliberate narrowing are in
[`event_dispatch_layers.md`](event_dispatch_layers.md), *"What becomes of an event nobody
consumed"*; the regression it pays is [`../technical_debt/input.md`](../technical_debt/input.md),
`T-ROUTE-EATS-UNCONSUMED`.

`app_state == 'starting'` is never observed by any input path: `main.lua`'s `love.load()` sets it, then flips it to `'ready'` a few lines later — both synchronously, before LÖVE's event pump runs, so no `love.handlers.*` entry point can ever see the `'starting'` value.

Global shortcuts are answered in `love.handlers.keypressed` before anything
reaches the active route's controller. (`setup_callback_handlers` also logs
`Harness input marker #1` once at startup, and `handlers.keypressed` logs
the next number on each non-repeat `'copy'` press without reserving or
swallowing the key.) They live in `RESERVED`
(`controller.lua`, in `setup_callback_handlers`): a **second, privileged combo
table** keyed per event, structurally separate from a project's
`compy.input.shortcuts` — same shape, consulted before any route exists, never
overridable by one, and consuming its key for the whole press: the route sees
neither its press, its repeats nor its release (`decisions/input.md`,
D-RESERVE-TABLE's note of 2026-11-16). Every other key's repeats and release go
to the receiver of its press, the route in force at the press, decided as the
press is handed over (`receivers`, `hand_press`, `route_owner`; a mouse button
and a touch by the same record and path), and to no one once it is gone. The
receiver is recorded before the press's handler runs, so a release the handler
raises itself finds it; the console replaces it only when the route handed the
press itself to the console, which a per-press token (`handing`) marks and a
nested event cannot. A release a paused program is owed comes at its
`continue()` (`owed_releases`), until one of them asks for a stop or a run or
leaves the program nothing to act with. A known limit: an error that escapes a
console handler during a press's hand-over (a program's own error is caught
inside the route) leaves `handing` set; the next hand-over saves and restores it
without reading it, and the next call of the same event outside a hand-over
takes it (a key repeat, which reaches the route through `follow`, takes a stale
key press's). No wrong delivery follows from it: no record points at the stale
token any more, so marking or taking it changes no receiver. Its keys are
canonical combo strings: `ctrl+pause` suspends, `ctrl+q` stops the run and
returns to the console with the project still open (from the file editor it
leaves the editor; in the console with no run it does nothing), `ctrl+r`
restarts a live program from its entry point (the predicate `program_live`
Ctrl+Q's stop asks too; with none it does nothing, playback apart), `ctrl+t`
quick-switches between run and edit, `ctrl+alt+p` / `ctrl+alt+shift+p` start and
stop the profiler, and bare `f10` cycles the FPS-overlay corner. In the console,
idle, running or paused, `f12` shows the next view and `shift+f12` shows the
previous one. In the editor, in playback and between a pause's request and the
pause (`snapshot`) the gate consumes both chords without changing the view.
`ctrl+escape` (quit) is the one reservation living on the release side,
in `RESERVED.keyreleased`, not keypressed: it is
decided at Escape's press, with Ctrl held then, and acts on Escape's release
whatever is held by then (`owed`). The glyph of a reserved chord, which the
device sends as text before or after the press (`Ctrl+R`'s `r`), reaches no
route: `handlers.textinput` drops it before the project's shortcuts and hooks
are offered a chord's glyph. Each entry is a function that also checks the state
it applies in — the project- and console-management ones no-op in playback
(`cfg.mode == 'play'`), the profiler three are reserved only in a profiling
build (`love.PROFILE`, which `conf.lua` sets before the gate is built), so
elsewhere a program receives F10 and the two profiler chords — which is why the
project guide's table carries a "when" column.

Each of these matches its modifier set **exactly** — the modifiers it names held, and no other (`decisions/input.md`, D-EXACT-RESERVE). Since a reservation is looked up by the canonical combo string built for the event, that exactness is a property of the representation: a string equality cannot tolerate an unnamed modifier. "Intercepted" describes what the gate may *claim*, not what passes through it: every keypress enters here; one the gate does not claim is forwarded to the route unchanged, and a claimed one is not: its key, with its repeats and release, is the gate's for the whole press, Ctrl+Escape's Escape included.

Ctrl+S in the **editor** shows both halves of that. The chord reaches the gate
like any other; the gate holds no reservation for it and forwards it to the
route, where `ConsoleController` hands it to the editor, whose key table
(`src/model/editor/editorKeys.lua`) names neither `ctrl+s` nor `ctrl+shift+s`:
**nothing acts on either**, so the key is **unclaimed** rather than reserved
(`../decisions/input.md`, D-EXACT-RESERVE and its notes). Deciding that inside
the route is the point: it is the editor's business, and the gate has no opinion
on it. A reserved chord consumes its key; an unclaimed key reaches the active
route.

The gateway (`love.handlers.*`) routes on the **active route** and nothing else: widget presence is not a routing condition, so the active route's controller always receives the event. The project route runs the three-consumer walk above: the project's captured `love.*` handler auto-provisions as the seeded hook (once, at the run's activation, never again at `continue()`, which passes no handlers to seed — seen even while the widget is shown, only when the project set no explicit `hooks[event]`; an explicit hook always wins), **consuming its channel** where an explicit hook would fall through on falsey (D-HOOKS-SEEDED, *"a seeded handler consumes"*), so the widget below a captured handler receives nothing, and the widget is the terminal consumer with its hidden-check *internal* (`is_shown()` reads a strictly-internal `self.shown` flag; the widget no-ops while hidden, so a hidden widget mutates nothing without any external gate). The console route reaches its widget by a plainer path: each console channel forwards straight to `ConsoleController`, which calls its own widget instance (`consoleController.lua`, `textinput` / `keyreleased`) — it consults neither `love.state.user_input` nor the widget's shownness, because it owns that instance outright. The widget is never a routing destination of the gateway and never the active route.

**One lifetime for every channel the project route occupies.** Keyboard, text,
pointer and the derived clicks are installed together at run start
(`occupy_input`) and released together at the project's stop, when
`stop_project_run` reinstalls the console's own handlers through
`set_default_handlers`. The `'running'` → `'ready'` transition releases
nothing: a non-blocking project that returns (no `update`/`draw` hooked) drops
to `'ready'` and keeps every channel, so its widget's submit/cancel and
any pointer hook keep working.

`Controller.release_keyboard_route` exists for one case only — defensive cleanup
when a project raises at top level (`consoleController.lua`, `run_project`'s
failure branch). `occupy_input` is only reached after a successful top-level
run, so in that branch there is usually nothing to disconnect; it is not a step
of the normal lifecycle.

`Controller.user_is_interactive()` — `love.state.user_input ~= nil or
user_pointer`, the latter set when a project installs any pointer/click handler
and reset in `set_default_handlers` — gates exactly one thing: `love.quit`
treats `'ready'` **plus** interactivity the same as `'running'`, so the
project's own quit (`love.event.quit`) stops it back to the console instead of
quitting the app. An idle console in `'ready'`, with neither a widget nor a
pointer hook, falls through and the app quits. `Ctrl+Esc` quits the app in
every state.

`ProjectInputController` carries no per-event "am I still running?" guard: once
`stop_project_run` re-points `love.keypressed` and friends at the console, the
route is simply unreachable, so there is nothing to guard between events.

### inspect mode — the console owns every channel

**`inspect` mode overrides all of the above.** While `app_state == 'inspect'` (a paused/broken-into project), the console REPL owns every input channel and a project-set widget is not honoured, regardless of the routing described above. The mechanism is two things at once. Events: `ConsoleController:suspend()` physically swaps `love.keypressed`/`textinput`/`draw`/`update` back to the console's own functions through `set_default_handlers`, rather than short-circuiting them, so every `love.handlers.*` entry point reaches the console's default handler. Drawing: `get_user_input()` (`controller.lua`) returns `nil` unconditionally while `app_state == 'inspect'`, and both of its call sites are draw paths, so the widget is not painted either. The console additionally runs the *paused project's own* environment while inspecting: `get_effective_env()`/`evaluate_input()` select `project_env` (not the console env) when `app_state == 'inspect'`, so REPL input mutates the paused project's globals — a live debugger console, not a separate idle console. This behaviour is carried as characterized status quo, not a ratified contract — its shape under a future console/editor migration is an open call for the owner, not settled here.

### A chord's own glyph: stopped at the gate

On the device a Ctrl+key or Alt+key chord also sends the key's glyph as
`textinput`, before the `keypressed` (the Compy input quirks 1 and 3); on a
desktop, where it surfaces, it comes after. `Key.chord_text(t)`
(`util/key.lua`) is the one statement of what that glyph is, and
`love.handlers.textinput` (`controller.lua`) is the one place that asks it:

- **Console route** (console, file editor): the text is dropped.
  `ConsoleController:textinput` and `EditorController:textinput` carry no
  modifier test of their own, and a message is not dismissed by it.
- **Project route**: `ProjectInputController:chord_text` runs tiers 1 and 2
  (shortcuts, hook), which the input API promises every text event, and
  stops: the widget does not type it and it does not fall through to the
  console.

The rule reads the device, like every modifier read (D-ASK-THE-DEVICE): Ctrl or
Alt held makes the text a chord's, unless the keys held are AltGr. On Android
(`love.system.getOS() == 'Android'`), which a Compy runs, no key is AltGr. On a
computer (Linux, Windows), where people run the IDE with their own keyboard
layouts, AltGr composes text and is the right Alt key: `ralt` alone, and on
Windows, which reports AltGr as left Ctrl plus `ralt`, those two as well. With
the left Alt or the right Ctrl held as well, or on Linux the left Ctrl, the keys
are a chord. A chord's stray glyph
exists only on the device: a computer's SDL sends no text for a Ctrl or Alt
chord, so every character that arrives under AltGr is typed, whatever it is (the
French `us-alt` layout types `6` through AltGr). `altgr()` in `util/key.lua` is
the one place that decides by platform. The text itself and the order of text
and key press do not enter the rule, which is why it holds in both orders.

A key pressed under AltGr belongs to typing, so AltGr is no Ctrl and no Alt: on
a computer `Key.ctrl()` and `Key.alt()` answer false while `altgr()` holds, and
the key's combo names neither. No Ctrl or Alt chord fires from such a key press,
whether reserved, the console's, the file editor's, a field's or a project's; a
combo without them does, so AltGr+F12 is F12, which the gate reserves. A key
press under AltGr whose combo the gate does not reserve goes the project route's
usual way: a project's shortcut for its combo can take it before the hooks see
it. The simple API's `on_key` (`arrives_as_text`, `consoleController.lua`)
reports every key pressed with Ctrl or Alt held; a printable pressed under AltGr
is not one of them.

One text source bypasses the gate: the web build's synthesised space
(`UserInputController:keypressed`), which asks `Key.chord_text` itself.

### Key state: modifier reads and `combo_string`

Modifier state is read from the device. `Key.ctrl()` / `Key.alt()` /
`Key.shift()` (`util/key.lua`) are `love.keyboard.isDown` over the
left/right pair of one modifier (Ctrl and Alt not while AltGr is held, as
above), and they are the single source of held-modifier truth in dispatch
(`../decisions/input.md`, D-ASK-THE-DEVICE). The framework maintains no held-key table of its own:
there is no accumulated model to go stale when a release never
arrives, and so nothing to reconcile against the device afterwards.

`Controller.combo_string(k)` serialises a key event into a canonical
combo string. It asks the device about each modifier row of
`Key.mod_triples` in fixed precedence order — `ctrl`, `alt`,
`shift` — prepends the generic name of every row that is
held, then appends the triggering key. Left/right fold to the
generic name here (`lctrl`/`rctrl` → `ctrl`, etc.), which is the
only place the fold happens at dispatch. A key with no held
modifiers serialises to just the key name.

```lua
-- left ctrl held, s triggers  → "ctrl+s"
-- left alt + shift held, f4   → "alt+shift+f4"
-- escape with nothing held    → "escape"
```

There are three rows, not four: `gui` is not a modifier
(`../decisions/input.md`, D-THREE-MODS), so `lgui`/`rgui` are
ordinary key names and reach the builder as triggers like any
other key.

`Controller.any_mod()` answers "is any modifier held at all" and is
the cheap pre-check the **triggerless** lookup runs first: a pointer
event has no key to name, so its shortcut is a modifier class and is
serialised with `'*'` in the trigger position — an unmodified
`mousemoved` therefore builds no string and allocates nothing.

Neither function takes a held-key table any more; both ask the
device themselves. The matcher is consequently **not** source-blind
— it cannot be driven by a synthetic table, and a test that proves
it patches `love.keyboard.isDown` instead.

Both surfaces are consumed by the free-function `dispatch`
(`projectInputController.lua`, "the three-consumer walk", called from
`ProjectInputController:_dispatch`), which serialises every
project-route keyboard/text event with `Controller.combo_string`
and looks the result up first against `compy.input.shortcuts.<event>`,
then `compy.input.hooks[event]`. Downstream consumers — shortcuts,
hooks, and the widget, project code included — receive LÖVE's own
argument list and nothing added (D-LOVE-ARGS); a consumer that wants
modifier state asks the device for it, and so does a project that
*renders* held state, since `love.draw` has no event argument to
consult (`examples/keyboard` draws shifted key labels this way).

**The clock this answers on, and the error it accepts.** A device
poll reports what is held *now*. LÖVE pumps the whole event queue
and then dispatches its events one at a time, so a poll taken while
dispatching the first of several queued events reports the state
after the last: with a press and a release queued in the same frame,
the combo built for the **press** can already see the key released.
That error is accepted (D-ASK-THE-DEVICE). It is bounded by one frame's
batch and gone on the next read, whereas a tracked set's staleness
persists until some later event happens to correct it — and the only
way to detect that drift is to compare the set against this same
poll, which makes the poll the authority either way.

The whole keypressed path hands the widget LÖVE's own
`(key, scancode, isrepeat)` — the widget is included by design
(one signature across the path) — but only on the project route;
see "Data flow" above for what the console route narrows. Dispatch
never gates on `isrepeat`, so a shortcut fires on **every** repeat
and not only on a fresh press. A binding that wants fresh-only
wraps itself: `compy.input.fn.ignore_repeat`
(`../decisions/input.md`, D-IGNORE-REPEAT) is a convenience for the
binding to apply, deliberately not a rule the tier enforces.

### Console-specific keys

- **Ctrl+Up/Ctrl+Down, PageUp/PageDown, Home/End with an empty field, and
  Ctrl+PageUp/Ctrl+PageDown**: scroll the output over its kept rows, a row, a page of 15 rows
  with one carried over, and to the oldest or the newest row; they recall nothing and leave the
  field's text and cursor as they are. With text in the field, Home and End are the field's own
  keys, and Ctrl+PageUp and Ctrl+PageDown go to the oldest and the newest row (the
  maintainer's ruling of November 17, 2026). Typing and every other key leave a
  scrolled view where it is; Enter on a line that runs brings the screen back. See
  `console.md`, "The Output and Its Kept Rows", for everything that does.
- **Up/Down at input boundary**: history navigation, through the widget's `on_limit_reached`
  (below). The walk is the classic shell's (`model/input/history.lua`): the entries are the lines
  that ran, and walking never changes one. Up from the line being typed keeps it in a slot below
  the newest entry, and Down past the newest brings it back; Down on it does nothing. An edit to a
  recalled line is kept for that entry while the walk moves away and back. A line is stored when
  it is accepted: `evaluate_input` calls `remember` once the line parses and loads, before it
  runs, so a line that fails while running is stored; a program's widget stores in `submit_flow`
  once its validator takes the line. Storing a line, or a cleared field (Escape, or any line that
  ran, error or not), ends the walk and forgets the kept line and every edit. A line the syntax refuses, or a
  draft it continues on a new line, is not stored and leaves the walk as it was. A recalled line
  shows with the cursor at its end. An empty or blank line is no entry, nor is a line equal to the
  newest entry, every line of it compared exactly (the ruling "The history skips a repeated
  line"); it ends the walk all the same.
- **Enter** (no shift): submit → `evaluate_input()`
- **Ctrl+L**: clear the terminal output and the rows it keeps
- **Shift+Enter**: insert newline in input (multiline expression)

These are interpreted by `ConsoleController` itself (console-mode-specific dispatch), not the
generic controller — see the dispatch chain above: the console/editor route forks in
`ConsoleController:keypressed` before any of this runs.

**The "limit reached" boundary signal used to travel two independent paths; the return-value one is
retired (D-EDIT-CALLBACKS).** `cursor_vertical_move`/`is_at_limit` return `true` at a boundary, but
`UserInputController:keypressed` no longer threads that out as its own return value at all — the
method returns nothing now. The sole notification path, for every consumer, is the widget's callback:
the same boundary check calls `self.callbacks.on_limit_reached(dir, scope)` directly from inside the
widget itself (`emit_limit`, `userInputController.lua:554-557`, called from both `vertical()` and
`horizontal()`) — this is the `compy.input.callbacks.on_limit_reached(direction, scope)` widget
output a project sets via `show()`/`configure()` or a direct field assignment (a leaf-write on
`callbacks`, same as console/editor's own instances). **Console's history navigation** now goes
through this same callback: `ConsoleController.new` wires `console_widget.callbacks.on_limit_reached`
directly on its own `UserInputController` instance (`consoleController.lua:49-52`) to call
`history_back()`/`history_fwd()`, replacing the old `local limit = input:keypressed(k)` return-value
capture (`ConsoleController:keypressed` now calls `input:keypressed(k)` purely for its editing side
effects, return value unused — D-EDIT-CALLBACKS). Editor never needed the signal at all: with text
in the field, `UserInputModel:cursor_vertical_move` handles the boundary directly, and with an empty
field `EditorController` handles browsing keys before the field.

**A project must be able to hear key events that produce no character in the widget** — Ctrl
combinations, navigation and function keys. **That requirement's keyboard exclusion is resolved as
of 1.0.0-rc20260712.**
Historically, while `love.state.user_input` was set, `controller.lua`'s
`handlers.keypressed`/`handlers.textinput` called *only* the widget — the project's own
`love.keypressed`/`love.textinput` were not called at all (binary, not partial). With the gate
removed, project key/text events always reach the project route (`ProjectInputController`); which
surface consumes them (the widget while shown, the project's handler — seeded as a
hook — while hidden) is the route's internal delegation, no longer a gateway drop. Mouse had no
such gate to begin with: at the time, `handlers.mousepressed`/`mousereleased` called the widget
conditionally but called the project's own handler **unconditionally**, regardless of widget
state — which is why touch and mouse needed no scope item of their own; only keyboard was ever
exclusively gated. That mouse-specific shape is itself now retired: pointer channels (mouse and
touch alike) have since been folded into this very same project-route dispatch chain as
keyboard/text — see "Mouse Input" below for the current routing and what changed.

### Editor-specific keys

See `editor.md` for full detail. Key differences from console mode:
- No history: PageUp and PageDown page through the file
- Up/Down browse blocks while the input is empty; with text in it they move the cursor a row, and
  Ctrl+Up/Down browse in every state
- F2 loads the viewed block's text into the input; Escape aborts an edit, and from the browsing
  state steps back from the file

The difference is now **one** fork, not two. The **outer** fork is the ConsoleController/
EditorController split already covered above (console handles escape/history/Ctrl+L itself; editor
delegates to `EditorController:keypressed`'s own dispatch, by editor state, instead).

There used to be a **second, inner** fork: the shared `UserInputController:keypressed` branched on
`love.state.app_state == 'editor'` to decide whether to run its own Enter/Escape submit/cancel at
all. That fork was **removed** (2026-07-21) — a reusable input widget reaching up into global
app-mode to change its own behaviour was an abstraction leak (the widget could not be reasoned about,
or migrated, without knowing it was "the editor"). It is gone; `UserInputController:keypressed` now
runs **one uniform path** for every instance (see the shared-keypressed section below).

**Every chord is its own key** (the maintainer's ruling of 2026-11-14). The editor and the console
look a key up by its full chord (`Key.combo`: `'up'`, `'ctrl+up'`, `'alt+shift+up'`) in the table of
the state in front: the editor's in `model/editor/editorKeys.lua` (browsing, inserting, replacing),
the console's in `model/input/consoleKeys.lua` (no program, a program live), both built by
`model/input/keymap.lua`. A chord the table does not name does nothing. An entry holds its action,
whether it repeats while held, and the words the key card shows for it; the card
(`model/editor/keyCard.lua`) is drawn from the same tables. An entry whose action is `field` hands
the key to the shared widget; the rest are the surface's own (`ACTIONS` in each controller). So the
editor consumes Enter and Escape itself (`submit()`; `cancel_edit()` or `close_buffer()`), and the
widget's `submit_flow`/`cancel_flow` never run for them; the console runs Enter as
`evaluate_input` and hands Escape to the widget, whose `clear_on_cancel` clears the line without
storing it: the history holds only lines that ran.
The project widget runs the flows for real (that IS its submit/cancel).

### UserInputController keypressed (shared)

`UserInputController:keypressed` looks the key's chord up in the widget's own
table (`model/input/fieldKeys.lua`) and does nothing for a chord it does not
name, whichever route drives it (console, editor, or the project widget), one
table for all three (the maintainer's ruling of 2026-11-14): moves (Left/Right,
Ctrl+Left/Right by word, Home/End to the ends of the cursor's row,
Ctrl+Home/End to the ends of the text, Up/Down), Alt+Shift+Up/Down moving the
cursor's line, Backspace (with Shift too, held from a capital) and Delete,
Ctrl+Backspace and Ctrl+W deleting what Ctrl+Left would cross (at a line's
start, the break and the word before it), Ctrl+K the rest of its line,
Shift+Enter and Alt+Enter breaking the line, Ctrl+Z and Ctrl+Y undoing and
redoing the draft (D-UNDO-KEYS), bare Enter submitting and bare Escape
canceling. Every owner gets the same keys. Alt+Up/Down are the editor's block
move and the widget's for no owner. Shift with each move selects, and Ctrl+A
selects the whole draft once per press (see "Selection" above); it has no
clipboard keys and never inserts literal characters — see "Text Input Widget"
above for why `keypressed` and `textinput` divide the work this way. Ahead of
the table run the error lock and the web build's space.

Enter and Escape are ordinary entries of that table, **uniformly for every instance**: bare Enter
calls `self:submit_flow()` (once per press: a repeat submits nothing, API2.2), bare Escape
`self:cancel_flow()` (once per press likewise) — see "Submit and cancel" below. Ctrl+Enter, Shift+Escape and every other
chord on those keys do nothing (the ruling of 2026-11-14, which ended D-DEFACTO-KEPT's
"Enter-without-Shift-or-Alt" guard), pinned by `tests/input/input_widget_callbacks_spec.lua`, the
`the same lifecycle on every route` group.
The widget's own
Enter/Escape handling IS the submit/cancel mechanism; there is no route-level interception above it.
Contexts that must NOT run the flows arrange it themselves: the editor consumes the key upstream
(its table binds them to its own actions); console binds Enter to `ConsoleController:evaluate_input`
and never hands it to the widget; the editor's real submit is
`EditorController:_handle_submit`. No instance branches on global state to decide.

### Key release

On the **project route** keyreleased runs the same unified walk as keypressed/textinput
(shortcuts → hooks → widget-if-shown, DOM-style truthy-stops-propagation) — see the
dispatch-chain diagram above. The rest of this section concerns the **console route**, which this
pass deliberately did not touch (its legacy fork stays until the console/editor migration).

`keypressed`/`textinput` get careful three-way routing (console / editor / project); **`keyreleased`
gets route-level delegation but no editor fork.** Since 1.0.0-rc20260712, `ProjectInputController:keyreleased`
runs the same three-consumer walk as the other channels (shortcuts → `hooks.keyreleased` → widget), the released
key already absent from the held set. On the
console route the default handler forwards to a shown widget, else falls to `CC:keyreleased`
= `ConsoleController:keyreleased` (`consoleController.lua:1203-1206`), which **unconditionally** calls
`self.input:keyreleased(k)` — console's own instance — with **no `app_state == 'editor'` fork**.
`EditorController` does not define a `:keyreleased` method at all. Net effect: the editor's own
`UserInputController` instance never receives `keyreleased`, under any circumstance, even while the
editor is on screen.

`UserInputController:keyreleased` only clears an error on Space-release. Checked whether the gap is
currently observable: it isn't, but only incidentally — the editor's error state is also clearable
via **any**
`textinput` character (`EditorController:textinput`, unconditional clear-on-error, same as console),
which covers Space too, since Space is itself a text-producing key. So the missing fork happens to be
inert today, not silently broken — but it is still a real asymmetry against the otherwise-careful
routing discipline. Carried as-is; out of this pass's scope (console/editor's own `keyreleased`
routing is untouched by the input API).

### Future editor migration path (analysis, not scheduled)

The input API **(1.0.0-rc20260712)** makes a later editor migration possible; it does not migrate
the editor. The reusable
seam is the three-consumer dispatch shape — shortcuts, hook, widget — over plain tables and a widget
instance. It must not be mistaken for an instruction to share the project widget: the console and
the editor keep independent text, cursor, history, and view state.

A future migration should preserve the controller that owns each command's meaning:

1. Keep normal editor commands upstream. Enter/Escape already demonstrate this split:
   the editor consumes its own commands, while ordinary editing can reach its widget. Introduce an
   editor-local adapter to the shared dispatch shape only after naming the editor's shortcut and hook
   tables; do not expose the project `compy.input` table to editor internals.
2. Block moves are editor-owned and widget-free (Alt+Up / Alt+Down, `src/controller/editorReuse.lua`).
   They are not a missing widget route.
3. Do not add editor `keyreleased` forwarding merely for symmetry. It is inert today; first
   identify a release-time consumer and specify its mode semantics.

This is implementation-derived migration guidance, not a new project-facing input API or a scheduled
refactor. Any migration must retain the editor-level characterization tests and add tests for each
newly adopted mode before replacing its current handler.

---

## Mouse Input

### Unified dispatch

Pointer events — `mousepressed`, `mousereleased`, `mousemoved`, `wheelmoved`, `touchpressed`,
`touchreleased`, `touchmoved` — now run through the very same project-route dispatch chain as
keyboard/text (`ProjectInputController`, "Keyboard Handling" above), not a broadcast. Previously
the gateway (`controller.lua`) called the widget unconditionally when present, then called
the project's own handler unconditionally as well — neither delivery order nor consumption could
be affected by the other, and nothing could stop the other from also seeing the event. Now the
project's *hook* runs first; the widget is the walk's terminal consumer, reached only if nothing
upstream consumed the event — so a pointer hook returning truthy now stops the widget from ever
seeing that event, the reverse of the old always-both delivery.

Pointer channels run the same three tiers as keyboard/text, with one combo vocabulary across all
of them (D-BUTTON-TRIGGER). `mousepressed`/`mousereleased` name the button as their trigger, serialised
`mouseN`, so `compy.input.shortcuts.mousepressed['mouse2']` is a right-click and `'ctrl+mouse2'` a
modified one. The channels with no discrete trigger — `mousemoved`, `wheelmoved`, touch, the
derived clicks — take modifier classes only; with no modifier held `find_shortcut` returns before
building a combo string (so an unmodified `mousemoved` allocates nothing) and the event goes to
the hook. A project's own `love.mousepressed` (etc.), if defined, is auto-seeded as that
event's hook exactly like keyboard/text (see "Keyboard Handling" above; the seeding is generic
over every bindable channel, `controller.lua`); an explicit `compy.input.hooks.<event>` write
still wins over the seed.

Pointer payloads are exactly LÖVE's own arguments, unchanged (`projectInputController.lua:30-39`),
as every other channel's are (D-LOVE-ARGS); a project that wants held modifier state inside a
pointer handler asks the device for it, the same way the matcher above does.

### Framework-level click handling

Click detection is framework-owned in `controller.lua`. The mouse gateway
tracks button 1 from press to release, rejecting movement of 2.5 pixels or
more on either axis while held. A valid release starts one fixed 0.4-second
pairing window. A second nearby valid release within that window emits
`love.handlers.doubleclick(x, y)` immediately and consumes the pair.
An unrelated second release completes the first single and starts its own
window. Otherwise `set_love_update` expires the pending single through
`love.handlers.singleclick(x, y)` using its saved release position.

Pointer motion of 2.5 pixels or more on either axis after release confirms
the pending single immediately at its saved release position. Raw
release delivery precedes a derived double-click. Route activation and
teardown clear pending press and click state, so a gesture stays with its
project. These derived events use the same gateway and route as native
pointer events. The public contract is in
[`Pointer and click hooks`](../../input_api.md#pointer-and-click-hooks).


`compy.singleclick` and `compy.doubleclick` — fields on the project's `compy` table that the old
framework code looked up and called directly — are **repositioned, not merely removed**. The firing
moved onto the `love.handlers.*` surface, where the click timer emits the derived event through the
gateway exactly as a native one arrives (`controller.lua`, the synthesis block); project consumption
moved to `compy.input.hooks` / `compy.input.shortcuts`. So they are ordinary
events: a project reaches them as `compy.input.hooks.singleclick` /
`compy.input.hooks.doubleclick`, through the identical dispatch chain as every other pointer
channel (`projectInputController.lua`, `dispatch`). **They are auto-seeded like every other
channel**: `_bindable` (`controller.lua`) and the seeder's own `EVENTS`
(`projectInputController.lua`) both carry the derived pair, so a project that defines
`love.singleclick` gets it seeded as `hooks.singleclick`, exactly as `love.mousepressed` is.
Keeping three hand-maintained subsets in step is precisely what failed before — a project
writing `love.singleclick` got nothing while the same project writing `love.mousepressed` got a
seeded hook — which is why seeding, teardown and dispatch now read one list.

Single-click confirmation waits for the pairing window, pointer motion
beyond the tolerance, or a subsequent click at another position. Double-click confirmation occurs on the second
release.

### Direct mouse events

`love.mousepressed`, `love.mousereleased`, `love.mousemoved`, `love.wheelmoved` still reach a
project the same way syntactically (projects set `love.mousepressed = function(...) end`), but the
mechanism underneath is the one described in "Unified dispatch" above, not a direct forward: an
unset `compy.input.hooks.<event>` is seeded from this function once at project activation, then
the seeded hook runs as an ordinary dispatch-chain participant — truthy consumes, falsy falls
through toward the widget. Error catching and canvas routing are no longer applied per handler:
`guarded` (`controller.lua`) wraps the point where the route is *entered*, so the whole walk —
shortcuts, hooks and widget alike — runs with the project canvas bound and one error handler above
it. (`ConsoleController:wrap_handler`, which used to do this per handler, is gone.)

### Input widget mouse

`UserInputController` handles mouse events on the input widget:
- `mousepressed`: ends any drag before it, then finds the cell under the point (`_point`, `cell_at`: the wrapped row counted from 1 downward with the visible offset added) and moves the cursor there (`translate_grid_to_cursor`, `move_cursor`), in every field; a press outside the field's rows does nothing more.
- `mousepressed` also clears a selection and marks where a drag would start
  (`drag_from`). With Shift held and neither Ctrl nor Alt (`Key.combo('mouse1')`
  is `shift+mouse1`), it selects instead from where the selection began, or from
  the cursor, to the cell (`select_to`), and marks that place as the drag's
  start, so that a drag goes on from it. Shift is read as held when the press is
  handled, as every chord's modifiers are. With no modifier held, LÖVE's own
  count of quick presses (`presses`, the fifth argument; SDL's double-click time
  and radius) at 2 and a word's character in the cell under the point
  (`cell_at`'s third value: the cell itself, where a click on a cell's right
  half puts the cursor after it), it selects that word
  (`UserInputModel:select_word`, which reuses Ctrl+Left's and Ctrl+Right's
  `_word_left_of` and `_word_right_of`) and marks no drag: the pointer's jitter
  before the release, a move in the same cell, would otherwise be a drag back on
  the press and clear the word, and a drag after a double click selects nothing
  more. The second press is counted in `love.state.presses` like any other, so a
  drag of the first press ends at it. The derived `doubleclick` (below) plays no
  part: it comes at the second release, after the raw one, and, on the console's
  route, reaches no handler. In a program's field the program comes first, as
  for every pointer event: a `mousepressed` hook or a `mouse1` or `shift+mouse1`
  shortcut that takes the press takes the gesture from the field, and a
  `doubleclick` hook changes nothing in the field by what it returns. The
  field's double click follows SDL's time and radius, the derived clicks the
  framework's 0.4 s and 2.5 pixels, so near those limits they disagree: the
  field may select a word while the program's hooks get two `singleclick`s, or
  the reverse.
- `mousemoved`: while the left button is down after such a press, selects from where the press was to the cell under the pointer, while it is in the field's rows; a point back on the press selects nothing. Whether the drag goes on comes from the press and release events: it ends with the field's release, with any change to the text since the press (`text_changes`) or to the draft the field holds (the editor's field takes the front file's), and with any later press of the button, wherever it went, which the gateway counts (`love.state.presses`; a program's hook may take a press and its release from the field). The button's live state (`love.mouse.isDown`) only says whether a move selects. With the button up a move only marks where it went (`last`): LÖVE reads a button's state as of the last event taken from the system, and on Android the state changes as soon as the release reaches the system, so a move handled before its release, in the same frame or the frame before, reads the button up. With the button down again after a move that read it up, the drag's release went unseen and the drag is over.
- `mousereleased`: ends the drag; where the last move went, it selects to there, so that a drag of one motion selects whether its release is handled in the frame of that move or a later one. A release after a later press, elsewhere than the last move, or with no move seen (under the key card the moves are held back), changes nothing.

The file editor forwards a press to its field (`EditorController:mousepressed`) while `cfg.editor.mouse_enabled` is on, as `main.lua` ships it; a click on the document view does nothing (PR #28, D-MOUSE-BROWSE).

### Touch

Touch handlers (`touchpressed`, `touchreleased`, `touchmoved`) are stubbed with `-- TODO` in
`UserInputController` (no-op bodies) — but touch runs through the same project-route dispatch
chain as every other pointer channel ("Unified dispatch" above): a project's own `love.touchpressed`
(etc.), if defined, is seeded as `compy.input.hooks.touchpressed` exactly like mouse, and the widget
still counts as consuming the event whenever it is shown (the shown-widget rule applies uniformly,
regardless of what the stub body does).

---


## The `user_input` Widget — Input Perspective

### Widget lifecycle (introduced in an earlier build)

`UserInputController` for the project widget is created **when a project run starts** and
destroyed when it stops (`consoleController.lua`, `build_input_widget` / `destroy_input_widget`,
called from `run_project` and `stop_project_run`); while it exists it is stored in
`love.state.user_input_controller`. **Between runs that field is nil**, and every consumer of it
resolves it dynamically and guards. The same model, controller, view — and the widget's own
evaluator — are reused across every widget session *within* the run, so per-session allocation is
eliminated, which is what the NFR asks for (`decisions/input.md`, D-WIDGET-AT-BOOT as amended).

The run boundary, not the open boundary: `restart()` and the `Ctrl+T` quickswitch call
`stop_project_run` + `run_project` directly and never re-open, so a widget built at open would
survive into a restart. Destruction is bound to the **stop**, never to the
`running → ready` transition — a non-blocking project (sapper) lives in `ready` and
still owns its widget there.

Activation: `compy.input.show(config)` calls
`UserInputController:show(config)`, which sets
`love.state.user_input = { M = model, C = widget, V = view }`
and runs a view update. Deactivation: `UserInputController:hide()` (or
`hide()` on the `compy.input` table) sets `love.state.user_input = nil`.
`compy.input.*` is the sole project-facing input surface
**(supported since 1.0.0-rc20260712)**; the five legacy globals
(`user_input`, `input_text`, `input_code`, `validated_input`,
`write_to_input`) and the debug-only `astv_input` are
**(deprecated, removed in 1.0.0-rc20260712)** — gone from the
project environment, an ordinary `nil` field, no shim.

`show()` on an already-active widget is a no-op unless
`{ force = true }` is passed — and the suppression **warns**
(`Log.warn('UserInputController:show ignored — widget already
active...')`, `userInputController.lua:319-320`), matching the
framework's warn-don't-swallow convention. With `force`, the text
is replaced if a `text` field is in the config; otherwise the
existing text is preserved. No cancel sequence fires in either case.

### Dispatch while active

While a project runs, `compy.input.show(config)`/etc. drive the *same* widget instance and the
*same* routing already described under "Keyboard Handling" above. In short: the gateway always calls the active
route's occupant; the console/editor route's default handler goes straight to its own surface
(the console line, or the editor fork) with no widget test in front of it — widget visibility is
state on the widget, never a routing condition (`../decisions/input.md`, D-ROUTE-OWNS); the project
route always reaches the widget as its walk's terminal consumer. The widget view is drawn via `user_input.V:draw()` inside
the framework's `love.update` wrapping of the project draw function (`controller.lua`,
`set_love_update`).

There is no per-frame polling. When the user presses Enter, submit runs synchronously within that
one keypress — see "Submit and cancel" below for the exact order.

### Submit and cancel — widget-owned callback sequences

Enter and Escape are **ordinary keys handled by the widget itself** (D-EDIT-LIFECYCLE), with no
non-overridable interception above it: a project
shortcut registered on `'return'`/`'escape'` (`compy.input.shortcuts.keypressed['return']`, etc.)
wins over the widget's default, same as any other combo (**withdrawn guarantee**, deliberate — see
D-EDIT-LIFECYCLE's "Withdrawn guarantee" note in `decisions/input.md`; the gateway's power keys, Ctrl+Q etc.,
remain the real, permanent escape hatch, non-overridable by any shortcut — though only for the
chords they name exactly, per D-EXACT-RESERVE). Only once no shortcut/hook
consumes the key does the widget's own `UserInputController:keypressed` reach its table (bare Enter →
submit, bare Escape → cancel; Shift+Enter and Alt+Enter are the newline, and every other chord on
those keys does nothing), and only while the widget is shown — hidden, the widget is skipped entirely
by the dispatch walk.

**Submit** (`UserInputController:submit_flow`):

```
local draft = string.unlines(self.model:get_text())
if run_callback(self, 'before_submit', draft) then return end  -- truthy = veto
if self.model:get_text():is_empty() then return end
local lines = self.model:get_text()
if not gate(self.model, self.callbacks.validator, lines) then return end
local text = string.unlines(lines)
dispose(self, self.clear_on_submit, self.hide_on_submit)  -- the flags, BEFORE the callbacks
run_callback(self, 'on_text_entered', text)
run_callback(self, 'after_submit', text)                -- DEFAULT: no-op
```

**Every content-bearing callback receives the same joined string** (D-ONE-PAYLOAD): both submit
callbacks, and the three guards — `before_submit` here, `before_cancel` and `after_cancel` below —
which received **no argument at all** until 2026-09-09, so a veto could not look at what it was
vetoing. What tells the two submit callbacks apart is **when they run**, not what they carry;
D-PAYLOAD-SPLIT's shape distinction is retired. The `validator` keeps the lines: it runs per line,
and `LineValidators` reports which one failed.

**The payload is read once, above the disposal, on both verbs** — which is why a callback sees the
content the verb was about even when a flag has already emptied the widget. On the cancel side that
single read is also what `before_cancel` sees, so a veto and a following `after_cancel` agree on
what the draft was. `before_submit` is the one read taken before the empty guard, and the model is
re-read after it, so a `before_submit` that edits content still decides the submit.

**The callbacks run after the disposal, and receive the content as their argument** — `lines` is
captured above the clear, and `clear_input()` replaces the model's `entered` table rather than
emptying it, so the payload survives whatever the flags did. A truthy `before_submit` **vetoes** the
submit outright: nothing downstream runs, no flag acts and the text stays. It is a guard on
*whether to submit at all*; rejecting bad input with a message is still the `validator`'s job.

**What a verb leaves behind is four flags, one per (verb × outcome)** (D-LIFECYCLE-FLAGS):
`clear_on_submit` / `hide_on_submit` here, `clear_on_cancel` / `hide_on_cancel` below. They are
**project-owned and persistent** — seated in `configure_core` like every other project-owned field,
so `show` and `configure` both set them, set-if-given, and each applies until a call passes `false`.
The class default is all four **off**, so a widget nobody configured does nothing at all on either
verb; each owner seats its own with `seat_lifecycle()` at construction (the console
`clear_on_cancel`, the project widget `clear_on_submit` **alone**, the editor **none**).

**The project widget seats nothing on the cancel side, and that is a ruling about how defaults are
chosen** (D-LIFECYCLE-FLAGS, *"the least-destructive basis"*, 2026-09-09): a seated cell destroys on
behalf of a project that never asked, and five shipped examples were measured stranded by a seated
`hide_on_cancel` — each shows once at load with no re-show path, so one Escape ended the program's
only input surface. Escape is therefore **opt-in**, and the recommended way to ask is a `configure`
call before the first `show`, one flag per line.

**Disposal runs before the callbacks, and that placement is the design rather than an ordering
detail.** A callback is entitled to ask a new question, and a trailing hide would take it down —
which is what the shipped surface pushed onto the caller as `force = true` plus a disarm. Placing
the flags first also gives the edges for free: every early return above suppresses them, and a
callback that **raises** now leaves the widget **hidden**, because the raise unwinds to the route
boundary past callbacks the disposal already ran ahead of. That inversion is ruled and accepted
(owner, 2026-09-07), and `D-AUTO-HIDE` statement 5 is superseded on it.

**Cancel** (`UserInputController:cancel_flow`):

```
local draft = string.unlines(self.model:get_text())
if run_callback(self, 'before_cancel', draft) then return end  -- veto, skips everything
dispose(self, self.clear_on_cancel, self.hide_on_cancel)  -- the flags, BEFORE the callback
run_callback(self, 'after_cancel', draft)              -- DEFAULT: no-op
```

`before_cancel`'s return value is honored the same way `before_submit`'s is: a
truthy return vetoes the whole flow (content and widget state untouched,
`after_cancel` does not fire). What Escape *does* is this instance's two cancel
flags and nothing else: on the console it clears and stays (`clear_on_cancel`),
and on a project's widget it does nothing at all, since it seats no cancel cell:
the least-destructive default, and the outcome is the project's to ask for. The
editor's widget never receives Escape: the editor's key table binds it
(`src/model/editor/editorKeys.lua`), and while browsing it steps back from the
file (`EditorController:close_buffer`), otherwise it drops the typed text or the
edit (`cancel_edit`).

`run_callback(self, name, ...)` (`userInputController.lua:438-442`) looks up `self.callbacks[name]`;
absent → no-op + debug-log. `self.callbacks` is the widget's own table, seeded at construction with
`DEFAULT_CALLBACKS` (`after_submit`/`after_cancel`/`on_limit_reached` = stay-open no-ops) and
re-seeded — never wiped to `nil` — on project teardown (D-ROUTE-LIFETIME; a nil'd `after_cancel` must
not silently mean "stays open forever" for the next project). For the **project widget**,
`compy.input.callbacks` **resolves to this exact same table** (owner ruling 2026-07-20, re-made
2026-08-27; resolved per access in `get_compy_input`, not captured) — a project's
`compy.input.callbacks.after_submit = fn` write lands directly on `self.callbacks.after_submit`, no
copy, no bridging. It resolves to the **current** widget, so a project sees one stable table for its
whole run and cannot observe the resolution. `highlighter` lives in this table too, and the
widget's evaluator **resolves** the slot rather than holding a copy of it
(`UserInputController:bind_highlighter`) — see "One home for the highlighter" below.
Console/editor set their own instance's `self.callbacks.X` directly (they are trusted host code, not routed through
`compy.input` at all — see `consoleController.lua:49-52` for console's own `on_limit_reached` wiring).

A project wanting "ask once, then hide" sets `hide_on_submit`; it is a flag rather than a
hand-written callback precisely so that a project setting its own `after_submit` cannot silently
lose it (D-LIFECYCLE-FLAGS, "Why flags rather than callbacks").

`compy.input.hide()` (the programmatic path) fires **no** cancel sequence — cancel is the
user-facing Escape path only.

The `before_*`/`after_*` hooks and the widget-output keys (`on_text_entered`,
`on_limit_reached`, `validator`, `highlighter`) are **one surface under two spellings**:
`self.callbacks` inside the controller, `compy.input.callbacks` to a project. The four
output keys are exactly `consoleController.lua`'s `CALLBACK_KEYS`. See "Keyboard
Handling" above for the three-consumer dispatch walk they hang off.

### `compy.input` namespace

**The call shapes live in the project-author guide, [Compy Input API](../../input_api.md), and this
section does not restate them.** What it records is what the table *is*, where it comes from, and
what its shape is fixed by.

`compy.input` is created **once for the application**, not once per project (`get_compy_input()` in
`consoleController.lua`, wrapped into the project's `compy` table by `get_compy_namespace()`): it is
built inside `prepare_project_env`, which `ConsoleController.new` calls a single time at
construction. Cloning the environment does not separate instances either — the container is
metatable-only and `table.clone` copies the metatable, so every clone resolves to the same private
state. Anything held there that must not outlive a run is therefore cleared by the stop teardown, or
kept on the widget where that teardown already reaches (D-ROUTE-LIFETIME).

Through it a project can raise and dismiss the widget, ask whether it is shown (D-ONE-STATE-ASK, and
the reason it must ask *here* is below), read and write the content and cursor (see "Cursor
manipulation" above for the layering that sits under it), reconfigure a live session, and register
its inbound handlers and outbound callbacks. Those registrations go through three sub-tables, each
with a decision of its own: **`shortcuts`** — the per-event combo tables (D-COMBO-TABLES);
**`hooks`** — the one seeded hook per event (D-HOOKS-SEEDED); **`callbacks`** — the widget's own
`self.callbacks` table, the same object rather than a copy (see "Submit and cancel" above).

The container and those three sub-table identities are **frozen** (D-FROZEN-SHELL — see the
"compy.input's write boundary" comment in `consoleController.lua`); every leaf inside them is freely
writable. Assigning over one of the method names, or over a sub-table itself, raises loudly rather
than replacing it silently (`build_input_surface`, `consoleController.lua`).

`compy.input.is_shown()` is the one state predicate on this surface (D-ONE-STATE-ASK). It returns the
widget's own internal `self.shown` flag (`UserInputController:is_shown()`), so a project's answer
cannot drift from the one the dispatch walk reads.

Reading `love.state.user_input` from inside a project instead does **not** work, and never did: a
project's `love` is a sandboxed deep clone (`project_sandbox_env.md`), so the framework writes the
real global while the project sees its own copy, which stays `nil` forever. An untracked scratch
project guards a per-tick re-arm with exactly that read; the guard has never fired, which is why
that project re-issues `show()` on every tick. That dead guard is the concrete reason the
predicate was added.

#### `show(config)` — activate

The field table is the guide's. What belongs here is that it is **closed**: the
project wrapper checks the config before it reaches `configure_core`, so an
unrecognised key **raises at the project's call line** rather than being dropped
(`decisions/input.md`, D-UNKNOWN-RAISES). The same check catches lifecycle names
such as `after_submit` — those are direct `compy.input.callbacks` assignments
rather than `show` keys, and the message says so. The wrapper exposes neither
the host evaluator nor the legacy result paths.

#### `configure(config)` — the live-reconfigure surface

`configure` carries the **project-owned** fields and only those. Each is applied
only when given, immediately, and stays until replaced; there is no partial
application — a field either applies in full or is not named at all. The content
keys **raise** here, because they belong to the other call: that is
D-UNKNOWN-RAISES's show-only category, added by D-CFG-BOUNDARY, and the message
names where each key belongs. The live writes for content are `set_text` /
`set_cursor` / `clear`.

Hidden or shown makes no difference. `configure` writes the fields
onto the widget, and the widget outlives its own visibility, so
there is nothing to defer and nothing to stash: a hidden
`configure` applies at once, is still in force at the next `show`,
and never warns (it is not a refusal). It is **run-scoped** by
construction rather than by a teardown step — the widget it wrote
on does not survive the run (`decisions/input.md`, D-ROUTE-LIFETIME), so
it cannot reach the next project's widget. Between runs there is no
widget at all and the call is inert.

`show{force = true}` over a live widget is the **same activation
path** a first `show` takes: a full re-setup with the config
passed, content baseline included. It is not a narrower mechanism
alongside `configure`, and there is no field it applies that
`configure` drops or vice versa. **`force` carries no content
meaning of its own** (owner ruling, 2026-09-09): activation seats
content only when `text` is given, forced or not, so a forced
`show{prompt = 'x'}` leaves the draft where it is.

**Activation destroys nothing** since 2026-09-09
(`decisions/input.md`, D-CFG-BOUNDARY statement 1 as amended):
`reset_content` is `if cfg.text ~= nil then set_text(cfg.text)`,
so a re-show finds what the last lifecycle verb left. The call it
lost, `clear_input()`, also dropped the **selection, the custom
status and the history index**, none of which `set_text('')`
touches — that breadth is why the removal needed a case each
rather than one, and it is what a project now keeps across a
hide/show cycle.

#### Why `prompt` is sticky rather than per-show

`prompt` is set-if-given and persists until replaced, like every
other project-owned field. It reads like an oversight — the label
is the most per-question-looking thing on the widget — and it was
questioned twice on exactly that ground before being ruled correct
(owner, 2026-08-27).

The evidence is **balloons**. In the pre-feature era the label died
with each `input_text()` call, so the example kept a shadow copy
(`ui_messages.hint`) and re-asserted it on every state transition.
A per-show `prompt` would make that shadow copy *necessary* rather
than vestigial: every project that wants a stable label would have
to re-send it on every activation, and forgetting once shows a
widget with no label. Sticky puts the label where the rest of the
project's configuration already is, and the shadow copy becomes
deletable.

This is recorded here rather than only in the feature's working
notes because the reasoning is not recoverable from the code: what
the code shows is a field that could as easily have been either.

#### One home for the highlighter

`highlighter` is a project callback like the other three, and it
lives in the widget's `callbacks` table with them. What makes it
different is where it is *read*: `UserInputModel:highlight` reads
`self.evaluator.highlighter`, not the callbacks table.

It is not copied there. `UserInputController:bind_highlighter`
gives the widget's own evaluator a metatable that **resolves** the
callbacks slot, so a `compy.input.callbacks.highlighter = fn`
assignment and a `show`/`configure` key are the same write by
construction. That matters because a copy step is something every
writing path has to remember, and one did not: a direct assignment
used to do nothing at all until an unrelated later call flushed it.

Resolution rather than a forwarding function, deliberately: the
model branches on the *truth* of `ev.highlighter`, and with none
set it must stay `nil` so the validation-colouring fallback still
runs. A forwarder would be permanently truthy and would replace
that fallback silently.

Bound only where the evaluator is the widget's **own**. The console
and editor share theirs and it carries a *language* highlighter —
not a project callback, and not something to resolve away.

#### `clear()`

Empties the active session's content and puts the cursor back at
the start; no widget-output callback fires. While hidden it is a
no-op and logs a warning — unlike `configure`, this call *is* a
refusal (there is no active session to clear).

---

## Key Files

| File | Role |
|---|---|
| `src/controller/userInputController.lua` | Keyboard, mouse, and text event handling for the input widget |
| `src/model/input/userInputModel.lua` | Input state: text, cursor, selection, history, error, evaluator |
| `src/model/input/inputText.lua` | Multiline string with cursor-aware insert/delete |
| `src/model/input/cursor.lua` | Cursor position model |
| `src/model/input/selection.lua` | Selection range model |
| `src/model/input/history.lua` | Command history (console) |
| `src/view/input/userInputView.lua` | Renders the input strip and status line |
| `src/view/layout.lua` | The screen's rows on one grid of `row_height`: the status line's height (a row and `status_extra`), the pixels above its text (`status_above`, 0: the extra pixels lie under the text), and the strip at the bottom (`bottom_strip`), all from `src/conf/display.lua` |
| `src/controller/controller.lua` | Gateway (`love.handlers.*`), global shortcuts, `combo_string`/`any_mod`, route management |
| `src/controller/projectInputController.lua` | The project route: the three-consumer dispatch walk (`shortcuts` → `hooks` → widget), hook seeding |
| `src/controller/consoleController.lua` | Console/editor route dispatch, `compy` namespace + `compy.input` surface construction |

`controller.lua` is consumed from `main.lua` (wires
`set_default_handlers`) and `consoleController.lua` (calls into it on every mode
transition — run, stop, suspend, inspect). `projectInputController.lua` is used
only by `controller.lua` (the single `Controller.project_input` instance) and is
never referenced by console/editor code directly. `userInputController.lua`
instances are constructed by `consoleController.lua` (the project's widget, at the run seam),
`editorController.lua` (its own main input), and implicitly by console
(`consoleModel`/`consoleController`).
