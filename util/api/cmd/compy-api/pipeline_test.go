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
	// cmd/compy-api -> util/api -> repo root -> tests/api-extractor/fixtures/...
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

// writeConsumerLuarc creates a consumer workspace `.luarc.json` that inherits
// the generated profile settings from libDir/.luarc.json and points
// workspace.library at libRelPath (without self-duplicating library/).
func writeConsumerLuarc(t *testing.T, libDir, consumerDir, libRelPath string, extraSeverity map[string]string) {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join(libDir, ".luarc.json"))
	if err != nil {
		t.Fatalf("read generated .luarc.json: %v", err)
	}
	var cfg map[string]any
	if err := json.Unmarshal(raw, &cfg); err != nil {
		t.Fatalf("decode generated .luarc.json: %v", err)
	}
	cfg["workspace.library"] = []string{libRelPath}
	if len(extraSeverity) > 0 {
		sev, _ := cfg["diagnostics.severity"].(map[string]any)
		if sev == nil {
			sev = map[string]any{}
		}
		for k, v := range extraSeverity {
			sev[k] = v
		}
		cfg["diagnostics.severity"] = sev
	}
	out, err := json.MarshalIndent(cfg, "", "  ")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(consumerDir, ".luarc.json"), append(out, '\n'), 0o644); err != nil {
		t.Fatal(err)
	}
}

// assertDirectLibraryCheckClean runs lua-language-server --check directly on a
// generated library/ directory and verifies zero duplicate-doc-* or unexpected
// stub diagnostics.
func assertDirectLibraryCheckClean(t *testing.T, libDir string) {
	t.Helper()
	res, err := luals.RunCheck("lua-language-server", libDir)
	if err != nil {
		t.Fatalf("direct luals --check on %s failed: %v", libDir, err)
	}
	for uri, diags := range res.Diagnostics {
		if len(diags) > 0 {
			t.Errorf("direct check of generated library %s reported unexpected diagnostics on %s: %+v", libDir, uri, diags)
		}
	}
}

