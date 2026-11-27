---@meta

---Row in `compy.key.modTriples`: `{ leftKey, rightKey, genericName }`.
---@alias ModifierTriple { [1]: string, [2]: string, [3]: "ctrl"|"alt"|"shift" }

-- api: {"kind": "namespace", "members": "closed"}
---Keyboard polling, key classification, and shortcut combo helpers.
compy.key = {}

-- api: {"checks": ["key.shift"]}
---Return whether either Shift key (`"lshift"` or `"rshift"`) is currently held.
---
---```lua
---if kbd.shift() then speed = 2 else speed = 1 end
---```
---@return boolean held `true` if left or right Shift is down.
function compy.key.shift() end

-- api: {"checks": ["key.ctrl"]}
---Return whether either Ctrl key (`"lctrl"` or `"rctrl"`) is currently held.
---On desktop platforms, AltGr does not count as Ctrl (even on Windows, where
---the OS reports AltGr as left Ctrl plus right Alt). On Android/Compy, no key
---is treated as AltGr.
---
---```lua
---if kbd.ctrl() then snapToGrid() end
---```
---@return boolean held `true` if Ctrl is down (excluding desktop AltGr).
function compy.key.ctrl() end

-- api: {"checks": ["key.alt"]}
---Return whether either Alt key (`"lalt"` or `"ralt"`) is currently held.
---On desktop platforms, AltGr alone does not count as Alt so third-level
---characters type normally. On Android/Compy, both Alt keys count as Alt.
---
---```lua
---if kbd.alt() then showOverlay() end
---```
---@return boolean held `true` if Alt is down (excluding desktop AltGr).
function compy.key.alt() end

-- api: {"checks": ["key.is-shift"]}
---Return whether key constant `k` is `"lshift"` or `"rshift"`.
---@param k string LÖVE key constant.
---@return boolean matched `true` if `k` names a Shift key.
function compy.key.isShift(k) end

-- api: {"checks": ["key.is-ctrl"]}
---Return whether key constant `k` is `"lctrl"` or `"rctrl"`.
---@param k string LÖVE key constant.
---@return boolean matched `true` if `k` names a Ctrl key.
function compy.key.isCtrl(k) end

-- api: {"checks": ["key.is-alt"]}
---Return whether key constant `k` is `"lalt"` or `"ralt"`.
---@param k string LÖVE key constant.
---@return boolean matched `true` if `k` names an Alt key.
function compy.key.isAlt(k) end

-- api: {"checks": ["key.is-mod"]}
---Return whether key constant `k` is any modifier key (`"lctrl"`, `"rctrl"`,
---`"lalt"`, `"ralt"`, `"lshift"`, or `"rshift"`).
---@param k string LÖVE key constant.
---@return boolean matched `true` if `k` is a modifier key.
function compy.key.isMod(k) end

-- api: {"checks": ["key.is-enter"]}
---Return whether key constant `k` is `"return"` or `"kpenter"`.
---@param k string LÖVE key constant.
---@return boolean matched `true` if `k` is Return or keypad Enter.
function compy.key.isEnter(k) end

-- api: {"checks": ["key.is-down.keys", "key.is-down.empty"]}
---Return whether any of the named LÖVE key constants is currently held down.
---Forwards to `love.keyboard.isDown(...)`. Calling `compy.key.isDown()` with
---no arguments returns `false`, matching `love.keyboard.isDown()`.
---
---```lua
---if kbd.isDown("left", "a") then
---  player.x = player.x - 4
---end
---```
---@param ... string LÖVE key constants to test.
---@return boolean down `true` if at least one listed key is held; `false` if none is held or no arguments are given.
function compy.key.isDown(...) end

-- api: {"checks": ["key.combo"]}
---Build the canonical lowercase combo string for key `k` together with the
---currently held modifiers, in `ctrl`, `alt`, `shift`, trigger order
---(for example `"ctrl+s"` or `"alt+shift+f4"`).
---
---```lua
---function love.keypressed(k)
---  if kbd.combo(k) == "ctrl+s" then save() end
---end
---```
---@param k string Raw LÖVE key constant.
---@return string combo Canonical lowercase combo string.
function compy.key.combo(k) end

-- api: {"checks": ["key.is-lone"]}
---Return whether key constant `k` is a modifier, lock, or system key
---(`"lctrl"`, `"rctrl"`, `"lalt"`, `"ralt"`, `"lshift"`, `"rshift"`,
---`"capslock"`, `"numlock"`, `"scrolllock"`, `"lgui"`, or `"rgui"`).
---@param k string LÖVE key constant.
---@return boolean lone `true` if `k` is a modifier, lock, or GUI key.
function compy.key.isLone(k) end

-- api: {"checks": ["key.chord-text"]}
---Return whether text arriving now belongs to a Ctrl or Alt modifier chord
---rather than ordinary typed text (`compy.key.ctrl() or compy.key.alt()`).
---@param text string Incoming textinput character (unused in the modifier check).
---@return boolean isChord `true` when Ctrl or Alt is held.
function compy.key.chordText(text) end

-- api: {"checks": ["key.normalize-combo"]}
---Canonicalize a combo string: lowercase all tokens, fold `l*`/`r*` modifier
---names to `ctrl`/`alt`/`shift`, order modifiers as `ctrl`, `alt`, `shift`,
---and append the trigger joined with `"+"`.
---
---```lua
---print(kbd.normalizeCombo("Shift+Ctrl+S")) -- "ctrl+shift+s"
---```
---@param combo string Raw combo string.
---@return string canonical Canonicalized combo string.
function compy.key.normalizeCombo(combo) end

-- api: {"checks": ["key.new-handler-table"], "failures": [{"id": "bad-combo", "condition": "An assigned key names zero triggers, more than one trigger, or a bare `\"*\"`.", "channel": "raises", "checks": ["key.new-handler-table.bad-combo"]}]}
---Create a table whose `__newindex` validates and normalizes combo string
---keys before storing them, matching `compy.input.shortcuts` sub-tables.
---
---```lua
---local actions = kbd.newHandlerTable()
---actions["Ctrl+S"] = save
---actions["ctrl+s"]()
---```
---@return table<string, any> handlers Combo-normalizing handler table.
function compy.key.newHandlerTable() end

-- api: {"kind": "constant"}
---Modifier folding table mapping left/right LÖVE key constants to generic
---combo modifier names in canonical precedence order.
---@type ModifierTriple[]
compy.key.modTriples = {
  { "lctrl", "rctrl", "ctrl" },
  { "lalt", "ralt", "alt" },
  { "lshift", "rshift", "shift" },
}

-- api: {"checks": ["key.kbd-alias"]}
---Shorthand alias for `compy.key`, sharing table identity.
---
---```lua
---if kbd.isDown("space") then fire() end
---```
kbd = compy.key
