-- The simulated board's USB serial port, as codal-core's
-- Serial keeps it (source/driver-models/Serial.cpp). Bytes in
-- wait in a ring until the script reads them; bytes out wait in
-- a ring until the port sends them, at its baud rate. A ring
-- keeps one place empty, to tell full from empty, and its
-- positions count from 0, as in CODAL. What has left the board
-- is kept for the screen, and when the last byte went through,
-- for the serial LED.

local events = require("sim_events")
local microbit = require("sim_microbit")

local serial = { }

-- The port's events that reach the script: a delimiter came
-- (CODAL's, which the firmware does not name), or the bytes
-- waited for did
local EVT_DELIM_MATCH = 1
local EVT_HEAD_MATCH = microbit.CODAL_SERIAL_EVT_HEAD_MATCH
-- The rings' sizes as the board starts them: main.cpp asks for
-- 254 bytes in, CODAL's default is 20 out, and a ring takes one
-- more (Serial::setRxBufferSize)
local RX_SIZE = 255
local TX_SIZE = 21
-- The largest a ring can be: its size is a byte
local LARGEST = 255
-- The baud rates the nRF52's UART has; another sets 115200
-- (NRF52Serial::setBaudrate)
local BAUDS = {
  [9600] = true,
  [31250] = true,
  [38400] = true,
  [57600] = true,
  [115200] = true,
  [230400] = true,
  [921600] = true,
  [1000000] = true
}
local DEFAULT_BAUD = 115200
-- Bits a byte takes on the wire: a start bit, 8, a stop bit
local BITS = 10
-- Milliseconds in a second
local MS = 1000
-- rx.match when no place is waited at
local NO_MATCH = -1
-- How many of the bytes that left are kept for the screen
serial.HISTORY = 1024

-- The rings, the delimiters the script is told of, the baud
-- rate, and since when, in ms, the port sends
local rx, tx, delimiters, baud, sent_from
-- Whether the event a waiting script waits for has come: the
-- bytes waited for, or a delimiter
local matched, delimited

-- serial.left: the bytes that left, the n-th of them at
-- n % HISTORY; serial.count: how many left in all;
-- serial.last_byte: when the last byte went through the port,
-- either way, in ms since the board started, as the USB
-- interface blinks its LED for both. What left stays when the
-- board starts again.
serial.left = { }
serial.count = 0

--- An empty ring
--- @param size integer
--- @return table
local function ring(size)
  return {
    size = size,
    bytes = { },
    head = 0,
    tail = 0
  }
end

--- The port starts afresh, as the board starts it. The ring
--- in also keeps the place its head is waited at.
function serial.open()
  rx = ring(RX_SIZE)
  rx.match = NO_MATCH
  tx = ring(TX_SIZE)
  delimiters = ""
  baud = DEFAULT_BAUD
  sent_from = 0
  serial.last_byte = nil
end

--- @param r table a ring
--- @return integer how many bytes it holds
local function buffered(r)
  return (r.head - r.tail) % r.size
end

--- @param r table
--- @return integer the place after the head
local function nextHead(r)
  return (r.head + 1) % r.size
end

--- @param r table
--- @return integer the place after the tail
local function nextTail(r)
  return (r.tail + 1) % r.size
end

--- An event for each delimiter the byte equals
--- @param byte integer
local function tellDelimiters(byte)
  for i = 1, #delimiters do
    if delimiters:byte(i) == byte then
      delimited = true
      events.raise(microbit.DEVICE_ID_SERIAL, EVT_DELIM_MATCH)
    end
  end
end

--- A byte comes in (Serial::dataReceived): first the events of
--- the delimiters it equals; then it is kept, if the ring has
--- room, with an event if it reaches the place waited at
--- @param byte integer
local function receive(byte)
  tellDelimiters(byte)
  if nextHead(rx) == rx.tail then
    return
  end
  rx.bytes[rx.head] = byte
  rx.head = nextHead(rx)
  if rx.head == rx.match then
    rx.match = NO_MATCH
    matched = true
    events.raise(microbit.DEVICE_ID_SERIAL, EVT_HEAD_MATCH)
  end
end

--- What was typed comes in, byte by byte
--- @param text string
function serial.receive(text)
  serial.last_byte = events.now()
  for i = 1, #text do
    receive(text:byte(i))
  end
end

--- @return number how many bytes the port sends in a ms
local function bytesPerMs()
  return (baud / BITS) / MS
end

--- A byte leaves the board, kept for the screen
--- @param byte integer
local function leave(byte)
  serial.left[serial.count % serial.HISTORY] = byte
  serial.count = serial.count + 1
  serial.last_byte = events.now()
end

--- @return integer n the oldest byte kept's number
function serial.oldest()
  return math.max(0, serial.count - serial.HISTORY)
end

--- The port sends what it has had time for since it last
--- sent, or since the first byte came into the empty ring out
function serial.update()
  local rate = bytesPerMs()
  local due = math.floor((events.now() - sent_from) * rate)
  for _ = 1, math.min(due, buffered(tx)) do
    leave(tx.bytes[tx.tail])
    tx.tail = nextTail(tx)
  end
  sent_from = sent_from + due / rate
end

--- @return boolean sending bytes wait in the ring out
local function sending()
  return buffered(tx) > 0
end

--- Room in the ring out for a byte. When it is full, a send
--- that waits sleeps until it is empty; one that does not stops
--- there.
--- @param wait boolean
--- @return boolean room
local function roomOut(wait)
  if nextHead(tx) ~= tx.tail then
    return true
  end
  if not wait then
    return false
  end
  events.waitWhile(sending)
  return true
end

--- A byte into the ring out; into an empty one, it starts the
--- port sending now
--- @param byte integer
local function put(byte)
  if not sending() then
    sent_from = events.now()
  end
  tx.bytes[tx.head] = byte
  tx.head = nextHead(tx)
end

--- Bytes go into the ring out (Serial::setTxInterrupt)
--- @param text string
--- @param wait boolean
--- @return integer? how many went in; none when there were none
--- to send
function serial.send(text, wait)
  if #text == 0 then
    return nil
  end
  local copied = 0
  while copied < #text and roomOut(wait) do
    copied = copied + 1
    put(text:byte(copied))
  end
  return copied
end

--- @return boolean readable a byte waits in the ring in
function serial.isReadable()
  return rx.head ~= rx.tail
end

--- As on the board: CODAL compares the head with the tail less
--- one, not round the ring
--- @return boolean
function serial.isWriteable()
  return tx.head ~= tx.tail - 1
end

--- @return boolean awaiting the bytes waited for have not come
local function awaitingMatch()
  return not matched
end

--- @return boolean awaiting no delimiter has come
local function awaitingDelimiter()
  return not delimited
end

--- An event when len more bytes have come in, at the place in
--- the ring they will reach (Serial::eventAfter); when the
--- script waits, it waits for that event. A place C's % makes
--- negative is never reached.
--- @param len integer
--- @param wait boolean
function serial.eventAfter(len, wait)
  rx.match = math.fmod(rx.head + len, rx.size)
  if wait then
    matched = false
    events.waitWhile(awaitingMatch)
  end
end

--- An event at each byte to come that is one of delimiters
--- (Serial::eventOn); when the script waits, it waits for the
--- first
--- @param text string the delimiters
--- @param wait boolean
function serial.eventOn(text, wait)
  delimiters = text
  if wait then
    delimited = false
    events.waitWhile(awaitingDelimiter)
  end
end

--- The next byte in (Serial::getChar)
--- @param wait boolean
--- @return integer? none when the ring is empty and the script
--- does not wait
function serial.getChar(wait)
  if not serial.isReadable() then
    if not wait then
      return nil
    end
    serial.eventAfter(1, true)
  end
  local byte = rx.bytes[rx.tail]
  rx.tail = nextTail(rx)
  return byte
end

--- n bytes in, one by one
--- @param n integer
--- @param wait boolean for each byte not in yet
--- @return string
local function take(n, wait)
  local chars = { }
  for i = 1, n do
    chars[i] = string.char(serial.getChar(wait))
  end
  return table.concat(chars)
end

--- Up to size bytes in (Serial::read): those there now, or,
--- for one that waits, all of them: it waits for those not in
--- yet, then takes them one by one
--- @param size integer
--- @param wait boolean
--- @return string
function serial.read(size, wait)
  if not wait then
    return take(math.min(size, buffered(rx)), false)
  end
  if size > buffered(rx) then
    serial.eventAfter(size - buffered(rx), true)
  end
  return take(size, true)
end

--- @param text string the delimiters
--- @return integer? how many bytes in come before the first
--- delimiter; none when none has come
local function beforeDelimiter(text)
  for n = 0, buffered(rx) - 1 do
    local byte = rx.bytes[(rx.tail + n) % rx.size]
    if text:find(string.char(byte), 1, true) then
      return n
    end
  end
end

--- The bytes in up to the first delimiter, which goes too
--- (Serial::readUntil, the board's only with SYNC_SLEEP). When
--- there is none yet, it waits for one. CODAL then takes the
--- last byte in for it, as it wakes before more come; here a
--- line comes in at once, so the delimiter is looked for again,
--- and the last byte taken only when the ring was full and
--- dropped it.
--- @param text string the delimiters
--- @return string
function serial.readUntil(text)
  local n = beforeDelimiter(text)
  if not n then
    serial.eventOn(text, true)
    delimiters = ""
    n = beforeDelimiter(text) or buffered(rx) - 1
  end
  local chars = take(n, false)
  serial.getChar(false)
  return chars
end

--- A rate the UART does not have sets the default
--- @param rate integer
--- @return boolean ok false for a negative rate
function serial.setBaud(rate)
  if rate < 0 then
    return false
  end
  baud = DEFAULT_BAUD
  if BAUDS[rate] then
    baud = rate
  end
  return true
end

--- A ring made anew, empty, of the size asked for and one more
--- but at 255 (Serial::setRxBufferSize, setTxBufferSize)
--- @param r table
--- @param size integer 0 to 255
local function resize(r, size)
  if size ~= LARGEST then
    size = size + 1
  end
  r.size = size
  r.bytes = { }
  r.head = 0
  r.tail = 0
end

--- @param size integer 0 to 255
function serial.setRxBufferSize(size)
  resize(rx, size)
end

--- @param size integer 0 to 255
function serial.setTxBufferSize(size)
  resize(tx, size)
end

--- @return integer the ring in's size
function serial.getRxBufferSize()
  return rx.size
end

--- @return integer the ring out's size
function serial.getTxBufferSize()
  return tx.size
end

function serial.clearRxBuffer()
  rx.tail = rx.head
end

function serial.clearTxBuffer()
  tx.tail = tx.head
end

--- @return integer how many bytes in wait to be read
function serial.rxBufferedSize()
  return buffered(rx)
end

--- @return integer how many bytes out wait to be sent
function serial.txBufferedSize()
  return buffered(tx)
end

return serial
