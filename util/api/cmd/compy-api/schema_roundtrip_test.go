package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"strings"
	"testing"

	"compy-ide/util/api/internal/contract"
	"compy-ide/util/api/internal/render"
)

func loadSchemaFile(t *testing.T, name string) map[string]any {
	t.Helper()
	wd, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	p := filepath.Join(wd, "..", "..", "schema", name)
	raw, err := os.ReadFile(p)
	if err != nil {
		t.Fatalf("read schema %s: %v", p, err)
	}
	var doc map[string]any
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatalf("decode schema %s: %v", p, err)
	}
	return doc
}

func validateSchema(root, schema map[string]any, val any, path string) []string {
	if ref, ok := schema["$ref"].(string); ok {
		resolved := resolveJSONPointer(root, ref)
		if resolved == nil {
			return []string{fmt.Sprintf("%s: unresolved $ref %q", path, ref)}
		}
		return validateSchema(root, resolved, val, path)
	}

	var errs []string
	if wantConst, hasConst := schema["const"]; hasConst {
		if !reflect.DeepEqual(val, wantConst) {
			errs = append(errs, fmt.Sprintf("%s: expected const %v, got %v", path, wantConst, val))
		}
	}
	if enumRaw, ok := schema["enum"].([]any); ok {
		matched := false
		for _, opt := range enumRaw {
			if reflect.DeepEqual(val, opt) {
				matched = true
				break
			}
		}
		if !matched {
			errs = append(errs, fmt.Sprintf("%s: value %v not in enum %v", path, val, enumRaw))
		}
	}
	if typ, ok := schema["type"].(string); ok {
		switch typ {
		case "object":
			obj, ok := val.(map[string]any)
			if !ok {
				return append(errs, fmt.Sprintf("%s: expected object, got %T", path, val))
			}
			if reqRaw, ok := schema["required"].([]any); ok {
				for _, rk := range reqRaw {
					key := rk.(string)
					if _, exists := obj[key]; !exists {
						errs = append(errs, fmt.Sprintf("%s: missing required property %q", path, key))
					}
				}
			}
			props, _ := schema["properties"].(map[string]any)
			addPropAllowed := true
			if ap, ok := schema["additionalProperties"].(bool); ok {
				addPropAllowed = ap
			}
			for k, v := range obj {
				if pSchema, ok := props[k].(map[string]any); ok {
					errs = append(errs, validateSchema(root, pSchema, v, path+"."+k)...)
				} else if !addPropAllowed {
					errs = append(errs, fmt.Sprintf("%s: unexpected additional property %q", path, k))
				}
			}
		case "array":
			arr, ok := val.([]any)
			if !ok {
				return append(errs, fmt.Sprintf("%s: expected array, got %T", path, val))
			}
			if itemSchema, ok := schema["items"].(map[string]any); ok {
				for i, elem := range arr {
					errs = append(errs, validateSchema(root, itemSchema, elem, fmt.Sprintf("%s[%d]", path, i))...)
				}
			}
		case "string":
			s, ok := val.(string)
			if !ok {
				return append(errs, fmt.Sprintf("%s: expected string, got %T", path, val))
			}
			if minL, ok := schema["minLength"].(float64); ok && len(s) < int(minL) {
				errs = append(errs, fmt.Sprintf("%s: string shorter than minLength %d", path, int(minL)))
			}
			if pat, ok := schema["pattern"].(string); ok {
				re := regexp.MustCompile(pat)
				if !re.MatchString(s) {
					errs = append(errs, fmt.Sprintf("%s: string %q does not match pattern %q", path, s, pat))
				}
			}
		case "integer":
			n, ok := val.(float64)
			if !ok || n != float64(int64(n)) {
				errs = append(errs, fmt.Sprintf("%s: expected integer, got %T (%v)", path, val, val))
			}
		case "boolean":
			if _, ok := val.(bool); !ok {
				errs = append(errs, fmt.Sprintf("%s: expected boolean, got %T", path, val))
			}
		}
	}
	return errs
}

