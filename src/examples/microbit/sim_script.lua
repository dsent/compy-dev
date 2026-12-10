-- The simulated script's world: the globals the board's Lua
-- starts with, require and module for the board's modules, and
-- the start of the script (source/main.cpp and
-- source/codal-lua.cpp in microbit-lua).

local events = require("sim_events")
local args = require("sim_args")

local script = { }

-- The base library as the board has it: print, dofile and
-- loadfile are not there (lbaselib-no-stdio.patch); load and
-- loadstring are the script's own, below
local BASE = "assert error gcinfo getfenv getmetatable" ..
    " ipairs next newproxy pairs pcall rawequal rawget" ..
    " rawset select setfenv setmetatable tonumber" ..
    " tostring type unpack xpcall _VERSION"
-- The libraries the board opens besides, each with the names
-- of Lua 5.1 that LuaJIT has: what Compy adds to its libraries
-- is not on the board. Lua 5.1's old math.mod and string.gfind,
-- which LuaJIT lacks, are the script's own, below. Each library
-- is a table of the script's own, so that a script that
-- changes one leaves Compy's as it was.
local LIBRARIES = {
  coroutine = "create resume running status wrap yield",
  string = "byte char dump find format gmatch gsub len" ..
      " lower match rep reverse sub upper",
  table = "concat foreach foreachi getn insert maxn" ..
      " remove sort",
  math = "abs acos asin atan atan2 ceil cos cosh deg exp" ..
      " floor fmod frexp huge ldexp log log10 max min" ..
      " modf pi pow rad random randomseed sin sinh sqrt" ..
      " tan tanh"
}
-- What the script may not change of the collector: it is
-- Compy's, shared, and keeps Compy's settings
local COMPY_OWN = {
  setpause = true,
  setstepmul = true,
  stop = true,
  restart = true
}

local env, loaded, modules

--- A library as the board has it: Compy's functions of the
--- names LIBRARIES lists for it
--- @param name string
--- @return table
local function library(name)
  local lib = { }
  for fname in LIBRARIES[name]:gmatch("%S+") do
    lib[fname] = _G[name][fname]
  end
  return lib
end

--- collectgarbage, all but the settings Compy keeps
--- @param opt string?
--- @param arg number?
local function collect(opt, arg)
  if COMPY_OWN[opt] then
    return 0
  end
  return collectgarbage(opt, arg)
end

--- A chunk just compiled goes into the script's globals, as on
--- the board; Compy's loadstring and load put it in Compy's
--- @param chunk function?
--- @param err string?
local function inScript(chunk, err)
  if chunk then
    setfenv(chunk, env)
  end
  return chunk, err
end

--- loadstring, its chunk in the script's globals
--- @param source string
--- @param name string?
local function boardLoadstring(source, name)
  return inScript(loadstring(source, name))
end

--- load, its chunk in the script's globals; it takes a reader
--- function only, as Lua 5.1's does, not a string as LuaJIT's
--- @param reader function
--- @param name string?
local function boardLoad(reader, name)
  reader = args.typed(reader, "function", 1, "load")
  return inScript(load(reader, name))
end

--- The table at a dotted name in the script's globals, the
--- tables on the way made when missing; nil when a name on the
--- way is something else (luaL_findtable)
--- @param name string
--- @return table?
local function findTable(name)
  local t = env
  for part in name:gmatch("[^.]+") do
    if rawget(t, part) == nil then
      rawset(t, part, { })
    end
    t = rawget(t, part)
    if type(t) ~= "table" then
      return nil
    end
  end
  return t
end

--- A module's own fields, as module() gives them
--- @param m table
--- @param name string
local function modinit(m, name)
  m._M = m
  m._NAME = name
  -- the name up to its last dot, the dot too: "microbit." for
  -- microbit.display, nothing for microbit
  m._PACKAGE = name:match("^(.*%.)") or ""
end

--- A module's table, made with its place in the globals and in
--- package.loaded when it has none yet (push_module)
--- @param name string
--- @return table
local function moduleTable(name)
  local m = loaded[name]
  if type(m) ~= "table" then
    m = findTable(name)
    if not m then
      error("name conflict for module '" .. name .. "'", 0)
    end
    loaded[name] = m
  end
  if m._NAME == nil then
    modinit(m, name)
  end
  return m
end

--- A function of the board's that gives the simulator a frame
--- when one is due (events.breathe), so that a loop calling the
--- board does not hold the screen
--- @param f function
--- @return function
local function breathing(f)
  return function(...)
    events.breathe()
    return f(...)
  end
end

