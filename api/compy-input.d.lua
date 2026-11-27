---@meta

---Direction reported when cursor movement hits a widget boundary.
---@alias InputLimitDirection
---| "up" # Cursor hit the first line.
---| "down" # Cursor hit the last line.
---| "left" # Cursor hit the start of the line or input.
---| "right" # Cursor hit the end of the line or input.

---Scope reported when cursor movement hits a widget boundary.
---@alias InputLimitScope
---| "input" # Boundary of the whole input widget.
---| "line" # Boundary of a line inside multi-line input.

---Input event channel names accepted by `compy.input.hooks` and
---`compy.input.shortcuts`.
---@alias InputEventName
---| "keypressed"
---| "keyreleased"
---| "textinput"
---| "mousepressed"
---| "mousereleased"
---| "mousemoved"
---| "wheelmoved"
---| "touchpressed"
---| "touchreleased"
---| "touchmoved"
---| "singleclick"
---| "doubleclick"

---1-based `{ line, col }` caret coordinate in the input widget.
---`col` counts UTF-8 characters (not bytes) and ranges from `1` (before the
---first character) to `string.ulen(line) + 1` (after the last character).
---@alias InputCursor { [1]: integer, [2]: integer }

---Positioned validation failure returned in a list by a whole-widget
---validator.
---@class ValidationError
---@field msg string Human-readable explanation shown in the widget's error area.
-- api.field: {"default": 1, "checks": ["input.validation-error.default-col"]}
---@field c? integer 1-based offending character column.
-- api.field: {"default": 1, "checks": ["input.validation-error.default-line"]}
---@field l? integer 1-based offending line number.

---Per-line, per-character palette index map returned by a widget highlighter.
---Each entry `coloring[line][col]` is a `0..63` palette index (such as
---`pal.red` or `pal.blue + pal.bright`), looked up in `compy.color` (`pal`);
---omitted entries fall back to the widget's foreground color.
---@alias SyntaxColoring integer[][]

---Highlighter function coloring widget lines for display only.
---@alias InputHighlighter fun(lines: string[]): SyntaxColoring?

---Whole-widget validator gating submission.
---Returns `true` to accept, or `false, errors` to reject and display the
---first failure while keeping the draft intact.
---@alias InputValidator fun(lines: string[]): boolean, ValidationError[]?

---Single-line filter passed to `lineValidators`.
---Returns `true` to accept the line, `false, message` to reject it, or
---`false, message, column` (1-based column) to point at the offending
---character. `lineValidators` supplies the line number.
---@alias LineFilter fun(line: string): boolean, string?, integer?

---Generic event handler assigned to `compy.input.hooks` or
---`compy.input.shortcuts`. Return a truthy value to consume the event and stop
---further dispatch; return `nil` or `false` to let the event fall through.
---@alias InputEventHandler fun(...: any): boolean?

---Combo-normalizing shortcut table for a single event channel.
---Keys are combo strings such as `"ctrl+s"`, `"mouse2"`, or `"alt+*"`,
---case-insensitive and stored lowercased in `ctrl`, `alt`, `shift`, trigger
---order. Assigning a combo with zero triggers, more than one trigger, or a
---bare `"*"` raises an error.
---@alias InputShortcutTable table<string, InputEventHandler>

---Project-owned widget configuration accepted by both `compy.input.configure`
---and `compy.input.show`.
---All keys are optional and persist across shows until changed. Boolean flags
---take the value you supply, including `false`. Other fields describe how to
---unset them or restore defaults. Passing an unknown key or a lifecycle
---callback key raises an error.
---@class InputConfigureConfig
---@field prompt? string|false Label shown in the widget status line (`""` for empty; `false` restores the default).
-- api.field: {"default": 14, "checks": ["input.maxrows"]}
---@field maxrows? integer|false Maximum visible rows (whole number from `1` to `14`, or `false` to restore `14`).
---@field highlighter? InputHighlighter|false Syntax highlighter function, or `false` to unset.
---@field validator? InputValidator|false Whole-widget validator function, or `false` to unset.
---@field textsubmitted? fun(text: string)|false Called after validation with submitted text joined by `"\n"`, or `false` to unset.
---@field limitreached? fun(dir: InputLimitDirection, scope: InputLimitScope)|false Called when cursor movement hits an edge, or `false` to unset.
-- api.field: {"default": true, "checks": ["input.clearonsubmit"]}
---@field clearonsubmit? boolean Clear widget text after a successful submit.
-- api.field: {"default": false, "checks": ["input.hideonsubmit"]}
---@field hideonsubmit? boolean Hide the widget after a successful submit.
-- api.field: {"default": false, "checks": ["input.clearoncancel"]}
---@field clearoncancel? boolean Clear widget text when Escape cancels.
-- api.field: {"default": false, "checks": ["input.hideoncancel"]}
---@field hideoncancel? boolean Hide the widget when Escape cancels.

