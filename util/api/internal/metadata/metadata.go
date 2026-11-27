package metadata

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"strings"

	"compy-ide/util/api/internal/luals"
)

// Kind identifies which structured metadata comment form appeared.
type Kind string

const (
	KindEntry Kind = "api"
	KindField Kind = "api.field"
	KindParam Kind = "api.param"
)

// OptionalValue distinguishes an omitted JSON key from an explicit JSON `null`
// (which represents Lua `nil`).
type OptionalValue struct {
	Set   bool `json:"-"`
	Value any  `json:"value"`
}

func (o *OptionalValue) UnmarshalJSON(data []byte) error {
	o.Set = true
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.UseNumber()
	if err := dec.Decode(&o.Value); err != nil {
		return err
	}
	return nil
}

type Failure struct {
	ID        string   `json:"id"`
	Condition string   `json:"condition"`
	Channel   string   `json:"channel"`
	Checks    []string `json:"checks"`
	Code      string   `json:"code,omitempty"`
	Message   string   `json:"message,omitempty"`
}

type Parsed struct {
	CommentKind Kind
	File        string
	Line        int
	Column      int
	EndLine     int

	Kind     string         `json:"kind,omitempty"`
	Profiles []string       `json:"profiles,omitempty"`
	Default  OptionalValue  `json:"default,omitempty"`
	Initial  OptionalValue  `json:"initial,omitempty"`
	Case     string         `json:"case,omitempty"`
	Checks   []string       `json:"checks,omitempty"`
	Failures []Failure      `json:"failures,omitempty"`
	Members  string         `json:"members,omitempty"`
	Fixture  string         `json:"fixture,omitempty"`
	Replaces string         `json:"replaces,omitempty"`
	Attached bool           `json:"-"`
}

var validEntryKinds = map[string]bool{
	"namespace":  true,
	"function":   true,
	"method":     true,
	"callback":   true,
	"field":      true,
	"constant":   true,
	"enum":       true,
	"collection": true,
}

var validChannels = map[string]bool{
	"raises":   true,
	"returns":  true,
	"callback": true,
	"device":   true,
}

var validMembers = map[string]bool{
	"closed":  true,
	"indexed": true,
}

