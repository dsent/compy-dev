---@meta

---Screen display mode.
---@alias ScreenMode
---| "text" # Console text mode.
---| "combined" # Split text and picture mode.
---| "picture" # Full-screen picture mode.

---RGB triplet (0-255 per channel).
---@alias ColorRGB [integer, integer, integer]

---Event handler with optional boolean return.
---@alias EventHandler fun(...: any): boolean?

---Line filter with multiple optional returns.
---@alias LineFilter fun(line: string): boolean, string?, integer?

---Generic container box.
---@class Box<T>
---@field value T Stored value.

---Configuration options for text input.
---@class InputConfig
-- api.field: {"default": true, "checks": ["input.clearonsubmit"]}
---@field clearonsubmit? boolean Clear text after successful submission.
-- api.field: {"profiles": ["extended"], "default": false, "checks": ["input.compasshint"]}
---@field compasshint? boolean Show compass hint indicator.
---@field maxwidth? integer | "auto" Maximum width in pixels or `"auto"`.
---@field textsubmitted? fun(text: string) Callback invoked when text is submitted.

---Interactive widget instance.
---@class Widget
---@field label string Current label text.
local Widget = {}

-- api: {"checks": ["widget.set-text"], "fixture": "fixture.widget"}
---Update the widget's displayed text.
---@param text string New text to display.
---@return boolean ok True when text changed.
function Widget:setText(text) end

---Pin drive mode enum.
---@enum PinMode
local PinMode = {
  ---Digital input mode.
  input = 0,
  ---Digital output mode.
  output = 1,
}

---Top-level Compy namespace.
compy = {}

---Screen control namespace.
compy.screen = {}

---Terminal control namespace.
compy.terminal = {}

---Serial link namespace.
compy.serial = {}

-- api: {"members": "indexed", "kind": "collection"}
---Indexed palette colors.
---@type table<integer, ColorRGB>
compy.color = {}

---Black palette entry at index 1.
compy.color[1] = { 0, 0, 0 }

-- api: {"checks": ["screen.get-mode"]}
---Return the mode the screen currently shows.
---
---```lua
---local mode = compy.screen.getMode()
---```
---@return ScreenMode mode Current screen mode.
function compy.screen.getMode() end

-- api: {"checks": ["screen.show"], "failures": [{"id": "invalid-mode", "condition": "Mode is not a valid ScreenMode.", "channel": "raises", "checks": ["screen.show.invalid"]}]}
---Switch the screen display mode.
---@param mode ScreenMode Target screen mode.
function compy.screen.show(mode) end

-- api: {"checks": ["screen.read-file"]}
---Read a file from the open project, returning `nil, err` when missing.
---@param name string Relative file path.
-- api.param: {"default": false, "checks": ["screen.read-file.quiet"]}
---@param quiet? boolean Suppress console error output.
---@return string? content File contents, or nil on failure.
---@return string? err Error message when content is nil.
function readFile(name, quiet) end

-- api: {"checks": ["console.log"]}
---Write formatted arguments to the log.
---@param tag string Log category prefix.
---@param ... any Additional values to format.
---@return nil, string err Always returns nil followed by error when disabled.
function logValues(tag, ...) end

-- api: {"case": "query", "checks": ["project.query"]}
---Print and return the open project's name.
---@return string name Open project name.
function project() end

-- api: {"case": "switch", "checks": ["project.switch"], "failures": [{"id": "invalid-name", "condition": "Name is empty or invalid.", "channel": "returns", "checks": ["project.switch.invalid"]}]}
---Switch to or create the named project.
---@param name string Project name.
---@return boolean? ok False on validation refusal.
---@return string? message Refusal explanation.
function project(name) end

---Command shorthand for `project`.
prj = project

---Namespace shorthand for `compy.terminal`.
tty = compy.terminal

---Namespace shorthand for `love.graphics`.
gfx = love.graphics

---Runtime Lua language version (built-in global).
_VERSION = "Lua 5.1"

---Maximum terminal rows.
MAX_ROWS = 24

---Sentinel negative offset.
MIN_OFFSET = -1

-- api: {"kind": "constant"}
---Platform-defined event ID supplied by C headers.
---@type integer
CODAL_EVENT_ID = nil

-- api: {"kind": "callback", "initial": null, "checks": ["serial.line"], "fixture": "fixture.serial"}
---Called when a full line arrives over serial.
---@type fun(line: string)?
compy.serial.line = nil

-- api: {"profiles": ["extended"]}
---Optional magnetometer namespace.
compy.compass = {}

-- api: {"profiles": ["extended"], "checks": ["compass.heading"]}
---Return magnetic heading in degrees.
---@return integer degrees Heading from 0 to 359.
function compy.compass.heading() end

-- api: {"checks": ["helpers.clone"]}
---Return a shallow copy preserving the input type.
---@generic T
---@param obj T Value to clone.
---@return T copy Cloned value.
function cloneValue(obj) end

-- api: {"checks": ["helpers.map"]}
---Transform table values while preserving keys.
---@generic K, V, R
---@param t table<K, V> Source table.
---@param f fun(v: V): R Mapping function.
---@return table<K, R> mapped Mapped table.
function mapTable(t, f) end

-- api: {"checks": ["helpers.freeze"]}
---Return a bounded generic table reference.
---@generic T : table
---@param t T Table to freeze.
---@return T frozen Frozen table.
function freezeTable(t) end

-- api: {"checks": ["gfx.draw-line"]}
---Draw connected line segments via aliased graphics call.
---@type fun(ax: number, ay: number, bx: number, by: number, ...: number) | fun(points: number[])
drawLine = love.graphics.line