---Configuration accepted by `compy.input.show`.
---Extends `InputConfigureConfig` with activation-only keys (`text`, `cursor`,
---and `force`), which raise an error if passed to `compy.input.configure`.
---@class InputShowConfig: InputConfigureConfig
---@field text? string|string[]|false Initial draft content as one string or a dense array of line strings (`false` leaves current content unchanged; `""` clears it).
---@field cursor? InputCursor|false Initial 1-based `{ line, col }` caret position applied after `text` (out-of-range coordinates clamp; `false` seats none).
-- api.field: {"default": false, "checks": ["input.show.force"]}
---@field force? boolean When `true`, re-shows and re-applies config over an already visible widget.

---Writable callback table exposed as `compy.input.callbacks` while a project
---run is active (`nil` when no project run is active, such as at an idle
---console).
---Content callbacks (`textsubmitted`, `limitreached`, `validator`,
---`highlighter`) may also be passed to `show` or `configure`. Lifecycle
---callbacks (`beforesubmit`, `aftersubmit`, `beforecancel`, `aftercancel`)
---are assignment-only. `limitreached`, `aftersubmit`, and `aftercancel` start
---as no-op functions rather than `nil`; the other five start `nil`. Assign
---`false` or `nil` to unset any callback.
---@class InputCallbacks
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.callbacks.textsubmitted"]}
---@field textsubmitted? fun(text: string)|false Called after validation and submit disposal with the submitted text.
-- api.field: {"kind": "callback", "checks": ["input.callbacks.limitreached"]}
---@field limitreached? fun(dir: InputLimitDirection, scope: InputLimitScope)|false Called when cursor navigation reaches a line or widget boundary (starts as a no-op function).
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.callbacks.validator"]}
---@field validator? InputValidator|false Gates submission on non-empty input.
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.callbacks.highlighter"]}
---@field highlighter? InputHighlighter|false Colors draft lines for display only.
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.callbacks.beforesubmit"]}
---@field beforesubmit? (fun(text: string): boolean?)|false Runs first on Enter; a truthy return vetoes submission.
-- api.field: {"kind": "callback", "checks": ["input.callbacks.aftersubmit"]}
---@field aftersubmit? fun(text: string)|false Runs last after a successful submit and disposal (starts as a no-op function).
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.callbacks.beforecancel"]}
---@field beforecancel? (fun(text: string): boolean?)|false Runs first on Escape; a truthy return vetoes cancel disposal and `aftercancel`.
-- api.field: {"kind": "callback", "checks": ["input.callbacks.aftercancel"]}
---@field aftercancel? fun(text: string)|false Runs after Escape disposal with the draft that was cancelled (starts as a no-op function).

---Per-channel generic event hooks exposed as `compy.input.hooks`.
---At program activation, any unset channel is seeded once from the program's
---matching `love.*` handler (wrapped so seeded handlers consume their
---channel). Explicitly assigned hooks follow the truthy-return consumption
---rule.
---@class InputHooks
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.keypressed"]}
---@field keypressed? fun(key: string, scancode: string, isrepeat: boolean): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.keyreleased"]}
---@field keyreleased? fun(key: string, scancode: string): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.textinput"]}
---@field textinput? fun(text: string): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.mousepressed"]}
---@field mousepressed? fun(x: number, y: number, button: integer, istouch: boolean, presses: integer): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.mousereleased"]}
---@field mousereleased? fun(x: number, y: number, button: integer, istouch: boolean, presses: integer): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.mousemoved"]}
---@field mousemoved? fun(x: number, y: number, dx: number, dy: number, istouch: boolean): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.wheelmoved"]}
---@field wheelmoved? fun(x: number, y: number): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.touchpressed"]}
---@field touchpressed? fun(id: lightuserdata, x: number, y: number, dx: number, dy: number, pressure: number): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.touchreleased"]}
---@field touchreleased? fun(id: lightuserdata, x: number, y: number, dx: number, dy: number, pressure: number): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.touchmoved"]}
---@field touchmoved? fun(id: lightuserdata, x: number, y: number, dx: number, dy: number, pressure: number): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.singleclick"]}
---@field singleclick? fun(x: number, y: number): boolean?
-- api.field: {"kind": "callback", "initial": null, "checks": ["input.hooks.doubleclick"]}
---@field doubleclick? fun(x: number, y: number): boolean?

