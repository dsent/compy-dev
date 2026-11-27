package luals

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

const PinnedVersion = "3.19.2"

// RawExport matches the JSON written by util/api/exporter/export.lua.
type RawExport struct {
	Format string    `json:"format"`
	Files  []RawFile `json:"files"`
}

type RawFile struct {
	File       string       `json:"file"`
	HasMeta    bool         `json:"hasMeta"`
	MetaLine   int          `json:"metaLine"`
	Errors     []RawError   `json:"errors"`
	Comments   []RawComment `json:"comments"`
	BlankLines []int        `json:"blankLines"`
	Decls      []RawDecl    `json:"decls"`
	Types      []RawTypeDef `json:"types"`
	Locals     []RawLocal   `json:"locals"`
	Returns    []RawReturn  `json:"returns"`
}

type RawError struct {
	File    string `json:"file"`
	Line    int    `json:"line"`
	Column  int    `json:"column"`
	Message string `json:"message"`
}

type RawSpan struct {
	Line      int `json:"line"`
	Column    int `json:"column"`
	EndLine   int `json:"endLine"`
	EndColumn int `json:"endColumn"`
}

type RawComment struct {
	Type      string `json:"type"`
	Text      string `json:"text"`
	Line      int    `json:"line"`
	Column    int    `json:"column"`
	EndLine   int    `json:"endLine"`
	EndColumn int    `json:"endColumn"`
}

type RawGeneric struct {
	Name    string    `json:"name"`
	Extends *TypeExpr `json:"extends,omitempty"`
}

type TypeExpr struct {
	Kind        string          `json:"kind"` // name, literal, array, generic, table, function, union, optional, code, unknown
	Name        string          `json:"name,omitempty"`
	Generic     bool            `json:"generic,omitempty"`
	LiteralKind string          `json:"literalKind,omitempty"`
	Value       any             `json:"value,omitempty"`
	Text        string          `json:"text,omitempty"`
	Comment     string          `json:"comment,omitempty"`
	Element     *TypeExpr       `json:"element,omitempty"`
	Base        *TypeExpr       `json:"base,omitempty"`
	Args        []TypeExpr      `json:"-"`
	Inner       *TypeExpr       `json:"inner,omitempty"`
	Types       []TypeExpr      `json:"types,omitempty"`
	Optional    bool            `json:"optional,omitempty"`
	IsTuple     bool            `json:"isTuple,omitempty"`
	Fields      []TypeTableItem `json:"fields,omitempty"`
	Async       bool            `json:"async,omitempty"`
	Generics    []RawGeneric    `json:"generics,omitempty"`
	FuncArgs    []TypeFuncArg   `json:"-"`
	Returns     []TypeFuncRet   `json:"returns,omitempty"`
}

// MarshalJSON writes polymorphic `args` canonically: TypeFuncArg[] when
// Kind == "function", and TypeExpr[] for generic type arguments.
func (t TypeExpr) MarshalJSON() ([]byte, error) {
	type wireObj struct {
		Kind        string          `json:"kind"`
		Name        string          `json:"name,omitempty"`
		Generic     bool            `json:"generic,omitempty"`
		LiteralKind string          `json:"literalKind,omitempty"`
		Value       any             `json:"value,omitempty"`
		Text        string          `json:"text,omitempty"`
		Comment     string          `json:"comment,omitempty"`
		Element     *TypeExpr       `json:"element,omitempty"`
		Base        *TypeExpr       `json:"base,omitempty"`
		Args        any             `json:"args,omitempty"`
		Inner       *TypeExpr       `json:"inner,omitempty"`
		Types       []TypeExpr      `json:"types,omitempty"`
		Optional    bool            `json:"optional,omitempty"`
		IsTuple     bool            `json:"isTuple,omitempty"`
		Fields      []TypeTableItem `json:"fields,omitempty"`
		Async       bool            `json:"async,omitempty"`
		Generics    []RawGeneric    `json:"generics,omitempty"`
		Returns     []TypeFuncRet   `json:"returns,omitempty"`
	}
	w := wireObj{
		Kind:        t.Kind,
		Name:        t.Name,
		Generic:     t.Generic,
		LiteralKind: t.LiteralKind,
		Value:       t.Value,
		Text:        t.Text,
		Comment:     t.Comment,
		Element:     t.Element,
		Base:        t.Base,
		Inner:       t.Inner,
		Types:       t.Types,
		Optional:    t.Optional,
		IsTuple:     t.IsTuple,
		Fields:      t.Fields,
		Async:       t.Async,
		Generics:    t.Generics,
		Returns:     t.Returns,
	}
	if t.Kind == "function" {
		if len(t.FuncArgs) > 0 {
			w.Args = t.FuncArgs
		}
	} else if len(t.Args) > 0 {
		w.Args = t.Args
	}
	return json.Marshal(w)
}

