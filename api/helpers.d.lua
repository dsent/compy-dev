---@meta

-- api: {"checks": ["helpers.lua-highlighter"]}
---Highlight an array of Lua source lines for the input widget.
---Pass directly to the `highlighter` option of `compy.input.show`,
---`compy.input.configure`, or `compy.ask`.
---
---```lua
---compy.input.show({
---  prompt = "Lua:",
---  highlighter = luaHighlighter,
---  validator = luaSyntaxValidator,
---})
---```
---@param lines string[] Source lines to color.
---@return SyntaxColoring coloring Per-line table of `0..63` palette indices for the widget.
function luaHighlighter(lines) end

-- api: {"checks": ["helpers.lua-syntax-validator.valid", "helpers.lua-syntax-validator.invalid"]}
---Validate an array of Lua source lines for syntax errors.
---Returns `true` when the lines parse as valid Lua, or `false, errors` where
---`errors` is a one-element list containing a positioned `ValidationError`
---(`{ msg, c, l }`).
---
---```lua
---local ok, errs = luaSyntaxValidator({ "local x = 1 + 2" })
---```
---@param lines string[] Source lines to parse.
---@return boolean ok `true` if `lines` is syntactically valid Lua.
---@return ValidationError[]? errors Positioned parse errors when `ok` is `false`.
function luaSyntaxValidator(lines) end

-- api: {"checks": ["helpers.line-validators.single", "helpers.line-validators.list", "helpers.line-validators.line-and-col"]}
---Build a whole-widget `InputValidator` from one `LineFilter` or an array of
---`LineFilter` functions.
---
---Each line filter receives one line string and returns one of:
--- - `true` to accept the line;
--- - `false, message` to reject the line with a message;
--- - `false, message, column` to reject the line and highlight from 1-based
---   character `column`.
---
---`lineValidators` runs every filter on every submitted line and supplies the
---failing 1-based line number on each rejection record (`{ msg, c, l }`).
---
---```lua
---local function digitsOnly(line)
---  local ok, col = string.forAll(line, compy.char.isDigit)
---  if ok then return true end
---  return false, "Expected a digit", col
---end
---
---compy.input.show({
---  prompt = "Number:",
---  validator = lineValidators({ digitsOnly }),
---  textsubmitted = function(text) print(tonumber(text)) end,
---})
---```
---@param filters LineFilter|LineFilter[] Single line filter or list of line filters.
---@return InputValidator validator Whole-widget validator function.
function lineValidators(filters) end

-- api: {"checks": ["helpers.string.lines"]}
---Split a string (or flatten and split an array of strings) on `"\n"` into an
---array of line strings. Returns `{}` for values that are neither strings nor
---tables.
---
---```lua
---local ls = string.lines("a\nb\nc") -- { "a", "b", "c" }
---```
---@param s string|string[] Text string or array of strings to split on newlines.
---@return string[] lines Array of line strings.
function string.lines(s) end

-- api: {"checks": ["helpers.string.ulen"]}
---Return the length of UTF-8 string `s` in Unicode characters (not bytes).
---Returns `0` when `s` is `nil` or `false`, and returns `nil, errpos` (via
---`utf8.len`) when `s` contains invalid UTF-8 bytes.
---
---```lua
---print(string.ulen("привет")) -- 6
---```
---@param s? string UTF-8 string to measure.
---@return integer? count Number of UTF-8 characters (`0` if `s` is falsy), or `nil` on invalid UTF-8.
---@return integer? errpos Byte position of the first invalid UTF-8 sequence when `count` is `nil`.
function string.ulen(s) end

-- api: {"checks": ["helpers.string.usub"]}
---Return a substring of valid UTF-8 string `s` from character index `i` to `j`
---(1-based, inclusive), supporting negative indices counted from the end like
---`string.sub`. Requires valid UTF-8 input; returns `""` when the resolved
---range is empty.
---
---```lua
---print(string.usub("привет", 2, 4)) -- "рив"
---```
---@param s string Valid UTF-8 string.
-- api.param: {"default": 1}
---@param i? integer 1-based start character index (defaults to `1`).
-- api.param: {"default": -1}
---@param j? integer 1-based end character index (defaults to `-1`, end of string).
---@return string sub Extracted UTF-8 substring.
function string.usub(s, i, j) end

-- api: {"checks": ["helpers.string.for-all"]}
---Apply predicate `f` to each UTF-8 character of `s` in order.
---Returns `true` if `f` returns truthy for every character, or `false, index`
---where `index` is the 1-based character position of the first character for
---which `f` returned falsy.
---
---```lua
---local ok, col = string.forAll("12x", compy.char.isDigit)
----- ok == false, col == 3
---```
---@param s string UTF-8 string to inspect.
---@param f fun(ch: string): boolean Predicate tested on each single UTF-8 character.
---@return boolean allPassed `true` if every character passed.
---@return integer? failIndex 1-based character index of the first failing character when `allPassed` is `false`.
function string.forAll(s, f) end

