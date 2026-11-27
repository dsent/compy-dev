package compare

import (
	"encoding/json"
	"testing"

	"compy-ide/util/api/internal/contract"
)

func sampleContract() (*contract.Contract, []byte) {
	c := &contract.Contract{
		Format:  contract.ContractFormat,
		Surface: "ide.project",
		Profile: contract.ProfileInfo{ID: "default"},
		Entries: []contract.Entry{
			{
				ID:         "ide.project:global:_G:compy",
				Surface:    "ide.project",
				ExportRoot: contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:       "compy",
				Name:       "compy",
				Kind:       "namespace",
				Members:    "closed",
			},
			{
				ID:         "ide.project:global:_G:compy.screen",
				Surface:    "ide.project",
				ExportRoot: contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:       "compy.screen",
				Name:       "screen",
				ParentPath: "compy",
				Kind:       "namespace",
				Members:    "closed",
			},
			{
				ID:         "ide.project:global:_G:compy.screen.getMode",
				Surface:    "ide.project",
				ExportRoot: contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:       "compy.screen.getMode",
				Name:       "getMode",
				ParentPath: "compy.screen",
				Kind:       "function",
				CallForms:  []contract.CallForm{{Case: "default", Checks: []string{"screen.get-mode"}}},
			},
			{
				ID:         "ide.project:global:_G:tty",
				Surface:    "ide.project",
				ExportRoot: contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:       "tty",
				Name:       "tty",
				Kind:       "alias",
				AliasOf:    "compy.terminal",
			},
			{
				ID:         "ide.project:global:_G:_VERSION",
				Surface:    "ide.project",
				ExportRoot: contract.ExportRoot{Kind: "global", Name: "_G"},
				Path:       "_VERSION",
				Name:       "_VERSION",
				Kind:       "constant",
				Literal:    &contract.LiteralBox{Kind: "string", Value: "Lua 5.1", Known: true},
			},
		},
	}
	b, _ := json.Marshal(c)
	return c, b
}

func passingSnapshot() ObservedSnapshot {
	return ObservedSnapshot{
		Surface:       "ide.project",
		Profile:       "default",
		BuildIdentity: BuildIdentity{Runner: "device", BuildID: "20261127-test", Debug: false},
		Scopes: map[string]ObservedScope{
			"_G":           {Complete: true, Members: map[string]string{"compy": "table", "tty": "table", "_VERSION": "string"}},
			"compy":        {Complete: true, Members: map[string]string{"screen": "table"}},
			"compy.screen": {Complete: true, Members: map[string]string{"getMode": "function"}},
		},
		Aliases:   map[string]ObservedAlias{"tty": {Target: "compy.terminal", Identical: true}},
		Constants: map[string]any{"_VERSION": "Lua 5.1"},
		Scenarios: []ObservedScenario{{ID: "screen.get-mode", Status: "passed"}},
	}
}

func TestComparePositiveAndNegativeControls(t *testing.T) {
	c, raw := sampleContract()

	// Positive control
	res, err := Compare(c, raw, passingSnapshot())
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if res.Status != "passed" {
		t.Fatalf("expected passed, got %s (%+v)", res.Status, res.Differences)
	}

	// Negative 1: missing expected member
	obs := passingSnapshot()
	delete(obs.Scopes["compy.screen"].Members, "getMode")
	res, _ = Compare(c, raw, obs)
	if res.Status != "failed" || res.Summary.MissingMembers != 1 {
		t.Fatalf("expected missing member failure, got %+v", res.Summary)
	}

	// Negative 2: extra undeclared member
	obs = passingSnapshot()
	obs.Scopes["compy.screen"].Members["secretHelper"] = "function"
	res, _ = Compare(c, raw, obs)
	if res.Status != "failed" || res.Summary.ExtraMembers != 1 {
		t.Fatalf("expected extra member failure, got %+v", res.Summary)
	}

	// Negative 3: wrong kind
	obs = passingSnapshot()
	obs.Scopes["compy.screen"].Members["getMode"] = "number"
	res, _ = Compare(c, raw, obs)
	if res.Status != "failed" || res.Summary.KindMismatches != 1 {
		t.Fatalf("expected kind mismatch failure, got %+v", res.Summary)
	}

	// Negative 4: wrong constant value
	obs = passingSnapshot()
	obs.Constants["_VERSION"] = "Lua 5.4"
	res, _ = Compare(c, raw, obs)
	if res.Status != "failed" || res.Summary.ConstantMismatches != 1 {
		t.Fatalf("expected constant mismatch failure, got %+v", res.Summary)
	}

	// Negative 5: wrong alias identity
	obs = passingSnapshot()
	obs.Aliases["tty"] = ObservedAlias{Target: "compy.terminal", Identical: false}
	res, _ = Compare(c, raw, obs)
	if res.Status != "failed" || res.Summary.AliasMismatches != 1 {
		t.Fatalf("expected alias mismatch failure, got %+v", res.Summary)
	}

	// Negative 6: required scenario not run -> incomplete (never pass!)
	obs = passingSnapshot()
	obs.Scenarios = nil
	res, _ = Compare(c, raw, obs)
	if res.Status != "incomplete" || res.Summary.CoverageGaps != 1 {
		t.Fatalf("expected incomplete coverage gap, got status=%s summary=%+v", res.Status, res.Summary)
	}

	// Negative 7: DEBUG=true rejected
	obs = passingSnapshot()
	obs.BuildIdentity.Debug = true
	res, _ = Compare(c, raw, obs)
	if res.Status != "failed" {
		t.Fatalf("expected failure for DEBUG=true, got %s", res.Status)
	}

	// Negative 8: unexpanded link-only upstream import (Resolved=false) MUST NOT pass!
	cUnexp, _ := sampleContract()
	cUnexp.Imports = []contract.ImportInfo{
		{Dependency: "love-11.5", Surface: "love.graphics", Modules: []string{"love"}, Resolved: false},
	}
	rawUnexp, _ := json.Marshal(cUnexp)
	res, err = Compare(cUnexp, rawUnexp, passingSnapshot())
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if res.Status == "passed" || res.Summary.UnresolvedImports != 1 || res.Summary.CoverageGaps == 0 {
		t.Fatalf("compare must never pass with unexpanded upstream imports: status=%s summary=%+v", res.Status, res.Summary)
	}

	// Negative 9: unverified draft contract MUST NOT pass!
	cDraft, _ := sampleContract()
	cDraft.Verification = contract.VerificationReport{Mode: "draft", Status: "unverified"}
	rawDraft, _ := json.Marshal(cDraft)
	res, _ = Compare(cDraft, rawDraft, passingSnapshot())
	if res.Status == "passed" || res.Summary.CoverageGaps == 0 {
		t.Fatalf("compare must never pass on an unverified draft contract: status=%s summary=%+v", res.Status, res.Summary)
	}

	// Negative 10: unrun TypeDef field/method scenario MUST NOT pass!
	cTypeCheck, _ := sampleContract()
	cTypeCheck.Types = []contract.TypeDef{
		{
			ID:   "ide.project:type:InputConfig",
			Name: "InputConfig",
			Kind: "class",
			Fields: []contract.Field{
				{Name: "clearonsubmit", Checks: []string{"input.clearonsubmit"}},
			},
		},
	}
	rawTC, _ := json.Marshal(cTypeCheck)
	res, _ = Compare(cTypeCheck, rawTC, passingSnapshot())
	if res.Status != "incomplete" || res.Summary.CoverageGaps == 0 {
		t.Fatalf("compare must report missing TypeDef field scenario as incomplete: status=%s summary=%+v", res.Status, res.Summary)
	}
}
