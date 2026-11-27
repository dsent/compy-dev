package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"compy-ide/util/api/internal/contract"
	"compy-ide/util/api/internal/luals"
	"compy-ide/util/api/internal/render"
)

func fixtureRoot(t *testing.T, rel string) string {
	t.Helper()
	// cmd/compy-api -> util/api -> repos/compy-ide -> tests/api-extractor/fixtures/...
	wd, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	p := filepath.Join(wd, "..", "..", "..", "..", "tests", "api-extractor", "fixtures", rel)
	abs, err := filepath.Abs(p)
	if err != nil {
		t.Fatal(err)
	}
	return abs
}

func TestRichFixtureEndToEndStrictAndDeterministic(t *testing.T) {
	pkgPath := filepath.Join(fixtureRoot(t, "rich-package"), "api", "package.lua")

	m1, bundles1, err := extractPackage(pkgPath, "strict", "lua-language-server", "")
	if err != nil {
		t.Fatalf("strict extraction failed: %v", err)
	}
	if len(bundles1) != 2 {
		t.Fatalf("expected 2 surfaces (ide.project, lib.easy), got %d", len(bundles1))
	}

	// Locate surfaces.
	var ideBundle, easyBundle *contract.SurfaceBundle
	for _, b := range bundles1 {
		switch b.SurfaceID {
		case "ide.project":
			ideBundle = b
		case "lib.easy":
			easyBundle = b
		}
	}
	if ideBundle == nil || easyBundle == nil {
		t.Fatalf("expected both ide.project and lib.easy bundles")
	}

	// Verify strict verification passed (0 gaps, contract-valid, runtimeConformance=not-run).
	if ideBundle.Full.Verification.Status != "contract-valid" || len(ideBundle.Full.Verification.Gaps) != 0 {
		t.Fatalf("expected contract-valid with 0 gaps, got status=%s gaps=%+v", ideBundle.Full.Verification.Status, ideBundle.Full.Verification.Gaps)
	}
	if ideBundle.Full.Verification.RuntimeConformance != "not-run" {
		t.Fatalf("expected runtimeConformance=not-run, got %s", ideBundle.Full.Verification.RuntimeConformance)
	}

	// Index entries and types in full ide.project contract.
	entryByPath := make(map[string]contract.Entry)
	for _, e := range ideBundle.Full.Entries {
		entryByPath[e.Path] = e
	}
	typeByName := make(map[string]contract.TypeDef)
	for _, td := range ideBundle.Full.Types {
		typeByName[td.Name] = td
	}

	// 1. Built-in global `_VERSION` preserved (stock LuaLS exporter omitted it).
	ver, ok := entryByPath["_VERSION"]
	if !ok || ver.Kind != "constant" || ver.Literal == nil || !ver.Literal.Known || ver.Literal.Value != "Lua 5.1" {
		t.Fatalf("expected _VERSION constant 'Lua 5.1', got %+v", ver)
	}

	// 2. Constants: positive, negative, and platform-defined unresolved constant.
	if maxR, ok := entryByPath["MAX_ROWS"]; !ok || maxR.Literal == nil || !maxR.Literal.Known || maxR.Literal.Value != float64(24) {
		t.Fatalf("expected MAX_ROWS=24, got %+v", maxR)
	}
	if minO, ok := entryByPath["MIN_OFFSET"]; !ok || minO.Literal == nil || !minO.Literal.Known || minO.Literal.Value != float64(-1) {
		t.Fatalf("expected MIN_OFFSET=-1, got %+v", minO)
	}
	if codal, ok := entryByPath["CODAL_EVENT_ID"]; !ok || codal.Kind != "constant" || codal.Literal == nil || codal.Literal.Known {
		t.Fatalf("expected platform-defined CODAL_EVENT_ID with Known=false, got %+v", codal)
	}

	// 3. Direct aliases (local and upstream).
	for alias, wantTarget := range map[string]string{"prj": "project", "tty": "compy.terminal", "gfx": "love.graphics"} {
		e, ok := entryByPath[alias]
		if !ok || e.Kind != "alias" || e.AliasOf != wantTarget {
			t.Fatalf("expected alias %s -> %s, got %+v", alias, wantTarget, e)
		}
	}

	// 4. Overloads (`project` has cases `query` and `switch`).
	proj, ok := entryByPath["project"]
	if !ok || len(proj.CallForms) != 2 {
		t.Fatalf("expected project with 2 overload call forms, got %+v", proj)
	}
	if proj.CallForms[0].Case != "query" || proj.CallForms[1].Case != "switch" {
		t.Fatalf("unexpected overload cases: %s, %s", proj.CallForms[0].Case, proj.CallForms[1].Case)
	}

	// 5. Optional param + default metadata (`readFile`).
	rf, ok := entryByPath["readFile"]
	if !ok || len(rf.CallForms) != 1 || len(rf.CallForms[0].Params) != 2 {
		t.Fatalf("expected readFile with 2 params, got %+v", rf)
	}
	quiet := rf.CallForms[0].Params[1]
	if !quiet.Optional || quiet.Default == nil || quiet.Default.Value != false {
		t.Fatalf("expected optional quiet param with default=false, got %+v", quiet)
	}

	// 6. Varargs + explicit nil return position (`logValues`).
	lv, ok := entryByPath["logValues"]
	if !ok || len(lv.CallForms) != 1 {
		t.Fatalf("expected logValues, got %+v", lv)
	}
	if len(lv.CallForms[0].Params) != 2 || !lv.CallForms[0].Params[1].Vararg {
		t.Fatalf("expected vararg second param on logValues, got %+v", lv.CallForms[0].Params)
	}
	if len(lv.CallForms[0].Returns) != 2 || lv.CallForms[0].Returns[0].Position != 1 || contract.FormatType(lv.CallForms[0].Returns[0].Type) != "nil" || lv.CallForms[0].Returns[1].Position != 2 {
		t.Fatalf("expected nil at return pos 1 and string at pos 2, got %+v", lv.CallForms[0].Returns)
	}

	// 7. Indexed collection + numeric table key.
	col, ok := entryByPath["compy.color"]
	if !ok || col.Members != "indexed" || col.KeyType == nil || col.ValueType == nil {
		t.Fatalf("expected indexed collection compy.color with key/value types, got %+v", col)
	}
	col1, ok := entryByPath["compy.color[1]"]
	if !ok || col1.IndexKeyKind != "integer" || col1.Literal == nil || col1.Literal.Kind != "table" {
		t.Fatalf("expected numeric table key compy.color[1] literal table, got %+v", col1)
	}

	// 8. Unset callback (`compy.serial.line`).
	cb, ok := entryByPath["compy.serial.line"]
	if !ok || cb.Kind != "callback" || cb.Initial == nil || cb.Initial.Value != nil || len(cb.CallForms) != 1 {
		t.Fatalf("expected callback compy.serial.line with initial=nil and 1 call form, got %+v", cb)
	}

	// 9. Named types separated from runtime entries: Widget must NOT be a runtime global!
	if _, leaked := entryByPath["Widget"]; leaked {
		t.Fatalf("Widget class leaked into runtime entries")
	}
	wType, ok := typeByName["Widget"]
	if !ok || len(wType.Methods) != 1 || wType.Methods[0].Name != "setText" || !wType.Methods[0].CallForms[0].Method {
		t.Fatalf("expected Widget type with colon method setText, got %+v", wType)
	}
	smType, ok := typeByName["ScreenMode"]
	if !ok || smType.Kind != "alias" || len(smType.Choices) != 3 {
		t.Fatalf("expected ScreenMode alias with 3 choices, got %+v", smType)
	}
	pmType, ok := typeByName["PinMode"]
	if !ok || pmType.Kind != "enum" || len(pmType.EnumValues) != 2 {
		t.Fatalf("expected PinMode enum with 2 values, got %+v", pmType)
	}

	// 10. Profile filtering: `default` excludes `compy.compass` & `InputConfig.compasshint`; `extended` includes both!
	defC := ideBundle.ByProfile["default"]
	extC := ideBundle.ByProfile["extended"]
	hasEntry := func(c *contract.Contract, path string) bool {
		for _, e := range c.Entries {
			if e.Path == path {
				return true
			}
		}
		return false
	}
	hasField := func(c *contract.Contract, typeName, fieldName string) bool {
		for _, td := range c.Types {
			if td.Name == typeName {
				for _, f := range td.Fields {
					if f.Name == fieldName {
						return true
					}
				}
			}
		}
		return false
	}
	if hasEntry(defC, "compy.compass") || hasEntry(defC, "compy.compass.heading") {
		t.Fatalf("default profile must exclude extended-only compy.compass")
	}
	if hasField(defC, "InputConfig", "compasshint") {
		t.Fatalf("default profile must exclude extended-only InputConfig.compasshint")
	}
	if !hasEntry(extC, "compy.compass.heading") || !hasField(extC, "InputConfig", "compasshint") {
		t.Fatalf("extended profile must include compy.compass.heading and InputConfig.compasshint")
	}

	// 11. Module export root (`lib.easy`) distinct from globals.
	easyHasCircle := false
	for _, e := range easyBundle.Full.Entries {
		if e.Path == "easy.circle" && e.ExportRoot.Kind == "module" && e.ExportRoot.Name == "easy" {
			easyHasCircle = true
		}
	}
	if !easyHasCircle {
		t.Fatalf("expected module export entry easy.circle in lib.easy, got %+v", easyBundle.Full.Entries)
	}

	// 12. Determinism & zero host paths in contract JSON and rendered Markdown.
	md1 := render.RenderMarkdown(m1, bundles1)
	json1, _ := json.MarshalIndent(defC, "", "  ")
	if strings.Contains(string(json1), "/home/") || strings.Contains(string(json1), "/tmp/") {
		t.Fatalf("contract JSON leaked host path: %s", string(json1))
	}

	m2, bundles2, err := extractPackage(pkgPath, "strict", "lua-language-server", "")
	if err != nil {
		t.Fatalf("second run failed: %v", err)
	}
	md2 := render.RenderMarkdown(m2, bundles2)
	if md1 != md2 {
		t.Fatalf("Markdown output is not deterministic across runs")
	}
	json2, _ := json.MarshalIndent(bundles2[0].ByProfile["default"], "", "  ")
	if string(json1) != string(json2) {
		t.Fatalf("Contract JSON is not deterministic across runs")
	}

	// 13. Verify rendered Markdown contains stable anchors with blank lines,
	// escaped union pipes in tables, signatures, defaults, aliases, and availability,
	// without developer-only badges.
	for _, want := range []string{
		"<a id=\"ide-project-global-compy-screen-getmode\"></a>\n\n#### `compy.screen.getMode`",
		"```text\nfunction compy.screen.getMode() -> mode: ScreenMode\n```",
		"```text\nfunction Widget:setText(text: string) -> ok: boolean\n```",
		"```text\nfunction logValues(tag: string, ...: any) -> nil, err: string\n```",
		"```lua\nlocal mode = compy.screen.getMode()\n```",
		"```lua\n_VERSION = \"Lua 5.1\"\n```",
		`Alias of [` + "`compy.terminal`" + `](#ide-project-global-compy-terminal)`,
		`Availability: ` + "`extended`.",
		`require("easy")`,
		"`integer \\| \"auto\"`",
	} {
		if !strings.Contains(md1, want) {
			t.Errorf("rendered Markdown missing expected fragment: %q", want)
		}
	}
	for _, unwanted := range []string{"*Kind:", "*Members:", "**Parameters**", "**Returns**", "**Fields**", "**Failures**"} {
		if strings.Contains(md1, unwanted) {
			t.Errorf("rendered Markdown must not contain developer/MD036 fragment: %q", unwanted)
		}
	}

	// 13b. Run markdownlint-cli2 (if installed) from an isolated cwd on the rendered Markdown!
	if mlBin, err := exec.LookPath("markdownlint-cli2"); err == nil {
		mlDir := t.TempDir()
		mdPath := filepath.Join(mlDir, "api.md")
		if err := os.WriteFile(mdPath, []byte(md1), 0o644); err != nil {
			t.Fatal(err)
		}
		cmd := exec.Command(mlBin, "api.md")
		cmd.Dir = mlDir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("markdownlint-cli2 failed on rendered rich-package Markdown:\n%s", string(out))
		}
	}

	// 14. Generate profile-filtered editor library and verify with `lua-language-server --check`!
	libTestDir := t.TempDir()
	libDir := filepath.Join(libTestDir, "library")
	if err := render.WriteEditorLibrary(libDir, defC); err != nil {
		t.Fatalf("WriteEditorLibrary failed: %v", err)
	}
	// Write a sample Lua file testing valid calls vs an extended-only call and field (must trigger diagnostics!).
	sampleLua := `
local mode = compy.screen.getMode()
compy.screen.show(mode)
compy.screen.show("not-a-valid-mode")
local _ = compy.compass
---@type InputConfig
local cfg = { clearonsubmit = true }
cfg.compasshint = true
`
	_ = os.WriteFile(filepath.Join(libTestDir, "check_sample.lua"), []byte(sampleLua), 0o644)
	_ = os.WriteFile(filepath.Join(libTestDir, ".luarc.json"), []byte(`{
  "runtime.version": "LuaJIT",
  "workspace.library": ["./library"],
  "workspace.checkThirdParty": false,
  "diagnostics.globals": ["love", "print", "ipairs", "pairs"],
  "diagnostics.severity": {
    "undefined-field": "Warning",
    "inject-field": "Warning"
  }
}`), 0o644)

	checkRes, err := luals.RunCheck("lua-language-server", libTestDir)
	if err != nil {
		t.Fatalf("luals --check failed: %v", err)
	}
	foundBadEnum := false
	foundMissingCompass := false
	foundMissingField := false
	for uri, diags := range checkRes.Diagnostics {
		if strings.HasSuffix(uri, ".d.lua") && len(diags) > 0 {
			t.Errorf("generated editor library %s produced unexpected LuaLS diagnostics: %+v", uri, diags)
		}
		for _, d := range diags {
			if d.Code == "param-type-mismatch" && strings.Contains(d.Message, "not-a-valid-mode") {
				foundBadEnum = true
			}
			if d.Code == "undefined-field" && strings.Contains(d.Message, "compass") {
				foundMissingCompass = true
			}
			if (d.Code == "inject-field" || d.Code == "undefined-field") && strings.Contains(d.Message, "compasshint") {
				foundMissingField = true
			}
		}
	}
	if !foundBadEnum {
		t.Errorf("expected LuaLS --check to catch invalid ScreenMode enum value; got diagnostics: %+v", checkRes.Diagnostics)
	}
	if !foundMissingCompass {
		t.Errorf("expected LuaLS --check to reject extended-only compy.compass in default profile library; got diagnostics: %+v", checkRes.Diagnostics)
	}
	if !foundMissingField {
		t.Errorf("expected LuaLS --check to reject extended-only InputConfig.compasshint in default profile library; got diagnostics: %+v", checkRes.Diagnostics)
	}
}