-- api: {"checks": ["helpers.string.split"]}
---Split string `str` into an array of substrings separated by Lua pattern
---`delimiter` (defaults to `" "`).
---Returns `{ "" }` for an empty string and `{}` if `str` is not a string.
---
---```lua
---local parts = string.split("red,green,blue", ",")
---```
---@param str string String to split.
-- api.param: {"default": " "}
---@param delimiter? string Lua pattern separator (defaults to `" "`).
---@return string[] parts Split substrings.
function string.split(str, delimiter) end

-- api: {"checks": ["helpers.string.trim"]}
---Remove leading and trailing whitespace (`"%s+"`) from string `s`.
---Returns `""` when `s` is `nil` or `false`.
---
---```lua
---print(string.trim("  hello  ")) -- "hello"
---```
---@param s? string String to trim.
---@return string trimmed Trimmed string.
function string.trim(s) end

-- api: {"checks": ["helpers.string.starts-with"]}
---Return whether string `s` begins with Lua pattern `sub` (tested as
---`"^" .. sub`). Escape Lua pattern magic characters in `sub` if matching
---literal punctuation.
---
---```lua
---if string.startsWith(cmd, "go ") then move() end
---```
---@param s string String to test.
---@param sub string Lua pattern matched at the start of `s`.
---@return boolean matched `true` if `s` starts with `sub`.
function string.startsWith(s, sub) end

-- api: {"checks": ["helpers.string.char-at"]}
---Return the single UTF-8 character at 1-based character index `i` in `s`
---(equivalent to `string.usub(s, i, i)`), or `""` if out of range.
---
---```lua
---print(string.charAt("café", 4)) -- "é"
---```
---@param s string UTF-8 string.
---@param i integer 1-based character index (negative indices count from the end).
---@return string ch Single UTF-8 character or `""`.
function string.charAt(s, i) end

-- api: {"checks": ["helpers.string.wrap-words"]}
---Break text `s` into an array of lines of at most `width` UTF-8 characters,
---wrapping between whitespace-delimited words.
---A single word longer than `width` stays unbroken on its own line. Invalid
---UTF-8 bytes are replaced with U+FFFD before measuring. Empty or
---whitespace-only text returns `{ "" }`.
---
---```lua
---local wrapped = string.wrapWords("hello brave new world", 10)
---```
---@param s string Text to wrap.
---@param width integer Maximum line length in UTF-8 characters.
---@return string[] lines Wrapped lines.
function string.wrapWords(s, width) end

-- api: {"checks": ["helpers.table.keys"]}
---Return a new array containing all keys of table `t` (in `pairs` order).
---
---```lua
---local ks = table.keys({ a = 1, b = 2 })
---```
---@param t table Source table.
---@return any[] keys Array of keys in `t`.
function table.keys(t) end

-- api: {"checks": ["helpers.table.clone"]}
---Return a deep copy of `obj`, preserving metatables and cyclic table
---references. Non-table values are returned unchanged.
---Optional `seen` defaults to a fresh internal table for cycle tracking;
---optional `omit` is a set (`{ key = true }`) of top-level keys to skip.
---
---```lua
---local copy = table.clone(board)
---```
---@generic T
---@param obj T Value or table to deep-copy.
---@param seen? table Internal map of already-copied tables for cycle handling.
-- api.param: {"default": null}
---@param omit? table<any, boolean> Optional set of top-level keys to exclude from the copy.
---@return T copy Deep copy of `obj`.
function table.clone(obj, seen, omit) end

-- api: {"checks": ["helpers.table.map"]}
---Return a new table with `f(v)` applied to every value in `t`, keeping the
---same keys (iterated via `pairs`).
---
---```lua
---local doubled = table.map({ a = 2, b = 3 }, function(v) return v * 2 end)
---```
---@generic K, V, R
---@param t table<K, V> Source table.
---@param f fun(v: V): R Transform applied to each value.
---@return table<K, R> mapped New table of transformed values.
function table.map(t, f) end

-- api: {"checks": ["helpers.table.imap"]}
---Return a new array with `f(v, i)` applied to each sequential element of `t`
---(iterated via `ipairs`).
---
---```lua
---local labels = table.imap({ "a", "b" }, function(v, i) return i .. ":" .. v end)
---```
---@generic V, R
---@param t V[] Source array.
---@param f fun(v: V, i: integer): R Transform receiving value and 1-based index.
---@return R[] mapped New array of transformed values.
function table.imap(t, f) end

-- api: {"checks": ["helpers.table.filter-array"]}
---Return a dense array of elements from `t` (iterated via `ipairs`) for which
---`pred(v)` returns truthy. Returns `{}` if `t` or `pred` is falsy.
---
---```lua
---local evens = table.filterArray({ 1, 2, 3, 4 }, function(n) return n % 2 == 0 end)
---```
---@generic V
---@param t V[] Source array.
---@param pred fun(v: V): boolean Predicate selecting elements to keep.
---@return V[] filtered Dense array of matching elements.
function table.filterArray(t, pred) end

