---@meta

-- api: {"kind": "namespace", "members": "closed"}
---Ready-made sound effects preloaded at IDE startup.
---Each of the 32 entries is a zero-argument playback function backed by a
---private static LÖVE `Source` (`assets/sounds/<name>.ogg`). Calling a function
---stops that sound if already playing and plays it from the beginning.
---
---To loop or adjust pitch/volume on your own copy, load the asset directly
---with `love.audio.newSource`:
---
---```lua
---local sfx = love.audio.newSource("assets/sounds/powerUp.ogg", "static")
---sfx:setLooping(true)
---sfx:play()
---```
compy.audio = {}

-- api: {"checks": ["audio.beep"]}
---Play the `beep` sound effect (`assets/sounds/beep.ogg`) from the beginning.
---
---```lua
---compy.audio.beep()
---```
function compy.audio.beep() end

-- api: {"checks": ["audio.blast"]}
---Play the `blast` sound effect (`assets/sounds/blast.ogg`) from the beginning.
function compy.audio.blast() end

-- api: {"checks": ["audio.boom"]}
---Play the `boom` sound effect (`assets/sounds/boom.ogg`) from the beginning.
function compy.audio.boom() end

-- api: {"checks": ["audio.chirp"]}
---Play the `chirp` sound effect (`assets/sounds/chirp.ogg`) from the beginning.
function compy.audio.chirp() end

-- api: {"checks": ["audio.correct"]}
---Play the `correct` sound effect (`assets/sounds/correct.ogg`) from the beginning.
function compy.audio.correct() end

-- api: {"checks": ["audio.game-over"]}
---Play the `gameOver` sound effect (`assets/sounds/gameOver.ogg`) from the beginning.
function compy.audio.gameOver() end

-- api: {"checks": ["audio.hyperjump"]}
---Play the `hyperjump` sound effect (`assets/sounds/hyperjump.ogg`) from the beginning.
function compy.audio.hyperjump() end

-- api: {"checks": ["audio.jump"]}
---Play the `jump` sound effect (`assets/sounds/jump.ogg`) from the beginning.
function compy.audio.jump() end

-- api: {"checks": ["audio.knock"]}
---Play the `knock` sound effect (`assets/sounds/knock.ogg`) from the beginning.
function compy.audio.knock() end

-- api: {"checks": ["audio.lose"]}
---Play the `lose` sound effect (`assets/sounds/lose.ogg`) from the beginning.
function compy.audio.lose() end

-- api: {"checks": ["audio.pew"]}
---Play the `pew` sound effect (`assets/sounds/pew.ogg`) from the beginning.
function compy.audio.pew() end

-- api: {"checks": ["audio.ping"]}
---Play the `ping` sound effect (`assets/sounds/ping.ogg`) from the beginning.
function compy.audio.ping() end

-- api: {"checks": ["audio.power-up"]}
---Play the `powerUp` sound effect (`assets/sounds/powerUp.ogg`) from the beginning.
function compy.audio.powerUp() end

-- api: {"checks": ["audio.punch"]}
---Play the `punch` sound effect (`assets/sounds/punch.ogg`) from the beginning.
function compy.audio.punch() end

-- api: {"checks": ["audio.rawr"]}
---Play the `rawr` sound effect (`assets/sounds/rawr.ogg`) from the beginning.
function compy.audio.rawr() end

-- api: {"checks": ["audio.shot"]}
---Play the `shot` sound effect (`assets/sounds/shot.ogg`) from the beginning.
function compy.audio.shot() end

-- api: {"checks": ["audio.step"]}
---Play the `step` sound effect (`assets/sounds/step.ogg`) from the beginning.
function compy.audio.step() end

-- api: {"checks": ["audio.sword"]}
---Play the `sword` sound effect (`assets/sounds/sword.ogg`) from the beginning.
function compy.audio.sword() end

-- api: {"checks": ["audio.toggle"]}
---Play the `toggle` sound effect (`assets/sounds/toggle.ogg`) from the beginning.
function compy.audio.toggle() end

-- api: {"checks": ["audio.win"]}
---Play the `win` sound effect (`assets/sounds/win.ogg`) from the beginning.
function compy.audio.win() end

-- api: {"checks": ["audio.wow"]}
---Play the `wow` sound effect (`assets/sounds/wow.ogg`) from the beginning.
function compy.audio.wow() end

-- api: {"checks": ["audio.wrong"]}
---Play the `wrong` sound effect (`assets/sounds/wrong.ogg`) from the beginning.
function compy.audio.wrong() end

-- api: {"checks": ["audio.ubit-giggle"]}
---Play the micro:bit `ubitGiggle` sound (`assets/sounds/ubitGiggle.ogg`) from the beginning.
function compy.audio.ubitGiggle() end

-- api: {"checks": ["audio.ubit-happy"]}
---Play the micro:bit `ubitHappy` sound (`assets/sounds/ubitHappy.ogg`) from the beginning.
function compy.audio.ubitHappy() end

-- api: {"checks": ["audio.ubit-hello"]}
---Play the micro:bit `ubitHello` sound (`assets/sounds/ubitHello.ogg`) from the beginning.
function compy.audio.ubitHello() end

-- api: {"checks": ["audio.ubit-mysterious"]}
---Play the micro:bit `ubitMysterious` sound (`assets/sounds/ubitMysterious.ogg`) from the beginning.
function compy.audio.ubitMysterious() end

-- api: {"checks": ["audio.ubit-sad"]}
---Play the micro:bit `ubitSad` sound (`assets/sounds/ubitSad.ogg`) from the beginning.
function compy.audio.ubitSad() end

-- api: {"checks": ["audio.ubit-slide"]}
---Play the micro:bit `ubitSlide` sound (`assets/sounds/ubitSlide.ogg`) from the beginning.
function compy.audio.ubitSlide() end

-- api: {"checks": ["audio.ubit-soaring"]}
---Play the micro:bit `ubitSoaring` sound (`assets/sounds/ubitSoaring.ogg`) from the beginning.
function compy.audio.ubitSoaring() end

-- api: {"checks": ["audio.ubit-spring"]}
---Play the micro:bit `ubitSpring` sound (`assets/sounds/ubitSpring.ogg`) from the beginning.
function compy.audio.ubitSpring() end

-- api: {"checks": ["audio.ubit-twinkle"]}
---Play the micro:bit `ubitTwinkle` sound (`assets/sounds/ubitTwinkle.ogg`) from the beginning.
function compy.audio.ubitTwinkle() end

-- api: {"checks": ["audio.ubit-yawn"]}
---Play the micro:bit `ubitYawn` sound (`assets/sounds/ubitYawn.ogg`) from the beginning.
function compy.audio.ubitYawn() end
