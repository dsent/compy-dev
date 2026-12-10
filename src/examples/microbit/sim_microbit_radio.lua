-- The microbit.radio module of the simulated board, which has
-- no radio: what is sent goes nowhere, and nothing comes. Each
-- function answers as the board's does when no other board is
-- there.

local m = { }

--- @return boolean ok
local function done()
  return true
end

--- @return boolean ok
local function failed()
  return false
end

--- @return nil nothing, as nothing came
local function nothing()
  return nil
end

m.setTransmitPower = done
m.setFrequencyBand = done
m.enable = done
m.disable = done
m.setGroup = done
m.send = done
m.connect = failed
m.tx = failed
m.recv = nothing
m.rx = nothing
m.answered = nothing
m.close = nothing
m.beacon = nothing

--- @return integer how many packets wait: none
function m.dataReady()
  return 0
end

--- @return table the boards found: none
function m.scan()
  return { }
end

return m