// UnmarshalJSON handles the polymorphic `args` field (TypeExpr[] for generic,
// TypeFuncArg[] for function).
func (t *TypeExpr) UnmarshalJSON(data []byte) error {
	type rawObj struct {
		Kind        string          `json:"kind"`
		Name        string          `json:"name,omitempty"`
		Generic     bool            `json:"generic,omitempty"`
		LiteralKind string          `json:"literalKind,omitempty"`
		Value       any             `json:"value,omitempty"`
		Text        string          `json:"text,omitempty"`
		Comment     string          `json:"comment,omitempty"`
		Element     *TypeExpr       `json:"element,omitempty"`
		Base        *TypeExpr       `json:"base,omitempty"`
		Args        json.RawMessage `json:"args,omitempty"`
		Inner       *TypeExpr       `json:"inner,omitempty"`
		Types       []TypeExpr      `json:"types,omitempty"`
		Optional    bool            `json:"optional,omitempty"`
		IsTuple     bool            `json:"isTuple,omitempty"`
		Fields      []TypeTableItem `json:"fields,omitempty"`
		Async       bool            `json:"async,omitempty"`
		Generics    []RawGeneric    `json:"generics,omitempty"`
		Returns     []TypeFuncRet   `json:"returns,omitempty"`
	}
	var r rawObj
	if err := json.Unmarshal(data, &r); err != nil {
		return err
	}
	t.Kind = r.Kind
	t.Name = r.Name
	t.Generic = r.Generic
	t.LiteralKind = r.LiteralKind
	t.Value = r.Value
	t.Text = r.Text
	t.Comment = r.Comment
	t.Element = r.Element
	t.Base = r.Base
	t.Inner = r.Inner
	t.Types = r.Types
	t.Optional = r.Optional
	t.IsTuple = r.IsTuple
	t.Fields = r.Fields
	t.Async = r.Async
	t.Generics = r.Generics
	t.Returns = r.Returns

	if len(r.Args) > 0 && string(r.Args) != "null" && string(r.Args) != "{}" {
		if r.Kind == "function" {
			if err := json.Unmarshal(r.Args, &t.FuncArgs); err != nil {
				return fmt.Errorf("decode function type args: %w", err)
			}
		} else {
			if err := json.Unmarshal(r.Args, &t.Args); err != nil {
				return fmt.Errorf("decode generic type args: %w", err)
			}
		}
	}
	return nil
}

type TypeTableItem struct {
	Name      string    `json:"name,omitempty"`
	IndexType *TypeExpr `json:"indexType,omitempty"`
	Optional  bool      `json:"optional,omitempty"`
	Type      TypeExpr  `json:"type"`
}

type TypeFuncArg struct {
	Name     string   `json:"name"`
	Optional bool     `json:"optional"`
	Vararg   bool     `json:"vararg"`
	Type     TypeExpr `json:"type"`
}

type TypeFuncRet struct {
	Position int      `json:"position"`
	Name     string   `json:"name,omitempty"`
	Optional bool     `json:"optional"`
	Vararg   bool     `json:"vararg"`
	Type     TypeExpr `json:"type"`
}

type RawLiteral struct {
	Kind    string            `json:"kind"` // string, integer, number, boolean, nil, table
	Value   any               `json:"value,omitempty"`
	Empty   bool              `json:"empty,omitempty"`
	Entries []RawLiteralEntry `json:"entries,omitempty"`
}

type RawLiteralEntry struct {
	KeyKind     string     `json:"keyKind"`
	Key         any        `json:"key"`
	Value       RawLiteral `json:"value"`
	Description string     `json:"description,omitempty"`
	Span        RawSpan    `json:"span"`
}

