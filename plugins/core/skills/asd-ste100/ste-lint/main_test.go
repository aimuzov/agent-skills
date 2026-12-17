package main

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestRunExitCodes(t *testing.T) {
	cases := []struct {
		name  string
		args  []string
		stdin string
		code  int
		out   string
	}{
		{"clean input", nil, "Run the tests.", 0, "0 hard, 0 advisory, baseline 0: ok"},
		{"hard finding", nil, "Run the tests; commit.", 1, "<stdin>:1:14 semicolon: "},
		{"baseline allows", []string{"--baseline", "1"}, "Run the tests; commit.", 0, "1 hard, 0 advisory, baseline 1: ok"},
		{"advisory only", nil, "The file was deleted.", 0, "passive-voice: advisory: "},
		{"disable", []string{"--disable", "semicolon"}, "Run the tests; commit.", 0, "0 hard"},
		{"unknown rule", []string{"--disable", "nope"}, "", 2, ""},
		{"stdin dash", []string{"-"}, "Run the tests.", 0, "ok"},
		{"commit-msg", []string{"--commit-msg"}, "feat: add a check\n\n# set up; x\n", 0, "0 hard"},
		{"quiet hides advisory", []string{"--quiet"}, "The file was deleted.", 0, "0 hard, 1 advisory"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			var out, errb bytes.Buffer
			code := run(tc.args, strings.NewReader(tc.stdin), &out, &errb)
			if code != tc.code {
				t.Fatalf("code = %d, want %d, out=%q err=%q", code, tc.code, out.String(), errb.String())
			}
			if !strings.Contains(out.String(), tc.out) {
				t.Errorf("out = %q, want it to contain %q", out.String(), tc.out)
			}
		})
	}
}

func TestRunQuietOutput(t *testing.T) {
	var out, errb bytes.Buffer
	run([]string{"--quiet"}, strings.NewReader("The file was deleted."), &out, &errb)
	if strings.Contains(out.String(), "passive-voice") {
		t.Fatalf("quiet output has an advisory finding: %q", out.String())
	}
}

func TestRunJSON(t *testing.T) {
	var out, errb bytes.Buffer
	code := run([]string{"--json"}, strings.NewReader("Run the tests; commit. The file was deleted."), &out, &errb)
	if code != 1 {
		t.Fatalf("code = %d", code)
	}
	var got struct {
		Findings []Finding `json:"findings"`
		Summary  struct {
			Hard, Advisory, Baseline int
			Failed                   bool
		} `json:"summary"`
	}
	if err := json.Unmarshal(out.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	if got.Summary.Hard != 1 || got.Summary.Advisory != 1 || !got.Summary.Failed || len(got.Findings) != 2 {
		t.Fatalf("got %+v", got)
	}
	if got.Findings[0].Rule != RuleSemicolon || got.Findings[0].Severity != Hard {
		t.Errorf("first finding = %+v", got.Findings[0])
	}
}

func TestRunFiles(t *testing.T) {
	dir := t.TempDir()
	a := filepath.Join(dir, "a.md")
	b := filepath.Join(dir, "b.md")
	os.WriteFile(a, []byte("Set up the server.\n"), 0o644)
	os.WriteFile(b, []byte("Install the server.\n"), 0o644)
	var out, errb bytes.Buffer
	if code := run([]string{a, b}, strings.NewReader(""), &out, &errb); code != 1 {
		t.Fatalf("code = %d", code)
	}
	if !strings.Contains(out.String(), a+":1:1 phrasal-verb: ") {
		t.Errorf("out = %q", out.String())
	}
	if code := run([]string{filepath.Join(dir, "missing.md")}, strings.NewReader(""), &out, &errb); code != 2 {
		t.Errorf("missing file: code = %d, want 2", code)
	}
}