---Per-channel combo shortcut tables exposed as `compy.input.shortcuts`.
---Sub-table identities are frozen (assigning `compy.input.shortcuts.keypressed = {}`
---raises); leaf combo assignments normalize the combo key and validate its
---grammar.
---@class InputShortcuts
-- api.field: {"members": "indexed"}
---@field keypressed InputShortcutTable
-- api.field: {"members": "indexed"}
---@field keyreleased InputShortcutTable
-- api.field: {"members": "indexed"}
---@field textinput InputShortcutTable
-- api.field: {"members": "indexed"}
---@field mousepressed InputShortcutTable
-- api.field: {"members": "indexed"}
---@field mousereleased InputShortcutTable
-- api.field: {"members": "indexed"}
---@field mousemoved InputShortcutTable
-- api.field: {"members": "indexed"}
---@field wheelmoved InputShortcutTable
-- api.field: {"members": "indexed"}
---@field touchpressed InputShortcutTable
-- api.field: {"members": "indexed"}
---@field touchreleased InputShortcutTable
-- api.field: {"members": "indexed"}
---@field touchmoved InputShortcutTable
-- api.field: {"members": "indexed"}
---@field singleclick InputShortcutTable
-- api.field: {"members": "indexed"}
---@field doubleclick InputShortcutTable

-- api: {"kind": "namespace", "members": "closed"}
---Project input widget and three-tier event dispatch surface.
---The `compy.input` container and its sub-table references (`callbacks`,
---`hooks`, `shortcuts`, `fn`) are read-only; assigning directly to `compy.input`
---raises an error. For walkthrough examples, see the
---[input widget guide](input_api.md).
---
---Event dispatch order for every channel in `InputEventName`:
--- 1. Platform keys (such as Ctrl+T, Ctrl+Q, Ctrl+R, Ctrl+Escape, F12, and
---    Ctrl+Pause) run first.
--- 2. `compy.input.shortcuts.<event>[combo]` runs next; exact combos take
---    precedence over modifier wildcards (`"alt+*"`, `"ctrl+*"`). Combo keys
---    are case-insensitive and normalize to `ctrl`, `alt`, `shift`, trigger
---    order; invalid combos (zero triggers, multiple triggers, or bare `"*"`)
---    raise on assignment.
--- 3. `compy.input.hooks.<event>` runs if no shortcut consumed the event. At
---    program activation, any unset hook channel is seeded once from the
---    matching `love.<event>` handler, wrapped so seeded `love.*` handlers
---    consume unconditionally.
--- 4. The active input widget handles remaining events when visible.
---
---In tiers 2 and 3, returning any truthy value consumes the event and stops
---further dispatch; returning `nil` or `false` lets it fall through.
---
---When you press Enter, the widget calls `beforesubmit(text)`. A truthy
---return stops submission. Otherwise, the widget checks that the input
---contains text, then runs `validator(lines)` if you set one. After a
---successful check it applies `clearonsubmit` and `hideonsubmit`, then calls
---`textsubmitted(text)` followed by `aftersubmit(text)`.
---
---When you press Escape, the widget calls `beforecancel(text)`. A truthy
---return keeps the input open. Otherwise, the widget applies `clearoncancel`
---and `hideoncancel`, then calls `aftercancel(text)`.
---
---In `show` and `configure`, explicit booleans set the lifecycle flags:
---`clearonsubmit = false` keeps submitted text. Pass `false` to unset a
---callback, highlighter or validator; `prompt` and `maxrows` describe their
---own default-restoring behavior.
compy.input = {}

-- api: {"kind": "field", "members": "closed", "checks": ["input.callbacks.surface"]}
---Live widget callback table for the active project run, or `nil` when no
---project run is active (such as at an idle console).
---@type InputCallbacks?
compy.input.callbacks = nil