type RawParam struct {
	Name        string   `json:"name"`
	Optional    bool     `json:"optional"`
	Vararg      bool     `json:"vararg"`
	Type        TypeExpr `json:"type"`
	Description string   `json:"description"`
	DocLine     int      `json:"docLine"`
	DocColumn   int      `json:"docColumn"`
}

type RawFuncReturn struct {
	Position    int      `json:"position"`
	Name        string   `json:"name"`
	Optional    bool     `json:"optional"`
	Vararg      bool     `json:"vararg"`
	Type        TypeExpr `json:"type"`
	Description string   `json:"description"`
}

type RawFunction struct {
	Method         bool            `json:"method"`
	Generics       []RawGeneric    `json:"generics"`
	Params         []RawParam      `json:"params"`
	ExtraParamDocs []RawParam      `json:"extraParamDocs"`
	Returns        []RawFuncReturn `json:"returns"`
	Overloads      []TypeExpr      `json:"overloads"`
	Deprecated     bool            `json:"deprecated"`
	Async          bool            `json:"async"`
	Description    string          `json:"description"`
	DocStartLine   int             `json:"docStartLine"`
	Span           RawSpan         `json:"span"`
}

type RawDecl struct {
	StmtType      string       `json:"stmtType"`
	RootKind      string       `json:"rootKind"` // global, local, return
	Path          []string     `json:"path"`
	IndexKeyKind  string       `json:"indexKeyKind,omitempty"`
	IndexKey      any          `json:"indexKey,omitempty"`
	ValueKind     string       `json:"valueKind"` // function, table, alias, literal
	Func          *RawFunction `json:"func,omitempty"`
	Literal       *RawLiteral  `json:"literal,omitempty"`
	AliasRootKind string       `json:"aliasRootKind,omitempty"`
	AliasPath     []string     `json:"aliasPath,omitempty"`
	Description   string       `json:"description"`
	DocType       *TypeExpr    `json:"docType,omitempty"`
	BoundClass    string       `json:"boundClass,omitempty"`
	BoundEnum     string       `json:"boundEnum,omitempty"`
	DocStartLine  int          `json:"docStartLine"`
	Span          RawSpan      `json:"span"`
}

type RawField struct {
	Name        string    `json:"name,omitempty"`
	IndexType   *TypeExpr `json:"indexType,omitempty"`
	Optional    bool      `json:"optional"`
	Visibility  string    `json:"visibility"`
	Type        TypeExpr  `json:"type"`
	Description string    `json:"description"`
	Line        int       `json:"line"`
	Column      int       `json:"column"`
	EndLine     int       `json:"endLine"`
	EndColumn   int       `json:"endColumn"`
}

type RawTypeDef struct {
	Kind         string            `json:"kind"` // class, alias, enum
	Name         string            `json:"name"`
	Generics     []RawGeneric      `json:"generics,omitempty"`
	Extends      []TypeExpr        `json:"extends,omitempty"`
	Fields       []RawField        `json:"fields,omitempty"`
	Target       *TypeExpr         `json:"target,omitempty"`
	Description  string            `json:"description"`
	BoundLocal   string            `json:"boundLocal,omitempty"`
	BoundGlobal  string            `json:"boundGlobal,omitempty"`
	RuntimePath  string            `json:"runtimePath,omitempty"`
	RootKind     string            `json:"rootKind,omitempty"`
	LocalName    string            `json:"localName,omitempty"`
	Entries      []RawLiteralEntry `json:"entries,omitempty"`
	DocStartLine int               `json:"docStartLine"`
	Span         RawSpan           `json:"span"`
}

type RawLocal struct {
	Name         string       `json:"name"`
	BoundClass   string       `json:"boundClass,omitempty"`
	BoundEnum    string       `json:"boundEnum,omitempty"`
	ValueKind    string       `json:"valueKind"`
	Literal      *RawLiteral  `json:"literal,omitempty"`
	Func         *RawFunction `json:"func,omitempty"`
	Description  string       `json:"description"`
	DocType      *TypeExpr    `json:"docType,omitempty"`
	DocStartLine int          `json:"docStartLine"`
	Span         RawSpan      `json:"span"`
}

