package luapkg

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestParseLiteralModuleValid(t *testing.T) {
	src := `
-- comment
return {
  format = "compy-api/v1",
  count = -42,
  ratio = 3.5,
  enabled = true,
  ["dashed-key"] = [[long string]],
  list = { "a", "b", "c" },
}
`
	tbl, err := ParseLiteralModule("package.lua", src)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if tbl.ByKey["format"].Str != "compy-api/v1" {
		t.Fatalf("unexpected format: %#v", tbl.ByKey["format"])
	}
	if !tbl.ByKey["count"].IsInt || tbl.ByKey["count"].Int != -42 {
		t.Fatalf("unexpected count: %#v", tbl.ByKey["count"])
	}
	if !tbl.ByKey["enabled"].Bool {
		t.Fatalf("expected enabled=true")
	}
	if tbl.ByKey["dashed-key"].Str != "long string" {
		t.Fatalf("unexpected long string: %q", tbl.ByKey["dashed-key"].Str)
	}
	if len(tbl.ByKey["list"].Table.Array) != 3 {
		t.Fatalf("expected 3 list items")
	}
}

func TestParseLiteralModuleRejectsCodeExecution(t *testing.T) {
	cases := []struct {
		name string
		src  string
	}{
		{"function-call", `return { name = os.execute("echo pwned") }`},
		{"variable-ref", `return { name = someVar }`},
		{"local-stmt", `local x = 1; return { format = "compy-api/v1" }`},
		{"binary-expr", `return { n = 1 + 2 }`},
		{"duplicate-key", `return { a = "1", a = "2" }`},
		{"trailing-code", `return { a = "1" } os.exit(1)`},
		{"nil-value", `return { a = nil }`},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := ParseLiteralModule("package.lua", tc.src); err == nil {
				t.Fatalf("expected error for %s, got nil", tc.name)
			}
		})
	}
}

func TestLoadManifestRejectsUnknownKeys(t *testing.T) {
	dir := t.TempDir()
	apiDir := filepath.Join(dir, "api")
	_ = os.MkdirAll(apiDir, 0o755)
	_ = os.WriteFile(filepath.Join(apiDir, "a.d.lua"), []byte("---@meta\n"), 0o644)
	pkg := `return {
  format = "compy-api/v1",
  name = "bad",
  extraKey = "nope",
  dependencies = {},
  surfaces = {
    s = {
      files = { "api/a.d.lua" },
      imports = {},
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        p = { runner = "r", setupFixture = "f", features = {} },
      },
    },
  },
}
`
	pkgPath := filepath.Join(apiDir, "package.lua")
	_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
	_, err := LoadManifest(pkgPath)
	if err == nil || !strings.Contains(err.Error(), "unknown key") {
		t.Fatalf("expected unknown key error, got: %v", err)
	}
}

func TestLoadAndValidateLockfileExporterSHA(t *testing.T) {
	dir := t.TempDir()
	apiDir := filepath.Join(dir, "api")
	_ = os.MkdirAll(apiDir, 0o755)
	_ = os.WriteFile(filepath.Join(apiDir, "a.d.lua"), []byte("---@meta\n"), 0o644)
	pkg := `return {
  format = "compy-api/v1",
  name = "lock-test",
  dependencies = {},
  surfaces = {
    s = {
      files = { "api/a.d.lua" },
      imports = {},
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        p = { runner = "r", setupFixture = "f", features = {} },
      },
    },
  },
}
`
	pkgPath := filepath.Join(apiDir, "package.lua")
	_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
	m, err := LoadManifest(pkgPath)
	if err != nil {
		t.Fatalf("LoadManifest failed: %v", err)
	}

	goodHash := strings.Repeat("a", 64)
	badHash := strings.Repeat("b", 64)
	lockJSON := `{
  "format": "compy-api-lock/v1",
  "tools": {
    "luals": { "version": "3.19.2" },
    "extractor": { "format": "compy-api/v1", "exporterSha256": "` + goodHash + `" }
  },
  "dependencies": {}
}`
	_ = os.WriteFile(filepath.Join(apiDir, "dependencies.lock.json"), []byte(lockJSON), 0o644)

	if _, err := LoadAndValidateLockfile(m, goodHash); err != nil {
		t.Fatalf("expected matching exporterSha256 to pass, got: %v", err)
	}
	if _, err := LoadAndValidateLockfile(m, badHash); err == nil || !strings.Contains(err.Error(), "exporter SHA-256 mismatch") {
		t.Fatalf("expected exporter SHA-256 mismatch error, got: %v", err)
	}
}

func TestLoadAndValidateLockfileRequiresHashForEverySelectedImportFile(t *testing.T) {
	dir := t.TempDir()
	apiDir := filepath.Join(dir, "api")
	_ = os.MkdirAll(apiDir, 0o755)
	_ = os.WriteFile(filepath.Join(apiDir, "a.d.lua"), []byte("---@meta\n"), 0o644)
	_ = os.WriteFile(filepath.Join(apiDir, "up.d.lua"), []byte("---@meta\nfunction ipairs(t) end\n"), 0o644)
	pkg := `return {
  format = "compy-api/v1",
  name = "unsigned-import",
  dependencies = {
    ["lua-5.1"] = {
      repository = "https://www.lua.org/manual/5.1/",
      revision = "5.1.5",
      surfaces = { "lua51.base" },
      kind = "upstream",
    },
  },
  surfaces = {
    s = {
      files = { "api/a.d.lua" },
      imports = {
        {
          dependency = "lua-5.1",
          surface = "lua51.base",
          globals = { "ipairs" },
          files = { "api/up.d.lua" },
        },
      },
      exports = { { kind = "global", name = "_G" } },
      profiles = {
        p = { runner = "r", setupFixture = "f", features = {} },
      },
    },
  },
}
`
	pkgPath := filepath.Join(apiDir, "package.lua")
	_ = os.WriteFile(pkgPath, []byte(pkg), 0o644)
	m, err := LoadManifest(pkgPath)
	if err != nil {
		t.Fatalf("LoadManifest failed: %v", err)
	}
	lockJSON := `{
  "format": "compy-api-lock/v1",
  "tools": {
    "luals": { "version": "3.19.2" },
    "extractor": { "format": "compy-api/v1" }
  },
  "dependencies": {
    "lua-5.1": {
      "repository": "https://www.lua.org/manual/5.1/",
      "revision": "5.1.5",
      "files": {}
    }
  }
}`
	_ = os.WriteFile(filepath.Join(apiDir, "dependencies.lock.json"), []byte(lockJSON), 0o644)

	_, err = LoadAndValidateLockfile(m, "")
	if err == nil || !strings.Contains(err.Error(), "without a SHA-256 entry") {
		t.Fatalf("expected missing SHA-256 entry error for selected import file, got: %v", err)
	}
}
