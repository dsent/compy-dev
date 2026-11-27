---@meta

---Device details passed to `compy.serial.connected` on Android/Compy.
---@class SerialDeviceInfo
---@field name string Android USB device name (for example, `"/dev/bus/usb/001/002"`).
---@field acm? string Non-fatal CDC-ACM setup refusal string when line coding or DTR/RTS was declined; `nil` when setup succeeded.

-- api: {"kind": "namespace", "members": "closed", "checks": ["serial.unknown-field-raises"]}
---USB serial communication with a connected micro:bit board.
---The `compy.serial` table refuses assignment to unknown keys on the assigning
---line. On Android Compies, connects to a plugged-in micro:bit over USB
---CDC-ACM; on desktop builds without a USB serial backend, `isConnected()` is
---`false`. On those desktop builds, `send` returns `nil, "no device connected"`
---and `reset` returns `nil, "no serial on this platform"`.
---
---Event delivery order per frame: raw chunks fire `bytesreceived` first, then
---any lines completed by those chunks fire `linereceived`, and finally
---`update(dt)` runs after that frame's bytes. While a program is running,
---console echo pauses so the program speaks exclusively for the board;
---pausing a program suspends its serial handlers until `continue()`, and
---stopping clears them.
compy.serial = {}

-- api: {"checks": ["serial.send"], "failures": [{"id": "not-connected", "condition": "No micro:bit serial connection is open.", "channel": "returns", "checks": ["serial.send.not-connected"]}, {"id": "flashing", "condition": "A firmware flash is currently in progress.", "channel": "returns", "checks": ["serial.send.flashing"]}]}
---Queue `line` to be written to the connected micro:bit over USB serial.
---Bytes are sent as given; append `"\r"` or `"\n"` yourself if the board's
---REPL or program expects a line terminator. Queued unsent bytes are dropped
---when a program stops or when a flash begins.
---
---```lua
---local ok, err = serial.send("print(1 + 2)\r")
---if not ok then print(err) end
---```
---@param line string Raw bytes or text to send to the board.
---@return true? ok `true` when queued, or `nil` on refusal.
---@return string? err Plain-text error reason when `ok` is `nil`.
function compy.serial.send(line) end

-- api: {"checks": ["serial.reset"], "failures": [{"id": "not-connected", "condition": "No micro:bit serial connection is open.", "channel": "returns", "checks": ["serial.reset.not-connected"]}, {"id": "flashing", "condition": "A firmware flash is currently in progress.", "channel": "returns", "checks": ["serial.reset.flashing"]}, {"id": "break-failed", "condition": "USB CDC break control transfer failed.", "channel": "returns", "checks": ["serial.reset.break-failed"]}]}
---Restart the connected micro:bit by sending a USB serial break pulse,
---equivalent to pressing its hardware reset button.
---Drops any queued outgoing bytes and clears partial incoming line and echo
---buffers before pulsing reset. Returning `true` confirms the break was sent.
---
---```lua
---local ok, err = serial.reset()
---```
---@return true? ok `true` if the reset signal was sent, or `nil` on error.
---@return string? err Error description when `ok` is `nil`.
function compy.serial.reset() end

-- api: {"checks": ["serial.is-connected"]}
---Return whether a micro:bit serial connection is currently open.
---
---```lua
---if serial.isConnected() then
---  serial.send("ping()\r")
---end
---```
---@return boolean connected `true` when a board is connected and open.
function compy.serial.isConnected() end

-- api: {"checks": ["serial.is-flashing"]}
---Return whether a firmware image is currently being prepared or flashed to
---the connected micro:bit over USB.
---
---```lua
---if not serial.isFlashing() then
---  serial.send("help()\r")
---end
---```
---@return boolean flashing `true` while a flash job is active.
function compy.serial.isFlashing() end

-- api: {"checks": ["serial.set-echo.on", "serial.set-echo.off", "serial.set-echo.frame"]}
---Show or hide bytes received from the micro:bit in the Compy console.
---Starts disabled until turned on. Pass `false` to stop echoing (returning
---`nil`); omit `on` or pass any value other than `false` to enable echoing
---(returning `true`). Optional `frame` and `rest` support the micro:bit tools'
---`exec` completion framing.
---
---```lua
---serial.setEcho(true)
---serial.setEcho(false)
---```
-- api.param: {"default": true}
---@param on? boolean Pass `false` to disable console echo; omit or pass `true` to enable.
-- api.param: {"default": null}
---@param frame? string Optional sentinel prefix line marking end of a board chunk.
-- api.param: {"default": null}
---@param rest? string Optional previously buffered bytes to feed through echo immediately.
---@return true? active `true` when echo is enabled; `nil` when disabled.
function compy.serial.setEcho(on, frame, rest) end

-- api: {"kind": "callback", "initial": null, "checks": ["serial.connected"]}
---Called when a micro:bit is plugged in and its USB serial connection opens.
---
---```lua
---serial.connected = function(info)
---  print("Connected: " .. info.name)
---end
---```
---@type fun(info: SerialDeviceInfo)?
compy.serial.connected = nil