type RawReturn struct {
	Kind    string      `json:"kind"` // local, global, table
	Name    string      `json:"name,omitempty"`
	Literal *RawLiteral `json:"literal,omitempty"`
	Decls   []RawDecl   `json:"decls,omitempty"`
	Span    RawSpan     `json:"span"`
}

// CheckVersion verifies that the installed lua-language-server matches the pinned version.
func CheckVersion(binary string) (string, error) {
	if binary == "" {
		binary = "lua-language-server"
	}
	out, err := exec.Command(binary, "--version").CombinedOutput()
	if err != nil {
		return "", fmt.Errorf("run %s --version: %w (%s)", binary, err, strings.TrimSpace(string(out)))
	}
	ver := strings.TrimSpace(string(out))
	if ver != PinnedVersion {
		return ver, fmt.Errorf("lua-language-server version is %q, expected pinned %q", ver, PinnedVersion)
	}
	return ver, nil
}

// ExporterSHA256 computes the SHA-256 hex digest of the custom LuaLS exporter script.
func ExporterSHA256(exporterPath string) (string, error) {
	data, err := os.ReadFile(exporterPath)
	if err != nil {
		return "", fmt.Errorf("read exporter script %s: %w", exporterPath, err)
	}
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:]), nil
}

// RunExport stages an isolated LuaLS workspace containing ONLY the selected stub files
// and runs lua-language-server --doc with the pinned custom exporter script.
func RunExport(binary, exporterPath, repoRoot string, relFiles []string, luaVersion string) (*RawExport, error) {
	if binary == "" {
		binary = "lua-language-server"
	}
	if luaVersion == "" {
		luaVersion = "LuaJIT"
	}
	tmpRoot, err := os.MkdirTemp("", "compy-api-luals-*")
	if err != nil {
		return nil, fmt.Errorf("create temp workspace: %w", err)
	}
	defer os.RemoveAll(tmpRoot)

	wsDir := filepath.Join(tmpRoot, "ws")
	outDir := filepath.Join(tmpRoot, "out")
	metaDir := filepath.Join(tmpRoot, "meta")
	logDir := filepath.Join(tmpRoot, "log")
	for _, d := range []string{wsDir, outDir, metaDir, logDir} {
		if err := os.MkdirAll(d, 0o755); err != nil {
			return nil, err
		}
	}

	expData, err := os.ReadFile(exporterPath)
	if err != nil {
		return nil, fmt.Errorf("read exporter %s: %w", exporterPath, err)
	}
	if err := os.WriteFile(filepath.Join(wsDir, "export.lua"), expData, 0o644); err != nil {
		return nil, err
	}

	luarc := map[string]any{
		"docScriptPath":          "/export.lua",
		"workspace.ignoreDir":    []string{"export.lua"},
		"workspace.library":      []string{},
		"workspace.checkThirdParty": false,
		"runtime.version":        luaVersion,
		"diagnostics.enable":     false,
	}
	luarcBytes, _ := json.MarshalIndent(luarc, "", "  ")
	if err := os.WriteFile(filepath.Join(wsDir, ".luarc.json"), append(luarcBytes, '\n'), 0o644); err != nil {
		return nil, err
	}

	for _, rel := range relFiles {
		src := filepath.Join(repoRoot, filepath.FromSlash(rel))
		dst := filepath.Join(wsDir, "stubs", filepath.FromSlash(rel))
		if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
			return nil, err
		}
		data, err := os.ReadFile(src)
		if err != nil {
			return nil, fmt.Errorf("read stub %s: %w", rel, err)
		}
		if err := os.WriteFile(dst, data, 0o644); err != nil {
			return nil, err
		}
	}

	cmd := exec.Command(
		binary,
		"--doc="+wsDir,
		"--doc_out_path="+outDir,
		"--metapath="+metaDir,
		"--logpath="+logDir,
	)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	if err := cmd.Run(); err != nil {
		return nil, fmt.Errorf("lua-language-server --doc failed: %w\nstdout: %s\nstderr: %s", err, stdout.String(), stderr.String())
	}

	rawPath := filepath.Join(outDir, "raw-export.json")
	rawBytes, err := os.ReadFile(rawPath)
	if err != nil {
		return nil, fmt.Errorf("read raw export %s: %w\nstdout: %s\nstderr: %s", rawPath, err, stdout.String(), stderr.String())
	}

	// Lua's json.encode encodes empty Lua arrays as `{}`; normalize empty objects
	// on array fields using a small helper decoder or standard JSON unmarshaling.
	rawBytes = normalizeLuaEmptyArrays(rawBytes)

	var exp RawExport
	if err := json.Unmarshal(rawBytes, &exp); err != nil {
		return nil, fmt.Errorf("decode raw-export.json: %w", err)
	}
	if exp.Format != "compy-api-raw-export/v1" {
		return nil, fmt.Errorf("unexpected raw-export format %q", exp.Format)
	}
	return &exp, nil
}

