---@meta

---Which combination of console text and program picture the screen shows.
---@alias ScreenMode
---| "text" # Console text, status line, and input field.
---| "combined" # Console text overlaid on the program's picture.
---| "picture" # The program's picture alone on the full screen.

-- api: {"kind": "namespace", "members": "closed", "checks": ["compy.unknown-field-raises"]}
---Top-level Compy platform namespace.
---Assigning an unknown key on `compy` raises an error on the assigning line;
---assigning `compy.input` or `compy.serial` raises an error.
compy = {}

-- api: {"checks": ["compy.ask.submit", "compy.ask.cancel", "compy.ask.args"], "failures": [{"id": "keypressed-collision", "condition": "`compy.input.hooks.keypressed` or `love.keypressed` is already set.", "channel": "raises", "checks": ["compy.ask.collision"]}, {"id": "invalid-text-or-cursor", "condition": "`text` is neither a string nor a dense array of strings, or `cursor` is not a `{ line, col }` pair of numbers.", "channel": "raises", "checks": ["compy.ask.invalid-args"]}]}
---Show a one-shot input prompt using the simple API.
---Saves the current widget lifecycle flags and callbacks, enables
---clear-and-hide on both submit and cancel, and shows the widget. Pressing
---Enter restores settings and calls `compy.answered(text)`; pressing Escape
---restores settings and calls `compy.answered(nil)`.
---
---All parameters are optional: omitting `prompt` or `highlighter` keeps any
---previously configured widget setting (pass `false` to clear or restore the
---default), omitting `text` leaves any existing draft intact (pass `""` to
---start empty), and omitting `cursor` keeps the default end-of-text caret
---position.
---
---Raises if the program has already installed `compy.input.hooks.keypressed`
---or `love.keypressed` (use `compy.input.show` when combining text entry with
---custom key handling).
---
---```lua
---compy.answered = function(name)
---  if name then print("Hello, " .. name) else print("Cancelled") end
---end
---compy.ask("Your name?")
---```
---@param prompt? string|false Prompt label shown in the widget status line (`false` restores the default).
---@param highlighter? InputHighlighter|false Syntax highlighter function for the draft (`false` clears highlighting).
---@param text? string|string[] Initial draft text.
---@param cursor? InputCursor Initial 1-based `{ line, col }` caret position.
function compy.ask(prompt, highlighter, text, cursor) end

-- api: {"checks": ["compy.unask"]}
---Withdraw an active `compy.ask` question, hiding the widget and restoring
---its saved settings without calling `compy.answered`.
---
---```lua
---compy.unask()
---```
function compy.unask() end

-- api: {"kind": "callback", "initial": null, "checks": ["compy.answered.submit", "compy.answered.cancel"]}
---Called when a question opened by `compy.ask` finishes.
---Receives the submitted string (lines joined with `"\n"`) on Enter, or `nil`
---when the user presses Escape. Widget settings are restored before this
---callback runs, so it may call `compy.ask` again for a follow-up question.
---@type fun(answer: string?)?
compy.answered = nil

-- api: {"kind": "callback", "initial": null, "checks": ["compy.askkey.consume", "compy.askkey.passthrough"]}
---Called for non-modifier, non-text key presses (and Ctrl/Alt chords) while a
---`compy.ask` question is open, after platform keys and program shortcuts.
---Return a truthy value to consume the key and prevent the input widget from
---handling it; return nothing or `false` to let normal editing continue.
---
---```lua
---compy.askkey = function(key)
---  if key == "f1" then
---    print("Type your answer and press Enter.")
---    return true
---  end
---end
---```
---@type (fun(key: string, scancode: string, isrepeat: boolean): boolean?)?
compy.askkey = nil

-- api: {"kind": "namespace", "members": "closed"}
---Console text-grid output controls.
compy.terminal = {}