-- api: {"kind": "callback", "initial": null, "checks": ["serial.disconnected"]}
---Called when the connected micro:bit is unplugged or stops answering.
---@type fun()?
compy.serial.disconnected = nil

-- api: {"kind": "callback", "initial": null, "checks": ["serial.bytesreceived"]}
---Called with each raw byte chunk received from the micro:bit before any
---completed lines from that chunk are delivered to `linereceived`.
---@type fun(chunk: string)?
compy.serial.bytesreceived = nil

-- api: {"kind": "callback", "initial": null, "checks": ["serial.linereceived"]}
---Called with each complete line received from the micro:bit (line endings
---stripped). Overlong lines that exceed the reader limit are dropped with a
---console notice when `linereceived` is active.
---@type fun(line: string)?
compy.serial.linereceived = nil

-- api: {"kind": "callback", "initial": null, "checks": ["serial.update", "serial.update.error-clears"]}
---Called on every IDE update frame with elapsed seconds `dt`, after that
---frame's serial bytes and lines have been dispatched.
---If the handler raises an error, the dispatcher automatically clears
---`compy.serial.update` to `nil` so the fault does not repeat every frame.
---@type fun(dt: number)?
compy.serial.update = nil

-- api: {"checks": ["serial.alias"]}
---Shorthand alias for `compy.serial`, sharing table identity.
---
---```lua
---serial.setEcho(false)
---```
serial = compy.serial

---Contiguous address run in a parsed Intel HEX firmware image passed to
---`MicrobitFlashCallbacks.read`.
---@class MicrobitImageRun
---@field addr integer Starting 32-bit flash address of this run.
---@field data string Raw binary bytes stored starting at `addr`.

---Optional lifecycle callbacks passed as the second argument to
---`compy.microbit.flash` on Android/Compy.
---Errors raised inside these callbacks are logged and do not abort the flash.
---@class MicrobitFlashCallbacks
---@field read? fun(image: MicrobitImageRun[]) Called once the Intel HEX image passes all validation checks, with its address-ordered runs.
---@field sending? fun() Called when CMSIS-DAP transfer to the board begins.
---@field took? fun() Called after the board accepts the firmware image and restarts.

-- api: {"kind": "namespace", "members": "closed"}
---micro:bit board detection and firmware flashing helpers.
compy.microbit = {}

-- api: {"checks": ["microbit.flash.android", "microbit.flash.desktop"], "failures": [{"id": "refused-return", "condition": "On Android/Compy, no micro:bit is connected, `content` is not a non-empty string, a flash is already running, or CMSIS-DAP cannot open; on desktop, `content` is empty or writing/renaming `microbit.hex` fails.", "channel": "returns", "checks": ["microbit.flash.refused"]}, {"id": "desktop-no-board", "condition": "On desktop, no micro:bit USB drive has been detected (`No micro:bit is plugged in.` prints to the console and the call returns nothing).", "channel": "device", "checks": ["microbit.flash.desktop-no-board"]}, {"id": "invalid-hex-image", "condition": "On Android/Compy, the Intel HEX file is damaged, cut short, universal-format, empty, too small, out of nRF52833 flash bounds, or targets the interface chip.", "channel": "device", "checks": ["microbit.flash.invalid-hex"]}]}
---Flash an Intel HEX firmware image string to the connected micro:bit.
---On Android/Compy, validates and re-encodes the image asynchronously over
---USB CMSIS-DAP, returning `true` immediately while progress and outcomes
---print to the console and optional `on` callbacks fire, or returning
---`nil, err` on refusal. On desktop, ignores `on` and copies the image to the
---detected micro:bit mass-storage drive (`microbit.hex`), returning `true` on
---copy, `false, err` on empty data or filesystem error, or printing
---`No micro:bit is plugged in.` and returning nothing (`nil, nil`) when no
---drive is detected.
---
---```lua
---local hexData = readFile("MICROBIT.hex")
---local ok, err = ubit.flash(hexData, {
---  sending = function() compy.audio.hyperjump() end,
---})
---if not ok and err then print(err) end
---```
---@param content string Complete Intel HEX firmware file text.
-- api.param: {"default": null}
---@param on? MicrobitFlashCallbacks Optional flash stage callbacks (Android/Compy only).
---@return boolean? ok `true` when the flash started (Android) or completed copy (desktop); `nil` or `false` on refusal.
---@return string? err Plain-text failure reason when returned, or `nil` when desktop printed a missing-board refusal to the console.
function compy.microbit.flash(content, on) end

-- api: {"checks": ["microbit.detect"]}
---Look for a connected micro:bit board.
---On Android/Compy, returns the connected board's unique chip ID (or
---`"micro:bit"` before the ID query finishes), or `nil` when disconnected.
---On desktop, scans for the mounted micro:bit USB drive and returns its
---filesystem path, or `nil` if none is found.
---
---```lua
---local board = ubit.detect()
---if board then print("Found: " .. board) end
---```
---@return string? found Board identifier (Android/Compy) or drive path (desktop), or `nil` if no board is detected.
function compy.microbit.detect() end

-- api: {"checks": ["microbit.ubit-alias"]}
---Shorthand alias for `compy.microbit`, sharing table identity.
---
---```lua
---print(ubit.detect())
---```
ubit = compy.microbit
