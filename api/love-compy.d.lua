---@meta

-- api: {"replaces": "love115.callbacks:love.quit", "kind": "callback", "initial": null, "checks": ["love.quit.stop", "love.quit.no-veto", "love.quit.crash-skips"]}
---Called when a live program is torn down (`stop()`, Ctrl+Q, Ctrl+R, Ctrl+T,
---`edit()`, `reset()`, `run()`, `project(name)`, `quit()`, or natural program
---end).
---
---Runs at the start of teardown before the IDE clears globals, handlers, and
---the input widget, so your variables, `writeFile`, and `compy.serial.send`
---still work. Unsent bytes queued for the serial board before teardown are
---dropped first so a final line sent from `love.quit` goes out last.
---
---Unlike stock LÖVE, the return value is ignored: a program cannot refuse or
---defer a stop. Not called when top-level startup code raises or when
---Ctrl+Escape exits the IDE immediately. Lifecycle calls (`stop()`, `run()`,
---`project(name)`, `reset()`) inside `love.quit` end the callback immediately
---and are dropped so teardown continues.
---
---```lua
---function love.quit()
---  writeFile("best.txt", tostring(bestScore))
---end
---```
---@type fun()?
love.quit = nil

-- api: {"kind": "callback", "initial": null, "checks": ["love.singleclick"]}
---Compy derived pointer callback invoked when a mouse press and release stay
---within 2.5 pixels on both axes and no second click arrives within 0.4
---seconds (or immediately once the pointer drifts 2.5 pixels or more after
---release). Moving 2.5 pixels or more while holding the button cancels the
---click gesture.
---
---Seeded into `compy.input.hooks.singleclick` as a consuming hook at program
---start; assign `compy.input.hooks.singleclick` directly if sharing clicks
---with an input widget.
---
---```lua
---function love.singleclick(x, y)
---  placeTile(x, y)
---end
---```
---@type fun(x: number, y: number)?
love.singleclick = nil

-- api: {"kind": "callback", "initial": null, "checks": ["love.doubleclick"]}
---Compy derived pointer callback invoked when two valid clicks occur within
---0.4 seconds and within 2.5 pixels on both axes of the first release. Each
---pair is consumed separately; clicks at separate positions remain singles.
---
---Seeded into `compy.input.hooks.doubleclick` as a consuming hook at program
---start; assign `compy.input.hooks.doubleclick` directly if sharing clicks
---with an input widget.
---
---```lua
---function love.doubleclick(x, y)
---  removeTile(x, y)
---end
---```
---@type fun(x: number, y: number)?
love.doubleclick = nil

-- api: {"replaces": "love115.graphics:love.graphics.setCanvas", "checks": ["love.graphics.set-canvas.screen", "love.graphics.set-canvas.custom"]}
---Compy-adapted `love.graphics.setCanvas`: calling with no arguments, `nil`,
---or a table with `t[1] == nil` binds the program's offscreen picture canvas
---(with stencil enabled) rather than LÖVE's raw window. Passing one or more
---program canvases forwards directly to LÖVE 11.5 `love.graphics.setCanvas`.
---
---```lua
---gfx.setCanvas(offscreen)
---gfx.circle("fill", 32, 32, 20)
---gfx.setCanvas() -- back to the program's picture
---```
---@param ... any Target canvas(es) or setup table, or none/`nil` for the program's picture.
function love.graphics.setCanvas(...) end