// ParseFileComments extracts and strictly validates all `-- api*` metadata comments
// from LuaLS's parsed state.comms. Any malformed prefix, JSON error, unknown key,
// or invalid value fails immediately with file:line:column.
func ParseFileComments(file string, comments []luals.RawComment) ([]*Parsed, error) {
	var out []*Parsed
	for _, c := range comments {
		// LuaLS strips the leading `--`. Doc comments (`---`) start with `-`.
		if c.Type != "comment.short" {
			// Check if someone mistakenly put api metadata in a block comment.
			trim := strings.TrimSpace(c.Text)
			if strings.HasPrefix(trim, "api:") || strings.HasPrefix(trim, "api.") {
				return nil, fmt.Errorf("%s:%d:%d: api metadata must be a single-line '-- api:' comment, not a block comment", file, c.Line, c.Column)
			}
			continue
		}
		if strings.HasPrefix(c.Text, "-") {
			// Triple-dash doc comment `---...`. Reject `--- api:` as misuse so metadata is never silently ignored as prose.
			afterDash := strings.TrimSpace(c.Text[1:])
			if strings.HasPrefix(afterDash, "api:") || strings.HasPrefix(afterDash, "api.field:") || strings.HasPrefix(afterDash, "api.param:") {
				return nil, fmt.Errorf("%s:%d:%d: metadata comment must use two dashes ('-- api:'), not '---'", file, c.Line, c.Column)
			}
			continue
		}

		trimmed := strings.TrimSpace(c.Text)
		if !isApiCandidate(trimmed) {
			continue
		}

		var ckind Kind
		var payload string
		switch {
		case strings.HasPrefix(trimmed, "api:"):
			ckind = KindEntry
			payload = strings.TrimSpace(trimmed[len("api:"):])
		case strings.HasPrefix(trimmed, "api.field:"):
			ckind = KindField
			payload = strings.TrimSpace(trimmed[len("api.field:"):])
		case strings.HasPrefix(trimmed, "api.param:"):
			ckind = KindParam
			payload = strings.TrimSpace(trimmed[len("api.param:"):])
		default:
			return nil, fmt.Errorf("%s:%d:%d: unknown api metadata prefix in %q (expected '-- api:', '-- api.field:', or '-- api.param:')", file, c.Line, c.Column, trimmed)
		}

		p, err := decodePayload(file, c.Line, c.Column, c.EndLine, ckind, payload)
		if err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, nil
}

func isApiCandidate(trimmed string) bool {
	if trimmed == "api" {
		return true
	}
	if strings.HasPrefix(trimmed, "api:") || strings.HasPrefix(trimmed, "api.") {
		return true
	}
	return false
}

func decodePayload(file string, line, col, endLine int, ckind Kind, payload string) (*Parsed, error) {
	if payload == "" || payload[0] != '{' {
		return nil, fmt.Errorf("%s:%d:%d: -- %s: payload must be a JSON object", file, line, col, ckind)
	}

	// First pass: verify raw JSON is an object and check allowed keys per comment kind.
	var rawMap map[string]json.RawMessage
	decMap := json.NewDecoder(strings.NewReader(payload))
	if err := decMap.Decode(&rawMap); err != nil {
		return nil, fmt.Errorf("%s:%d:%d: invalid JSON in -- %s: %w", file, line, col, ckind, err)
	}
	var trailing any
	if err := decMap.Decode(&trailing); err != io.EOF {
		return nil, fmt.Errorf("%s:%d:%d: trailing characters after JSON object in -- %s:", file, line, col, ckind)
	}
	if rawMap == nil {
		return nil, fmt.Errorf("%s:%d:%d: -- %s: payload must be a JSON object", file, line, col, ckind)
	}

	allowed := allowedKeysFor(ckind)
	for k := range rawMap {
		if !allowed[k] {
			return nil, fmt.Errorf("%s:%d:%d: unknown metadata key %q in -- %s:", file, line, col, k, ckind)
		}
	}

	// Second pass: decode typed struct with DisallowUnknownFields (also validates failure sub-objects).
	type rawDTO struct {
		Kind     *string        `json:"kind"`
		Profiles *[]string      `json:"profiles"`
		Default  OptionalValue  `json:"default"`
		Initial  OptionalValue  `json:"initial"`
		Case     *string        `json:"case"`
		Checks   *[]string      `json:"checks"`
		Failures *[]Failure     `json:"failures"`
		Members  *string        `json:"members"`
		Fixture  *string        `json:"fixture"`
		Replaces *string        `json:"replaces"`
	}
	var dto rawDTO
	dec := json.NewDecoder(strings.NewReader(payload))
	dec.DisallowUnknownFields()
	if err := dec.Decode(&dto); err != nil {
		return nil, fmt.Errorf("%s:%d:%d: invalid metadata value in -- %s: %w", file, line, col, ckind, err)
	}

	p := &Parsed{
		CommentKind: ckind,
		File:        file,
		Line:        line,
		Column:      col,
		EndLine:     endLine,
		Default:     dto.Default,
		Initial:     dto.Initial,
	}

	if dto.Kind != nil {
		if !validEntryKinds[*dto.Kind] {
			return nil, fmt.Errorf("%s:%d:%d: invalid kind %q in -- %s:", file, line, col, *dto.Kind, ckind)
		}
		p.Kind = *dto.Kind
	}
	if dto.Profiles != nil {
		if len(*dto.Profiles) == 0 {
			return nil, fmt.Errorf("%s:%d:%d: profiles must be a non-empty array", file, line, col)
		}
		seen := make(map[string]bool)
		for _, id := range *dto.Profiles {
			if strings.TrimSpace(id) == "" {
				return nil, fmt.Errorf("%s:%d:%d: profiles contains an empty profile ID", file, line, col)
			}
			if seen[id] {
				return nil, fmt.Errorf("%s:%d:%d: duplicate profile ID %q in profiles", file, line, col, id)
			}
			seen[id] = true
		}
		p.Profiles = *dto.Profiles
	}
	if dto.Case != nil {
		if strings.TrimSpace(*dto.Case) == "" {
			return nil, fmt.Errorf("%s:%d:%d: case must be a non-empty string", file, line, col)
		}
		p.Case = *dto.Case
	}
	if dto.Checks != nil {
		if len(*dto.Checks) == 0 {
			return nil, fmt.Errorf("%s:%d:%d: checks must be a non-empty array", file, line, col)
		}
		for _, id := range *dto.Checks {
			if strings.TrimSpace(id) == "" {
				return nil, fmt.Errorf("%s:%d:%d: checks contains an empty scenario ID", file, line, col)
			}
		}
		p.Checks = *dto.Checks
	}
	if dto.Failures != nil {
		if len(*dto.Failures) == 0 {
			return nil, fmt.Errorf("%s:%d:%d: failures must be a non-empty array", file, line, col)
		}
		seenFail := make(map[string]bool)
		for i, f := range *dto.Failures {
			if strings.TrimSpace(f.ID) == "" {
				return nil, fmt.Errorf("%s:%d:%d: failures[%d].id must be a non-empty string", file, line, col, i)
			}
			if seenFail[f.ID] {
				return nil, fmt.Errorf("%s:%d:%d: duplicate failure id %q", file, line, col, f.ID)
			}
			seenFail[f.ID] = true
			if strings.TrimSpace(f.Condition) == "" {
				return nil, fmt.Errorf("%s:%d:%d: failures[%d].condition must be a non-empty string", file, line, col, i)
			}
			if !validChannels[f.Channel] {
				return nil, fmt.Errorf("%s:%d:%d: failures[%d].channel %q must be raises, returns, callback, or device", file, line, col, i, f.Channel)
			}
			if len(f.Checks) == 0 {
				return nil, fmt.Errorf("%s:%d:%d: failures[%d].checks must be a non-empty array", file, line, col, i)
			}
			for _, cid := range f.Checks {
				if strings.TrimSpace(cid) == "" {
					return nil, fmt.Errorf("%s:%d:%d: failures[%d].checks contains an empty scenario ID", file, line, col, i)
				}
			}
		}
		p.Failures = *dto.Failures
	}
	if dto.Members != nil {
		if !validMembers[*dto.Members] {
			return nil, fmt.Errorf("%s:%d:%d: members %q must be 'closed' or 'indexed'", file, line, col, *dto.Members)
		}
		p.Members = *dto.Members
	}
	if dto.Fixture != nil {
		if strings.TrimSpace(*dto.Fixture) == "" {
			return nil, fmt.Errorf("%s:%d:%d: fixture must be a non-empty string", file, line, col)
		}
		p.Fixture = *dto.Fixture
	}
	if dto.Replaces != nil {
		if strings.TrimSpace(*dto.Replaces) == "" {
			return nil, fmt.Errorf("%s:%d:%d: replaces must be a non-empty string", file, line, col)
		}
		p.Replaces = *dto.Replaces
	}

	return p, nil
}

func allowedKeysFor(k Kind) map[string]bool {
	switch k {
	case KindEntry:
		return map[string]bool{
			"kind": true, "profiles": true, "default": true, "initial": true,
			"case": true, "checks": true, "failures": true, "members": true,
			"fixture": true, "replaces": true,
		}
	case KindField:
		return map[string]bool{
			"kind": true, "profiles": true, "default": true, "initial": true,
			"checks": true, "failures": true, "members": true, "fixture": true,
		}
	case KindParam:
		return map[string]bool{
			"default": true, "checks": true,
		}
	default:
		return map[string]bool{}
	}
}