func TestRichFixtureEndToEndDraftAndDeterministic(t *testing.T) {
	pkgPath := filepath.Join(fixtureRoot(t, "rich-package"), "api", "package.lua")

	m1, bundles1, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
	if err != nil {
		t.Fatalf("draft extraction failed: %v", err)
	}
	if len(bundles1) != 2 {
		t.Fatalf("expected 2 surfaces (ide.project, lib.easy), got %d", len(bundles1))
	}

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

	// Verification is ALWAYS honest draft/unverified/not-run, with unresolved-import and unverified-registry gaps.
	if ideBundle.Full.Verification.Mode != "draft" || ideBundle.Full.Verification.Status != "unverified" {
		t.Fatalf("expected draft/unverified, got mode=%s status=%s", ideBundle.Full.Verification.Mode, ideBundle.Full.Verification.Status)
	}
	if ideBundle.Full.Verification.RuntimeConformance != "not-run" {
		t.Fatalf("expected runtimeConformance=not-run, got %s", ideBundle.Full.Verification.RuntimeConformance)
	}
	for _, imp := range ideBundle.Full.Imports {
		if imp.Resolved {
			t.Fatalf("import %s/%s must remain Resolved=false until upstream flattening is implemented", imp.Dependency, imp.Surface)
		}
	}
	hasUnresolvedImp := false
	hasUnverifiedReg := false
	for _, g := range ideBundle.Full.Verification.Gaps {
		if g.Kind == "unresolved-import" {
			hasUnresolvedImp = true
		}
		if g.Kind == "unverified-registry" {
			hasUnverifiedReg = true
		}
	}
	if !hasUnresolvedImp || !hasUnverifiedReg {
		t.Fatalf("expected unresolved-import and unverified-registry gaps, got %+v", ideBundle.Full.Verification.Gaps)
	}

	entryByPath := make(map[string]contract.Entry)
	for _, e := range ideBundle.Full.Entries {
		entryByPath[e.Path] = e
	}
	typeByName := make(map[string]contract.TypeDef)
	for _, td := range ideBundle.Full.Types {
		typeByName[td.Name] = td
	}

	// 1. Built-in global `_VERSION` preserved.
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

	// 3. Direct aliases (local, upstream, and callable alias with explicit @type).
	for alias, wantTarget := range map[string]string{
		"prj":      "project",
		"tty":      "compy.terminal",
		"gfx":      "love.graphics",
		"drawLine": "love.graphics.line",
	} {
		e, ok := entryByPath[alias]
		if !ok || e.Kind != "alias" || e.AliasOf != wantTarget {
			t.Fatalf("expected alias %s -> %s, got %+v", alias, wantTarget, e)
		}
	}
	dl := entryByPath["drawLine"]
	if dl.Type == nil || dl.Type.Kind != "union" || len(dl.Type.Types) != 2 {
		t.Fatalf("expected callable alias drawLine to retain explicit union function type, got %+v", dl.Type)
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

	// 7. Generics preserved on functions (including bounds!) and classes.
	cv, ok := entryByPath["cloneValue"]
	if !ok || len(cv.CallForms) != 1 || len(cv.CallForms[0].Generics) != 1 || cv.CallForms[0].Generics[0].Name != "T" {
		t.Fatalf("expected cloneValue generic T, got %+v", cv.CallForms)
	}
	mt, ok := entryByPath["mapTable"]
	if !ok || len(mt.CallForms) != 1 || len(mt.CallForms[0].Generics) != 3 {
		t.Fatalf("expected mapTable generics K, V, R, got %+v", mt.CallForms)
	}
	ft, ok := entryByPath["freezeTable"]
	if !ok || len(ft.CallForms) != 1 || len(ft.CallForms[0].Generics) != 1 || ft.CallForms[0].Generics[0].Extends == nil || contract.FormatType(*ft.CallForms[0].Generics[0].Extends) != "table" {
		t.Fatalf("expected freezeTable bounded generic T: table, got %+v", ft.CallForms)
	}
	boxType, ok := typeByName["Box"]
	if !ok || len(boxType.Generics) != 1 || boxType.Generics[0].Name != "T" {
		t.Fatalf("expected Box<T> class generic, got %+v", boxType)
	}

	// 8. Optional callback return aliases render single `?` (never `??`).
	ehType, ok := typeByName["EventHandler"]
	if !ok || ehType.Target == nil || contract.FormatType(*ehType.Target) != "fun(...: any): boolean?" {
		t.Fatalf("expected EventHandler 'fun(...: any): boolean?', got %+v", ehType.Target)
	}
	lfType, ok := typeByName["LineFilter"]
	if !ok || lfType.Target == nil || contract.FormatType(*lfType.Target) != "fun(line: string): boolean, string?, integer?" {
		t.Fatalf("expected LineFilter single optional markers, got %q", contract.FormatType(*lfType.Target))
	}

	// 9. Indexed collection + numeric table key + unset callback + named types separation.
	col, ok := entryByPath["compy.color"]
	if !ok || col.Members != "indexed" || col.KeyType == nil || col.ValueType == nil {
		t.Fatalf("expected indexed collection compy.color, got %+v", col)
	}
	col1, ok := entryByPath["compy.color[1]"]
	if !ok || col1.IndexKeyKind != "integer" || col1.Literal == nil || col1.Literal.Kind != "table" {
		t.Fatalf("expected numeric table key compy.color[1], got %+v", col1)
	}
	cb, ok := entryByPath["compy.serial.line"]
	if !ok || cb.Kind != "callback" || cb.Initial == nil || cb.Initial.Value != nil || len(cb.CallForms) != 1 {
		t.Fatalf("expected callback compy.serial.line, got %+v", cb)
	}
	if _, leaked := entryByPath["Widget"]; leaked {
		t.Fatalf("Widget class leaked into runtime entries")
	}

	// 10. Profile filtering (`default` vs `extended`).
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
	if hasEntry(defC, "compy.compass") || hasEntry(defC, "compy.compass.heading") || hasField(defC, "InputConfig", "compasshint") {
		t.Fatalf("default profile must exclude extended-only declarations")
	}
	if !hasEntry(extC, "compy.compass.heading") || !hasField(extC, "InputConfig", "compasshint") {
		t.Fatalf("extended profile must include extended-only declarations")
	}

	// 11. Determinism & zero host paths & zero `??` in Markdown.
	md1 := render.RenderMarkdown(m1, bundles1)
	json1, _ := json.MarshalIndent(defC, "", "  ")
	if strings.Contains(string(json1), "/home/") || strings.Contains(string(json1), "/tmp/") {
		t.Fatalf("contract JSON leaked host path: %s", string(json1))
	}
	if strings.Contains(md1, "??") {
		t.Fatalf("rendered Markdown contains duplicate optional marker '??'")
	}

	m2, bundles2, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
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

	// 12. Verify rendered Markdown fragments.
	for _, want := range []string{
		"<a id=\"ide-project-global-compy-screen-getmode\"></a>\n\n#### `compy.screen.getMode`",
		"```text\nfunction compy.screen.getMode() -> mode: ScreenMode\n```",
		"```text\nfunction Widget:setText(text: string) -> ok: boolean\n```",
		"```text\nfunction logValues(tag: string, ...: any) -> nil, err: string\n```",
		"```text\nfunction cloneValue<T>(obj: T) -> copy: T\n```",
		"```text\nfunction mapTable<K, V, R>(t: table<K, V>, f: fun(v: V): R) -> mapped: table<K, R>\n```",
		"```text\nfunction freezeTable<T: table>(t: T) -> frozen: T\n```",
		"```text\ndrawLine: fun(ax: number, ay: number, bx: number, by: number, ...: number) | fun(points: number[])\n```",
		"```lua\nlocal mode = compy.screen.getMode()\n```",
		"```lua\n_VERSION = \"Lua 5.1\"\n```",
		"---@alias EventHandler fun(...: any): boolean?",
		"---@alias LineFilter fun(line: string): boolean, string?, integer?",
		`Alias of [` + "`compy.terminal`" + `](#ide-project-global-compy-terminal)`,
		`Availability: ` + "`extended`.",
		`require("easy")`,
		"`integer \\| \"auto\"`",
	} {
		if !strings.Contains(md1, want) {
			t.Errorf("rendered Markdown missing expected fragment: %q", want)
		}
	}

	// 13. Run markdownlint-cli2 on rendered rich-package Markdown.
	if mlBin, err := exec.LookPath("markdownlint-cli2"); err == nil {
		mlDir := t.TempDir()
		if err := os.WriteFile(filepath.Join(mlDir, "api.md"), []byte(md1), 0o644); err != nil {
			t.Fatal(err)
		}
		cmd := exec.Command(mlBin, "api.md")
		cmd.Dir = mlDir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("markdownlint-cli2 failed on rendered rich-package Markdown:\n%s", string(out))
		}
	}

	// 14. Generate profile-filtered editor library, verify DIRECT check of library/
	// has zero duplicate-doc-* diagnostics, and verify EXTERNAL consumer workspace!
	libTestDir := t.TempDir()
	libDir := filepath.Join(libTestDir, "library")
	if err := render.WriteEditorLibrary(libDir, defC); err != nil {
		t.Fatalf("WriteEditorLibrary failed: %v", err)
	}
	assertDirectLibraryCheckClean(t, libDir)

	stubData, _ := os.ReadFile(filepath.Join(libDir, "ide-project.d.lua"))
	if strings.Contains(string(stubData), "??") {
		t.Fatalf("generated editor stub contains duplicate optional marker '??'")
	}
	for _, wantStub := range []string{
		"---@generic T\n",
		"---@generic K, V, R\n",
		"---@generic T: table\n",
		"---@class (exact) Box<T>\n",
		"---@type fun(ax: number, ay: number, bx: number, by: number, ...: number) | fun(points: number[])\ndrawLine = love.graphics.line",
	} {
		if !strings.Contains(string(stubData), wantStub) {
			t.Errorf("generated editor stub missing %q", wantStub)
		}
	}

	consumerDir := t.TempDir()
	sampleLua := `
local mode = compy.screen.getMode()
compy.screen.show(mode)
compy.screen.show("not-a-valid-mode")
local _ = compy.compass
---@type InputConfig
local cfg = { clearonsubmit = true }
cfg.compasshint = true
drawLine(0, 0, 10, 10)
drawLine({ 0, 0, 10, 10 })
drawLine("wrong")
local cloned = cloneValue({ a = 1 })
local _ = cloned.a
`
	_ = os.WriteFile(filepath.Join(consumerDir, "check_sample.lua"), []byte(sampleLua), 0o644)
	writeConsumerLuarc(t, libDir, consumerDir, libDir, map[string]string{
		"inject-field":       "Warning",
		"undefined-doc-name": "Warning",
	})

	checkRes, err := luals.RunCheck("lua-language-server", consumerDir)
	if err != nil {
		t.Fatalf("luals --check failed: %v", err)
	}
	foundBadEnum := false
	foundMissingCompass := false
	foundMissingField := false
	foundBadDrawLine := false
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
			if d.Code == "param-type-mismatch" && strings.Contains(d.Message, "number[]") {
				foundBadDrawLine = true
			}
		}
	}
	if !foundBadEnum || !foundMissingCompass || !foundMissingField || !foundBadDrawLine {
		t.Errorf("missing expected LuaLS diagnostics: badEnum=%v missingCompass=%v missingField=%v badDrawLine=%v; got: %+v",
			foundBadEnum, foundMissingCompass, foundMissingField, foundBadDrawLine, checkRes.Diagnostics)
	}
}

