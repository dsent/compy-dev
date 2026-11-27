package contract

import (
	"testing"

	"compy-ide/util/api/internal/luals"
)

func TestStructuralOptionalityHelpersAndFormatType(t *testing.T) {
	boolType := luals.TypeExpr{Kind: "name", Name: "boolean"}
	strType := luals.TypeExpr{Kind: "name", Name: "string"}
	intType := luals.TypeExpr{Kind: "name", Name: "integer"}

	cbRetOptBool := luals.TypeExpr{
		Kind: "function",
		Returns: []luals.TypeFuncRet{
			{Position: 1, Optional: true, Type: boolType},
		},
	}
	askkeyFn := luals.TypeExpr{
		Kind: "function",
		FuncArgs: []luals.TypeFuncArg{
			{Name: "key", Type: strType},
			{Name: "scancode", Type: strType},
			{Name: "isrepeat", Type: boolType},
		},
		Returns: []luals.TypeFuncRet{
			{Position: 1, Optional: true, Type: boolType},
		},
	}
	optCb := luals.TypeExpr{Kind: "optional", Inner: &cbRetOptBool}
	optAskkey := luals.TypeExpr{Kind: "optional", Inner: &askkeyFn}
	optStr := luals.TypeExpr{Kind: "optional", Inner: &strType}
	doubleOptStr := luals.TypeExpr{Kind: "optional", Inner: &optStr}
	optUnion := luals.TypeExpr{
		Kind:     "union",
		Optional: true,
		Types:    []luals.TypeExpr{strType, intType},
	}

	// IsOptionalType must inspect top-level structure, never nested return optionality.
	if IsOptionalType(cbRetOptBool) {
		t.Fatalf("function with optional return must not be treated as top-level optional")
	}
	if !IsOptionalType(optCb) || !IsOptionalType(optAskkey) || !IsOptionalType(optUnion) {
		t.Fatalf("expected top-level optional nodes to report IsOptionalType=true")
	}

	// StripTopOptional must unwrap only top-level optionality and preserve nested callback returns.
	if got := FormatType(StripTopOptional(cbRetOptBool)); got != "fun(): boolean?" {
		t.Fatalf("StripTopOptional corrupted non-optional callback return: got %q", got)
	}
	if got := FormatType(StripTopOptional(optCb)); got != "fun(): boolean?" {
		t.Fatalf("StripTopOptional on optional callback: got %q, want %q", got, "fun(): boolean?")
	}
	if got := FormatType(StripTopOptional(doubleOptStr)); got != "string" {
		t.Fatalf("StripTopOptional on double optional string: got %q, want %q", got, "string")
	}
	if got := FormatType(StripTopOptional(optUnion)); got != "string | integer" {
		t.Fatalf("StripTopOptional on optional union: got %q, want %q", got, "string | integer")
	}

	cases := []struct {
		name string
		got  string
		want string
	}{
		{
			name: "optional-callback-returning-optional-bool",
			got:  FormatType(optCb),
			want: "(fun(): boolean?)?",
		},
		{
			name: "askkey-shape",
			got:  FormatType(optAskkey),
			want: "(fun(key: string, scancode: string, isrepeat: boolean): boolean?)?",
		},
		{
			name: "format-optional-type-on-callback",
			got:  FormatOptionalType(cbRetOptBool, true),
			want: "(fun(): boolean?)?",
		},
		{
			name: "format-optional-type-already-optional-no-double-wrap",
			got:  FormatOptionalType(optCb, true),
			want: "(fun(): boolean?)?",
		},
		{
			name: "double-optional-primitive-collapses-to-single",
			got:  FormatType(doubleOptStr),
			want: "string?",
		},
		{
			name: "named-optional-callback-arg-with-following-arg",
			got: FormatType(luals.TypeExpr{
				Kind: "function",
				FuncArgs: []luals.TypeFuncArg{
					{Name: "cb", Optional: true, Type: cbRetOptBool},
					{Name: "x", Type: intType},
				},
			}),
			want: "fun(cb?: (fun(): boolean?), x: integer)",
		},
		{
			name: "unnamed-optional-callback-arg",
			got: FormatType(luals.TypeExpr{
				Kind: "function",
				FuncArgs: []luals.TypeFuncArg{
					{Optional: true, Type: cbRetOptBool},
				},
			}),
			want: "fun((fun(): boolean?)?)",
		},
		{
			name: "function-returning-optional-callback",
			got: FormatType(luals.TypeExpr{
				Kind: "function",
				Returns: []luals.TypeFuncRet{
					{Position: 1, Optional: true, Type: cbRetOptBool},
				},
			}),
			want: "fun(): ((fun(): boolean?)?)",
		},
		{
			name: "table-with-optional-callback-and-next-field",
			got: FormatType(luals.TypeExpr{
				Kind: "table",
				Fields: []luals.TypeTableItem{
					{Name: "cb", Optional: true, Type: cbRetOptBool},
					{Name: "label", Type: strType},
				},
			}),
			want: "{ cb?: (fun(): boolean?), label: string }",
		},
		{
			name: "array-of-optional-callback",
			got: FormatType(luals.TypeExpr{
				Kind:    "array",
				Element: &optCb,
			}),
			want: "((fun(): boolean?)?)[]",
		},
		{
			name: "optional-array-of-callbacks",
			got: FormatType(luals.TypeExpr{
				Kind: "optional",
				Inner: &luals.TypeExpr{
					Kind:    "array",
					Element: &cbRetOptBool,
				},
			}),
			want: "(fun(): boolean?)[]?",
		},
		{
			name: "union-with-callback-and-false",
			got: FormatType(luals.TypeExpr{
				Kind: "union",
				Types: []luals.TypeExpr{
					cbRetOptBool,
					{Kind: "literal", LiteralKind: "boolean", Value: false},
				},
			}),
			want: "(fun(): boolean?) | false",
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if tc.got != tc.want {
				t.Fatalf("got %q, want %q", tc.got, tc.want)
			}
		})
	}
}