func TestDraftVsStrictMissingRegistries(t *testing.T) {
	dir := t.TempDir()
	apiDir := filepath.Join(dir, "api")
	_ = os.MkdirAll(apiDir, 0o755)
	pkg := `return {
  format = "compy-api/v1",
  name = "draft-pkg",
  dependencies = {},
  surfaces = {
    s = {
      files = { "api/stub.d.lua" },
      imports = {},
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        p = { runner = "r", setupFixture = "f", features = {} },
      },
    },
  },
}
`
	stub := `---@meta

-- api: {"checks": ["foo.basic"]}
---Do foo.
function foo() end
`
	pkgPath := filepath.Join(apiDir, "package.lua")
	_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
	_ = os.WriteFile(filepath.Join(apiDir, "stub.d.lua"), []byte(stub), 0o644)

	// Strict mode MUST fail when registries & lockfile are missing!
	if _, _, err := extractPackage(pkgPath, "strict", "lua-language-server", ""); err == nil {
		t.Fatalf("expected strict validation to fail when registries/lockfile are missing")
	}

	// Draft mode succeeds AND explicitly marks verification.status = "unverified" with gaps!
	_, bundles, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
	if err != nil {
		t.Fatalf("draft mode failed unexpectedly: %v", err)
	}
	ver := bundles[0].Full.Verification
	if ver.Status != "unverified" {
		t.Fatalf("expected draft verification.status=unverified, got %q", ver.Status)
	}
	if ver.Registries.Fixtures != "missing" || ver.Registries.Scenarios != "missing" {
		t.Fatalf("expected missing registries reported, got %+v", ver.Registries)
	}
	if len(ver.Gaps) < 3 {
		t.Fatalf("expected lockfile + fixture registry + scenario registry gaps, got %+v", ver.Gaps)
	}
}

