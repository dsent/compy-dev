---@meta

-- api: {"kind": "namespace", "members": "closed"}
---Single-character classification predicates used with `string.forAll` and
---input line filters.
---Letter and case checks follow Lua's ASCII/English character classes (`%a`,
---`%w`, `%l`, `%u`, `%d`, `%s`, `%p`). Each function expects a single-character
---string `c`.
compy.char = {}

-- api: {"checks": ["char.is-alpha"]}
---Return whether `c` matches Lua's letter class (`"%a"`).
---
---```lua
---local ok = compy.char.isAlpha("A") -- true
---```
---@param c string Single character to test.
---@return boolean matched `true` if `c` is an ASCII letter.
function compy.char.isAlpha(c) end

-- api: {"checks": ["char.is-alnum"]}
---Return whether `c` matches Lua's alphanumeric class (`"%w"`).
---@param c string Single character to test.
---@return boolean matched `true` if `c` is an ASCII letter or digit.
function compy.char.isAlnum(c) end

-- api: {"checks": ["char.is-lower"]}
---Return whether `c` matches Lua's lowercase letter class (`"%l"`).
---
---```lua
---local ok, col = string.forAll("hello", compy.char.isLower)
---```
---@param c string Single character to test.
---@return boolean matched `true` if `c` is a lowercase ASCII letter.
function compy.char.isLower(c) end

-- api: {"checks": ["char.is-upper"]}
---Return whether `c` matches Lua's uppercase letter class (`"%u"`).
---@param c string Single character to test.
---@return boolean matched `true` if `c` is an uppercase ASCII letter.
function compy.char.isUpper(c) end

-- api: {"checks": ["char.is-digit"]}
---Return whether `c` matches Lua's decimal digit class (`"%d"`).
---
---```lua
---local ok, col = string.forAll("42", compy.char.isDigit)
---```
---@param c string Single character to test.
---@return boolean matched `true` if `c` is a digit `"0"`..`"9"`.
function compy.char.isDigit(c) end

-- api: {"checks": ["char.is-space"]}
---Return whether `c` matches Lua's whitespace class (`"%s"`).
---@param c string Single character to test.
---@return boolean matched `true` if `c` is whitespace.
function compy.char.isSpace(c) end

-- api: {"checks": ["char.is-punct"]}
---Return whether `c` matches Lua's punctuation class (`"%p"`).
---@param c string Single character to test.
---@return boolean matched `true` if `c` is punctuation.
function compy.char.isPunct(c) end

-- api: {"checks": ["char.is-ascii"]}
---Return whether the first byte of `c` is in the 7-bit ASCII range (`< 128`).
---Raises if `c` is empty (`string.byte(c, 1)` returns `nil`).
---@param c string Non-empty single-character string to test.
---@return boolean matched `true` if the first byte of `c` is less than 128.
function compy.char.isASCII(c) end