-- api: {"replaces": "love115.graphics:love.graphics.getCanvas", "checks": ["love.graphics.get-canvas"]}
---Compy-adapted `love.graphics.getCanvas`: returns `nil` when the program's
---picture canvas is the active render target (matching LÖVE's screen behavior),
---or returns the currently bound program canvas.
---@return any? canvas Active program canvas, or `nil` when drawing to the program's picture.
function love.graphics.getCanvas() end

-- api: {"replaces": "love115.graphics:love.graphics.setBackgroundColor", "checks": ["love.graphics.set-background-color"]}
---Compy-adapted `love.graphics.setBackgroundColor`: sets the LÖVE background
---color and records it with the program's picture so frames and pauses keep
---the chosen background.
---@param ... any Red, green, blue, optional alpha (`0..1`), or an RGBA table.
function love.graphics.setBackgroundColor(...) end

-- api: {"replaces": "love115.graphics:love.graphics.pop", "checks": ["love.graphics.pop"]}
---Compy-adapted `love.graphics.pop`: pops the graphics state stack and updates
---the persisted picture background color if the restored state changed it.
function love.graphics.pop() end

-- api: {"replaces": "love115.graphics:love.graphics.reset", "checks": ["love.graphics.reset"]}
---Compy-adapted `love.graphics.reset`: resets LÖVE graphics state, re-binds
---the program's picture canvas as the active target (with stencil), and resets
---the persisted picture background color to black.
function love.graphics.reset() end

-- api: {"replaces": "love115.graphics:love.graphics.arc", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.arc`: marks the program's picture as drawn
---(triggering automatic screen mode switching on first draw) and forwards all
---arguments to LÖVE 11.5 `love.graphics.arc`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.arc`.
function love.graphics.arc(...) end

-- api: {"replaces": "love115.graphics:love.graphics.circle", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.circle`: marks the program's picture as drawn
---and forwards all arguments to LÖVE 11.5 `love.graphics.circle`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.circle`.
function love.graphics.circle(...) end

-- api: {"replaces": "love115.graphics:love.graphics.draw", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.draw`: marks the program's picture as drawn
---and forwards all arguments to LÖVE 11.5 `love.graphics.draw`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.draw`.
function love.graphics.draw(...) end

-- api: {"replaces": "love115.graphics:love.graphics.drawInstanced", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.drawInstanced`: marks the program's picture as
---drawn and forwards all arguments to LÖVE 11.5 `love.graphics.drawInstanced`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.drawInstanced`.
function love.graphics.drawInstanced(...) end

-- api: {"replaces": "love115.graphics:love.graphics.drawLayer", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.drawLayer`: marks the program's picture as
---drawn and forwards all arguments to LÖVE 11.5 `love.graphics.drawLayer`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.drawLayer`.
function love.graphics.drawLayer(...) end

-- api: {"replaces": "love115.graphics:love.graphics.ellipse", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.ellipse`: marks the program's picture as drawn
---and forwards all arguments to LÖVE 11.5 `love.graphics.ellipse`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.ellipse`.
function love.graphics.ellipse(...) end

-- api: {"replaces": "love115.graphics:love.graphics.line", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.line`: marks the program's picture as drawn
---and forwards all arguments to LÖVE 11.5 `love.graphics.line`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.line`.
function love.graphics.line(...) end

-- api: {"replaces": "love115.graphics:love.graphics.points", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.points`: marks the program's picture as drawn
---and forwards all arguments to LÖVE 11.5 `love.graphics.points`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.points`.
function love.graphics.points(...) end

-- api: {"replaces": "love115.graphics:love.graphics.polygon", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.polygon`: marks the program's picture as drawn
---and forwards all arguments to LÖVE 11.5 `love.graphics.polygon`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.polygon`.
function love.graphics.polygon(...) end

-- api: {"replaces": "love115.graphics:love.graphics.print", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.print`: marks the program's picture as drawn
---and forwards all arguments to LÖVE 11.5 `love.graphics.print`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.print`.
function love.graphics.print(...) end

-- api: {"replaces": "love115.graphics:love.graphics.printf", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.printf`: marks the program's picture as drawn
---and forwards all arguments to LÖVE 11.5 `love.graphics.printf`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.printf`.
function love.graphics.printf(...) end

-- api: {"replaces": "love115.graphics:love.graphics.rectangle", "checks": ["love.graphics.draw-marks-picture"]}
---Compy-adapted `love.graphics.rectangle`: marks the program's picture as
---drawn and forwards all arguments to LÖVE 11.5 `love.graphics.rectangle`.
---@param ... any Arguments forwarded to LÖVE `love.graphics.rectangle`.
function love.graphics.rectangle(...) end

-- api: {"replaces": "love115.event:love.event.quit", "checks": ["love.event.quit"]}
---Compy-adapted `love.event.quit`: tags the quit event internally so the IDE
---distinguishes program-requested exits from Android OS shutdowns while
---preserving the exit status (`number` or `"restart"`).
-- api.param: {"default": 0}
---@param exitstatus? integer|"restart" Optional numeric exit code or `"restart"`.
function love.event.quit(exitstatus) end

-- api: {"replaces": "love115.event:love.event.push", "checks": ["love.event.push"]}
---Compy-adapted `love.event.push`: tags `"quit"` events before forwarding to
---LÖVE 11.5 `love.event.push`; all other events pass through unchanged.
---@param n string Event name.
---@param a? any First event argument.
---@param b? any Second event argument.
---@param c? any Third event argument.
---@param d? any Fourth event argument.
---@param e? any Fifth event argument.
---@param f? any Sixth event argument.
function love.event.push(n, a, b, c, d, e, f) end

-- api: {"checks": ["love.gfx-alias"]}
---Shorthand alias for the program's wrapped `love.graphics` table, sharing
---table identity.
---
---```lua
---gfx.setColor(pal[pal.yellow + pal.bright])
---gfx.rectangle("fill", 50, 50, 120, 80)
---```
gfx = love.graphics
