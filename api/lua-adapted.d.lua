---@meta

-- api: {"replaces": "lua51.base:dofile", "checks": ["lua.dofile.returns", "lua.dofile.env"], "failures": [{"id": "load-or-runtime-error", "condition": "No project is open, `name` cannot be read or compiled, or the chunk raises at run time.", "channel": "raises", "checks": ["lua.dofile.propagates-errors"]}]}
---Run a file from the open project in your program's environment. You receive
---every value the file returns. If Compy cannot read the file, the Lua syntax
---is invalid, or the file raises an error, the call raises an error.
---
---```lua
----- colors.lua
---return "red", "blue"
---```
---
---```lua
----- main.lua
---local first, second = dofile("colors.lua")
---print(first, second)
---```
---@param name string Filename inside the open project.
---@return any ... Values returned by the executed file.
function dofile(name) end

-- api: {"replaces": "lua51.base:loadfile", "checks": ["lua.loadfile.success", "lua.loadfile.env"], "failures": [{"id": "load-failure", "condition": "No project is open, the file is missing or unreadable, or compilation fails.", "channel": "returns", "checks": ["lua.loadfile.returns-nil-msg"]}]}
---Compile a file from the open project. Call the returned function when you
---want to run it. It uses your program's environment unless you supply `env`.
---If the file cannot be read or compiled, you get `nil` and an error message.
---
---```lua
---local fn, err = loadfile("level1.lua")
---if fn then fn() else print(err) end
---```
---@param name? string Filename inside the open project.
-- api.param: {"default": "bt"}
---@param mode? "b"|"t"|"bt" Chunk mode (`"b"` binary, `"t"` text, `"bt"` both; LuaJIT 2.1).
---@param env? table Optional environment table for the compiled chunk (LuaJIT 2.1); defaults to the program's environment.
---@return function? chunk Compiled chunk, or `nil` on error.
---@return string? message Error message when `chunk` is `nil`.
function loadfile(name, mode, env) end

-- api: {"replaces": "lua51.package:require", "checks": ["lua.require.project-module", "lua.require.evicts-on-run"], "failures": [{"id": "module-not-found", "condition": "Module cannot be found in the open project or standard search paths, or raises while loading.", "channel": "raises", "checks": ["lua.require.missing"]}]}
---Load a module from the open project (`<name>.lua`) or from bundled/standard
---Lua libraries.
---A project module executes in the program's environment. Modules first
---loaded by a program are removed from `package.loaded` when the program
---stops or restarts so each run starts fresh; modules preloaded by the IDE
---stay shared.
---
---```lua
---local hex = require("hex")
---```
---@param modname string Module name without `.lua` extension.
---@return any module Loaded module value (or `true` if the module returns nothing).
function require(modname) end

-- api: {"replaces": "lua51.base:loadstring", "checks": ["lua.loadstring.env"], "failures": [{"id": "syntax-error", "condition": "`text` cannot be compiled as Lua code.", "channel": "returns", "checks": ["lua.loadstring.error"]}]}
---Compile Lua code from a string. The returned function runs in your
---program's environment. If the code has a syntax error, you get `nil` and an
---error message.
---
---```lua
---local fn, err = loadstring("return 6 * 7", "=expr")
---if fn then print(fn()) else print(err) end
---```
---@param text string Lua source code or bytecode string.
---@param chunkname? string Optional chunk name used in error messages (defaults to `text`).
---@return function? chunk Compiled chunk, or `nil` on error.
---@return string? message Error message when `chunk` is `nil`.
function loadstring(text, chunkname) end

-- api: {"replaces": "lua51.base:load", "checks": ["lua.load.string", "lua.load.reader", "lua.load.custom-env"], "failures": [{"id": "syntax-or-reader-error", "condition": "Chunk fails to compile or reader fails.", "channel": "returns", "checks": ["lua.load.error"]}]}
---Compile a Lua string or reader function into a chunk bound to the program's
---environment by default, or to `env` when a table is supplied as the fourth
---argument.
---Preserves LuaJIT's `load` contract: returns the compiled function, or
---`nil, message` on failure.
---
---```lua
---local fn, err = load("return 6 * 7", "=calc", "t")
---```
---@param chunk string|fun():string? Source string or reader function yielding chunks.
---@param chunkname? string Optional chunk name for diagnostics.
-- api.param: {"default": "bt"}
---@param mode? "b"|"t"|"bt" Chunk mode (`"b"` binary, `"t"` text, `"bt"` both).
---@param env? table Optional environment table; defaults to the program's environment.
---@return function? fn Compiled chunk, or `nil` on error.
---@return string? message Error message when `fn` is `nil`.
function load(chunk, chunkname, mode, env) end

-- api: {"replaces": "lua51.base:print", "checks": ["lua.print.console"]}
---Convert each argument with `tostring`, join them with tabs (`"\t"`), write
---a line to standard output, and append that line to the Compy console.
---
---```lua
---print("score:", 120)
---```
---@param ... any Values to print.
function print(...) end

-- api: {"replaces": "lua51.io:io.write", "checks": ["lua.io.write.console", "lua.io.write.return-contract"], "failures": [{"id": "write-error", "condition": "Underlying output stream rejects the write.", "channel": "returns", "checks": ["lua.io.write.failure"]}]}
---Write strings or numbers to the current default output without a trailing
---newline. When `io.output()` is the default output, also writes each value
---to the Compy console text grid at the current cursor position.
---Preserves Lua 5.1 / LuaJIT 2.1's `io.write` contract: returns `true` on
---success, or `nil, message[, errno]` on failure.
---
---```lua
---io.write("Loading")
---io.write("...\n")
---```
---@param ... string|number Values to write.
---@return true? ok `true` on success, or `nil` on error.
---@return string? message Error message when `ok` is `nil`.
---@return integer? errno System error number on failure when provided by the underlying stream.
function io.write(...) end