-- api: {"checks": ["helpers.table.find"]}
---Return the key or index of value `e` in `t` (searched via `pairs`), or
---`nil` if not found or if `t` or `e` is falsy.
---
---```lua
---local idx = table.find({ "a", "b", "c" }, "b") -- 2
---```
---@param t table Table to search.
---@param e any Value to locate using `==`.
---@return any? key Key where `e` was found, or `nil`.
function table.find(t, e) end

-- api: {"checks": ["helpers.table.find-by"]}
---Return the key or index of the first entry in `t` (searched via `pairs`)
---for which `pred(v)` returns truthy, or `nil` if none matches.
---
---```lua
---local idx = table.findBy(players, function(p) return p.active end)
---```
---@generic K, V
---@param t table<K, V> Table to search.
---@param pred fun(v: V): boolean Predicate tested on each value.
---@return K? key Key of the matching entry, or `nil`.
function table.findBy(t, pred) end

-- api: {"checks": ["helpers.table.find-by-v"]}
---Return the first value in `t` (searched via `pairs`) for which `pred(v)`
---returns truthy, or `nil` if none matches.
---
---```lua
---local active = table.findByV(players, function(p) return p.active end)
---```
---@generic V
---@param t table<any, V> Table to search.
---@param pred fun(v: V): boolean Predicate tested on each value.
---@return V? value First matching value, or `nil`.
function table.findByV(t, pred) end

-- api: {"checks": ["helpers.table.is-member"]}
---Return whether value `e` appears as a value in table `t` (searched via
---`pairs`). Returns `false` if `t` or `e` is falsy.
---
---```lua
---if table.isMember(inventory, "key") then openDoor() end
---```
---@param t table Table to search.
---@param e any Value to look for.
---@return boolean present `true` if `e` is found in `t`.
function table.isMember(t, e) end

-- api: {"checks": ["helpers.table.delete-by-value"]}
---Remove value `e` from array `t` using `table.remove` and return `true`, or
---return `false` if `e` is not found (or `t` or `e` is falsy).
---
---```lua
---table.deleteByValue(enemies, hitEnemy)
---```
---@param t any[] Array to mutate in place.
---@param e any Value to remove.
---@return boolean removed `true` if an element was removed.
function table.deleteByValue(t, e) end

-- api: {"checks": ["helpers.table.slice"]}
---Return a new array containing elements of `t` from index `first` to `last`
---with step `step`. Omitting `last` slices through `#t`.
---
---```lua
---local middle = table.slice({ 10, 20, 30, 40 }, 2, 3) -- { 20, 30 }
---```
---@generic V
---@param t V[] Source array.
-- api.param: {"default": 1}
---@param first? integer Start index (defaults to `1`).
---@param last? integer End index inclusive (defaults to `#t`).
-- api.param: {"default": 1}
---@param step? integer Step increment (defaults to `1`).
---@return V[] sliced New array slice.
function table.slice(t, first, last, step) end

-- api: {"checks": ["helpers.table.fill"]}
---Create an array of `n` elements by calling `f()` once for each position
---`1..n`.
---
---```lua
---local row = table.fill(8, function() return 0 end)
---```
---@generic V
---@param n integer Number of elements to generate.
---@param f fun(): V Factory function called `n` times.
---@return V[] list Newly created array of length `n`.
function table.fill(n, f) end

-- api: {"checks": ["helpers.table.min-by"]}
---Return the element of non-empty array `t` whose score `select(elem)` is
---smallest (compared with `<`).
---Requires `#t >= 1`: calls `select(t[1])` unconditionally, so passing an
---empty array invokes `select(nil)`.
---
---```lua
---local nearest = table.minBy(targets, function(item) return item.dist end)
---```
---@generic V
---@param t V[] Non-empty array of candidates.
---@param select fun(v: V): number Key function returning a comparable score.
---@return V best Element with the smallest score.
function table.minBy(t, select) end

-- api: {"checks": ["helpers.table.pack"]}
---Pack all arguments into a new table with field `n` recording the argument
---count (Lua 5.2's `table.pack` supplied for Lua 5.1 / LuaJIT).
---
---```lua
---local args = table.pack(10, 20, 30)
---print(args.n, args[2]) -- 3, 20
---```
---@param ... any Values to store in the returned table.
---@return { [integer]: any, n: integer } packed Table of arguments with count field `n`.
function table.pack(...) end

-- api: {"checks": ["helpers.math.int-div"]}
---Return the truncated integer quotient of `x / y` (`math.modf(x / y)`),
---falling back to `0` when the result is NaN.
---
---```lua
---local cell = math.intDiv(px, tileSize)
---```
---@param x number Dividend.
---@param y number Divisor.
---@return integer quotient Whole-number quotient, or `0` if NaN.
function math.intDiv(x, y) end
