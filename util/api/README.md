# Compy API Documentation Toolchain

Use `compy-api` to turn a package's LuaCATS definitions into a Markdown
reference, editor definitions and a machine-readable contract. The `compare`
command checks that contract against a saved set of runtime observations.

## Usage

Requires Go 1.22+ and `lua-language-server` `3.19.2` on `PATH`. Run the
`compy-api` wrapper from any working directory; it preserves the caller's
working directory via `COMPY_API_CALLER_PWD` and sets `GOWORK=off` before
invoking `go -C`:

```sh
# Draft build (reports missing registries and unexpanded imports as unverified)
./util/api/compy-api build --package api/package.lua --mode draft

# Strict contract validation (fails on missing registries, checks, lockfile,
# or unexpanded link-only upstream imports)
./util/api/compy-api validate --package api/package.lua --mode strict

# Check committed reference for drift
./util/api/compy-api build --package api/package.lua --mode draft --check-drift

# Compare a saved observation with the expected contract
./util/api/compy-api compare \
  --contract dist/api/<profile>/contract.json \
  --observed dist/api/<profile>/observed.json \
  --out dist/api/<profile>/results.json

# Print format version, pinned LuaLS version, and custom exporter SHA-256
./util/api/compy-api version
```

When invoking `go -C util/api run ./cmd/compy-api` directly instead of the
wrapper, pass absolute paths or export `COMPY_API_CALLER_PWD="$(pwd)"` and
`GOWORK=off`.

## Architecture

1. **Literal manifest parser (`internal/luapkg`)**: Parses `api/package.lua`
   directly from its literal Lua AST without executing Lua, and validates
   `api/dependencies.lock.json` against pinned hashes, `exporterSha256`, and
   LuaLS `3.19.2`.
2. **LuaLS 3.19.2 custom exporter (`exporter/export.lua`)**: Runs inside an
   isolated `lua-language-server --doc` workspace containing only the selected
   stub files. Reads LuaLS's parsed AST, LuaCATS doc nodes, and `state.comms`
   directly without parsing hover labels or regex-parsing signatures.
3. **Metadata validator and contract normalizer (`internal/metadata`,
   `internal/contract`)**: Parses `-- api:`, `-- api.field:`, and
   `-- api.param:` JSON comments strictly, rejects unknown keys, invalid values,
   and detached metadata, separates runtime entries from named types, checks
   profile coverage, case-only collisions, conflicts, overload cases, and alias
   cycles, and emits deterministic `dist/api/<profile>/contract.json`.
4. **Renderer and editor library generator (`internal/render`)**: Renders
   deterministic, reader-focused Markdown with stable `<a id="..."></a>`
   anchors, `text`-fenced signatures, escaped GFM table cells (including union
   pipes inside inline code spans), fenced `text` blocks for long exact failure
   messages, 80-column prose wrapping, and profile availability notes.
   Generates profile-filtered `dist/api/<profile>/library/` stubs and
   `.luarc.json` settings. Generated Markdown includes narrow
   `markdownlint-configure-file` directives only for `MD013` (allowing wide
   code blocks, tables, and headings while keeping 80-column prose wrapping),
   `MD024` (`siblings_only`), and `MD033` (allowing `<a>` anchors only).
5. **Runtime comparator (`internal/compare`)**: Compares a generated contract
   against runtime probe observations and produces `results.json`.

Schemas live under `schema/`:

- `schema/package.schema.json`
- `schema/metadata.schema.json`
- `schema/lock.schema.json`
- `schema/contract.schema.json`
- `schema/results.schema.json`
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
  explicit `---@param`, optional parameters (`?`), varargs (`...`), and
  ordered `---@return` positions (preserving `nil` positions).
- Overloaded functions via repeated annotated declarations, each carrying an
  explicit unique `-- api: {"case": "..."}`.
- Literal constants (strings, integers, numbers, booleans, negative numbers,
  and literal tables), plus platform-defined typed constants (`---@type T` with
  `nil` and `-- api: {"kind": "constant"}`).
- Direct aliases (`tty = compy.terminal`, `prj = project`).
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

- **Link-only upstream imports (`files = {}`)**: Draft references can link
  upstream documentation without bundling full upstream LuaCATS definitions,
  and the contract records `resolved: false` plus `unresolved-import` gaps.
  Strict validation fails on unexpanded imports, and `compare` refuses to
  report `status: "passed"` when any import is unexpanded, the contract is
  unverified, or any required entry/type scenario did not pass.
- **Exact upstream flattening and runtime runners**: Importing full pinned
  upstream definition trees (Lua 5.1, LuaJIT, LOVE) and executing live runtime
  probes on a Compy or micro:bit board are separate future work.

## Running Tests

```sh
GOWORK=off go -C util/api test -v ./...
```
