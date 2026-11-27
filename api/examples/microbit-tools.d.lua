---@meta

-- api: {"checks": ["microbit-tools.help"]}
---Print a summary of the micro:bit console tools and firmware commands,
---including default `upload()` usage for `MICROBIT.hex`, `tpbot.lua`, and
---`tpbot-radio.lua`.
---Available after `require("tools")` in the `microbit` project.
---
---```lua
---require("tools")
---help()
---```
function help() end

-- api: {"checks": ["microbit-tools.send"], "failures": [{"id": "not-connected-or-busy", "condition": "No micro:bit is connected, another `send`/`exec` or flash is already active, or `filename` is missing/invalid.", "channel": "device", "checks": ["microbit-tools.send.refused"]}, {"id": "board-timeout-or-unplugged", "condition": "The board does not accept a line within 60 seconds, a running line does not return to a prompt within 60 seconds, or the board is unplugged mid-transfer.", "channel": "device", "checks": ["microbit-tools.send.board-error"]}]}
---Send a project file to the connected micro:bit over USB serial one line at
---a time, as if typed at the board's Lua prompt, waiting for each prompt and
---showing the board's echo and output as they arrive.
---Runs asynchronously by temporarily taking over `compy.serial.bytesreceived`,
---`compy.serial.update`, `compy.serial.disconnected`, and `love.quit`,
---restoring them when done. Refusals and transfer timeouts print plain
---recovery instructions in the console.
---
---```lua
---send("blink.lua")
---```
---@param filename string Project file to send to the board.
function send(filename) end

-- api: {"checks": ["microbit-tools.exec"], "failures": [{"id": "not-connected-or-busy", "condition": "No micro:bit is connected, another `send`/`exec` or flash is already active, or `filename` is missing/invalid.", "channel": "device", "checks": ["microbit-tools.exec.refused"]}, {"id": "board-timeout-or-error", "condition": "Board stops answering, is unplugged, corrupts echo, or reports a compile/runtime error.", "channel": "device", "checks": ["microbit-tools.exec.board-error"]}]}
---Send a project file to the connected micro:bit line by line, wrapped as a
---single Lua chunk executed under `pcall` on the board.
---Runs asynchronously by temporarily taking over `compy.serial.bytesreceived`,
---`compy.serial.update`, `compy.serial.disconnected`, and `love.quit`,
---restoring them and re-enabling echo when done. Hides the file's echoed
---source lines while displaying the board's printed output and final
---completion or error status.
---
---```lua
---exec("demo.lua")
---```
---@param filename string Project file to run as one chunk on the board.
function exec(filename) end

-- api: {"checks": ["microbit-tools.reset-serial"], "failures": [{"id": "not-connected-or-flashing", "condition": "No micro:bit is connected or a flash is currently in progress.", "channel": "device", "checks": ["microbit-tools.reset-serial.refused"]}, {"id": "reset-failed", "condition": "`compy.serial.reset()` fails to send the USB break pulse (prints manual reset-button instructions).", "channel": "device", "checks": ["microbit-tools.reset-serial.failed"]}]}
---Restart the connected micro:bit via `compy.serial.reset()`, stopping any
---in-flight `send` or `exec`, re-enabling console serial echo so the board's
---greeting appears, and printing recovery instructions if the reset fails or
---no greeting arrives.
---
---```lua
---resetSerial()
---```
function resetSerial() end

-- api: {"checks": ["microbit-tools.hex-map", "microbit-tools.hex-map.default"], "failures": [{"id": "missing-or-damaged-hex", "condition": "Named hex file is missing or fails Intel HEX parsing/checksum validation.", "channel": "device", "checks": ["microbit-tools.hex-map.refused"]}]}
---Inspect an Intel HEX file in the open project and print its memory address
---regions, embedded Lua script metadata (`start`, `stop`, `size`, `space`),
---and up to 256 bytes of script preview.
---
---```lua
---hexMap()
---hexMap("custom.hex")
---```
-- api.param: {"default": "MICROBIT.hex"}
---@param filename? string Intel HEX filename in the open project (defaults to `"MICROBIT.hex"`).
function hexMap(filename) end

-- api: {"checks": ["microbit-tools.extract", "microbit-tools.extract.defaults"], "failures": [{"id": "invalid-or-protected-target", "condition": "`luaName` is not a string or would overwrite `MICROBIT.hex` (case-insensitively).", "channel": "device", "checks": ["microbit-tools.extract.protected"]}, {"id": "missing-or-no-metadata", "condition": "Source hex file is missing, damaged, or contains no Lua script metadata.", "channel": "device", "checks": ["microbit-tools.extract.bad-hex"]}]}
---Extract the embedded Lua start-up script from an Intel HEX firmware file
---and write it to a project file via `writeFile`.
---Refuses to overwrite the shipped `MICROBIT.hex`.
---
---```lua
---extract()
---extract("MICROBIT.hex", "backup.lua")
---```
-- api.param: {"default": "MICROBIT.hex"}
---@param hexName? string Source Intel HEX file (defaults to `"MICROBIT.hex"`).
-- api.param: {"default": "MICROBIT.lua"}
---@param luaName? string Destination Lua filename (defaults to `"MICROBIT.lua"`).
function extract(hexName, luaName) end

-- api: {"checks": ["microbit-tools.embed", "microbit-tools.embed.default-lua"], "failures": [{"id": "protected-output", "condition": "`hexName` is not a string or names `MICROBIT.hex` (case-insensitively).", "channel": "device", "checks": ["microbit-tools.embed.protected"]}, {"id": "invalid-script-or-overflow", "condition": "Lua file is missing, empty, starts with a UTF-8 BOM or `#`, has a syntax error, or exceeds the firmware's available flash space.", "channel": "device", "checks": ["microbit-tools.embed.bad-script"]}]}
---Validate a Lua file, embed it into a copy of `MICROBIT.hex`, and write the
---resulting Intel HEX firmware image to `hexName`.
---Always reads base firmware from `MICROBIT.hex` and refuses to overwrite it.
---
---```lua
---embed("robot.hex", "tpbot.lua")
---```
---@param hexName string Destination Intel HEX filename (cannot be `"MICROBIT.hex"`).
-- api.param: {"default": "MICROBIT.lua"}
---@param luaName? string Source Lua script filename (defaults to `"MICROBIT.lua"`).
function embed(hexName, luaName) end

-- api: {"checks": ["microbit-tools.upload.hex", "microbit-tools.upload.lua", "microbit-tools.upload.default"], "failures": [{"id": "busy-or-no-board", "condition": "A `send`/`exec` or flash is already active, or no micro:bit is detected.", "channel": "device", "checks": ["microbit-tools.upload.busy-or-missing"]}, {"id": "invalid-source-or-save-failed", "condition": "Source file is missing/invalid, a `.lua` file named `microbit.lua` would overwrite `MICROBIT.hex`, or saving the generated `.hex` fails.", "channel": "device", "checks": ["microbit-tools.upload.bad-file"]}]}
---Flash a firmware image to the connected micro:bit using
---`compy.microbit.flash`.
---If `filename` ends with `.lua` (case-insensitive), validates and embeds it
---into `MICROBIT.hex`, saves the built `<stem>.hex` file in the project, and
---flashes that image. If `filename` is omitted, flashes `"MICROBIT.hex"`.
---
---```lua
---upload()
---upload("tpbot.lua")
---upload("tpbot-radio.lua")
---```
-- api.param: {"default": "MICROBIT.hex"}
---@param filename? string `.hex` image or `.lua` script to embed and flash (defaults to `"MICROBIT.hex"`).
function upload(filename) end