func TestFailClosedNegativeFixtures(t *testing.T) {
	basePkg := `return {
  format = "compy-api/v1",
  name = "neg",
  dependencies = {},
  surfaces = {
    s = {
      files = { "api/stub.d.lua" },
      imports = {},
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        p = { runner = "r", setupFixture = "f", features = {} },
      },
    },
  },
}
`
	cases := []struct {
		name    string
		pkg     string
		stub    string
		wantSub string
	}{
		{
			name:    "non-literal-package",
			pkg:     `return { format = "compy-api/v1", name = os.getenv("USER") }`,
			stub:    "---@meta\n",
			wantSub: "non-literal",
		},
		{
			name:    "missing-meta-header",
			pkg:     basePkg,
			stub:    "---Doc.\nfunction foo() end\n",
			wantSub: "---@meta",
		},
		{
			name:    "non-empty-function-body",
			pkg:     basePkg,
			stub:    "---@meta\nfunction foo() return 1 end\n",
			wantSub: "non-empty function body",
		},
		{
			name:    "unsupported-if-statement",
			pkg:     basePkg,
			stub:    "---@meta\nif true then end\n",
			wantSub: "unsupported top-level statement",
		},
		{
			name:    "unknown-metadata-key",
			pkg:     basePkg,
			stub:    "---@meta\n-- api: {\"nope\": 1}\nfunction foo() end\n",
			wantSub: "unknown metadata key",
		},
		{
			name:    "detached-metadata-blank-line",
			pkg:     basePkg,
			stub:    "---@meta\n-- api: {\"checks\": [\"a\"]}\n\nfunction foo() end\n",
			wantSub: "unattached",
		},
		{
			name:    "detached-param-metadata",
			pkg:     basePkg,
			stub:    "---@meta\n-- api.param: {\"default\": 1}\n---Doc.\n---@param x integer\nfunction foo(x) end\n",
			wantSub: "unattached",
		},
		{
			name:    "case-only-collision",
			pkg:     basePkg,
			stub:    "---@meta\nKey = {}\nkey = {}\n",
			wantSub: "case-only name collision",
		},
		{
			name:    "cyclic-alias",
			pkg:     basePkg,
			stub:    "---@meta\na = b\nb = a\n",
			wantSub: "cyclic alias",
		},
		{
			name:    "overload-missing-case",
			pkg:     basePkg,
			stub:    "---@meta\nfunction foo() end\nfunction foo(x) end\n",
			wantSub: `explicit '-- api: {"case": "..."}'`,
		},
		{
			name:    "unknown-profile",
			pkg:     basePkg,
			stub:    "---@meta\n-- api: {\"profiles\": [\"ghost\"]}\nfunction foo() end\n",
			wantSub: "unknown profile",
		},
		{
			name:    "duplicate-non-function",
			pkg:     basePkg,
			stub:    "---@meta\ncompy = {}\ncompy = {}\n",
			wantSub: "conflicting duplicate declaration",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			dir := t.TempDir()
			apiDir := filepath.Join(dir, "api")
			_ = os.MkdirAll(apiDir, 0o755)
			pkgPath := filepath.Join(apiDir, "package.lua")
			_ = os.WriteFile(pkgPath, []byte(tc.pkg), 0o644)
			_ = os.WriteFile(filepath.Join(apiDir, "stub.d.lua"), []byte(tc.stub), 0o644)

			_, _, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
			if err == nil {
				t.Fatalf("expected failure containing %q, got nil", tc.wantSub)
			}
			if !strings.Contains(err.Error(), tc.wantSub) {
				t.Fatalf("expected error containing %q, got: %v", tc.wantSub, err)
			}
		})
	}
}

