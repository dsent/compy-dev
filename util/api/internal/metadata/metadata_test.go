package metadata

import (
	"strings"
	"testing"

	"compy-ide/util/api/internal/luals"
)

func TestParseFileCommentsValid(t *testing.T) {
	comms := []luals.RawComment{
		{Type: "comment.short", Text: "-Regular doc line.", Line: 1, Column: 1, EndLine: 1},
		{Type: "comment.short", Text: ` api: {"kind": "callback", "initial": null, "checks": ["cb.test"]}`, Line: 2, Column: 1, EndLine: 2},
		{Type: "comment.short", Text: ` api.field: {"default": true, "checks": ["f.test"]}`, Line: 5, Column: 1, EndLine: 5},
		{Type: "comment.short", Text: ` api.param: {"default": null}`, Line: 8, Column: 1, EndLine: 8},
	}
	parsed, err := ParseFileComments("test.d.lua", comms)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if len(parsed) != 3 {
		t.Fatalf("expected 3 metadata entries, got %d", len(parsed))
	}
	if !parsed[0].Initial.Set || parsed[0].Initial.Value != nil {
		t.Fatalf("expected explicit null initial, got %#v", parsed[0].Initial)
	}
	if parsed[0].Default.Set {
		t.Fatalf("expected omitted default to have Set=false")
	}
	if !parsed[1].Default.Set || parsed[1].Default.Value != true {
		t.Fatalf("expected default=true, got %#v", parsed[1].Default)
	}
	if !parsed[2].Default.Set || parsed[2].Default.Value != nil {
		t.Fatalf("expected param default=nil, got %#v", parsed[2].Default)
	}
}

func TestParseFileCommentsRejectsInvalid(t *testing.T) {
	cases := []struct {
		name    string
		comm    luals.RawComment
		wantSub string
	}{
		{
			name:    "unknown-key",
			comm:    luals.RawComment{Type: "comment.short", Text: ` api: {"bogus": 1}`, Line: 3, Column: 1},
			wantSub: "unknown metadata key",
		},
		{
			name:    "triple-dash",
			comm:    luals.RawComment{Type: "comment.short", Text: `- api: {"checks": ["a"]}`, Line: 4, Column: 1},
			wantSub: "two dashes",
		},
		{
			name:    "unknown-prefix",
			comm:    luals.RawComment{Type: "comment.short", Text: ` api.return: {"checks": ["a"]}`, Line: 5, Column: 1},
			wantSub: "unknown api metadata prefix",
		},
		{
			name:    "bad-channel",
			comm:    luals.RawComment{Type: "comment.short", Text: ` api: {"failures": [{"id":"x","condition":"c","channel":"magic","checks":["s"]}]}`, Line: 6, Column: 1},
			wantSub: "channel",
		},
		{
			name:    "empty-checks",
			comm:    luals.RawComment{Type: "comment.short", Text: ` api: {"checks": []}`, Line: 7, Column: 1},
			wantSub: "non-empty array",
		},
		{
			name:    "case-on-param",
			comm:    luals.RawComment{Type: "comment.short", Text: ` api.param: {"case": "x"}`, Line: 8, Column: 1},
			wantSub: "unknown metadata key",
		},
		{
			name:    "malformed-json",
			comm:    luals.RawComment{Type: "comment.short", Text: ` api: {bad}`, Line: 9, Column: 1},
			wantSub: "invalid JSON",
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			_, err := ParseFileComments("bad.d.lua", []luals.RawComment{tc.comm})
			if err == nil {
				t.Fatalf("expected error containing %q, got nil", tc.wantSub)
			}
			if !strings.Contains(err.Error(), tc.wantSub) {
				t.Fatalf("expected error containing %q, got: %v", tc.wantSub, err)
			}
		})
	}
}