-- api: {"checks": ["terminal.goto-xy"], "failures": [{"id": "non-numeric", "condition": "`x` or `y` cannot be converted to a number with `tonumber`.", "channel": "raises", "checks": ["terminal.goto-xy.non-numeric"]}]}
---Move the console text grid cursor to 1-based column `x` and row `y`.
---Values are floored to whole numbers and clamped to the grid bounds (64
---columns; 16 rows when an input field is shown, or 17 rows while a running
---program owns input with no field shown). Use `cls()` to clear the grid.
---
---```lua
---cls()
---compy.terminal.gotoXY(1, 1)
---io.write("Top left")
---```
---@param x number 1-based column coordinate.
---@param y number 1-based row coordinate.
function compy.terminal.gotoXY(x, y) end

-- api: {"checks": ["terminal.set-echo"], "failures": [{"id": "invalid-arg", "condition": "Argument count is not 1 or `on` is not a boolean.", "channel": "raises", "checks": ["terminal.set-echo.invalid-arg"]}]}
---Enable or disable echoing accepted console input lines into the console
---output. Takes effect on the next accepted console line and resets to `true`
---when a run starts or stops.
---
---```lua
---tty.setEcho(false)
---```
---@param on boolean `true` to echo typed console lines; `false` to hide them.
function compy.terminal.setEcho(on) end

-- api: {"checks": ["terminal.tty-alias"]}
---Shorthand alias for `compy.terminal`, sharing table identity.
---
---```lua
---tty.gotoXY(1, 5)
---```
tty = compy.terminal

-- api: {"kind": "namespace", "members": "closed"}
---Controls which combination of console text and program picture is shown.
---
---Automatic mode transitions during a run:
--- - A program starts in `"text"` mode with a clean picture canvas.
--- - The first graphics draw call from a running program automatically switches
---   to `"picture"` mode unless the program already called `compy.screen.show`.
--- - Drawing from the console switches to `"combined"` mode so console text
---   stays visible over the picture.
--- - `pause()` switches to `"text"` mode; `continue()` restores the program's
---   mode; `stop()` keeps the last picture viewable via F12 until the next
---   `run()` or `reset()`.
compy.screen = {}

-- api: {"checks": ["screen.show"], "failures": [{"id": "invalid-mode", "condition": "`mode` is not `\"text\"`, `\"combined\"`, or `\"picture\"`.", "channel": "raises", "checks": ["screen.show.invalid-mode"]}]}
---Set the active screen viewing mode (`"text"`, `"combined"`, or `"picture"`).
---A program's explicit choice overrides the automatic switch on first draw
---until the run ends. Raises an error on any other value.
---
---```lua
---compy.screen.show("combined")
---```
---@param mode ScreenMode Screen mode to display.
function compy.screen.show(mode) end

-- api: {"checks": ["screen.get-mode"]}
---Return the screen viewing mode currently displayed.
---
---```lua
---if compy.screen.getMode() == "picture" then
---  compy.screen.show("combined")
---end
---```
---@return ScreenMode mode Current screen mode.
function compy.screen.getMode() end

-- api: {"checks": ["screen.show-notice", "screen.clear-notice"], "failures": [{"id": "invalid-arg", "condition": "Argument count is not 1 or `text` is not a string.", "channel": "raises", "checks": ["screen.show-notice.invalid-arg"]}]}
---Display `text` in the notice band above the status line, or clear the
---notice band when `text` is `""`.
---
---```lua
---compy.screen.showNotice("Saved!")
---compy.screen.showNotice("")
---```
---@param text string Notice message to display, or `""` to clear.
function compy.screen.showNotice(text) end

-- api: {"kind": "namespace", "members": "closed"}
---Built-in font asset paths for `love.graphics.newFont`.
compy.fonts = {}

-- api: {"kind": "constant"}
---Ubuntu Mono Bold Nerd font file path.
compy.fonts.mono = "assets/fonts/ubuntu_mono_bold_nerd.ttf"

-- api: {"kind": "constant"}
---Press Start 2P pixel font file path.
compy.fonts.retro = "assets/fonts/PressStart2P-Regular.ttf"

-- api: {"kind": "constant"}
---FreeSans Bold font file path.
compy.fonts.sans = "assets/fonts/FreeSansBold.ttf"

-- api: {"kind": "constant"}
---FreeSerif Bold font file path.
compy.fonts.serif = "assets/fonts/FreeSerifBold.ttf"
