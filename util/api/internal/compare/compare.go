package compare

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"reflect"
	"sort"

	"compy-ide/util/api/internal/contract"
)

const ResultsFormat = "compy-api-results/v1"

// ObservedSnapshot is the runtime probe output consumed by the comparator.
type ObservedSnapshot struct {
	Surface       string                    `json:"surface"`
	Profile       string                    `json:"profile"`
	BuildIdentity BuildIdentity             `json:"buildIdentity"`
	Scopes        map[string]ObservedScope  `json:"scopes"`    // scopePath ("_G", "compy.screen", "easy") -> observed members
	Aliases       map[string]ObservedAlias  `json:"aliases"`   // aliasPath -> identity check result
	Constants     map[string]any            `json:"constants"` // fullPath -> observed value
	Scenarios     []ObservedScenario        `json:"scenarios"`
}

type BuildIdentity struct {
	Runner          string `json:"runner"`
	BuildID         string `json:"buildId"`
	FirmwareVersion string `json:"firmwareVersion,omitempty"`
	Debug           bool   `json:"debug"`
}

type ObservedScope struct {
	Complete bool              `json:"complete"`
	Members  map[string]string `json:"members"` // memberName -> runtime Lua type ("function", "table", "string", "number", "boolean", "nil", "userdata")
}

type ObservedAlias struct {
	Target    string `json:"target"`
	Identical bool   `json:"identical"`
}

type ObservedScenario struct {
	ID      string `json:"id"`
	Status  string `json:"status"` // "passed" | "failed" | "untested"
	Detail  string `json:"detail,omitempty"`
}

type Results struct {
	Format         string             `json:"format"`
	Surface        string             `json:"surface"`
	Profile        string             `json:"profile"`
	ContractSHA256 string             `json:"contractSha256"`
	BuildIdentity  BuildIdentity      `json:"buildIdentity"`
	Status         string             `json:"status"` // "passed" | "failed" | "incomplete"
	Summary        Summary            `json:"summary"`
	Differences    []Difference       `json:"differences"`
	Scenarios      []ObservedScenario `json:"scenarios"`
	CoverageGaps   []CoverageGap      `json:"coverageGaps"`
}

type Summary struct {
	MissingMembers     int `json:"missingMembers"`
	ExtraMembers       int `json:"extraMembers"`
	KindMismatches     int `json:"kindMismatches"`
	ConstantMismatches int `json:"constantMismatches"`
	AliasMismatches    int `json:"aliasMismatches"`
	UnresolvedImports  int `json:"unresolvedImports"`
	ScenariosPassed    int `json:"scenariosPassed"`
	ScenariosFailed    int `json:"scenariosFailed"`
	ScenariosUntested  int `json:"scenariosUntested"`
	CoverageGaps       int `json:"coverageGaps"`
}

type Difference struct {
	Kind     string `json:"kind"` // missing-member, extra-member, kind-mismatch, constant-mismatch, alias-mismatch, incomplete-scope, debug-environment
	Path     string `json:"path"`
	Expected string `json:"expected,omitempty"`
	Observed string `json:"observed,omitempty"`
	Message  string `json:"message"`
}

type CoverageGap struct {
	EntryID    string `json:"entryId"`
	ScenarioID string `json:"scenarioId"`
	Reason     string `json:"reason"`
}