-- api: {"kind": "field", "members": "closed", "checks": ["input.hooks.surface"]}
---Per-channel generic event handlers.
---@type InputHooks
compy.input.hooks = {}

-- api: {"kind": "field", "members": "closed", "checks": ["input.shortcuts.surface"]}
---Per-channel combo shortcut tables checked before `compy.input.hooks`.
---@type InputShortcuts
compy.input.shortcuts = {}

-- api: {"kind": "namespace", "members": "closed"}
---Stateless handler wrappers controlling key-repeat filtering and event
---propagation.
compy.input.fn = {}

-- api: {"checks": ["input.show.basic", "input.show.preserves-draft", "input.show.already-shown"], "failures": [{"id": "unknown-or-lifecycle-key", "condition": "`config` contains an unrecognized key or a lifecycle callback key (`beforesubmit`, `aftersubmit`, `beforecancel`, `aftercancel`).", "channel": "raises", "checks": ["input.show.bad-key"]}, {"id": "invalid-value", "condition": "`text`, `cursor`, or `maxrows` fails shape or range validation.", "channel": "raises", "checks": ["input.show.bad-value"]}]}
---Show the project's input widget and apply any supplied configuration keys.
---`config` is optional (omitting it behaves like `{}`). All keys in `config`
---are optional. Omitting `text` preserves any existing draft; pass `text = ""`
---to start empty. Calling `show` while the widget is already visible warns and
---does nothing unless `force = true`.
---
---```lua
---compy.input.show({
---  prompt = "Command:",
---  maxrows = 3,
---  textsubmitted = function(text)
---    print("Ran: " .. text)
---  end,
---})
---```
---@param config? InputShowConfig Optional widget configuration table.
function compy.input.show(config) end

-- api: {"checks": ["input.hide"]}
---Hide the input widget without firing cancel callbacks.
---Preserves draft text, cursor position, selection, prompt, callbacks, and
---lifecycle flags for the next `compy.input.show()`.
---
---```lua
---compy.input.hide()
---```
function compy.input.hide() end

-- api: {"checks": ["input.configure.shown", "input.configure.hidden"], "failures": [{"id": "unknown-or-show-only-key", "condition": "`config` contains an unknown key, a lifecycle callback key, or a `show`-only key (`text`, `cursor`, `force`).", "channel": "raises", "checks": ["input.configure.bad-key"]}, {"id": "invalid-maxrows", "condition": "`maxrows` is not `false` or an integer in `1..14`.", "channel": "raises", "checks": ["input.configure.bad-maxrows"]}]}
---Update persistent project-owned widget settings, whether the widget is
---currently visible or hidden.
---`config` is optional (omitting it behaves like `{}`). Accepts `prompt`,
---`maxrows`, `highlighter`, `validator`, `textsubmitted`, `limitreached`, and
---the four lifecycle flags (`clearonsubmit`, `hideonsubmit`, `clearoncancel`,
---`hideoncancel`). Explicit booleans set those flags; `false` turns a flag
---off. Other fields describe their own unset or default-restoring behavior.
---
---```lua
---compy.input.configure({
---  clearonsubmit = false,
---  hideoncancel = true,
---})
---```
---@param config? InputConfigureConfig Persistent settings to update.
function compy.input.configure(config) end

-- api: {"checks": ["input.clear.shown", "input.clear.hidden"]}
---Empty the input widget's draft text, clear any validation error, reset undo
---history, and move the cursor to `(1, 1)` without firing callbacks.
---Logs a warning and does nothing while the widget is hidden.
---
---```lua
---compy.input.clear()
---```
function compy.input.clear() end

-- api: {"checks": ["input.is-visible"]}
---Return whether the project's input widget is currently visible.
---
---```lua
---compy.input.hooks.keypressed = function(key)
---  if compy.input.isVisible() then return end
---  if key == "space" then jump() return true end
---end
---```
---@return boolean visible `true` when the widget is shown; `false` otherwise.
function compy.input.isVisible() end

-- api: {"checks": ["input.get-text.shown", "input.get-text.hidden"]}
---Return the input widget's current draft as a single string with lines
---joined by `"\n"`, or `nil` while the widget is hidden.
---An empty visible widget returns `""`. Reading while hidden does not warn.
---
---```lua
---local draft = compy.input.getText()
---```
---@return string? text Current draft text, or `nil` when hidden.
function compy.input.getText() end

