--- The simulated board's look follows its state: the matrix by
--- brightness, the serial LED by the port, the strips of the
--- edge connector by the pins. Drawing is recorded, not done:
--- which part was drawn, in which colour.

package.path = "./src/examples/microbit/?.lua;" .. package.path

require("util.color")

describe("micro:bit simulator board #microbit", function()
  local board, serial, pins, clock, sounds, drawn, color

  -- a stand-in for love.graphics: every call does nothing, but
  -- setColor, whose colour is kept
  local function graphics()
    return setmetatable({
      setColor = function(r, g, b)
        if type(r) == "table" then
          r, g, b = r[1], r[2], r[3]
        end
        color = { r, g, b }
      end,
      newCanvas = function() return { } end
    }, { __index = function() return function() end end })
  end

  --- the colour each part was last drawn in, by id
  local function draw()
    drawn = { }
    board.draw()
    return drawn
  end

  local function near(a, b)
    for i = 1, 3 do
      assert.is_true(math.abs(a[i] - b[i]) < 0.001)
    end
  end

  before_each(function()
    clock = 0
    sounds = 0
    _G.love = {
      graphics = graphics(),
      timer = { getTime = function() return clock end },
      audio = {
        getActiveSourceCount = function() return sounds end
      },
      math = { triangulate = function(p) return { p } end }
    }
    _G.gfx = love.graphics
    _G.compy = {
      graphics = { shape2d = require("util.graphics.shape2d") }
    }
    for _, name in ipairs({ "sim_events", "sim_serial",
      "sim_board", "sim_pcb", "sim_pcb_parts", "sim_pins",
      "sim_buttons" }) do
      package.loaded[name] = nil
    end
    local parts = require("sim_pcb_parts")
    for id, part in pairs(parts) do
      part.draw = function() drawn[id] = color end
    end
    require("sim_events").open({ }, { }, function() end)
    serial = require("sim_serial")
    serial.open()
    pins = require("sim_pins")
    pins.open()
    board = require("sim_board")
    board.open()
  end)

  it("starts dark, the pins inputs", function()
    local seen = draw()
    near(seen.rect1029, { 0.302, 0.302, 0.302 })
    near(seen.rect653, { 0.302, 0.302, 0.302 })
    near(seen.path1293, { 0.831, 0.667, 0 })
    near(seen.path1265, { 0.831, 0, 0 })
    near(seen.path1257, { 0, 0.333, 0.831 })
  end)

  it("lights an LED as bright as the display says", function()
    board.leds[1][1] = 255
    board.leds[5][5] = 128
    local seen = draw()
    near(seen.rect1029, { 1, 0, 0 })
    near(seen.rect1205, { 0.302 + 0.698 * 128 / 255,
      0.302 - 0.302 * 128 / 255, 0.302 - 0.302 * 128 / 255 })
  end)

  it("colours an output pin by its level", function()
    pins.setDigitalValue(pins.by_name.P3, 1)
    pins.setDigitalValue(pins.by_name.P4, 0)
    local seen = draw()
    near(seen.path1293, { 0.831, 0, 0 })
    near(seen.path869, { 0.831, 0, 0 })
    near(seen.path1291, { 0, 0.333, 0.831 })
  end)

  it("shades a PWM by its value", function()
    pins.setAnalogValue(pins.by_name.P0, 341)
    near(draw().path909, { 0.277, 0.222, 0.554 })
  end)

  it("colours an input by what the mouse drives it to",
    function()
      local p0 = pins.by_name.P0
      pins.drive(p0, pins.FULL)
      near(draw().path909, { 0.831, 0, 0 })
      pins.drive(p0, 0)
      near(draw().path909, { 0, 0.333, 0.831 })
      pins.drive(p0, 341)
      near(draw().path909, { 0.277, 0.222, 0.554 })
      pins.drive(p0, nil)
      near(draw().path909, { 0.831, 0.667, 0 })
    end)

  it("measures how high up the strips a point is", function()
    assert.are.equal(0.5, board.heightAt(386.435))
    assert.are.equal(1, board.heightAt(330))
    assert.are.equal(0, board.heightAt(420))
  end)

  it("shades P0 while a sound plays", function()
    sounds = 1
    near(draw().path909, { 0.416, 0.167, 0.416 })
    sounds = 0
    near(draw().path909, { 0.831, 0.667, 0 })
  end)

  it("finds what a click reaches", function()
    assert.are.equal("A", board.placeAt(75, 225).name)
    assert.are.equal("RESET", board.placeAt(850, 50).name)
    assert.are.equal("P0", board.placeAt(60, 380).name)
    assert.are.equal("P0", board.placeAt(960, 330).name)
    assert.are.equal("P5", board.placeAt(104, 400).name)
    assert.are.equal("P20", board.placeAt(600, 370).name)
    assert.is_nil(board.placeAt(512, 200))
  end)

  it("lights the serial LED while bytes go through", function()
    serial.send("hi", false)
    clock = clock + 0.001
    serial.update()
    near(draw().rect653, { 1, 0.8, 0 })
    clock = clock + 0.2
    near(draw().rect653, { 0.302, 0.302, 0.302 })
  end)

  it("lights the serial LED as bytes come in", function()
    serial.receive("x")
    near(draw().rect653, { 1, 0.8, 0 })
    clock = clock + 0.2
    near(draw().rect653, { 0.302, 0.302, 0.302 })
  end)
end)
