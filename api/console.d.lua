---@meta

-- api: {"case": "query", "checks": ["console.project.query", "console.project.query-running", "console.project.query-paused", "console.project.query-nil", "console.project.query-readonly"]}
---Print and return the name of the open workspace project as one Lua string.
---You can also pass `nil`. Your program—whether running, paused, or an
---isolated read-only program—keeps its current state and the rest of the
---calling line or handler runs normally.
---
---```lua
---local name = project()
---print("Working in " .. name)
---```
-- api.param: {"default": null}
---@param name? nil Omit or pass `nil` to query the selected workspace project.
---@return string name Selected workspace project name.
function project(name) end

-- api: {"case": "switch", "checks": ["console.project.switch-existing", "console.project.switch-current", "console.project.create", "console.project.switch-readonly", "console.project.pcall-limit"], "failures": [{"id": "invalid-name", "condition": "Argument is a non-string (other than nil), an empty string, invalid UTF-8, longer than 60 characters, contains `..` or `/`, uses a reserved temporary name, or fails workspace/domain validation.", "channel": "returns", "checks": ["console.project.refuse-validation"]}, {"id": "preparation-failed", "condition": "Target structure or observable storage restriction fails non-mutating preparation before acceptance.", "channel": "returns", "checks": ["console.project.refuse-preparation"]}, {"id": "post-acceptance-failure", "condition": "Opening or creating the target fails after lifecycle acceptance.", "channel": "device", "checks": ["console.project.late-failure"]}]}
---Open an existing workspace project or create a new one with starter files
---(`main.lua` and `README.md`).
---
---Before accepting the switch, Compy runs non-mutating validation and
---preparation checks. On refusal, Compy prints the reason and returns
---`false, message` while leaving project selection and any running or paused
---program intact.
---
---Every accepted named call is a lifecycle transition, including naming the
---already-open project (which stops its program and resets its execution
---environment without restoring source files). An accepted call interrupts
---the calling console line or handler and does not return normally; enclosing
---assignments and trailing statements do not complete. Catching the
---interruption with `pcall` does not produce a switch result.
---
---If opening or creating the target fails after acceptance, Compy restores
---the previous workspace project at its console with a clean environment and
---its program stopped, and prints an error naming the failed target.
---
---```lua
---project("drawings")
---```
---@param name string Workspace project name to open or create.
---@return false ok Returned on validation or preparation refusal (an accepted switch interrupts its caller and does not return normally).
---@return string message Explanation of the refusal.
function project(name) end

-- api: {"checks": ["console.prj-alias"]}
---`prj` is another name for `project`. Use `prj()` to find out which project
---is open, or `prj("scratchpad")` to open or create one.
---
---```lua
---local current = prj()
---prj("scratchpad")
---```
prj = project

-- api: {"checks": ["console.clone"], "failures": [{"id": "missing-source", "condition": "Source project `old` does not exist.", "channel": "device", "checks": ["console.clone.missing-source"]}, {"id": "invalid-or-existing-target", "condition": "Target name `new` fails filename validation or already exists.", "channel": "device", "checks": ["console.clone.bad-target"]}, {"id": "copy-failed", "condition": "Copying files to the target directory fails.", "channel": "device", "checks": ["console.clone.io-error"]}]}
---Copy an existing project `old` to a new project named `new`.
---Refuses and prints a reason in the console output if `old` does not exist,
---`new` is invalid or already taken, or copying fails.
---
---```lua
---clone("microbit", "myboard")
---```
---@param old string Existing source project name.
---@param new string New destination project name.
function clone(old, new) end

-- api: {"checks": ["console.reset"], "failures": [{"id": "unexpected-arguments", "condition": "One or more arguments are passed to `reset()`.", "channel": "device", "checks": ["console.reset.refuse-args"]}]}
---Reset the current runtime state without modifying project files.
---Stops any live program (calling its `love.quit` callback), clears globals,
---handlers, hooks, shortcuts, and settings, stops all playing audio, clears
---the console output, scrollback, and picture canvas, and prints
---`Runtime reset for <project>. All files kept.`.
---
---A successful reset ends the calling line or callback. If you pass an
---argument, Compy prints a message and leaves the program as it was.
---
---```lua
---reset()
---```
function reset() end

