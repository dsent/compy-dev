-- Arguments of the simulated board's functions, checked as the
-- board's C code checks them (luaL_checkinteger and the like),
-- with the same words when one is wrong. Each gives back what
-- it checked; a function that has no use for the value calls
-- it for the error alone, so that a wrong argument stops the
-- script with the board's words even where the board's command
-- goes no further.

local args = { }

-- Where a uint32_t wraps
args.UINT32 = 4294967296

--- Stop with the board's words for a wrong argument
--- (luaL_argerror)
--- @param n integer which argument
--- @param fname string the function's name
--- @param message string what is wrong
local function argError(n, fname, message)
  local text = "bad argument #%d to '%s' (%s)"
  error(text:format(n, fname, message), 0)
end

--- An argument of the wrong type
--- @param n integer which argument
--- @param fname string the function's name
--- @param expected string what it takes
--- @param got any what it was given
local function wrong(n, fname, expected, got)
  argError(n, fname, expected .. " expected, got " .. type(got))
end

--- Stop with the board's words when cond does not hold
--- (luaL_argcheck)
--- @param cond boolean
--- @param n integer which argument
--- @param fname string the function's name
--- @param message string what is wrong
function args.check(cond, n, fname, message)
  if not cond then
    argError(n, fname, message)
  end
end

--- A number, or a string that reads as one (luaL_checknumber)
--- @param value any
--- @param n integer which argument
--- @param fname string the function's name
--- @return number
function args.number(value, n, fname)
  local number = tonumber(value)
  if not number then
    wrong(n, fname, "number", value)
  end
  return number
end

--- An optional number: the default when none is given
--- (luaL_optnumber)
--- @param value any
--- @param default number
--- @param n integer which argument
--- @param fname string the function's name
--- @return number
function args.optNumber(value, default, n, fname)
  if value == nil then
    return default
  end
  return args.number(value, n, fname)
end

--- A number as an integer: cut towards zero, as the board's C
--- cast cuts it
--- @param value any
--- @param n integer which argument
--- @param fname string the function's name
--- @return integer
function args.integer(value, n, fname)
  local whole = math.modf(args.number(value, n, fname))
  return whole
end

--- An optional integer: the default when none is given
--- (luaL_optint)
--- @param value any
--- @param default integer
--- @param n integer which argument
--- @param fname string the function's name
--- @return integer
function args.optInteger(value, default, n, fname)
  if value == nil then
    return default
  end
  return args.integer(value, n, fname)
end

--- A string, or a number as its text
--- @param value any
--- @param n integer which argument
--- @param fname string the function's name
--- @return string
function args.string(value, n, fname)
  local kind = type(value)
  if kind ~= "string" and kind ~= "number" then
    wrong(n, fname, "string", value)
  end
  return tostring(value)
end

--- An integer as the board's C casts it to a uint32_t: a
--- negative one wraps around to a large one
--- @param value any
--- @param n integer which argument
--- @param fname string the function's name
--- @return integer
function args.uint32(value, n, fname)
  return args.integer(value, n, fname) % args.UINT32
end

--- An argument of one type, checked as luaL_checktype checks it
--- @param value any
--- @param kind string the type it must be
--- @param n integer which argument
--- @param fname string the function's name
--- @return any value
function args.typed(value, kind, n, fname)
  if type(value) ~= kind then
    wrong(n, fname, kind, value)
  end
  return value
end

return args
