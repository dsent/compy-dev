package contract

import (
	"fmt"
	"sort"
	"strconv"
	"strings"

	"compy-ide/util/api/internal/luals"
	"compy-ide/util/api/internal/metadata"
)

const ContractFormat = "compy-api-contract/v1"

// Contract is the versioned, deterministic normalized API contract for one
// surface + profile pair.
type Contract struct {
	Format       string             `json:"format"`
	Package      PackageInfo        `json:"package"`
	Surface      string             `json:"surface"`
	SurfaceTitle string             `json:"surfaceTitle,omitempty"`
	SurfaceDesc  string             `json:"surfaceDescription,omitempty"`
	Profile      ProfileInfo        `json:"profile"`
	Provenance   Provenance         `json:"provenance"`
	Verification VerificationReport `json:"verification"`
	Exports      []ExportRoot       `json:"exports"`
	Imports      []ImportInfo       `json:"imports"`
	Entries      []Entry            `json:"entries"`
	Types        []TypeDef          `json:"types"`
}

type PackageInfo struct {
	Name        string `json:"name"`
	Format      string `json:"format"`
	Title       string `json:"title,omitempty"`
	Description string `json:"description,omitempty"`
}

type ProfileInfo struct {
	ID           string   `json:"id"`
	Title        string   `json:"title,omitempty"`
	Description  string   `json:"description,omitempty"`
	Runner       string   `json:"runner"`
	SetupFixture string   `json:"setupFixture"`
	Features     []string `json:"features"`
	LuaVersion   string   `json:"luaVersion"`
	Required     bool     `json:"required"`
}

type Provenance struct {
	LuaLSVersion    string            `json:"lualsVersion"`
	ExtractorFormat string            `json:"extractorFormat"`
	PackageSHA256   string            `json:"packageSha256"`
	ExporterSHA256  string            `json:"exporterSha256"`
	LockfileSHA256  string            `json:"lockfileSha256,omitempty"`
	SourceFiles     []FileDigest      `json:"sourceFiles"`
	Dependencies    []DepProvenance   `json:"dependencies"`
}

type FileDigest struct {
	Path   string `json:"path"`
	SHA256 string `json:"sha256"`
}

type DepProvenance struct {
	ID           string       `json:"id"`
	Repository   string       `json:"repository"`
	Revision     string       `json:"revision"`
	Kind         string       `json:"kind"`
	ReferenceURL string       `json:"referenceUrl,omitempty"`
	SHA256       string       `json:"sha256,omitempty"`
	Files        []FileDigest `json:"files,omitempty"`
}

type VerificationReport struct {
	Mode               string            `json:"mode"`               // "draft" | "strict"
	Status             string            `json:"status"`             // "unverified" | "contract-valid"
	RuntimeConformance string            `json:"runtimeConformance"` // "not-run"
	Registries         RegistryStatus    `json:"registries"`
	Gaps               []VerificationGap `json:"gaps"`
}

type RegistryStatus struct {
	Fixtures  string `json:"fixtures"`  // "missing" | "present"
	Scenarios string `json:"scenarios"` // "missing" | "present"
}

type VerificationGap struct {
	Kind    string `json:"kind"` // missing-registry, missing-lockfile, unresolved-fixture, unresolved-check, missing-checks, missing-description
	EntryID string `json:"entryId,omitempty"`
	Ref     string `json:"ref,omitempty"`
	Message string `json:"message"`
}

type ExportRoot struct {
	Kind       string `json:"kind"`
	Name       string `json:"name"`
	ModuleFile string `json:"moduleFile,omitempty"`
	Preload    string `json:"preload,omitempty"`
}

type ImportInfo struct {
	Dependency   string   `json:"dependency"`
	Surface      string   `json:"surface"`
	Globals      []string `json:"globals,omitempty"`
	Modules      []string `json:"modules,omitempty"`
	Files        []string `json:"files,omitempty"`
	Resolved     bool     `json:"resolved"`
	ReferenceURL string   `json:"referenceUrl,omitempty"`
	Notes        string   `json:"notes,omitempty"`
}

type SourceLoc struct {
	File      string `json:"file"`
	Line      int    `json:"line"`
	Column    int    `json:"column"`
	EndLine   int    `json:"endLine"`
	EndColumn int    `json:"endColumn"`
}

