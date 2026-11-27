package render

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"compy-ide/util/api/internal/contract"
)

func TestModuleAliasTargets(t *testing.T) {
	dir := t.TempDir()
	root := contract.ExportRoot{Kind: "module", Name: "example"}
	c := &contract.Contract{Surface: "sample", Entries: []contract.Entry{
		{Path: "example.short", Kind: "alias", AliasOf: "example.long", ExportRoot: root},
		{Path: "example.external", Kind: "alias", AliasOf: "example_other.long", ExportRoot: root},
	}}
	if err := WriteEditorLibrary(dir, c); err != nil {
		t.Fatal(err)
	}
	data, err := os.ReadFile(filepath.Join(dir, "example.d.lua"))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"_M.short = _M.long", "_M.external = example_other.long"} {
		if !strings.Contains(string(data), want) {
			t.Errorf("missing %q in %s", want, data)
		}
	}
}