func TestStrictAndCompareExplicitlyRejected(t *testing.T) {
	wd, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	wrapper, err := filepath.Abs(filepath.Join(wd, "..", "..", "compy-api"))
	if err != nil {
		t.Fatal(err)
	}
	richDir := fixtureRoot(t, "rich-package")

	// Direct internal call with Mode="strict" must fail cleanly.
	if _, _, err := extractPackage(filepath.Join(richDir, "api", "package.lua"), "strict", "lua-language-server", ""); err == nil || !strings.Contains(err.Error(), "strict contract certification is not implemented") {
		t.Fatalf("expected strict rejection from extractPackage, got: %v", err)
	}

	// CLI subcommands: validate --mode strict, build --mode strict, compare.
	for _, tc := range []struct {
		name    string
		args    []string
		wantSub string
	}{
		{"validate-strict", []string{"validate", "--package", "api/package.lua", "--mode", "strict"}, "strict contract certification is not implemented"},
		{"build-strict", []string{"build", "--package", "api/package.lua", "--mode", "strict"}, "strict contract certification is not implemented"},
		{"compare", []string{"compare", "--contract", "c.json", "--observed", "o.json"}, "compare is not implemented"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cmd := exec.Command(wrapper, tc.args...)
			cmd.Dir = richDir
			out, err := cmd.CombinedOutput()
			if err == nil {
				t.Fatalf("expected non-zero exit for %s, got success:\n%s", tc.name, string(out))
			}
			if !strings.Contains(string(out), tc.wantSub) {
				t.Fatalf("expected output containing %q, got:\n%s", tc.wantSub, string(out))
			}
		})
	}
}

