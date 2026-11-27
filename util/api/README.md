# Compy API Documentation Toolchain

Use `compy-api` to turn a package's LuaCATS definitions into a Markdown
reference, draft editor definitions and a machine-readable contract. Runtime
conformance comparison and strict contract certification are not implemented in
this draft manual toolchain.

## Usage

Requires Go 1.22+ and `lua-language-server` `3.19.2` on `PATH`. Run the
`compy-api` wrapper from any working directory; it preserves the caller's
working directory via `COMPY_API_CALLER_PWD` and sets `GOWORK=off` before
invoking `go -C`:

```sh
# Draft build (authoring validation, reference, editor stubs, and contract)
./util/api/compy-api build --package api/package.lua --mode draft

# Validate package manifest, lockfile, LuaCATS subset, and metadata comments
./util/api/compy-api validate --package api/package.lua --mode draft

# Check committed reference for drift
./util/api/compy-api build --package api/package.lua --mode draft --check-drift

# Print format version, pinned LuaLS version, and custom exporter SHA-256
./util/api/compy-api version
```

When invoking `go -C util/api run ./cmd/compy-api` directly instead of the
wrapper, pass absolute paths or export `COMPY_API_CALLER_PWD="$(pwd)"` and
`GOWORK=off`.

## Architecture

1. **Literal manifest parser (`internal/luapkg`)**: Parses `api/package.lua`
   directly from its literal Lua AST without executing Lua, and validates
   `api/dependencies.lock.json` against pinned hashes (including a required
   SHA-256 for every selected import file), `exporterSha256`, and LuaLS
   `3.19.2`.
2. **LuaLS 3.19.2 custom exporter (`exporter/export.lua`)**: Runs inside an
   isolated `lua-language-server --doc` workspace containing only the selected
   stub files. Reads LuaLS's parsed AST, LuaCATS doc nodes (including
   `---@generic` bindings), and `state.comms` directly without parsing hover
   labels or regex-parsing signatures.
3. **Metadata validator and contract normalizer (`internal/metadata`,
   `internal/contract`)**: Parses `-- api:`, `-- api.field:`, and
   `-- api.param:` JSON comments strictly, rejects unknown keys, invalid values,
   and detached metadata, separates runtime entries from named types, checks
   profile coverage, case-only collisions, conflicts, overload cases, and alias
   cycles, and emits deterministic `dist/api/<profile>/contract.json` with
   `status: "unverified"` and `runtimeConformance: "not-run"`.
4. **Renderer and editor library generator (`internal/render`)**: Renders
   deterministic, reader-focused Markdown with stable `<a id="..."></a>`
   anchors, `text`-fenced signatures, escaped GFM table cells (including union
   pipes inside inline code spans), fenced `text` blocks for long exact failure
   messages, 80-column prose wrapping, and profile availability notes.
   Generates profile-filtered `dist/api/<profile>/library/` stubs and
   `.luarc.json` settings (emitting multi-form functions with `---@overload` so
   aliases inherit every call form, preserving generics and explicit alias
   `---@type` annotations, and configuring selective `runtime.builtin` disables
   on runtime-base surfaces that declare their Lua runtime imports). Rebuilding
   into the same output directory removes stale `compy-api`-generated `.d.lua`
   stubs inside active `library/` directories after a successful build while
   preserving handwritten files; there is no automatic whole-profile cleanup, so
   removed profiles require a fresh output directory or manual removal of old
   generated profile directories. Generated Markdown includes narrow
   `markdownlint-configure-file` directives only for `MD013` (allowing wide
   code blocks, tables, and headings while keeping 80-column prose wrapping),
   `MD024` (`siblings_only`), and `MD033` (allowing `<a>` anchors only).

Schemas live under `schema/`:

- `schema/package.schema.json`
- `schema/metadata.schema.json`
- `schema/lock.schema.json`
- `schema/contract.schema.json`
- `schema/manual.schema.json`

## Pinning Custom Exporter SHA-256

`api/dependencies.lock.json` accepts an optional `tools.extractor.exporterSha256`
field (64 lowercase hex characters). When present, the CLI verifies it against
the actual SHA-256 of `exporter/export.lua` and fails closed on mismatch. Run
`./util/api/compy-api version` to print the current `exporterSha256` for
stamping once the exporter is frozen.

## Supported Declaration Subset

Start each `.d.lua` file with `---@meta`. Use the forms below for the names
your package exposes. If a file contains an unsupported statement, the
extractor reports the file, line and column.

- Namespaces (`compy = {}`, `compy.screen = {}`) and module tables
  (`local M = {} ... return M` or `return { ... }`).
