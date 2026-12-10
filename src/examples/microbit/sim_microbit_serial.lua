-- The microbit.serial module of the simulated board: each
-- function as source/codal-lua.cpp in microbit-lua has it, but
-- redirect, which would take the port off USB, and which the
-- simulator does not have. A function
-- whose name ends in Async does not wait; the others wait, as
-- CODAL's SYNC_SLEEP does. sim_serial.lua does what CODAL does
-- with the port.

local args = require("sim_args")
local serial = require("sim_serial")
local unsupported = require("sim_unsupported")

local m = { }

-- The most read takes, in bytes
local READ_MAX = 256
-- How many values a byte has: a buffer's size is a uint8_t
local BYTE_VALUES = 256

function m.send(text)
  return serial.send(args.string(text, 1, "send"), true)
end

function m.sendAsync(text)
  return serial.send(args.string(text, 1, "sendAsync"), false)
end

function m.getByte()
  return serial.getChar(true)
end

function m.getByteAsync()
  return serial.getChar(false)
end

function m.getChar()
  return string.char(serial.getChar(true))
end

--- @return string? none when no byte is in
function m.getCharAsync()
  local byte = serial.getChar(false)
  if byte then
    return string.char(byte)
  end
end

--- read's size, checked as the board checks it
--- @param size any
--- @param fname string
--- @return integer
local function sizeArg(size, fname)
  size = args.integer(size, 1, fname)
  args.check(
    0 <= size and size <= READ_MAX,
    1,
    fname,
    "0 to " .. READ_MAX .. " bytes"
  )
  return size
end

function m.read(size)
  return serial.read(sizeArg(size, "read"), true)
end

function m.readAsync(size)
  return serial.read(sizeArg(size, "readAsync"), false)
end

function m.readUntil(delimiters)
  return serial.readUntil(
    args.string(delimiters, 1, "readUntil")
  )
end

function m.setBaud(rate)
  return serial.setBaud(args.integer(rate, 1, "setBaud"))
end

function m.eventAfter(len)
  serial.eventAfter(args.integer(len, 1, "eventAfter"), true)
end

function m.eventAfterAsync(len)
  serial.eventAfter(
    args.integer(len, 1, "eventAfterAsync"),
    false
  )
end

function m.eventOn(delimiters)
  serial.eventOn(args.string(delimiters, 1, "eventOn"), true)
end

function m.eventOnAsync(delimiters)
  serial.eventOn(
    args.string(delimiters, 1, "eventOnAsync"),
    false
  )
end

m.isReadable = serial.isReadable
m.isWriteable = serial.isWriteable

--- A buffer's size as the board's C takes it: a uint8_t
--- @param size any
--- @param fname string
--- @return integer 0 to 255
local function byteArg(size, fname)
  return args.integer(size, 1, fname) % BYTE_VALUES
end

function m.setRxBufferSize(size)
  serial.setRxBufferSize(byteArg(size, "setRxBufferSize"))
  return true
end

function m.setTxBufferSize(size)
  serial.setTxBufferSize(byteArg(size, "setTxBufferSize"))
  return true
end

m.getRxBufferSize = serial.getRxBufferSize
m.getTxBufferSize = serial.getTxBufferSize

function m.clearRxBuffer()
  serial.clearRxBuffer()
  return true
end

function m.clearTxBuffer()
  serial.clearTxBuffer()
  return true
end

m.rxBufferedSize = serial.rxBufferedSize
m.txBufferedSize = serial.txBufferedSize

--- Nothing else of the script's can be using the port while it
--- asks: one call runs at a time
function m.rxInUse()
  return false
end

function m.txInUse()
  return false
end

unsupported.add(m, "redirect")

return m