// normalizeLuaEmptyArrays converts `{}` to `[]` for known array-valued keys
// produced by LuaLS's json.encode (since empty Lua tables serialize as `{}`).
func normalizeLuaEmptyArrays(in []byte) []byte {
	arrayKeys := []string{
		`"files":{}`,
		`"errors":{}`,
		`"comments":{}`,
		`"blankLines":{}`,
		`"decls":{}`,
		`"types":{}`,
		`"locals":{}`,
		`"returns":{}`,
		`"params":{}`,
		`"generics":{}`,
		`"extraParamDocs":{}`,
		`"overloads":{}`,
		`"fields":{}`,
		`"extends":{}`,
		`"entries":{}`,
		`"args":{}`,
		`"path":{}`,
		`"aliasPath":{}`,
	}
	s := string(in)
	for _, k := range arrayKeys {
		s = strings.ReplaceAll(s, k, strings.TrimSuffix(k, "{}")+"[]")
	}
	return []byte(s)
}

// CheckResult holds diagnostics from running `lua-language-server --check`.
type CheckResult struct {
	Diagnostics map[string][]CheckDiagnostic
}

type CheckDiagnostic struct {
	Code     string `json:"code"`
	Message  string `json:"message"`
	Severity int    `json:"severity"`
	Range    struct {
		Start struct {
			Line      int `json:"line"`
			Character int `json:"character"`
		} `json:"start"`
	} `json:"range"`
}

// RunCheck runs `lua-language-server --check` on a workspace directory (used for
// editor definition library verification in tests and validation).
func RunCheck(binary, wsDir string) (*CheckResult, error) {
	if binary == "" {
		binary = "lua-language-server"
	}
	tmpRoot, err := os.MkdirTemp("", "compy-api-check-*")
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(tmpRoot)

	outPath := filepath.Join(tmpRoot, "check.json")
	metaDir := filepath.Join(tmpRoot, "meta")
	logDir := filepath.Join(tmpRoot, "log")
	_ = os.MkdirAll(metaDir, 0o755)
	_ = os.MkdirAll(logDir, 0o755)

	cmd := exec.Command(
		binary,
		"--check="+wsDir,
		"--checklevel=Warning",
		"--check_format=json",
		"--check_out_path="+outPath,
		"--metapath="+metaDir,
		"--logpath="+logDir,
	)
	var stdout, stderr bytes.Buffer
	cmd.Stdout = &stdout
	cmd.Stderr = &stderr
	runErr := cmd.Run()
	data, err := os.ReadFile(outPath)
	if err != nil {
		if runErr != nil {
			return nil, fmt.Errorf("lua-language-server --check failed: %w\nstdout: %s\nstderr: %s", runErr, stdout.String(), stderr.String())
		}
		return nil, fmt.Errorf("read check.json: %w", err)
	}
	// LuaLS writes `[]` when there are zero diagnostics, or an object mapping URI -> []CheckDiagnostic.
	trimmed := bytes.TrimSpace(data)
	res := &CheckResult{Diagnostics: make(map[string][]CheckDiagnostic)}
	if bytes.Equal(trimmed, []byte("[]")) || bytes.Equal(trimmed, []byte("{}")) || len(trimmed) == 0 {
		return res, nil
	}
	if err := json.Unmarshal(trimmed, &res.Diagnostics); err != nil {
		return nil, fmt.Errorf("decode check.json: %w", err)
	}
	return res, nil
}