func resolveJSONPointer(root map[string]any, ref string) map[string]any {
	if !strings.HasPrefix(ref, "#/") {
		return nil
	}
	cur := any(root)
	for _, part := range strings.Split(ref[2:], "/") {
		m, ok := cur.(map[string]any)
		if !ok {
			return nil
		}
		cur = m[part]
	}
	res, _ := cur.(map[string]any)
	return res
}

func TestGeneratedContractsValidateAgainstSchemaAndRoundTrip(t *testing.T) {
	schema := loadSchemaFile(t, "contract.schema.json")
	pkgPath := filepath.Join(fixtureRoot(t, "rich-package"), "api", "package.lua")

	_, bundles, err := extractPackage(pkgPath, "draft", "lua-language-server", "")
	if err != nil {
		t.Fatalf("extract rich-package failed: %v", err)
	}

	checkedCallbackParams := false
	checkedGenericArgs := false
	checkedCallableAlias := false

	for _, b := range bundles {
		for _, pid := range b.AllProfileIDs {
			c := b.ByProfile[pid]
			raw1, err := json.MarshalIndent(c, "", "  ")
			if err != nil {
				t.Fatalf("marshal contract %s/%s: %v", b.SurfaceID, pid, err)
			}
			if bytes.Contains(raw1, []byte(`"args_func"`)) {
				t.Fatalf("contract %s/%s serialized obsolete key 'args_func'", b.SurfaceID, pid)
			}

			// 1. Validate generated contract JSON directly against contract.schema.json.
			var genericDoc any
			if err := json.Unmarshal(raw1, &genericDoc); err != nil {
				t.Fatalf("unmarshal generic JSON: %v", err)
			}
			if errs := validateSchema(schema, schema, genericDoc, "$"); len(errs) > 0 {
				t.Fatalf("contract %s/%s failed contract.schema.json validation:\n  %s", b.SurfaceID, pid, strings.Join(errs, "\n  "))
			}

			// Negative schema check: injecting an unknown top-level field MUST be caught!
			mutDoc := genericDoc.(map[string]any)
			mutDoc["undeclaredField"] = true
			if errs := validateSchema(schema, schema, mutDoc, "$"); len(errs) == 0 {
				t.Fatalf("schema validator failed to reject undeclared top-level property")
			}

			// 2. Round-trip unmarshal into contract.Contract and re-marshal byte-for-byte.
			var rt contract.Contract
			if err := json.Unmarshal(raw1, &rt); err != nil {
				t.Fatalf("round-trip unmarshal %s/%s failed: %v", b.SurfaceID, pid, err)
			}
			raw2, err := json.MarshalIndent(&rt, "", "  ")
			if err != nil {
				t.Fatalf("round-trip re-marshal %s/%s failed: %v", b.SurfaceID, pid, err)
			}
			if !bytes.Equal(raw1, raw2) {
				t.Fatalf("contract %s/%s JSON changed on round-trip:\n--- before ---\n%s\n--- after ---\n%s", b.SurfaceID, pid, string(raw1), string(raw2))
			}

			// 3. Verify concrete function-type params, generics, optional returns, and callable alias survived round-trip.
			for _, td := range rt.Types {
				if td.Name == "LineFilter" && td.Target != nil {
					if len(td.Target.FuncArgs) != 1 || td.Target.FuncArgs[0].Name != "line" {
						t.Fatalf("LineFilter callback param lost on round-trip: %+v", td.Target)
					}
					if got := contract.FormatType(*td.Target); got != "fun(line: string): boolean, string?, integer?" {
						t.Fatalf("LineFilter FormatType changed after round-trip: %q", got)
					}
					checkedCallbackParams = true
				}
			}
			for _, e := range rt.Entries {
				if e.Path == "drawLine" && e.Type != nil {
					if e.Type.Kind != "union" || len(e.Type.Types) != 2 || len(e.Type.Types[0].FuncArgs) != 5 || len(e.Type.Types[1].FuncArgs) != 1 {
						t.Fatalf("drawLine callable alias FuncArgs lost on round-trip: %+v", e.Type)
					}
					checkedCallableAlias = true
				}
				if e.Path == "mapTable" && len(e.CallForms) == 1 {
					cf := e.CallForms[0]
					if len(cf.Generics) != 3 || len(cf.Params) != 2 {
						t.Fatalf("mapTable generics/params lost on round-trip: %+v", cf)
					}
					if cf.Params[0].Type.Kind != "generic" || len(cf.Params[0].Type.Args) != 2 {
						t.Fatalf("mapTable generic table<K, V> Args lost on round-trip: %+v", cf.Params[0].Type)
					}
					if cf.Params[1].Type.Kind != "function" || len(cf.Params[1].Type.FuncArgs) != 1 || cf.Params[1].Type.FuncArgs[0].Name != "v" {
						t.Fatalf("mapTable callback param FuncArgs lost on round-trip: %+v", cf.Params[1].Type)
					}
					checkedGenericArgs = true
				}
			}
		}
	}

	if !checkedCallbackParams || !checkedGenericArgs || !checkedCallableAlias {
		t.Fatalf("expected all concrete round-trip checks to execute: callback=%v generic=%v alias=%v",
			checkedCallbackParams, checkedGenericArgs, checkedCallableAlias)
	}
}