// Compare evaluates runtime observations against a normalized contract and returns
// deterministic comparison results conforming to results.schema.json.
func Compare(c *contract.Contract, rawContractBytes []byte, obs ObservedSnapshot) (*Results, error) {
	if obs.Surface != c.Surface {
		return nil, fmt.Errorf("surface mismatch: contract=%q, observed=%q", c.Surface, obs.Surface)
	}
	if obs.Profile != c.Profile.ID {
		return nil, fmt.Errorf("profile mismatch: contract=%q, observed=%q", c.Profile.ID, obs.Profile)
	}

	sum := sha256.Sum256(rawContractBytes)
	res := &Results{
		Format:         ResultsFormat,
		Surface:        c.Surface,
		Profile:        c.Profile.ID,
		ContractSHA256: hex.EncodeToString(sum[:]),
		BuildIdentity:  obs.BuildIdentity,
		Differences:    []Difference{},
		Scenarios:      []ObservedScenario{},
		CoverageGaps:   []CoverageGap{},
	}

	if obs.BuildIdentity.Debug {
		res.Differences = append(res.Differences, Difference{
			Kind:    "debug-environment",
			Path:    "love.DEBUG",
			Message: "exact conformance requires DEBUG unset; observed debug environment",
		})
	}

	// Group expected entries by parent scope.
	expectedByScope := make(map[string]map[string]contract.Entry)
	indexedScopes := make(map[string]bool)
	for _, e := range c.Entries {
		if e.Members == "indexed" {
			indexedScopes[e.Path] = true
		}
		scope := e.ParentPath
		if scope == "" {
			scope = e.ExportRoot.Name
		}
		if e.ExportRoot.Kind == "module" && e.Path == e.ExportRoot.Name {
			continue
		}
		if expectedByScope[scope] == nil {
			expectedByScope[scope] = make(map[string]contract.Entry)
		}
		expectedByScope[scope][e.Name] = e
	}

	// Flag unverified contracts so compare can never certify exact conformance on a draft/gapped contract.
	if c.Verification.Status != "" && c.Verification.Status != "contract-valid" {
		res.CoverageGaps = append(res.CoverageGaps, CoverageGap{
			EntryID:    c.Surface,
			ScenarioID: "",
			Reason:     fmt.Sprintf("contract verification status is %q (%d validation gap(s)); exact conformance cannot pass", c.Verification.Status, len(c.Verification.Gaps)),
		})
	}

	// Reconcile imports: only resolved (pinned) imports supply closed expectations.
	// Unexpanded link-only imports MUST emit explicit unresolved-import gaps and
	// prevent a "passed" result.
	for _, imp := range c.Imports {
		if !imp.Resolved {
			res.Summary.UnresolvedImports++
			ref := imp.Dependency + "/" + imp.Surface
			res.Differences = append(res.Differences, Difference{
				Kind:    "unresolved-import",
				Path:    ref,
				Message: fmt.Sprintf("upstream import %q has no expanded definition files; cannot certify exact conformance of imported members", ref),
			})
			res.CoverageGaps = append(res.CoverageGaps, CoverageGap{
				EntryID:    c.Surface,
				ScenarioID: ref,
				Reason:     "unexpanded upstream import cannot be certified as a closed contract",
			})
			continue
		}
		for _, g := range imp.Globals {
			if expectedByScope["_G"] == nil {
				expectedByScope["_G"] = make(map[string]contract.Entry)
			}
			if _, exists := expectedByScope["_G"][g]; !exists {
				expectedByScope["_G"][g] = contract.Entry{Path: g, Name: g, Kind: "imported"}
			}
		}
		for _, mod := range imp.Modules {
			if expectedByScope["_G"] == nil {
				expectedByScope["_G"] = make(map[string]contract.Entry)
			}
			if _, exists := expectedByScope["_G"][mod]; !exists {
				expectedByScope["_G"][mod] = contract.Entry{Path: mod, Name: mod, Kind: "namespace"}
			}
		}
	}

	scopeNames := make([]string, 0, len(expectedByScope))
	for s := range expectedByScope {
		scopeNames = append(scopeNames, s)
	}
	sort.Strings(scopeNames)

	for _, scope := range scopeNames {
		expMembers := expectedByScope[scope]
		obsScope, ok := obs.Scopes[scope]
		if !ok {
			res.Differences = append(res.Differences, Difference{
				Kind:    "incomplete-scope",
				Path:    scope,
				Message: fmt.Sprintf("scope %q was not observed by the runtime probe", scope),
			})
			continue
		}
		if !obsScope.Complete {
			res.Differences = append(res.Differences, Difference{
				Kind:    "incomplete-scope",
				Path:    scope,
				Message: fmt.Sprintf("scope %q could not be completely inspected", scope),
			})
		}

		// Direction 1: expected -> observed.
		mNames := make([]string, 0, len(expMembers))
		for mn := range expMembers {
			mNames = append(mNames, mn)
		}
		sort.Strings(mNames)
		for _, mn := range mNames {
			ent := expMembers[mn]
			// Optional callbacks starting at nil are absent from raw table traversal.
			if ent.Kind == "callback" && ent.Initial != nil && ent.Initial.Value == nil {
				continue
			}
			obsType, found := obsScope.Members[mn]
			if !found {
				res.Summary.MissingMembers++
				res.Differences = append(res.Differences, Difference{
					Kind:     "missing-member",
					Path:     ent.Path,
					Expected: expectedLuaType(ent),
					Message:  fmt.Sprintf("expected member %q is missing from scope %q", ent.Path, scope),
				})
				continue
			}
			if wantType := expectedLuaType(ent); wantType != "" && obsType != wantType {
				res.Summary.KindMismatches++
				res.Differences = append(res.Differences, Difference{
					Kind:     "kind-mismatch",
					Path:     ent.Path,
					Expected: wantType,
					Observed: obsType,
					Message:  fmt.Sprintf("member %q expected runtime type %q, observed %q", ent.Path, wantType, obsType),
				})
			}
		}

		// Direction 2: observed -> expected (for closed scopes).
		if !indexedScopes[scope] {
			obsNames := make([]string, 0, len(obsScope.Members))
			for on := range obsScope.Members {
				obsNames = append(obsNames, on)
			}
			sort.Strings(obsNames)
			for _, on := range obsNames {
				if _, declared := expMembers[on]; !declared {
					res.Summary.ExtraMembers++
					full := on
					if scope != "_G" {
						full = scope + "." + on
					}
					res.Differences = append(res.Differences, Difference{
						Kind:     "extra-member",
						Path:     full,
						Observed: obsScope.Members[on],
						Message:  fmt.Sprintf("undeclared extra member %q (%s) observed in closed scope %q", full, obsScope.Members[on], scope),
					})
				}
			}
		}
	}

	// Check literal constant values and alias identity.
	for _, e := range c.Entries {
		if e.Kind == "constant" && e.Literal != nil && e.Literal.Known && e.Literal.Kind != "table" {
			obsVal, ok := obs.Constants[e.Path]
			if !ok {
				res.Summary.ConstantMismatches++
				res.Differences = append(res.Differences, Difference{
					Kind:     "constant-mismatch",
					Path:     e.Path,
					Expected: contract.FormatLiteral(*e.Literal),
					Message:  fmt.Sprintf("constant %q value not observed", e.Path),
				})
			} else if !valuesEqual(e.Literal.Value, obsVal) {
				res.Summary.ConstantMismatches++
				res.Differences = append(res.Differences, Difference{
					Kind:     "constant-mismatch",
					Path:     e.Path,
					Expected: fmt.Sprint(e.Literal.Value),
					Observed: fmt.Sprint(obsVal),
					Message:  fmt.Sprintf("constant %q expected %v, observed %v", e.Path, e.Literal.Value, obsVal),
				})
			}
		}
		if e.Kind == "alias" {
			oa, ok := obs.Aliases[e.Path]
			if !ok || oa.Target != e.AliasOf || !oa.Identical {
				res.Summary.AliasMismatches++
				res.Differences = append(res.Differences, Difference{
					Kind:     "alias-mismatch",
					Path:     e.Path,
					Expected: e.AliasOf,
					Observed: oa.Target,
					Message:  fmt.Sprintf("alias %q failed runtime identity check against %q", e.Path, e.AliasOf),
				})
			}
		}
	}

	// Reconcile executed scenarios against required behavior checks.
	scenByID := make(map[string]ObservedScenario, len(obs.Scenarios))
	for _, s := range obs.Scenarios {
		scenByID[s.ID] = s
		res.Scenarios = append(res.Scenarios, s)
		switch s.Status {
		case "passed":
			res.Summary.ScenariosPassed++
		case "failed":
			res.Summary.ScenariosFailed++
		default:
			res.Summary.ScenariosUntested++
		}
	}
	sort.Slice(res.Scenarios, func(i, j int) bool { return res.Scenarios[i].ID < res.Scenarios[j].ID })

	checkRequiredScenario := func(entryID string, ids []string) {
		for _, id := range ids {
			s, ok := scenByID[id]
			if !ok {
				res.CoverageGaps = append(res.CoverageGaps, CoverageGap{
					EntryID:    entryID,
					ScenarioID: id,
					Reason:     "required scenario did not run",
				})
			} else if s.Status != "passed" {
				res.CoverageGaps = append(res.CoverageGaps, CoverageGap{
					EntryID:    entryID,
					ScenarioID: id,
					Reason:     "required scenario status is " + s.Status,
				})
			}
		}
	}
	for _, e := range c.Entries {
		checkRequiredScenario(e.ID, e.Checks)
		for _, f := range e.Failures {
			checkRequiredScenario(e.ID, f.Checks)
		}
		for _, cf := range e.CallForms {
			checkRequiredScenario(e.ID, cf.Checks)
			for _, p := range cf.Params {
				checkRequiredScenario(e.ID, p.Checks)
			}
			for _, f := range cf.Failures {
				checkRequiredScenario(e.ID, f.Checks)
			}
		}
	}
	for _, td := range c.Types {
		checkRequiredScenario(td.ID, td.Checks)
		for _, f := range td.Failures {
			checkRequiredScenario(td.ID, f.Checks)
		}
		for _, fld := range td.Fields {
			checkRequiredScenario(td.ID, fld.Checks)
			for _, f := range fld.Failures {
				checkRequiredScenario(td.ID, f.Checks)
			}
		}
		for _, mth := range td.Methods {
			for _, cf := range mth.CallForms {
				checkRequiredScenario(td.ID, cf.Checks)
				for _, p := range cf.Params {
					checkRequiredScenario(td.ID, p.Checks)
				}
				for _, f := range cf.Failures {
					checkRequiredScenario(td.ID, f.Checks)
				}
			}
		}
	}
	res.Summary.CoverageGaps = len(res.CoverageGaps)

	// Overall status: no required skipped case or unresolved import counts as a pass.
	hasIncomplete := res.Summary.UnresolvedImports > 0
	hasHardFailure := res.Summary.MissingMembers > 0 || res.Summary.ExtraMembers > 0 ||
		res.Summary.KindMismatches > 0 || res.Summary.ConstantMismatches > 0 ||
		res.Summary.AliasMismatches > 0 || res.Summary.ScenariosFailed > 0
	for _, d := range res.Differences {
		if d.Kind == "incomplete-scope" || d.Kind == "unresolved-import" {
			hasIncomplete = true
		} else if d.Kind == "debug-environment" {
			hasHardFailure = true
		}
	}
	switch {
	case hasHardFailure:
		res.Status = "failed"
	case hasIncomplete || res.Summary.ScenariosUntested > 0 || res.Summary.CoverageGaps > 0:
		res.Status = "incomplete"
	default:
		res.Status = "passed"
	}
	return res, nil
}

func expectedLuaType(e contract.Entry) string {
	switch e.Kind {
	case "namespace", "enum", "collection":
		return "table"
	case "function", "method", "callback":
		return "function"
	case "constant":
		if e.Literal == nil {
			return ""
		}
		switch e.Literal.Kind {
		case "string":
			return "string"
		case "integer", "number":
			return "number"
		case "boolean":
			return "boolean"
		case "table":
			return "table"
		}
	}
	return ""
}

func valuesEqual(a, b any) bool {
	// Normalize JSON float64 vs int64 comparisons cleanly.
	ja, errA := json.Marshal(a)
	jb, errB := json.Marshal(b)
	if errA == nil && errB == nil {
		var va, vb any
		_ = json.Unmarshal(ja, &va)
		_ = json.Unmarshal(jb, &vb)
		return reflect.DeepEqual(va, vb)
	}
	return reflect.DeepEqual(a, b)
}