type LiteralBox struct {
	Kind    string         `json:"kind"` // string, integer, number, boolean, nil, table
	Value   any            `json:"value,omitempty"`
	Known   bool           `json:"known"`
	Entries []LiteralEntry `json:"entries,omitempty"`
}

type LiteralEntry struct {
	KeyKind     string     `json:"keyKind"`
	Key         any        `json:"key"`
	Value       LiteralBox `json:"value"`
	Description string     `json:"description,omitempty"`
}

type ValueBox struct {
	Value any `json:"value"`
}

type Param struct {
	Name        string          `json:"name"`
	Optional    bool            `json:"optional"`
	Vararg      bool            `json:"vararg"`
	Type        luals.TypeExpr  `json:"type"`
	Description string          `json:"description,omitempty"`
	Default     *ValueBox       `json:"default,omitempty"`
	Checks      []string        `json:"checks,omitempty"`
}

type Return struct {
	Position    int            `json:"position"`
	Name        string         `json:"name,omitempty"`
	Optional    bool           `json:"optional"`
	Vararg      bool           `json:"vararg"`
	Type        luals.TypeExpr `json:"type"`
	Description string         `json:"description,omitempty"`
}

type CallForm struct {
	Case        string             `json:"case"`
	Method      bool               `json:"method"`
	Receiver    string             `json:"receiver,omitempty"`
	Async       bool               `json:"async,omitempty"`
	Deprecated  bool               `json:"deprecated,omitempty"`
	Params      []Param            `json:"params"`
	Returns     []Return           `json:"returns"`
	Description string             `json:"description,omitempty"`
	Profiles    []string           `json:"profiles"`
	Checks      []string           `json:"checks,omitempty"`
	Failures    []metadata.Failure `json:"failures,omitempty"`
	Fixture     string             `json:"fixture,omitempty"`
	Source      SourceLoc          `json:"source"`
}

type EnumValue struct {
	Name        string     `json:"name"`
	KeyKind     string     `json:"keyKind"`
	Key         any        `json:"key"`
	Literal     LiteralBox `json:"literal"`
	Description string     `json:"description,omitempty"`
	Source      SourceLoc  `json:"source"`
}

type Entry struct {
	ID           string             `json:"id"`
	Surface      string             `json:"surface"`
	ExportRoot   ExportRoot         `json:"exportRoot"`
	Path         string             `json:"path"`
	Name         string             `json:"name"`
	ParentPath   string             `json:"parentPath,omitempty"`
	IndexKeyKind string             `json:"indexKeyKind,omitempty"`
	IndexKey     any                `json:"indexKey,omitempty"`
	Kind         string             `json:"kind"` // namespace, function, method, callback, field, constant, enum, collection, alias
	Anchor       string             `json:"anchor"`
	Profiles     []string           `json:"profiles"`
	Source       SourceLoc          `json:"source"`
	Description  string             `json:"description,omitempty"`
	Type         *luals.TypeExpr    `json:"type,omitempty"`
	Members      string             `json:"members,omitempty"` // closed, indexed
	KeyType      *luals.TypeExpr    `json:"keyType,omitempty"`
	ValueType    *luals.TypeExpr    `json:"valueType,omitempty"`
	CallForms    []CallForm         `json:"callForms,omitempty"`
	Literal      *LiteralBox        `json:"literal,omitempty"`
	AliasOf      string             `json:"aliasOf,omitempty"`
	Default      *ValueBox          `json:"default,omitempty"`
	Initial      *ValueBox          `json:"initial,omitempty"`
	EnumValues   []EnumValue        `json:"enumValues,omitempty"`
	Checks       []string           `json:"checks,omitempty"`
	Failures     []metadata.Failure `json:"failures,omitempty"`
	Fixture      string             `json:"fixture,omitempty"`
	Replaces     string             `json:"replaces,omitempty"`
	Provenance   string             `json:"provenance"` // owned, adapted
}

