package render

import (
	"strings"
	"testing"

	"compy-ide/util/api/internal/contract"
	"compy-ide/util/api/internal/luals"
	"compy-ide/util/api/internal/luapkg"
	"compy-ide/util/api/internal/metadata"
)

func TestEscapePipesInTableCells(t *testing.T) {
	got := formatTableCodeCell(`string | integer | nil`)
	want := "`string \\| integer \\| nil`"
	if got != want {
		t.Fatalf("formatTableCodeCell mismatch: got %q, want %q", got, want)
	}
	// Already escaped pipe must not double-escape.
	if got2 := escapeTablePipes(`a \| b | c`); got2 != `a \| b \| c` {
		t.Fatalf("escapeTablePipes double-escaped: %q", got2)
	}
}

func TestFormatProseBlockWrappingAndLists(t *testing.T) {
	raw := "This is a long introductory prose sentence that intentionally exceeds eighty columns so the renderer wraps it cleanly at word boundaries without breaking `inline code spans`.\n- First item that is also quite long and needs wrapping onto a properly indented continuation line.\n- Second item.\nFollow-up paragraph right after list.\n\n```lua\nlocal very_long_code_line = \"this line inside a fenced code block must never be wrapped even past eighty columns\"\n```"
	out := formatProseBlock(raw)

	inCode := false
	for _, line := range strings.Split(out, "\n") {
		if strings.HasPrefix(line, "```") {
			inCode = !inCode
			continue
		}
		if inCode {
			continue
		}
		if len(line) > 80 {
			t.Errorf("prose line exceeded 80 columns (%d): %q", len(line), line)
		}
	}
	if !strings.Contains(out, "\n\n- First item") {
		t.Errorf("expected blank line inserted before list (MD032), got:\n%s", out)
	}
	if !strings.Contains(out, "- Second item.\n\nFollow-up") {
		t.Errorf("expected blank line inserted after list (MD032), got:\n%s", out)
	}
	if !strings.Contains(out, "`inline code spans`") {
		t.Errorf("inline code span was split across lines:\n%s", out)
	}
	if !strings.Contains(out, `local very_long_code_line = "this line inside a fenced code block must never be wrapped even past eighty columns"`) {
		t.Errorf("fenced code block was altered:\n%s", out)
	}
}

func TestRenderMarkdownCleanPublicOutputAndEscapedUnions(t *testing.T) {
	m := &luapkg.Manifest{
		Format: "compy-api/v1",
		Name:   "sample",
		Title:  "Sample API",
	}
	unionType := luals.TypeExpr{
		Kind: "union",
		Types: []luals.TypeExpr{
			{Kind: "name", Name: "string"},
			{Kind: "name", Name: "integer"},
		},
	}
	c := &contract.Contract{
		Format:  contract.ContractFormat,
		Surface: "sample.api",
		Profile: contract.ProfileInfo{ID: "default"},
		Verification: contract.VerificationReport{
			Mode:               "draft",
			Status:             "unverified",
			RuntimeConformance: "not-run",
		},
		Exports: []contract.ExportRoot{{Kind: "global", Name: "_G"}},
		Entries: []contract.Entry{
			{
				ID:         "sample.api:global:_G:draw",
				Surface:    "sample.api",
				ExportRoot: contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:       "draw",
				Name:       "draw",
				Kind:       "function",
				Anchor:     "sample-api-global-draw",
				Profiles:   []string{"extended"},
				Replaces:   "upstream:draw",
				CallForms: []contract.CallForm{
					{
						Case:     "default",
						Profiles: []string{"extended"},
						Params: []contract.Param{
							{Name: "value", Type: unionType, Description: "Accepts `a | b`."},
						},
						Returns: []contract.Return{
							{Position: 1, Name: "res", Type: unionType},
						},
						Description: "Draw a value.",
					},
				},
			},
		},
	}
	bundle := &contract.SurfaceBundle{
		SurfaceID:     "sample.api",
		AllProfileIDs: []string{"default", "extended"},
		Full:          c,
		ByProfile: map[string]*contract.Contract{
			"default":  {Profile: contract.ProfileInfo{ID: "default"}},
			"extended": {Profile: contract.ProfileInfo{ID: "extended", Features: []string{"extra"}}},
		},
	}

	md := RenderMarkdown(m, []*contract.SurfaceBundle{bundle})

	// Must escape union pipes in table cells (both type column and description column).
	if !strings.Contains(md, "| `value` | `string \\| integer` | — | Accepts `a \\| b`. |") {
		t.Errorf("expected escaped union pipes in param table row, got:\n%s", md)
	}
	if !strings.Contains(md, "| 1 | `res` | `string \\| integer` | — |") {
		t.Errorf("expected escaped union pipes in return table row, got:\n%s", md)
	}
	// Must have blank line between anchor and heading.
	if !strings.Contains(md, "<a id=\"sample-api-global-draw\"></a>\n\n#### `draw`") {
		t.Errorf("expected blank line between anchor and heading, got:\n%s", md)
	}
	// Must keep Availability, notation explanation, and text-fenced signatures;
	// omit developer-only badges and emphasis-only headings.
	if !strings.Contains(md, "Availability: `extended`.") {
		t.Errorf("expected reader Availability line, got:\n%s", md)
	}
	if !strings.Contains(md, "Signature blocks use `function name(arg?: Type) -> ReturnType` notation") {
		t.Errorf("expected signature notation note, got:\n%s", md)
	}
	if !strings.Contains(md, "```text\nfunction draw(value: string | integer) -> res: string | integer\n```") {
		t.Errorf("expected text-fenced signature block, got:\n%s", md)
	}
	if strings.Contains(md, "```lua\nfunction draw(") {
		t.Errorf("signature pseudo-syntax must not use lua fence, got:\n%s", md)
	}
	for _, unwanted := range []string{"*Kind:", "*Members:", "Replaces:", "**Parameters**", "**Returns**", "contract.json", "unverified gap(s)"} {
		if strings.Contains(md, unwanted) {
			t.Errorf("rendered public Markdown must not contain developer clutter %q", unwanted)
		}
	}
}