func TestStrictRejectsUnexpandedLinkOnlyImports(t *testing.T) {
	dir := t.TempDir()
	apiDir := filepath.Join(dir, "api")
	testApiDir := filepath.Join(dir, "tests", "api")
	_ = os.MkdirAll(apiDir, 0o755)
	_ = os.MkdirAll(testApiDir, 0o755)

	pkg := `return {
  format = "compy-api/v1",
  name = "unexpanded-import-test",
  dependencies = {
    ["love-11.5"] = {
      repository = "https://github.com/love2d/love",
      revision = "11.5",
      surfaces = { "love.graphics" },
      kind = "upstream",
    },
  },
  surfaces = {
    s = {
      files = { "api/stub.d.lua" },
      imports = {
        {
          dependency = "love-11.5",
          surface = "love.graphics",
          modules = { "love" },
          files = {},
        },
      },
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        p = { runner = "r", setupFixture = "f.clean", features = {} },
      },
    },
  },
}
`
	lock := `{
  "format": "compy-api-lock/v1",
  "tools": {
    "luals": { "version": "3.19.2" },
    "extractor": { "format": "compy-api/v1" }
  },
  "dependencies": {
    "love-11.5": {
      "repository": "https://github.com/love2d/love",
      "revision": "11.5",
      "files": {}
    }
  }
}`
	stub := `---@meta

---Shorthand for love.graphics.
gfx = love.graphics
`
	pkgPath := filepath.Join(apiDir, "package.lua")
	_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
	_ = os.WriteFile(filepath.Join(apiDir, "dependencies.lock.json"), []byte(lock), 0o644)
	_ = os.WriteFile(filepath.Join(apiDir, "stub.d.lua"), []byte(stub), 0o644)
	_ = os.WriteFile(filepath.Join(testApiDir, "fixtures.lua"), []byte(`return { ["f.clean"] = function() end }`), 0o644)
	_ = os.WriteFile(filepath.Join(testApiDir, "scenarios.lua"), []byte(`return {}`), 0o644)

	// Strict mode MUST fail when upstream imports are link-only (files={}).
	_, _, err := extractPackage(pkgPath, "strict", "lua-language-server", "")
	if err == nil || !strings.Contains(err.Error(), "unresolved-import") {
		t.Fatalf("expected strict validation to fail with unresolved-import, got: %v", err)
	}

	// Draft mode succeeds and records explicit unresolved-import gaps and Resolved=false.
	_, bundles, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
	if err != nil {
		t.Fatalf("draft mode failed unexpectedly: %v", err)
	}
	if len(bundles[0].Full.Imports) != 1 || bundles[0].Full.Imports[0].Resolved {
		t.Fatalf("expected import Resolved=false, got %+v", bundles[0].Full.Imports)
	}
	foundGap := false
	for _, g := range bundles[0].Full.Verification.Gaps {
		if g.Kind == "unresolved-import" {
			foundGap = true
		}
	}
	if !foundGap || bundles[0].Full.Verification.Status != "unverified" {
		t.Fatalf("expected unverified status with unresolved-import gap, got %+v", bundles[0].Full.Verification)
	}
}

