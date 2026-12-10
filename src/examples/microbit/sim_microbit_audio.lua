-- The microbit.audio module of the simulated board: express
-- plays the board's built-in sounds, which Compy has copies of
-- (compy.audio.ubit_giggle and the others). The rest of the
-- module the simulator does not have.

local args = require("sim_args")
local unsupported = require("sim_unsupported")

local m = { }

-- What express says of a sound of the script's own
local BUILT_IN_ONLY =
    "express takes only the built-in sounds in" ..
    " the simulator"

--- A built-in sound, played without waiting for its end
--- (SoundExpressions::playAsync): giggle, happy, hello,
--- mysterious, sad, slide, soaring, spring, twinkle or yawn
--- @param expression string
function m.express(expression)
  expression = args.string(expression, 1, "express")
  local play = compy.audio["ubit_" .. expression]
  if not play then
    error(BUILT_IN_ONLY, 0)
  end
  play()
end

unsupported.add(m, "getAudioPin setVolume getVolume")

return m
