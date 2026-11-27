---@meta

---Contiguous memory block decoded from an Intel HEX file by `hex.parse`.
---@class HexBlock
---@field addr integer Starting 32-bit byte address of this block.
---@field data string Raw binary bytes starting at `addr`.

---Embedded Lua script metadata discovered inside a microbit-lua firmware
---image by `hex.meta`.
---@class HexScriptMeta
---@field start integer Start address of the embedded Lua script in flash.
---@field stop integer End address (exclusive) of the embedded Lua script.
---@field size integer Current script byte length (`stop - start`).
---@field space integer Total flash byte space reserved for the Lua script.

-- api: {"kind": "namespace", "members": "closed"}
---Intel HEX reader, writer, and microbit-lua script embedding library shipped
---in the `microbit` project (`local hex = require("hex")`).
local hex = {}

-- api: {"checks": ["example.hex.parse"], "failures": [{"id": "bad-record-or-checksum", "condition": "Any non-blank line is not a valid Intel HEX record or fails its checksum.", "channel": "raises", "checks": ["example.hex.parse.invalid"]}]}
---Parse Intel HEX text into an ordered array of contiguous `HexBlock` tables,
---merging adjacent data records (`00`) under extended segment (`02`) and
---extended linear (`04`) base address records.
---Raises `"bad hex record"` or `"bad hex checksum"` on malformed input.
---
---```lua
---local hex = require("hex")
---local blocks = hex.parse(readFile("MICROBIT.hex"))
---```
---@param text string Intel HEX file contents.
---@return HexBlock[] blocks Contiguous memory blocks in appearance order.
function hex.parse(text) end

-- api: {"checks": ["example.hex.at"]}
---Locate the `HexBlock` containing 32-bit address `addr` and return that
---block together with the 1-based byte offset into `block.data`.
---Returns `nil` when no block covers `addr`.
---
---```lua
---local block, offset = hex.at(blocks, 0x00000000)
---```
---@param blocks HexBlock[] Blocks returned by `hex.parse`.
---@param addr integer 32-bit address to look up.
---@return HexBlock? block Matching block, or `nil` if uncovered.
---@return integer? offset 1-based byte index into `block.data`, or `nil`.
function hex.at(blocks, addr) end

-- api: {"checks": ["example.hex.meta"]}
---Search `blocks` for the 4-byte-aligned `"1AUL"` (`LUA1`) firmware metadata
---header whose `start`, `stop`, `size`, and `space` fields agree and lie
---within a single block.
---Returns `nil` if the firmware image contains no valid Lua script metadata.
---
---```lua
---local addr, meta = hex.meta(blocks)
---if meta then print(meta.size, meta.space) end
---```
---@param blocks HexBlock[] Blocks returned by `hex.parse`.
---@return integer? addr 32-bit address of the metadata header, or `nil`.
---@return HexScriptMeta? meta Validated script region metadata, or `nil`.
function hex.meta(blocks) end

-- api: {"checks": ["example.hex.write"]}
---Encode an array of `HexBlock` tables back into Intel HEX text using 16-byte
---data records (`00`), extended linear address records (`04`), and a trailing
---end-of-file record (`:00000001FF`) ending with `"\n"`.
---
---```lua
---local out = hex.write(blocks)
---writeFile("custom.hex", out)
---```
---@param blocks HexBlock[] Memory blocks to serialize.
---@return string text Encoded Intel HEX file text.
function hex.write(blocks) end

-- api: {"checks": ["example.hex.script"], "failures": [{"id": "no-metadata", "condition": "`blocks` does not contain valid Lua script metadata.", "channel": "raises", "checks": ["example.hex.script.no-meta"]}]}
---Extract and return the embedded Lua start-up script string from `blocks`.
---Raises `"no Lua metadata in this hex"` if no valid metadata header exists.
---
---```lua
---local source = hex.script(blocks)
---```
---@param blocks HexBlock[] Blocks returned by `hex.parse`.
---@return string script Embedded Lua source string.
function hex.script(blocks) end

-- api: {"checks": ["example.hex.room"]}
---Compute the maximum byte length available for an embedded Lua script given
---the metadata address `addr` and `HexScriptMeta` table `meta`.
---If the metadata header itself sits inside `[meta.start, meta.start + meta.space)`,
---returns `addr - meta.start`; otherwise returns `meta.space`.
---
---```lua
---local addr, meta = hex.meta(blocks)
---print("Max bytes:", hex.room(addr, meta))
---```
---@param addr integer Metadata header address from `hex.meta`.
---@param meta HexScriptMeta Metadata table from `hex.meta`.
---@return integer bytes Maximum script size in bytes.
function hex.room(addr, meta) end

-- api: {"checks": ["example.hex.embed"], "failures": [{"id": "no-metadata", "condition": "`blocks` has no Lua script metadata.", "channel": "raises", "checks": ["example.hex.embed.no-meta"]}, {"id": "script-too-large", "condition": "`#script` exceeds `hex.room(addr, meta)`.", "channel": "raises", "checks": ["example.hex.embed.too-large"]}]}
---Replace the embedded Lua script inside `blocks` in place with `script` and
---update the metadata header's `stop` and `size` words.
---Raises if metadata is absent or `#script` exceeds `hex.room(addr, meta)`.
---
---```lua
---hex.embed(blocks, readFile("tpbot.lua"))
---writeFile("tpbot.hex", hex.write(blocks))
---```
---@param blocks HexBlock[] Blocks returned by `hex.parse` (mutated in place).
---@param script string Replacement Lua script bytes.
function hex.embed(blocks, script) end

-- api: {"checks": ["example.hex.version"]}
---Read the NUL-terminated firmware version string following the
---`"microbit-lua firmware "` marker inside `blocks` (prefix stripped), or
---return `nil` if the image carries no version marker.
---
---```lua
---local ver = hex.version(blocks)
---if ver then print("Firmware:", ver) end
---```
---@param blocks HexBlock[] Blocks returned by `hex.parse`.
---@return string? version Firmware version text after `"microbit-lua firmware "`, or `nil` if absent.
function hex.version(blocks) end

return hex