func TestWrapperRelativePackageFromCallerCWD(t *testing.T) {
	wd, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	wrapper, err := filepath.Abs(filepath.Join(wd, "..", "..", "compy-api"))
	if err != nil {
		t.Fatal(err)
	}
	richDir := fixtureRoot(t, "rich-package")
	fixturesDir := filepath.Dir(richDir)

	// Strip COMPY_API_CALLER_PWD from env to prove the wrapper itself sets it from caller cwd.
	var cleanEnv []string
	for _, kv := range os.Environ() {
		if !strings.HasPrefix(kv, "COMPY_API_CALLER_PWD=") {
			cleanEnv = append(cleanEnv, kv)
		}
	}

	for _, tc := range []struct {
		name   string
		dir    string
		relPkg string
	}{
		{"from-repo-root", richDir, "api/package.lua"},
		{"from-parent-dir", fixturesDir, "rich-package/api/package.lua"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cmd := exec.Command(wrapper, "validate", "--package", tc.relPkg, "--mode", "strict")
			cmd.Dir = tc.dir
			cmd.Env = cleanEnv
			out, err := cmd.CombinedOutput()
			if err != nil {
				t.Fatalf("wrapper failed from %s with --package %s: %v\n%s", tc.dir, tc.relPkg, err, string(out))
			}
			if !strings.Contains(string(out), "Package: fixture-rich") {
				t.Fatalf("unexpected wrapper output:\n%s", string(out))
			}
		})
	}
}