- Empty-body functions and colon methods (`function Foo:bar(x) end`), with
  explicit `---@generic` bindings (and bounds), `---@param`, optional
  parameters (`?`), varargs (`...`), and ordered `---@return` positions
  (preserving `nil` positions).
- Overloaded functions via repeated annotated declarations, each carrying an
  explicit unique `-- api: {"case": "..."}`.
- Literal constants (strings, integers, numbers, booleans, negative numbers,
  and literal tables), plus platform-defined typed constants (`---@type T` with
  `nil` and `-- api: {"kind": "constant"}`).
- Direct aliases (`tty = compy.terminal`, `prj = project`), with optional
  explicit `---@type` annotations retained for callable aliases.
- Named types (`---@class` with `---@field` and indexed `[K] V` fields,
  `---@alias` with single-line or multi-line `---|` choices, and `---@enum`).
- Callbacks (function declarations or `nil`-initialized `fun(...)` fields with
  `-- api: {"kind": "callback"}`).
- Indexed collections (`members = "indexed"` or `kind = "collection"` paired
  with `table<K, V>` or `---@field [K] V`).

Executable statements, non-empty function bodies, arbitrary expressions,
case-only collisions within a scope, cyclic aliases, unknown metadata keys,
and detached metadata comments fail extraction.

## Current Scope And Limitations

- **No runtime comparison or strict certification yet**: `compy-api compare`
  and `--mode strict` are explicitly rejected. Every generated `contract.json`
  records `verification.mode = "draft"`, `verification.status = "unverified"`,
  and `verification.runtimeConformance = "not-run"`.
- **Unexpanded upstream imports**: Upstream imports are not flattened into
  contracts yet, so every import exposing `globals` or `modules` records
  `resolved: false` and an `unresolved-import` gap even when local import stub
  files are listed.
- **Unverified test registries and unknown named types**: Registry file
  presence is recorded without executing or regex-scanning Lua registries, so
  scenario/fixture coverage stays explicitly unverified. Cross-file validation
  of misspelled named type references is deferred.
- **Web demo imports**: The draft IDE import list still includes `jit` on
  the Lua 5.1 web profile. Its generated editor library can therefore suggest
  unavailable LuaJIT calls. The manual labels `jit` as LuaJIT-only; exact
  profile-specific upstream import expansion remains unimplemented.
- **Editor library configuration and board consumer setup**: Each generated
  `library/.luarc.json` sets `runtime.version`, root-only `diagnostics.globals`
  (always an array), `diagnostics.severity`, and `"workspace.library": []` so
  checking the `library/` directory directly does not double-load its own
  `.d.lua` files. `runtime.builtin` disables unimported Lua standard libraries
  only on runtime-base surfaces that declare explicit Lua runtime imports (such
  as `board.prompt`, which disables `os`, `debug`, `io`, and `package` while
  keeping prompt-only `io.write`). Individual board module surfaces (such as
  `board.compass`, `board.tpbot`, `board.tpbot2`, `board.planetx`, and
  `board.robot`) do not describe a complete Lua runtime environment; their
  generated `library/.luarc.json` is for isolated stub checks, not a standalone
  runtime configuration.

  For a micro:bit board consumer workspace, start from `board.prompt`'s
  generated `library/.luarc.json` for the matching firmware profile as the base
  configuration, then add `board.prompt`'s `library/` and the matching-profile
  module `library/` directories to `"workspace.library"`:

  ```json
  {
    "runtime.version": "Lua 5.1",
    "runtime.builtin": {
      "...": "copy from board-prompt/<profile>/library/.luarc.json"
    },
    "workspace.library": [
      "path/to/dist/api/board-prompt/<profile>/library",
      "path/to/dist/api/board-tpbot2/<profile>/library"
    ],
    "workspace.checkThirdParty": false,
    "diagnostics.disable": ["duplicate-set-field"],
    "diagnostics.globals": ["ipairs", "pairs", "print"],
    "diagnostics.severity": { "undefined-field": "Warning" }
  }
  ```

  Editor stubs cannot infer global namespace fields that `require(...)`
  installs at runtime. Use the returned module value (for example,
  `local c = require("microbit.compass"); c.heading()`), which LuaLS checks
  cleanly, rather than calling `require("microbit.compass")` and then
  `microbit.compass.heading()`, which the firmware supports at runtime but
  current editor stubs warn about.

  Because LuaLS toggles built-ins at module granularity and full upstream
  library trees remain unexpanded, sub-module omissions (such as `dofile` and
  `loadfile` on a board without a filesystem) remain partial editor support.

## Running Tests

```sh
GOWORK=off go -C util/api test -v ./...
```
