-- What the board has and the simulator does not: a call to it
-- stops the script with an error that says so.

local unsupported = { }

--- A module's functions that the simulator does not have
--- @param m table the module
--- @param names string the functions' names, a space between
function unsupported.add(m, names)
  for name in names:gmatch("%S+") do
    m[name] = function()
      error(name .. " is not supported in the simulator", 0)
    end
  end
end

return unsupported