func TestLuaLSRegressionsSelfContained(t *testing.T) {
	// 1. Callable alias regression (Shapes `line`): reject `line("wrong")`, accept both valid forms.
	t.Run("callable-alias-line", func(t *testing.T) {
		dir := t.TempDir()
		apiDir := filepath.Join(dir, "api")
		_ = os.MkdirAll(apiDir, 0o755)
		pkg := `return {
  format = "compy-api/v1",
  name = "shapes-regression",
  dependencies = {
    ["compy-ide"] = {
      repository = "https://github.com/dsent/compy-ide",
      revision = "HEAD",
      surfaces = { "ide.project" },
      kind = "package",
    },
  },
  surfaces = {
    ["shapesticker.shapes"] = {
      files = { "api/shapes.d.lua" },
      imports = {
        {
          dependency = "compy-ide",
          surface = "ide.project",
          globals = { "gfx" },
          files = {},
        },
      },
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        ["default"] = { runner = "r", setupFixture = "f", features = {}, luaVersion = "LuaJIT" },
      },
    },
  },
}
`
		stub := `---@meta

-- api: {"checks": ["shapes.line"]}
---Draw connected line segments.
---@type fun(ax: number, ay: number, bx: number, by: number, ...: number) | fun(points: number[])
line = gfx.line
`
		pkgPath := filepath.Join(apiDir, "package.lua")
		_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
		_ = os.WriteFile(filepath.Join(apiDir, "shapes.d.lua"), []byte(stub), 0o644)

		m, bundles, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
		if err != nil {
			t.Fatalf("extract shapes regression failed: %v", err)
		}
		md := render.RenderMarkdown(m, bundles)
		if !strings.Contains(md, "line: fun(ax: number, ay: number, bx: number, by: number, ...: number) | fun(points: number[])") {
			t.Fatalf("manual missing callable alias signature for line:\n%s", md)
		}
		libDir := filepath.Join(t.TempDir(), "library")
		c := bundles[0].ByProfile["default"]
		if err := render.WriteEditorLibrary(libDir, c); err != nil {
			t.Fatalf("WriteEditorLibrary failed: %v", err)
		}
		assertDirectLibraryCheckClean(t, libDir)

		wsDir := t.TempDir()
		writeConsumerLuarc(t, libDir, wsDir, libDir, nil)
		_ = os.WriteFile(filepath.Join(wsDir, "check.lua"), []byte("line(1, 2, 3, 4)\nline({ 1, 2, 3, 4 })\nline(\"wrong\")\n"), 0o644)

		res, err := luals.RunCheck("lua-language-server", wsDir)
		if err != nil {
			t.Fatalf("luals --check failed: %v", err)
		}
		foundWrongLine := false
		for uri, diags := range res.Diagnostics {
			if strings.HasSuffix(uri, ".d.lua") && len(diags) > 0 {
				t.Errorf("shapes stub %s had diagnostics: %+v", uri, diags)
			}
			for _, d := range diags {
				if d.Code == "param-type-mismatch" && d.Range.Start.Line == 2 {
					foundWrongLine = true
				} else if strings.HasSuffix(uri, "check.lua") {
					t.Errorf("unexpected diagnostic on valid line call: %+v", d)
				}
			}
		}
		if !foundWrongLine {
			t.Fatalf("expected LuaLS to reject line(\"wrong\") on line 3; got: %+v", res.Diagnostics)
		}
	})

	// 2. Generics + single optional marker regression (IDE helpers + callbacks).
	t.Run("generics-and-single-optional", func(t *testing.T) {
		dir := t.TempDir()
		apiDir := filepath.Join(dir, "api")
		_ = os.MkdirAll(apiDir, 0o755)
		pkg := `return {
  format = "compy-api/v1",
  name = "helpers-regression",
  dependencies = {
    ["lua-5.1"] = {
      repository = "https://www.lua.org/manual/5.1/",
      revision = "5.1.5",
      surfaces = { "lua51.base", "lua51.table" },
      kind = "upstream",
    },
  },
  surfaces = {
    ["ide.project"] = {
      files = { "api/helpers.d.lua" },
      imports = {
        { dependency = "lua-5.1", surface = "lua51.base", globals = { "pairs", "ipairs" }, files = {} },
        { dependency = "lua-5.1", surface = "lua51.table", modules = { "table" }, files = {} },
      },
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        ["default"] = { runner = "r", setupFixture = "f", features = {}, luaVersion = "LuaJIT" },
      },
    },
  },
}
`
		stub := `---@meta

---Event handler.
---@alias EventHandler fun(...: any): boolean?

---Single-line filter.
---@alias LineFilter fun(line: string): boolean, string?, integer?

---Deep-copy a value.
---@generic T
---@param obj T Source value.
---@return T copy Cloned value.
function table.clone(obj) end

---Map table values.
---@generic K, V, R
---@param t table<K, V> Source table.
---@param f fun(v: V): R Transform.
---@return table<K, R> mapped Mapped table.
function table.map(t, f) end

---Filter array elements.
---@generic V
---@param t V[] Source array.
---@param pred fun(v: V): boolean Predicate.
---@return V[] filtered Filtered array.
function table.filterArray(t, pred) end
`
		pkgPath := filepath.Join(apiDir, "package.lua")
		_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
		_ = os.WriteFile(filepath.Join(apiDir, "helpers.d.lua"), []byte(stub), 0o644)

		m, bundles, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
		if err != nil {
			t.Fatalf("extract helpers regression failed: %v", err)
		}
		md := render.RenderMarkdown(m, bundles)
		if strings.Contains(md, "??") {
			t.Fatalf("rendered Markdown contains duplicate optional marker '??':\n%s", md)
		}
		libDir := filepath.Join(t.TempDir(), "library")
		if err := render.WriteEditorLibrary(libDir, bundles[0].ByProfile["default"]); err != nil {
			t.Fatalf("WriteEditorLibrary failed: %v", err)
		}
		assertDirectLibraryCheckClean(t, libDir)

		stubOut, _ := os.ReadFile(filepath.Join(libDir, "ide-project.d.lua"))
		if strings.Contains(string(stubOut), "??") {
			t.Fatalf("generated stub contains duplicate optional marker '??':\n%s", string(stubOut))
		}
		wsDir := t.TempDir()
		writeConsumerLuarc(t, libDir, wsDir, libDir, map[string]string{"undefined-doc-name": "Warning"})
		_ = os.WriteFile(filepath.Join(wsDir, "check.lua"), []byte("local c = table.clone({ x = 1 })\nlocal _ = c.x\n"), 0o644)

		res, err := luals.RunCheck("lua-language-server", wsDir)
		if err != nil {
			t.Fatalf("luals --check failed: %v", err)
		}
		for uri, diags := range res.Diagnostics {
			for _, d := range diags {
				if d.Code == "undefined-doc-name" {
					t.Errorf("undefined generic/doc name in %s: %+v", uri, d)
				}
			}
		}
	})

	// 3. Firmware board.prompt selective builtins regression: accept io.write, reject os.remove & io.open.
	t.Run("board-prompt-selective-builtins", func(t *testing.T) {
		dir := t.TempDir()
		apiDir := filepath.Join(dir, "api")
		_ = os.MkdirAll(apiDir, 0o755)
		pkg := `return {
  format = "compy-api/v1",
  name = "board-regression",
  dependencies = {
    ["lua-5.1"] = {
      repository = "https://www.lua.org/manual/5.1/",
      revision = "5.1.5",
      surfaces = { "lua51.base", "lua51.table", "lua51.string", "lua51.math" },
      kind = "upstream",
    },
  },
  surfaces = {
    ["board.prompt"] = {
      files = { "api/globals.d.lua" },
      imports = {
        { dependency = "lua-5.1", surface = "lua51.base", globals = { "print", "pairs", "ipairs" }, files = {} },
        { dependency = "lua-5.1", surface = "lua51.table", modules = { "table" }, files = {} },
        { dependency = "lua-5.1", surface = "lua51.string", modules = { "string" }, files = {} },
        { dependency = "lua-5.1", surface = "lua51.math", modules = { "math" }, files = {} },
      },
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        ["microbit-v2-default"] = { runner = "board", setupFixture = "f", features = {}, luaVersion = "Lua 5.1" },
      },
    },
  },
}
`
		stub := `---@meta

-- api: {"kind": "namespace"}
---Minimal I/O namespace exposing only io.write.
io = {}

-- api: {"checks": ["board.prompt.io-write"]}
---Write string to active REPL output.
---@param s string Text to write.
function io.write(s) end
`
		pkgPath := filepath.Join(apiDir, "package.lua")
		_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
		_ = os.WriteFile(filepath.Join(apiDir, "globals.d.lua"), []byte(stub), 0o644)

		_, bundles, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
		if err != nil {
			t.Fatalf("extract board regression failed: %v", err)
		}
		libDir := filepath.Join(t.TempDir(), "library")
		if err := render.WriteEditorLibrary(libDir, bundles[0].ByProfile["microbit-v2-default"]); err != nil {
			t.Fatalf("WriteEditorLibrary failed: %v", err)
		}
		assertDirectLibraryCheckClean(t, libDir)

		wsDir := t.TempDir()
		writeConsumerLuarc(t, libDir, wsDir, libDir, nil)
		_ = os.WriteFile(filepath.Join(wsDir, "check.lua"), []byte("io.write(\"ok\")\nlocal _ = io.open(\"a\")\nos.remove(\"a\")\n"), 0o644)

		res, err := luals.RunCheck("lua-language-server", wsDir)
		if err != nil {
			t.Fatalf("luals --check failed: %v", err)
		}
		foundNoOs := false
		foundNoIoOpen := false
		for uri, diags := range res.Diagnostics {
			if !strings.HasSuffix(uri, "check.lua") {
				continue
			}
			for _, d := range diags {
				if d.Range.Start.Line == 0 {
					t.Errorf("valid io.write produced unexpected diagnostic: %+v", d)
				}
				if d.Code == "undefined-field" && strings.Contains(d.Message, "open") {
					foundNoIoOpen = true
				}
				if d.Code == "undefined-global" && strings.Contains(d.Message, "os") {
					foundNoOs = true
				}
			}
		}
		if !foundNoOs || !foundNoIoOpen {
			t.Fatalf("expected board.prompt to reject os.remove (%v) and io.open (%v); got: %+v", foundNoOs, foundNoIoOpen, res.Diagnostics)
		}
	})

	// 4. Nested optional callback fidelity: optional field, optional callback arg,
	// optional callable return, and compy.askkey-shaped annotation — with positive
	// and negative LuaLS controls discriminating outer nilability vs inner return nilability.
	t.Run("nested-optional-callback-fidelity", func(t *testing.T) {
		dir := t.TempDir()
		apiDir := filepath.Join(dir, "api")
		_ = os.MkdirAll(apiDir, 0o755)
		pkg := `return {
  format = "compy-api/v1",
  name = "optional-callback-regression",
  dependencies = {},
  surfaces = {
    ["ide.callbacks"] = {
      files = { "api/callbacks.d.lua" },
      imports = {},
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        ["default"] = { runner = "r", setupFixture = "f", features = {}, luaVersion = "LuaJIT" },
      },
    },
  },
}
`
		stub := `---@meta

---Hook table discriminating optional vs required fields and nullable vs non-nullable callback returns.
---@class HookTable
---@field optCb? fun(key: string): boolean? Optional hook returning optional boolean.
---@field reqCb fun(key: string): boolean? Required hook returning optional boolean.
---@field optStrict? fun(key: string): boolean Optional hook returning strict boolean.
---@field beforesubmit? (fun(text: string): boolean?)|false Optional union with callback returning optional boolean.

-- api: {"kind": "namespace", "members": "closed"}
---Top-level namespace.
compy = {}

-- api: {"kind": "field", "members": "closed"}
---Hook table field.
---@type HookTable
compy.hooks = {}

-- api: {"kind": "callback", "initial": null, "checks": ["askkey.test"]}
---Optional callback returning optional boolean (compy.askkey shape).
---@type (fun(key: string, scancode: string, isrepeat: boolean): boolean?)?
compy.askkey = nil

-- api: {"kind": "callback", "initial": null, "checks": ["strictkey.test"]}
---Optional callback returning strict boolean.
---@type (fun(key: string): boolean)?
compy.strictkey = nil

-- api: {"checks": ["reqkey.test"]}
---Required callback function returning optional boolean.
---@param key string Key name.
---@return boolean? consumed Whether key was consumed.
function compy.reqkey(key) end

-- api: {"checks": ["install-hook.test"]}
---Install an optional callback returning an optional boolean, and optionally return the previous callback.
---@param cb? fun(x: integer): boolean? Optional callback argument.
---@param nested? fun(inner?: (fun(): boolean?), tag: string): ((fun(): boolean?)?) Optional higher-order callback.
---@return (fun(): boolean?)? previous Previous callback, or nil when none was installed.
function compy.installHook(cb, nested) end
`
		pkgPath := filepath.Join(apiDir, "package.lua")
		_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
		_ = os.WriteFile(filepath.Join(apiDir, "callbacks.d.lua"), []byte(stub), 0o644)

		m, bundles, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
		if err != nil {
			t.Fatalf("extract optional callback regression failed: %v", err)
		}
		defC := bundles[0].ByProfile["default"]

		// 1. Validate contract JSON against contract.schema.json and verify byte-for-byte round-trip.
		schema := loadSchemaFile(t, "contract.schema.json")
		raw1, err := json.MarshalIndent(defC, "", "  ")
		if err != nil {
			t.Fatal(err)
		}
		var genericDoc any
		if err := json.Unmarshal(raw1, &genericDoc); err != nil {
			t.Fatal(err)
		}
		if errs := validateSchema(schema, schema, genericDoc, "$"); len(errs) > 0 {
			t.Fatalf("contract failed schema validation: %v", errs)
		}
		var rt contract.Contract
		if err := json.Unmarshal(raw1, &rt); err != nil {
			t.Fatalf("round-trip unmarshal failed: %v", err)
		}
		raw2, _ := json.MarshalIndent(&rt, "", "  ")
		if string(raw1) != string(raw2) {
			t.Fatalf("contract JSON drifted on round-trip:\n--- before ---\n%s\n--- after ---\n%s", string(raw1), string(raw2))
		}

		// Check structured AST types survived round-trip faithfully.
		foundAskkey := false
		for _, e := range rt.Entries {
			if e.Path == "compy.askkey" && e.Type != nil {
				got := contract.FormatType(*e.Type)
				want := "(fun(key: string, scancode: string, isrepeat: boolean): boolean?)?"
				if got != want {
					t.Fatalf("compy.askkey formatted as %q, want %q", got, want)
				}
				foundAskkey = true
			}
		}
		if !foundAskkey {
			t.Fatalf("compy.askkey missing from round-tripped contract")
		}

		// 2. Verify Markdown output retains both outer and inner optionality with zero `??`.
		md := render.RenderMarkdown(m, bundles)
		if strings.Contains(md, "??") {
			t.Fatalf("rendered Markdown contains '??':\n%s", md)
		}
		for _, want := range []string{
			"function compy.installHook(cb?: fun(x: integer): boolean?, nested?: fun(inner?: (fun(): boolean?), tag: string): ((fun(): boolean?)?)) -> previous: (fun(): boolean?)?",
			"| `cb?` | `fun(x: integer): boolean?` |",
			"| 1 | `previous` | `(fun(): boolean?)?` |",
			"| `optCb?` | `fun(key: string): boolean?` |",
			"| `beforesubmit?` | `(fun(text: string): boolean?) \\| false` |",
		} {
			if !strings.Contains(md, want) {
				t.Errorf("rendered Markdown missing %q:\n%s", want, md)
			}
		}

		// 3. Verify generated editor stub and direct library check.
		libDir := filepath.Join(t.TempDir(), "library")
		if err := render.WriteEditorLibrary(libDir, defC); err != nil {
			t.Fatalf("WriteEditorLibrary failed: %v", err)
		}
		assertDirectLibraryCheckClean(t, libDir)

		stubBytes, err := os.ReadFile(filepath.Join(libDir, "ide-callbacks.d.lua"))
		if err != nil {
			t.Fatal(err)
		}
		stubOut := string(stubBytes)
		if strings.Contains(stubOut, "??") {
			t.Fatalf("generated stub contains '??':\n%s", stubOut)
		}
		for _, wantStub := range []string{
			"---@field optCb? fun(key: string): boolean?",
			"---@field reqCb fun(key: string): boolean?",
			"---@field optStrict? fun(key: string): boolean",
			"---@field beforesubmit? (fun(text: string): boolean?) | false",
			"---@type (fun(key: string, scancode: string, isrepeat: boolean): boolean?)?\ncompy.askkey = nil",
			"---@param cb? fun(x: integer): boolean?",
			"---@return (fun(): boolean?)? previous",
		} {
			if !strings.Contains(stubOut, wantStub) {
				t.Errorf("generated stub missing %q:\n%s", wantStub, stubOut)
			}
		}

		// 4. External consumer workspace LuaLS discrimination controls:
		// Separate functions prevent flow-sensitive assignment narrowing from
		// leaking between cases. 0-based line numbers are annotated inline.
		checkLua := strings.Join([]string{
			`local function testFieldAndCallbackOuterOptionality()`,              // 0
			`  ---@type HookTable`,                                              // 1
			`  local validOmitOpt = { reqCb = function(k) return nil end }`,     // 2: valid (optCb? omitted, reqCb returns nil)
			`  ---@type HookTable`,                                              // 3
			`  local validNilOpt = { reqCb = function(k) return true end, optCb = nil }`, // 4: valid (optCb? = nil)
			`  ---@type HookTable`,                                              // 5
			`  local missingReq = { optCb = function(k) return nil end }`,       // 6: INVALID missing-fields (reqCb missing)
			`  validNilOpt.optCb = nil`,                                         // 7: valid (assigning nil to optional field)
			`  compy.askkey = nil`,                                              // 8: valid (compy.askkey is outer optional)
			`  return validOmitOpt, validNilOpt, missingReq`,                    // 9
			`end`,                                                               // 10
			`local function testCallNilChecks()`,                                // 11
			`  local fOpt = compy.hooks.optCb`,                                  // 12
			`  fOpt("a")`,                                                       // 13: INVALID need-check-nil (optional field)
			`  local fReq = compy.hooks.reqCb`,                                  // 14
			`  fReq("a")`,                                                       // 15: valid (required field)
			`  local fAsk = compy.askkey`,                                       // 16
			`  fAsk("a", "a", false)`,                                           // 17: INVALID need-check-nil (outer optional compy.askkey)
			`  local fReqKey = compy.reqkey`,                                    // 18
			`  fReqKey("a")`,                                                    // 19: valid (non-optional function)
			`end`,                                                               // 20
			`local function testCallbackReturnNilability()`,                     // 21
			`  ---@type HookTable`,                                              // 22
			`  local h = { reqCb = function(k) return nil end }`,                // 23: valid (reqCb returns nil)
			`  h.optCb = function(k) return nil end`,                            // 24: valid (boolean? return)
			`  h.optCb = function(k) return true end`,                           // 25: valid (boolean? return)
			`  h.optCb = function(k) return "bad" end`,                          // 26: INVALID return-type-mismatch
			`  h.optStrict = function(k) return nil end`,                        // 27: INVALID return-type-mismatch (strict boolean)
			`  compy.askkey = function(k, s, r) return nil end`,                 // 28: valid (boolean? return)
			`  compy.strictkey = function(k) return nil end`,                    // 29: INVALID return-type-mismatch (strict boolean)
			`  return h`,                                                        // 30
			`end`,                                                               // 31
			`local function testParamAndReturnCallbacks()`,                      // 32
			`  compy.installHook()`,                                             // 33: valid (omitted optional cb)
			`  compy.installHook(nil)`,                                          // 34: valid (nil optional cb)
			`  compy.installHook(function(x) return nil end)`,                   // 35: valid (cb returning nil)
			`  compy.installHook(function(x) return "bad" end)`,                 // 36: INVALID return-type-mismatch
			`  compy.installHook("not-a-fn")`,                                   // 37: INVALID param-type-mismatch
			`  local prev = compy.installHook()`,                                // 38
			`  local _ = prev()`,                                                // 39: INVALID need-check-nil (outer optional return)
			`  if prev then`,                                                    // 40
			`    ---@type boolean?`,                                             // 41
			`    local optB = prev()`,                                           // 42: valid (inner boolean? return)
			`    ---@type boolean`,                                              // 43
			`    local strictB = prev()`,                                        // 44: INVALID assign-type-mismatch (boolean? -> boolean)
			`    local _ = optB or strictB`,                                     // 45
			`  end`,                                                             // 46
			`end`,                                                               // 47
			`return { testFieldAndCallbackOuterOptionality, testCallNilChecks, testCallbackReturnNilability, testParamAndReturnCallbacks }`, // 48
		}, "\n") + "\n"

		wsDir := t.TempDir()
		writeConsumerLuarc(t, libDir, wsDir, libDir, map[string]string{
			"assign-type-mismatch": "Warning",
			"param-type-mismatch":  "Warning",
			"return-type-mismatch": "Warning",
			"need-check-nil":       "Warning",
			"missing-fields":       "Warning",
		})
		_ = os.WriteFile(filepath.Join(wsDir, "check.lua"), []byte(checkLua), 0o644)

		res, err := luals.RunCheck("lua-language-server", wsDir)
		if err != nil {
			t.Fatalf("luals --check failed: %v", err)
		}

		// Map 0-based line -> list of diagnostic codes on check.lua.
		byLine := make(map[int][]string)
		for uri, diags := range res.Diagnostics {
			if strings.HasSuffix(uri, ".d.lua") && len(diags) > 0 {
				t.Errorf("generated stub %s reported diagnostics: %+v", uri, diags)
			}
			if !strings.HasSuffix(uri, "check.lua") {
				continue
			}
			for _, d := range diags {
				byLine[d.Range.Start.Line] = append(byLine[d.Range.Start.Line], d.Code)
			}
		}

		// Positive controls: MUST have ZERO diagnostics.
		for _, okLine := range []int{2, 4, 7, 8, 15, 19, 23, 24, 25, 28, 33, 34, 35, 42} {
			if codes := byLine[okLine]; len(codes) > 0 {
				t.Errorf("positive control at 0-based line %d produced unexpected diagnostics: %v (all: %+v)", okLine, codes, res.Diagnostics)
			}
		}

		// Negative controls: MUST fire specific discriminating diagnostics.
		wantErrLines := map[int]string{
			6:  "missing-fields",       // HookTable missing required reqCb
			13: "need-check-nil",       // calling optional field optCb without nil-check
			17: "need-check-nil",       // calling compy.askkey without nil-check
			26: "return-type-mismatch", // optCb callback returning string
			27: "return-type-mismatch", // optStrict callback returning nil
			29: "return-type-mismatch", // strictkey callback returning nil
			36: "return-type-mismatch", // installHook callback returning string
			37: "param-type-mismatch",  // installHook non-function arg
			39: "need-check-nil",       // calling optional callable return prev() without nil-check
			44: "assign-type-mismatch", // assigning prev() (boolean?) to strict boolean
		}
		for line, wantCode := range wantErrLines {
			codes := byLine[line]
			matched := false
			for _, c := range codes {
				if c == wantCode {
					matched = true
					break
				}
			}
			if !matched {
				t.Errorf("negative control at 0-based line %d expected %q, got %v (all: %+v)", line, wantCode, codes, res.Diagnostics)
			}
		}
	})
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
			cmd := exec.Command(wrapper, "validate", "--package", tc.relPkg, "--mode", "draft")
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