type Field struct {
	Name        string             `json:"name,omitempty"`
	IndexType   *luals.TypeExpr    `json:"indexType,omitempty"`
	Optional    bool               `json:"optional"`
	Visibility  string             `json:"visibility"`
	Kind        string             `json:"kind,omitempty"`
	Type        luals.TypeExpr     `json:"type"`
	Description string             `json:"description,omitempty"`
	Profiles    []string           `json:"profiles"`
	Default     *ValueBox          `json:"default,omitempty"`
	Initial     *ValueBox          `json:"initial,omitempty"`
	Members     string             `json:"members,omitempty"`
	Checks      []string           `json:"checks,omitempty"`
	Failures    []metadata.Failure `json:"failures,omitempty"`
	Fixture     string             `json:"fixture,omitempty"`
	Source      SourceLoc          `json:"source"`
}

type AliasChoice struct {
	Type        luals.TypeExpr `json:"type"`
	Description string         `json:"description,omitempty"`
}

type TypeMethod struct {
	Name      string     `json:"name"`
	Anchor    string     `json:"anchor"`
	CallForms []CallForm `json:"callForms"`
}

type TypeDef struct {
	ID          string             `json:"id"`
	Surface     string             `json:"surface"`
	Name        string             `json:"name"`
	Kind        string             `json:"kind"` // class, alias, enum
	Anchor      string             `json:"anchor"`
	Profiles    []string           `json:"profiles"`
	Source      SourceLoc          `json:"source"`
	Description string             `json:"description,omitempty"`
	Extends     []luals.TypeExpr   `json:"extends,omitempty"`
	Members     string             `json:"members,omitempty"`
	Target      *luals.TypeExpr    `json:"target,omitempty"`
	Choices     []AliasChoice      `json:"choices,omitempty"`
	Fields      []Field            `json:"fields,omitempty"`
	Methods     []TypeMethod       `json:"methods,omitempty"`
	EnumValues  []EnumValue        `json:"enumValues,omitempty"`
	Fixture     string             `json:"fixture,omitempty"`
	Checks      []string           `json:"checks,omitempty"`
	Failures    []metadata.Failure `json:"failures,omitempty"`
	Replaces    string             `json:"replaces,omitempty"`
}

// SurfaceBundle holds the full (unfiltered) surface model plus per-profile filtered contracts.
type SurfaceBundle struct {
	SurfaceID       string
	AllProfileIDs   []string
	Full            *Contract
	ByProfile       map[string]*Contract
}

// FormatType renders a structured TypeExpr AST deterministically in LuaCATS syntax.
func FormatType(t luals.TypeExpr) string {
	switch t.Kind {
	case "name":
		return t.Name
	case "literal":
		switch t.LiteralKind {
		case "string":
			return strconv.Quote(fmt.Sprint(t.Value))
		case "boolean":
			if b, ok := t.Value.(bool); ok && b {
				return "true"
			}
			return "false"
		case "integer":
			return formatNumber(t.Value)
		default:
			return fmt.Sprint(t.Value)
		}
	case "code":
		return "`" + t.Text + "`"
	case "array":
		if t.Element == nil {
			return "any[]"
		}
		inner := FormatType(*t.Element)
		if t.Element.Kind == "union" || t.Element.Kind == "function" {
			return "(" + inner + ")[]"
		}
		return inner + "[]"
	case "generic":
		base := "table"
		if t.Base != nil {
			base = FormatType(*t.Base)
		}
		parts := make([]string, len(t.Args))
		for i, a := range t.Args {
			parts[i] = FormatType(a)
		}
		return fmt.Sprintf("%s<%s>", base, strings.Join(parts, ", "))
	case "table":
		if t.IsTuple {
			parts := make([]string, len(t.Fields))
			for i, f := range t.Fields {
				parts[i] = FormatType(f.Type)
			}
			return "[" + strings.Join(parts, ", ") + "]"
		}
		parts := make([]string, len(t.Fields))
		for i, f := range t.Fields {
			opt := ""
			if f.Optional {
				opt = "?"
			}
			if f.Name != "" {
				parts[i] = fmt.Sprintf("%s%s: %s", f.Name, opt, FormatType(f.Type))
			} else if f.IndexType != nil {
				parts[i] = fmt.Sprintf("[%s]%s: %s", FormatType(*f.IndexType), opt, FormatType(f.Type))
			} else {
				parts[i] = FormatType(f.Type)
			}
		}
		return "{ " + strings.Join(parts, ", ") + " }"
	case "function":
		var sb strings.Builder
		if t.Async {
			sb.WriteString("async ")
		}
		sb.WriteString("fun(")
		for i, a := range t.FuncArgs {
			if i > 0 {
				sb.WriteString(", ")
			}
			if a.Vararg {
				sb.WriteString("...")
				if a.Type.Kind != "" && a.Type.Kind != "unknown" {
					sb.WriteString(": ")
					sb.WriteString(FormatType(a.Type))
				}
			} else {
				if a.Name != "" {
					sb.WriteString(a.Name)
					if a.Optional {
						sb.WriteString("?")
					}
					sb.WriteString(": ")
				}
				sb.WriteString(FormatType(a.Type))
				if a.Name == "" && a.Optional {
					sb.WriteString("?")
				}
			}
		}
		sb.WriteString(")")
		if len(t.Returns) > 0 {
			sb.WriteString(": ")
			for i, r := range t.Returns {
				if i > 0 {
					sb.WriteString(", ")
				}
				if r.Vararg {
					sb.WriteString("...")
				}
				sb.WriteString(FormatType(r.Type))
				if r.Optional {
					sb.WriteString("?")
				}
			}
		}
		return sb.String()
	case "optional":
		if t.Inner == nil {
			return "any?"
		}
		inner := FormatType(*t.Inner)
		if t.Inner.Kind == "union" || t.Inner.Kind == "function" {
			return "(" + inner + ")?"
		}
		return inner + "?"
	case "union":
		parts := make([]string, len(t.Types))
		for i, u := range t.Types {
			parts[i] = FormatType(u)
		}
		joined := strings.Join(parts, " | ")
		if t.Optional {
			return "(" + joined + ")?"
		}
		return joined
	default:
		return "any"
	}
}