-- api: {"checks": ["input.set-text.string", "input.set-text.lines", "input.set-text.keep-cursor", "input.set-text.hidden"], "failures": [{"id": "invalid-text", "condition": "The widget is visible and `text` is not a string, `false`, `nil`, or a dense array of strings.", "channel": "raises", "checks": ["input.set-text.invalid"]}]}
---Replace the visible input widget's draft text.
---Accepts a single string or a dense array of line strings (embedded newlines
---always split into lines). Moves the cursor to the end unless `keepCursor`
---is truthy (which clamps the existing cursor into the new text). Passing
---`nil` or `false` keeps the text and still applies the cursor rule. Every
---call on a visible widget clears its selection and edit history, even when
---the text stays unchanged. Logs a warning and does nothing while hidden.
---
---```lua
---compy.input.setText("hello")
---compy.input.setText({ "line 1", "line 2" }, true)
---```
-- api.param: {"default": null}
---@param text? string|string[]|false New draft text, or `nil`/`false` to keep the current text.
-- api.param: {"default": false}
---@param keepCursor? boolean When truthy, keep and clamp the current cursor position instead of moving to the end.
function compy.input.setText(text, keepCursor) end

-- api: {"checks": ["input.get-cursor.shown", "input.get-cursor.hidden"]}
---Return the input widget's 1-based `(line, col)` caret position in UTF-8
---characters, or `nil` while the widget is hidden.
---
---```lua
---local line, col = compy.input.getCursor()
---```
---@return integer? line 1-based line number, or `nil` when hidden.
---@return integer? col 1-based character column (`1` to `ulen + 1`), or `nil` when hidden.
function compy.input.getCursor() end

-- api: {"checks": ["input.set-cursor.shown", "input.set-cursor.clamped", "input.set-cursor.hidden"], "failures": [{"id": "invalid-cursor", "condition": "`line` or `col` is not a number when the widget is shown.", "channel": "raises", "checks": ["input.set-cursor.invalid"]}]}
---Move the input widget's caret to 1-based `(line, col)` in UTF-8 characters.
---Out-of-range coordinates clamp to the text bounds. Logs a warning and does
---nothing while the widget is hidden.
---
---```lua
---compy.input.setCursor(1, 1)
---```
---@param line integer 1-based line number.
---@param col integer 1-based character column.
function compy.input.setCursor(line, col) end

-- api: {"checks": ["input.fn.ignore-repeat"]}
---Wrap a `keypressed` handler so OS key repeats (`isrepeat == true`) are
---skipped without calling `fn`.
---Does not change propagation: a fresh press returns whatever `fn` returns,
---and a skipped repeat returns nothing.
---
---```lua
---local fn = compy.input.fn
---compy.input.shortcuts.keypressed["alt+p"] = fn.stopHere(fn.ignoreRepeat(togglePause))
---```
---@param fn fun(key: string, scancode: string, isrepeat: boolean): boolean? Keypress handler to wrap.
---@return fun(key: string, scancode: string, isrepeat: boolean): boolean? wrapped Handler that ignores repeats.
function compy.input.fn.ignoreRepeat(fn) end

-- api: {"checks": ["input.fn.stop-here"]}
---Wrap an optional handler so the event is always consumed (returns `true`).
---Call with no argument to swallow a combo or modifier class without running
---anything.
---
---```lua
---compy.input.shortcuts.keypressed["alt+*"] = compy.input.fn.stopHere()
---```
-- api.param: {"default": null}
---@param fn? fun(...: any): any Optional handler to invoke before consuming.
---@return fun(...: any): true wrapped Consuming handler that always returns `true`.
function compy.input.fn.stopHere(fn) end

-- api: {"checks": ["input.fn.side-run"]}
---Wrap an optional handler so the event always falls through (returns
---`false`), even if `fn` itself returns a truthy value.
---
---```lua
---compy.input.shortcuts.keypressed["backspace"] = compy.input.fn.sideRun(onBackspace)
---```
-- api.param: {"default": null}
---@param fn? fun(...: any): any Optional side-effect handler to invoke.
---@return fun(...: any): false wrapped Non-consuming handler that always returns `false`.
function compy.input.fn.sideRun(fn) end