func TestLongFailureMessageAndNonCallableFieldFences(t *testing.T) {
	exactLongErr := "The robot does not answer. Check that it is switched on, or switch it off and on again."
	m := &luapkg.Manifest{Format: "compy-api/v1", Name: "fw", Title: "Firmware API"}
	c := &contract.Contract{
		Format:  contract.ContractFormat,
		Surface: "board.tpbot",
		Profile: contract.ProfileInfo{ID: "default"},
		Verification: contract.VerificationReport{
			Mode:               "draft",
			Status:             "unverified",
			RuntimeConformance: "not-run",
		},
		Exports: []contract.ExportRoot{{Kind: "global", Name: "_G"}},
		Entries: []contract.Entry{
			{
				ID:          "board.tpbot:global:_G:tpbot.setLight",
				Surface:     "board.tpbot",
				ExportRoot:  contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:        "tpbot.setLight",
				Name:        "setLight",
				Kind:        "function",
				Anchor:      "board-tpbot-global-tpbot-setlight",
				Profiles:    []string{"default"},
				Description: "Example:\n\n```lua\ntpbot.setLight(255, 0, 0)\n```",
				CallForms: []contract.CallForm{
					{
						Case:        "default",
						Profiles:    []string{"default"},
						Description: "Set the headlight color. Raises `\"The robot does not answer. Check that it is switched on, or switch it off and on again.\"` on timeout.\n\n```lua\ntpbot.setLight(255, 0, 0)\n```",
						Failures: []metadata.Failure{
							{ID: "out-of-range", Condition: "Channel out of 0..255.", Channel: "raises", Message: "out of range", Checks: []string{"c1"}},
							{ID: "robot-no-answer", Condition: "No I2C ack at address 32.", Channel: "raises", Message: exactLongErr, Checks: []string{"c2"}},
						},
					},
				},
			},
			{
				ID:         "board.tpbot:global:_G:tpbot.state",
				Surface:    "board.tpbot",
				ExportRoot: contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:       "tpbot.state",
				Name:       "state",
				Kind:       "field",
				Anchor:     "board-tpbot-global-tpbot-state",
				Profiles:   []string{"default"},
				Type:       &luals.TypeExpr{Kind: "name", Name: "string"},
			},
			{
				ID:         "board.tpbot:global:_G:MAX_SPEED",
				Surface:    "board.tpbot",
				ExportRoot: contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:       "MAX_SPEED",
				Name:       "MAX_SPEED",
				Kind:       "constant",
				Anchor:     "board-tpbot-global-max-speed",
				Profiles:   []string{"default"},
				Literal:    &contract.LiteralBox{Kind: "integer", Value: 255, Known: true},
			},
		},
	}
	bundle := &contract.SurfaceBundle{
		SurfaceID:     "board.tpbot",
		AllProfileIDs: []string{"default"},
		Full:          c,
		ByProfile:     map[string]*contract.Contract{"default": c},
	}

	md := RenderMarkdown(m, []*contract.SurfaceBundle{bundle})

	// Short message stays inline in Failures table.
	if !strings.Contains(md, "message: `out of range`") {
		t.Errorf("expected short failure message inline in table, got:\n%s", md)
	}
	// Long exact message is preserved verbatim in a fenced text block (not truncated).
	wantLongBlock := "Exact message for `robot-no-answer`:\n\n```text\n" + exactLongErr + "\n```"
	if !strings.Contains(md, wantLongBlock) {
		t.Errorf("expected faithful fenced text block for long failure message, got:\n%s", md)
	}
	// Non-callable typed field uses text fence, NOT lua fence.
	if !strings.Contains(md, "```text\ntpbot.state: string\n```") {
		t.Errorf("expected text fence for non-callable field, got:\n%s", md)
	}
	// Actual Lua literal constant and Lua example stay fenced as lua.
	if !strings.Contains(md, "```lua\nMAX_SPEED = 255\n```") {
		t.Errorf("expected lua fence for literal constant, got:\n%s", md)
	}
	if !strings.Contains(md, "```lua\ntpbot.setLight(255, 0, 0)\n```") {
		t.Errorf("expected lua fence preserved for runnable example, got:\n%s", md)
	}
	// Every prose line outside code blocks and tables must be <= 80 chars.
	inCode := false
	for _, line := range strings.Split(md, "\n") {
		if strings.HasPrefix(line, "```") {
			inCode = !inCode
			continue
		}
		if inCode || strings.HasPrefix(line, "|") || strings.HasPrefix(line, "#") || strings.HasPrefix(line, "<a ") || strings.HasPrefix(line, "<!--") {
			continue
		}
		if len(line) > 80 {
			t.Errorf("prose line exceeded 80 columns (%d): %q", len(line), line)
		}
	}
}

