--- The simulated display does what CODAL's AnimatedDisplay and
--- the LED matrix do: text scrolls by a column a step, printed
--- text a character a step, frames of an animation follow each
--- other, every animation tells when it is over, and the LEDs
--- show the image by mode, brightness and rotation. The clock
--- is the test's, moved a frame at a time.

package.path = "./src/examples/microbit/?.lua;" .. package.path
if jit then
  jit.off()
end

describe("micro:bit simulator display #microbit", function()
  local events, script, display, image, clock, failed

  -- one frame, in seconds
  local FRAME = 0.016
  local LIT = 255

  local function boot(source)
    local env = script.open({
      microbit = require("sim_microbit"),
      ["microbit.display"] = require("sim_microbit_display")
    })
    events.open(env, { source = 12, value = 2, timestamp = 0 },
      function() end)
    display.open()
    require("sim_pins").open()
    script.boot(source, function(title, err)
      failed[#failed + 1] = title .. tostring(err)
    end)
    return env
  end

  --- ms of frames: the display's ticks, then the call
  local function run(ms)
    local stop_at = clock + ms / 1000
    while clock < stop_at do
      display.update()
      events.step()
      clock = clock + FRAME
    end
  end

  --- the LEDs, all dark
  local function dark()
    local leds = { }
    for y = 1, display.HEIGHT do
      leds[y] = { 0, 0, 0, 0, 0 }
    end
    return leds
  end

  --- the display's image as rows of "#" and "."
  local function picture()
    local rows = { }
    for y = 0, display.HEIGHT - 1 do
      local row = ""
      for x = 0, display.WIDTH - 1 do
        local lit = image.getPixel(display.image, x, y) > 0
        row = row .. (lit and "#" or ".")
      end
      rows[#rows + 1] = row
    end
    return table.concat(rows, " ")
  end

  before_each(function()
    clock, failed = 0, { }
    _G.love = {
      timer = { getTime = function() return clock end }
    }
    for _, name in ipairs({ "sim_events", "sim_script",
      "sim_microbit", "sim_display", "sim_microbit_display",
      "sim_image", "sim_pins", "sim_buttons" }) do
      package.loaded[name] = nil
    end
    events = require("sim_events")
    script = require("sim_script")
    display = require("sim_display")
    image = require("sim_image")
  end)

  it("scrolls a character in, a column every 120 ms", function()
    boot([[require("microbit.display").scrollAsync("A")]])
    run(5 * 120 + 10)
    assert.are.equal(".##.. #..#. ####. #..#. #..#.", picture())
  end)

  it("tells when a scroll is over", function()
    local env = boot([[
      over = 0
      function on_event(source, value)
        if source == 7 and value == 1 then over = over + 1 end
      end
      require("microbit.display").scrollAsync("A")
    ]])
    -- a character and its spacing in, then out: 12 steps
    run(11 * 120)
    assert.are.equal(0, env.over)
    run(2 * 120)
    assert.are.equal(1, env.over)
    assert.are.equal("..... ..... ..... ..... .....", picture())
  end)

  it("waits in a blocking scroll, not in its async", function()
    local env = boot([[
      local d = require("microbit.display")
      d.scroll("A")
      scrolled = true
    ]])
    run(11 * 120)
    assert.is_nil(env.scrolled)
    run(2 * 120)
    assert.is_true(env.scrolled)
  end)

  it("prints text a character every delay ms", function()
    boot([[require("microbit.display").printAsync("AB", 100)]])
    -- the first step comes when the ticks reach the delay:
    -- 25 ticks of 4 ms
    run(130)
    assert.are.equal(".##.. #..#. ####. #..#. #..#.", picture())
    run(100)
    assert.are.equal("###.. #..#. ###.. #..#. ###..", picture())
  end)

  it("moves an animation in the board's 4 ms ticks", function()
    boot("")
    display.printAsync("AB", 102)
    -- the ticks come at 0, 4, 8 ms...: 102 ms is reached at the
    -- 26th, at 100 ms
    clock = 0.099
    display.update()
    local before = picture()
    clock = 0.1
    display.update()
    assert.are.equal("..... ..... ..... ..... .....", before)
    assert.are.equal(".##.. #..#. ####. #..#. #..#.", picture())
  end)

  it("shows one character at once, waiting for none", function()
    local env = boot([[
      local d = require("microbit.display")
      shown = d.print("A")
      busy = d.busy()
    ]])
    run(20)
    assert.is_true(env.shown)
    assert.is_false(env.busy)
    assert.are.equal(".##.. #..#. ####. #..#. #..#.", picture())
  end)

  it("shows an image, its data a string or a list", function()
    boot([[
      local d = require("microbit.display")
      d.show({ width = 2, height = 1, data = "\255\0" })
      d.show({ width = 1, height = 2, data = { 0, 9 } }, 4, 3)
    ]])
    run(20)
    assert.are.equal("#.... ..... ..... ..... ....#", picture())
  end)

  it("animates frames, clearing after the last", function()
    boot([[
      local d = require("microbit.display")
      local two = { width = 10, height = 1,
        data = { 9, 0, 0, 0, 0, 0, 9, 0, 0, 0 } }
      d.animateAsync(two, 100, 5)
    ]])
    run(20)
    assert.are.equal("#.... ..... ..... ..... .....", picture())
    run(100)
    assert.are.equal(".#... ..... ..... ..... .....", picture())
    run(100)
    assert.are.equal("..... ..... ..... ..... .....", picture())
  end)

  it("refuses a second animation while one runs", function()
    local env = boot([[
      local d = require("microbit.display")
      first = d.scrollAsync("AB")
      second = d.scrollAsync("CD")
      bad = d.scrollAsync("CD", 0)
    ]])
    run(20)
    assert.is_true(env.first)
    assert.is_false(env.second)
    assert.is_false(env.bad)
  end)

  it("stops an animation, clearing and telling", function()
    local env = boot([[
      local d = require("microbit.display")
      function on_event(source, value) stopped = source end
      d.scrollAsync("AB")
      require("microbit").sleep(300)
      d.stopAnimation()
    ]])
    run(400)
    assert.are.equal(7, env.stopped)
    assert.is_false(display.busy())
    assert.are.equal("..... ..... ..... ..... .....", picture())
  end)

  it("sets and gets pixels inside the display only", function()
    local env = boot([[
      local d = require("microbit.display")
      set = d.setPixelValue(1, 2, 300)
      outside = d.setPixelValue(5, 0, 9)
      value = d.getPixelValue(1, 2)
      none = d.getPixelValue(-1, 0)
    ]])
    run(20)
    assert.is_true(env.set)
    assert.is_false(env.outside)
    assert.are.equal(44, env.value)
    assert.is_nil(env.none)
  end)

  it("lights the LEDs by mode, brightness, rotation", function()
    local leds = dark()
    boot([[
      local d = require("microbit.display")
      d.setPixelValue(1, 0, 100)
    ]])
    run(20)
    display.render(leds)
    assert.are.equal(100, leds[1][2])
    display.mode = 0
    display.render(leds)
    assert.are.equal(LIT, leds[1][2])
    display.brightness = 51
    display.render(leds)
    assert.are.equal(51, leds[1][2])
    display.rotation = 2
    display.render(leds)
    assert.are.equal(0, leds[1][2])
    assert.are.equal(51, leds[5][4])
  end)

  it("is dark disabled, and asleep, on again awake", function()
    local leds = dark()
    boot([[
      local d = require("microbit.display")
      d.setPixelValue(0, 0, 255)
      d.setSleep(true)
    ]])
    run(20)
    display.render(leds)
    assert.are.equal(0, leds[1][1])
    display.setSleep(false)
    display.render(leds)
    assert.are.equal(LIT, leds[1][1])
  end)

  it("checks an image as the board does", function()
    boot([[require("microbit.display").show(nil)]])
    run(20)
    assert.are.equal("Lua error!bad argument #1 to 'show'"
      .. " (table expected, got nil)", failed[1])
    boot([[require("microbit.display").show({ width = 100,
      height = 100, data = "" })]])
    run(20)
    assert.are.equal("Lua error!bad argument #1 to 'show' (an"
      .. " image has at most 4096 pixels, width times height)",
      failed[2])
  end)
end)
