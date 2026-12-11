-- Critical dispatch seam: `setup_callback_handlers` logs
-- `Harness input marker #1` once at startup and `handlers.keypressed`
-- logs `#2`, `#3`, ... on each non-repeat `'copy'` press without
-- reserving or swallowing the key (running programs and generic
-- any-key effects still receive `'copy'`).

local K = require("tests.helpers.editor_keys")

local function capture_markers(fn)
  local seqs = { }
  local orig = Log.info
  Log.info = function(...)
    local parts = { }
    for i = 1, select("#", ...) do
      parts[i] = tostring(select(i, ...))
    end
    local msg = table.concat(parts, " ")
    local n = msg:match("^Harness input marker #(%d+)$")
    if n then
      seqs[#seqs + 1] = tonumber(n)
    end
  end
  local ok, err = pcall(fn)
  Log.info = orig
  if not ok then error(err, 0) end
  return seqs
end

describe("harness input marker key #controller", function()
  after_each(K.cleanup)

  it("logs #1 at startup and increments on non-repeat copy presses",
    function()
      K.reset({ ["main.lua"] = "x = 1\n" })

      local seqs = capture_markers(function()
        Controller.setup_callback_handlers(K.cc)
        K.keys("copy")
        -- repeats and bare releases do not log
        K.repeat_key("copy")
        K.release("copy")
        -- held modifiers still log the next number
        K.hold("lctrl")
        K.hold("lshift")
        K.keys("copy")
        K.release("lshift")
        K.release("lctrl")
        -- a fresh setup restarts the sequence at #1
        Controller.setup_callback_handlers(K.cc)
        K.keys("copy")
      end)

      assert.are.same({ 1, 2, 3, 1, 2 }, seqs)
    end)

  it("stays an unbound key with normal any-key effects in the "
    .. "console and editor", function()
    K.reset({ ["main.lua"] = "x = 1\n" })
    K.type("abc")
    K.cc.input:set_error({ "dismiss me" })
    K.screen()
    assert.is_true(K.cc.input:has_error())

    local seqs = capture_markers(function()
      Controller.setup_callback_handlers(K.cc)
      K.keys("copy")
    end)

    assert.are.same({ 1, 2 }, seqs)
    assert.are.equal("abc", K.console_draft())
    -- generic any-key effect: a seen notice is dismissed
    assert.is_false(K.cc.input:has_error())

    -- generic any-key effect: full-picture view returns to text
    K.keys("f12")
    assert.are.equal("view", K.cc.model.screen:get())
    local view_seqs = capture_markers(function() K.keys("copy") end)
    assert.are.same({ 3 }, view_seqs)
    assert.are.equal("text", K.cc.model.screen:get())
  end)

  it("is delivered normally to a running program's hooks and "
    .. "shortcuts", function()
    K.reset({
      ["main.lua"] = table.concat({
        "seen = {}",
        "compy.input.hooks.keypressed = function(k)",
        "  seen[#seen + 1] = 'hook_down:' .. k",
        "end",
        "compy.input.hooks.keyreleased = function(k)",
        "  seen[#seen + 1] = 'hook_up:' .. k",
        "end",
        "compy.input.shortcuts.keypressed['copy'] = function()",
        "  seen[#seen + 1] = 'shortcut_copy'",
        "end",
        "function love.update() end",
      }, "\n") .. "\n",
    })
    K.type("run()")
    K.keys("return")
    K.frame(100)
    assert.is_true(K.cc.run_live)

    local seqs = capture_markers(function()
      K.keys("copy")
    end)

    assert.are.equal(1, #seqs)
    assert.are.same({
      "shortcut_copy",
      "hook_down:copy",
      "hook_up:copy",
    }, K.cc:get_project_env().seen)
  end)
end)