func TestAliasEntryRendersTypeAndFailures(t *testing.T) {
	m := &luapkg.Manifest{Format: "compy-api/v1", Name: "shapes", Title: "Shapes API"}
	c := &contract.Contract{
		Format:  contract.ContractFormat,
		Surface: "shapesticker.shapes",
		Profile: contract.ProfileInfo{ID: "default"},
		Verification: contract.VerificationReport{
			Mode:               "draft",
			Status:             "unverified",
			RuntimeConformance: "not-run",
		},
		Exports: []contract.ExportRoot{{Kind: "global", Name: "_G"}},
		Entries: []contract.Entry{
			{
				ID:          "shapesticker.shapes:global:_G:line",
				Surface:     "shapesticker.shapes",
				ExportRoot:  contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:        "line",
				Name:        "line",
				Kind:        "alias",
				Anchor:      "shapesticker-shapes-global-line",
				Profiles:    []string{"default"},
				AliasOf:     "gfx.line",
				Description: "Draw connected straight line segments.",
				Type: &luals.TypeExpr{
					Kind: "function",
					FuncArgs: []luals.TypeFuncArg{
						{Name: "points", Type: luals.TypeExpr{Kind: "array", Element: &luals.TypeExpr{Kind: "name", Name: "number"}}},
					},
				},
				Failures: []metadata.Failure{
					{
						ID:        "shapes.line.invalid-args",
						Condition: "Fewer than two points or non-number coordinates.",
						Channel:   "raises",
						Checks:    []string{"shapes.line.invalid-args"},
					},
				},
			},
		},
	}
	bundle := &contract.SurfaceBundle{
		SurfaceID:     "shapesticker.shapes",
		AllProfileIDs: []string{"default"},
		Full:          c,
		ByProfile:     map[string]*contract.Contract{"default": c},
	}

	md := RenderMarkdown(m, []*contract.SurfaceBundle{bundle})
	for _, want := range []string{
		"```text\nline: fun(points: number[])\n```",
		"Alias of `gfx.line` (same runtime object).",
		"Failures:",
		"`shapes.line.invalid-args`",
		"Fewer than two points or non-number coordinates.",
	} {
		if !strings.Contains(md, want) {
			t.Errorf("alias Markdown missing %q:\n%s", want, md)
		}
	}
}