-- api: {"checks": ["console.edit", "console.edit.default-main"], "failures": [{"id": "no-open-project", "condition": "No project is open.", "channel": "device", "checks": ["console.edit.no-project"]}, {"id": "invalid-or-unreadable", "condition": "Filename fails validation, cannot be read, or contains non-UTF-8 bytes.", "channel": "device", "checks": ["console.edit.refused"]}]}
---Open a project file in the block editor. With no filename, `edit()` opens
---`main.lua`. If you give a new filename, Compy creates the file when you
---first save it. When an idle or paused program is live, opening the editor
---stops it and ends the calling line; from an idle console with no live
---program, `edit()` returns normally. Calls from a running main loop or from
---`love.quit` have no effect.
---
---```lua
---edit()
---edit("helpers.lua")
---```
-- api.param: {"default": "main.lua"}
---@param name? string Project filename to edit (defaults to `"main.lua"`).
function edit(name) end

-- api: {"checks": ["console.tidy", "console.tidy.default-main"], "failures": [{"id": "refused", "condition": "No project is open, the file does not exist, contains syntax or formatting errors, or cannot be saved.", "channel": "returns", "checks": ["console.tidy.refused"]}]}
---Format a project file to match the Compy editor's layout and width (64
---columns), saving with LF line endings only when the content changes.
---Prints a refusal and leaves the file untouched when formatting fails.
---
---```lua
---local ok = tidy("main.lua")
---```
-- api.param: {"default": "main.lua"}
---@param name? string Project filename to format (defaults to `"main.lua"`).
---@return boolean tidy `true` if the file is now formatted; `false` if refused.
function tidy(name) end

-- api: {"checks": ["console.run", "console.run.named-project", "console.run.custom-entry", "console.run.self-replace"], "failures": [{"id": "already-running", "condition": "Typed from the console while a program is running or paused.", "channel": "device", "checks": ["console.run.already-running"]}, {"id": "missing-project-or-entry", "condition": "Named project does not exist, entry filename is invalid, or entry file is missing or unreadable.", "channel": "device", "checks": ["console.run.refused"]}]}
---Run the open project or an existing named project from `main.lua` or an
---explicit entry file, starting from a clean execution environment and blank
---picture canvas.
---
---To create a project, use `project(name)`. If a program is running or
---paused, typing `run()` at the console prints a refusal. A program can call
---`run()` to replace itself. On success, code after the call on the same line
---or in the same callback is skipped.
---
---```lua
---run()
---run("pong")
---run(nil, "demo.lua")
---run("microbit", "main.lua")
---```
---@param name? string Existing project name to open and run; omit or pass `nil` to run the open project.
-- api.param: {"default": "main.lua"}
---@param entry? string Project file to execute as the entry point (defaults to `"main.lua"`).
function run(name, entry) end

-- api: {"checks": ["console.stop"], "failures": [{"id": "nothing-running", "condition": "Called when no program is live.", "channel": "device", "checks": ["console.stop.nothing-running"]}]}
---Stop the live program and return to the console while keeping the current
---project open and its picture canvas visible via F12.
---Calls `love.quit`, clears program globals, handlers, hooks, shortcuts,
---serial handlers, input widget, and program-loaded modules, resets graphics,
---keyboard, mouse, and audio volume, and ends looping audio.
---
---An accepted call interrupts the calling line or handler through the
---lifecycle boundary and does not return normally.
---
---```lua
---stop()
---```
function stop() end

-- api: {"checks": ["console.pause", "console.pause.with-message"], "failures": [{"id": "nothing-running", "condition": "Called when no program is live.", "channel": "device", "checks": ["console.pause.nothing-running"]}]}
---Pause a live program and return control to the console while preserving all
---program variables, handlers, canvas contents, and mouse settings for
---`continue()`.
---If `msg` is provided, it is converted with `tostring`, stripped of a
---trailing newline, and printed in the console output (appending
---`(F12 shows the picture)` when the program has drawn).
---
---```lua
---pause("Inspecting player state")
---```
-- api.param: {"default": null}
---@param msg? any Optional message shown in the console when paused.
function pause(msg) end

