return {
  format = "compy-api/v1",
  name = "fixture-rich",
  title = "Fixture Rich API Reference",
  description = "Extractor and renderer verification fixture covering globals, namespaces, overloads, colon methods, constants, aliases, callbacks, collections, profiles, and module roots.",
  reference = "doc/api.md",
  lockfile = "api/dependencies.lock.json",
  registries = {
    fixtures = "tests/api/fixtures.lua",
    scenarios = "tests/api/scenarios.lua",
  },
  dependencies = {
    ["lua-5.1"] = {
      repository = "https://www.lua.org/manual/5.1/",
      revision = "5.1.5",
      surfaces = { "lua51.base" },
      referenceUrl = "https://www.lua.org/manual/5.1/manual.html",
      kind = "upstream",
    },
    ["love-11.5"] = {
      repository = "https://love2d.org/wiki/Main_Page",
      revision = "11.5",
      surfaces = { "love.graphics" },
      referenceUrl = "https://love2d.org/wiki/love.graphics",
      kind = "upstream",
    },
  },
  surfaces = {
    ["ide.project"] = {
      title = "IDE Project Environment",
      description = "Globals exposed to a running project.",
      files = {
        "api/runtime.d.lua",
      },
      imports = {
        {
          dependency = "lua-5.1",
          surface = "lua51.base",
          globals = { "print", "ipairs", "pairs" },
          files = { "api/upstream/lua51.d.lua" },
          referenceUrl = "https://www.lua.org/manual/5.1/manual.html#5.1",
          notes = "Core Lua 5.1 globals.",
        },
        {
          dependency = "love-11.5",
          surface = "love.graphics",
          modules = { "love" },
          files = { "api/upstream/love.d.lua" },
          referenceUrl = "https://love2d.org/wiki/love.graphics",
          notes = "LOVE graphics module.",
        },
      },
      exports = {
        {
          kind = "global",
          name = "_G",
        },
      },
      profiles = {
        ["default"] = {
          title = "Default Build",
          description = "Ordinary build without optional hardware features.",
          runner = "host-fixture-runner",
          setupFixture = "fixture.clean",
          features = {},
          luaVersion = "LuaJIT",
          required = true,
        },
        ["extended"] = {
          title = "Extended Build",
          description = "Build enabling optional compass feature.",
          runner = "host-fixture-runner",
          setupFixture = "fixture.extended",
          features = { "compass" },
          luaVersion = "LuaJIT",
          required = false,
        },
      },
    },
    ["lib.easy"] = {
      title = "Easy Drawing Library",
      description = "Loaded via `local easy = require(\"easy\")`.",
      files = {
        "api/easy.d.lua",
      },
      imports = {},
      exports = {
        {
          kind = "module",
          name = "easy",
          moduleFile = "api/easy.d.lua",
          preload = "easy",
        },
      },
      profiles = {
        ["default"] = {
          title = "Default Build",
          runner = "host-fixture-runner",
          setupFixture = "fixture.easy",
          features = {},
          luaVersion = "LuaJIT",
          required = true,
        },
      },
    },
  },
}