func formatNumber(v any) string {
	switch n := v.(type) {
	case float64:
		if n == float64(int64(n)) {
			return strconv.FormatInt(int64(n), 10)
		}
		return strconv.FormatFloat(n, 'g', -1, 64)
	case int64:
		return strconv.FormatInt(n, 10)
	case int:
		return strconv.Itoa(n)
	default:
		return fmt.Sprint(v)
	}
}

// FormatLiteral renders a LiteralBox deterministically as Lua literal syntax.
func FormatLiteral(lit LiteralBox) string {
	if !lit.Known {
		return "(platform-defined)"
	}
	switch lit.Kind {
	case "string":
		return strconv.Quote(fmt.Sprint(lit.Value))
	case "integer", "number":
		return formatNumber(lit.Value)
	case "boolean":
		if b, ok := lit.Value.(bool); ok && b {
			return "true"
		}
		return "false"
	case "nil":
		return "nil"
	case "table":
		if len(lit.Entries) == 0 {
			return "{}"
		}
		isPureArray := true
		for i, e := range lit.Entries {
			if e.KeyKind != "integer" || formatNumber(e.Key) != strconv.Itoa(i+1) {
				isPureArray = false
				break
			}
		}
		parts := make([]string, len(lit.Entries))
		for i, e := range lit.Entries {
			if isPureArray {
				parts[i] = FormatLiteral(e.Value)
			} else if e.KeyKind == "string" {
				parts[i] = fmt.Sprintf("%s = %s", e.Key, FormatLiteral(e.Value))
			} else {
				parts[i] = fmt.Sprintf("[%s] = %s", formatNumber(e.Key), FormatLiteral(e.Value))
			}
		}
		return "{ " + strings.Join(parts, ", ") + " }"
	default:
		return fmt.Sprint(lit.Value)
	}
}

// MakeAnchor builds a deterministic, URL-safe anchor ID for Markdown headings.
func MakeAnchor(parts ...string) string {
	var clean []string
	for _, p := range parts {
		if p == "" {
			continue
		}
		var sb strings.Builder
		for _, r := range strings.ToLower(p) {
			if (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9') || r == '_' || r == '-' {
				sb.WriteRune(r)
			} else {
				sb.WriteByte('-')
			}
		}
		s := strings.Trim(sb.String(), "-")
		for strings.Contains(s, "--") {
			s = strings.ReplaceAll(s, "--", "-")
		}
		if s != "" {
			clean = append(clean, s)
		}
	}
	return strings.Join(clean, "-")
}

func sortStringsCopy(in []string) []string {
	if len(in) == 0 {
		return []string{}
	}
	cp := append([]string(nil), in...)
	sort.Strings(cp)
	return cp
}