func TestLuarcEmptyGlobalsAndRootNamesOnly(t *testing.T) {
	// Zero-import surface: diagnostics.globals must serialize as `[]` (not `null`),
	// and workspace.library must be `[]` (not `["."]`).
	cZero := &contract.Contract{
		Format:  contract.ContractFormat,
		Surface: "solo.lib",
		Profile: contract.ProfileInfo{ID: "default", LuaVersion: "LuaJIT"},
	}
	dirZero := t.TempDir()
	if err := render.WriteEditorLibrary(dirZero, cZero); err != nil {
		t.Fatalf("WriteEditorLibrary failed: %v", err)
	}
	rawZero, err := os.ReadFile(filepath.Join(dirZero, ".luarc.json"))
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(rawZero), `"diagnostics.globals": null`) {
		t.Fatalf("diagnostics.globals must serialize as [], not null:\n%s", string(rawZero))
	}
	if strings.Contains(string(rawZero), `"."`) {
		t.Fatalf("library/.luarc.json must not self-reference workspace.library [\".\"]:\n%s", string(rawZero))
	}

	// Surface with dotted module imports (`love.audio`, `love.graphics`, `microbit.display`):
	// diagnostics.globals must contain root global names ONLY (`love`, `microbit`).
	cDotted := &contract.Contract{
		Format:  contract.ContractFormat,
		Surface: "dotted.surface",
		Profile: contract.ProfileInfo{ID: "default", LuaVersion: "LuaJIT"},
		Imports: []contract.ImportInfo{
			{Dependency: "love-11.5", Surface: "love.audio", Modules: []string{"love.audio", "love.graphics"}},
			{Dependency: "microbit-lua", Surface: "board.prompt", Modules: []string{"microbit.display", "microbit.io"}},
		},
	}
	dirDotted := t.TempDir()
	if err := render.WriteEditorLibrary(dirDotted, cDotted); err != nil {
		t.Fatalf("WriteEditorLibrary failed: %v", err)
	}
	rawDotted, _ := os.ReadFile(filepath.Join(dirDotted, ".luarc.json"))
	var cfg struct {
		Globals []string `json:"diagnostics.globals"`
		Library []string `json:"workspace.library"`
	}
	if err := json.Unmarshal(rawDotted, &cfg); err != nil {
		t.Fatal(err)
	}
	wantGlobals := []string{"love", "microbit"}
	if !reflect.DeepEqual(cfg.Globals, wantGlobals) {
		t.Fatalf("expected root-only diagnostics.globals %v, got %v", wantGlobals, cfg.Globals)
	}
	if len(cfg.Library) != 0 {
		t.Fatalf("expected empty workspace.library in library/.luarc.json, got %v", cfg.Library)
	}
}