-- api: {"checks": ["console.continue"], "failures": [{"id": "nothing-paused", "condition": "Called when no program is paused.", "channel": "device", "checks": ["console.continue.nothing-paused"]}]}
---Resume a paused program, restoring its saved screen mode, event handlers,
---serial delivery, mouse state, and any key releases owed while paused.
---
---```lua
---continue()
---```
function continue() end

-- api: {"checks": ["console.eval"], "failures": [{"id": "non-string", "condition": "`s` is not a string.", "channel": "raises", "checks": ["console.eval.non-string"]}, {"id": "syntax-or-runtime-error", "condition": "`s` is not a valid Lua expression or raises during evaluation.", "channel": "raises", "checks": ["console.eval.error"]}]}
---Evaluate a string `s` as a Lua expression (`"return " .. s`) in the
---program's environment and return its first result.
---Syntax and runtime errors propagate to the caller. Use `print(eval(s))` to
---display the result, or `loadstring(s)` to compile statements.
---
---```lua
---local n = eval("2 + 3 * 4")
---print(n) -- 14
---```
---@param s string Lua expression source text.
---@return any result First value produced by the expression.
function eval(s) end

-- api: {"checks": ["console.cls"]}
---Clear the console's visible text grid and move its grid cursor to `(1, 1)`.
---Unlike Ctrl+L, `cls()` clears only the active screen grid and preserves
---kept scrollback rows.
---
---```lua
---cls()
---```
function cls() end

-- api: {"checks": ["console.app-ver"]}
---Print the Compy IDE version string from the packaged `ver.txt` file.
---
---```lua
---appVer()
---```
function appVer() end

-- api: {"checks": ["console.quit"]}
---Request exit through `love.event.quit`.
---Calls `love.quit` for every live program before teardown. Stops a running
---interactive program back to the console, or exits the IDE when idle.
---
---```lua
---quit()
---```
function quit() end

-- api: {"checks": ["console.read-file", "console.read-file.quiet"], "failures": [{"id": "missing-or-unreadable", "condition": "No project is open, or `name` does not exist or cannot be read.", "channel": "returns", "checks": ["console.read-file.missing"]}]}
---Read a file from the open project and return its entire contents as a
---single string.
---Returns `nil` when the file is missing or unreadable, printing a refusal
---message to the console unless `quiet` is truthy.
---
---```lua
---local text = readFile("notes.txt")
---local optional = readFile("save.txt", true)
---```
---@param name string Filename inside the open project.
-- api.param: {"default": false}
---@param quiet? boolean When truthy, suppress the console refusal message if the file cannot be read.
---@return string? content File contents, or `nil` on refusal.
function readFile(name, quiet) end

-- api: {"checks": ["console.read-lines"], "failures": [{"id": "missing-or-unreadable", "condition": "No project is open, or `name` does not exist or cannot be read.", "channel": "returns", "checks": ["console.read-lines.missing"]}]}
---Read a file from the open project and return its contents split into an
---array of line strings.
---Returns `nil` and prints a refusal to the console if the file does not
---exist or cannot be read.
---
---```lua
---local lines = readLines("main.lua")
---if lines then print(#lines) end
---```
---@param name string Filename inside the open project.
---@return string[]? lines Array of lines, or `nil` on refusal.
function readLines(name) end

-- api: {"checks": ["console.write-file.string", "console.write-file.lines"], "failures": [{"id": "invalid-or-unwritable", "condition": "No project is open, `name` fails filename validation, or the file cannot be written.", "channel": "device", "checks": ["console.write-file.refused"]}]}
---Write `content` to a file inside the open project, replacing any previous
---contents atomically.
---Accepts either a single string or an array of line strings (joined with
---`"\n"`). Prints `<name> written` on success, or a refusal message on
---invalid filenames (empty, non-UTF-8, over 60 characters, containing `..` or
---`/`, or using a reserved temporary name) or write failure.
---
---```lua
---writeFile("score.txt", "42")
---writeFile("lines.txt", { "first", "second" })
---```
---@param name string Destination filename inside the open project.
---@param content string|string[] Text string or sequence of line strings to write.
function writeFile(name, content) end