--- A module's lookup of a name its table does not have, as the
--- board's l_lazy_index: the name found in the API is kept in
--- the table, a function breathing
--- @param api table
--- @return function
local function lazyIndex(api)
  return function(t, key)
    local value = api[key]
    if value == nil then
      return nil
    end
    if type(value) == "function" then
      value = breathing(value)
    end
    rawset(t, key, value)
    return value
  end
end

--- A module's table, given the board's API for it, filled as it
--- is used; what the table has already stays
--- @param m table
--- @param api table
--- @return table
local function withApi(m, api)
  return setmetatable(m, { __index = lazyIndex(api) })
end

--- The simulator's API for a module of the board; for any other
--- name, the board's error that there is none
--- @param name string
--- @return table
local function apiOf(name)
  local api = modules[name]
  if not api then
    error("module '" .. name .. "' not found", 0)
  end
  return api
end

--- require: a module of the board, made the first time it is
--- asked for, with its API
--- @param name string
--- @return table
local function boardRequire(name)
  name = args.string(name, 1, "require")
  local m = loaded[name]
  if m then
    return m
  end
  local api = apiOf(name)
  return withApi(moduleTable(name), api)
end

--- module: the caller's globals become the module's table, and
--- each option after the name is called with it
--- @param name string
local function boardModule(name, ...)
  local m = moduleTable(args.string(name, 1, "module"))
  setfenv(2, m)
  for i = 1, select("#", ...) do
    local option = select(i, ...)
    option(m)
  end
end

--- package.loaded at the start: the globals and the libraries,
--- as luaL_register leaves them
--- @return table
local function loadedAtStart()
  local at_start = { _G = env }
  for name in pairs(LIBRARIES) do
    at_start[name] = env[name]
  end
  return at_start
end

--- What a pcall of the script's gives back, but for a stop by
--- the simulator, which goes on up: a pcall of the script's
--- must not hold a call the simulator has stopped
--- @param ok boolean
--- @return boolean ok
local function unlessStopped(ok, ...)
  local err = ...
  if not ok and err == events.STALLED then
    error(err, 0)
  end
  return ok, ...
end

--- pcall, as the script has it
--- @param f function
local function scriptPcall(f, ...)
  return unlessStopped(pcall(f, ...))
end

--- xpcall, as the script has it: its handler does not see a
--- stop by the simulator
--- @param f function
--- @param handler function
local function scriptXpcall(f, handler)
  return unlessStopped(xpcall(f, function(err)
    if err == events.STALLED then
      return err
    end
    return handler(err)
  end))
end

--- coroutine.resume, as the script has it
--- @param co thread
local function scriptResume(co, ...)
  return unlessStopped(coroutine.resume(co, ...))
end

--- The functions of the script's own, where Compy's would do
--- what the board's do not
--- @param globals table
local function setOwn(globals)
  globals.pcall = scriptPcall
  globals.xpcall = scriptXpcall
  globals.coroutine.resume = scriptResume
  globals.collectgarbage = collect
  globals.loadstring = boardLoadstring
  globals.load = boardLoad
  globals.math.mod = math.fmod
  globals.string.gfind = string.gmatch
end

--- The globals the board's Lua opens with
--- @return table
local function baseGlobals()
  local globals = { }
  for name in BASE:gmatch("%S+") do
    globals[name] = _G[name]
  end
  for name in pairs(LIBRARIES) do
    globals[name] = library(name)
  end
  setOwn(globals)
  globals._G = globals
  return globals
end

--- A fresh world for the script: the globals the board starts
--- with, and require for the board's modules given
--- @param board_modules table each module's functions, by name
--- @return table env
function script.open(board_modules)
  modules = board_modules
  env = baseGlobals()
  loaded = loadedAtStart()
  env.package = { loaded = loaded }
  env.require = boardRequire
  env.module = boardModule
  return env
end

--- The script compiled and run, or the reason it is not, as
--- fail(title, err) says it
--- @param chunk function?
--- @param err any
--- @param fail function
local function runChunk(chunk, err, fail)
  if not chunk then
    return fail("Compile error: ", err)
  end
  setfenv(chunk, env)
  local ok, e = pcall(chunk)
  if not ok then
    fail("Lua error!", e)
  end
end

--- The script starts as the board starts it: compiled, then run
--- as the first call. An event that comes meanwhile waits.
--- @param source string
--- @param fail function says what stopped the script
function script.boot(source, fail)
  local chunk, err = loadstring(source, "embedded")
  events.callBegin()
  events.start(function()
    runChunk(chunk, err, fail)
    events.callEnd()
  end)
end

return script
