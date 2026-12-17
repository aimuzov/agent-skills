package main

import (
	"bytes"
	"encoding/json"
	"os"
	"strings"
	"testing"
)

func TestRules(t *testing.T) {
	instruction := "Inspect" + strings.Repeat(" part", 19)
	description := "The" + strings.Repeat(" part", 24)
	paragraph := strings.Repeat("It works. ", 6)
	for _, tc := range []struct {
		id, good, bad string
		advice        bool
	}{
		{"semicolon", "Stop. Wait.", "Stop; wait.", false},
		{"sentence-length", instruction, instruction + " now.", false},
		{"sentence-length", description, description + " works.", false},
		{"paragraph-length", paragraph, paragraph + "Stop.", false},
		{"phrasal-verb", "Start the pump.", "Turn on the pump.", false},
		{"nominalization", "Inspect the part.", "Perform an inspection.", false},
		{"marketing-adjective", "Use the new pump.", "Use the world-class pump.", false},
		{"noun-cluster", "Check the fuel pump filter.", "Check the fuel pump filter housing.", false},
		{"passive-voice", "We closed the door.", "The door was closed.", true},
		{"compound-tense", "The test failed.", "The test has failed.", true},
		{"compound-tense", "It runs.", "It is running.", true},
		{"synonym-rotation", "Open the folder. Close the folder.", "Open the folder. Close the directory.", true},
	} {
		t.Run(tc.id, func(t *testing.T) {
			if f := lint("file", tc.good, false); len(f) != 0 {
				t.Errorf("good: %+v", f)
			}
			if f := lint("file", tc.bad, false); len(f) != 1 || f[0].Rule != tc.id || f[0].Advisory != tc.advice {
				t.Errorf("bad: %+v", f)
			}
		})
	}
}

func TestExclusions(t *testing.T) {
	for _, s := range []string{
		"Check the pump, valve, pressure sensor and tank.",
		"Test fuel pump pressure.",
		"It may have failed. It could have been removed. It might be damaged.",
		"See https://example.org/a;b and `turn on;`.",
		"~~~go\nx; y\n~~~\n    turn on;",
		"```\nx; y\n```",
		"| a; | b |\n|---|---|\n| turn on | c |",
		"Проверьте насос; закройте клапан.",
		strings.Repeat("- Check it.\n", 8),
	} {
		if f := lint("file", s, false); len(f) != 0 {
			t.Errorf("%q: %+v", s, f)
		}
	}
}

func TestCommit(t *testing.T) {
	long := strings.Repeat("word ", 30)
	s := "# Skip;\r\nfeat(core)!: set up " + long + "\n\n" + long + "\n\nRefs: a;b\nSigned-off-by: turn on\n# skip;\n"
	f := lint("msg", s, true)
	if len(f) != 2 || f[0].Rule != "phrasal-verb" || f[0].Line != 2 || f[0].Col != 14 || f[1].Rule != "sentence-length" || f[1].Line != 4 {
		t.Fatalf("%+v", f)
	}
}

func TestRun(t *testing.T) {
	for _, tc := range []struct {
		args, input, contains string
		code                  int
	}{
		{"", "Café `ø`;", "<stdin>:1:9 semicolon:", 1},
		{"--disable semicolon,phrasal-verb", "Turn on;", "0 hard", 0},
		{"--baseline 1", "Stop;", "1 hard", 0},
		{"--baseline 1", "Stop; wait;", "2 hard", 1},
		{"--relaxed", "Perform an inspection.", "1 advisory", 0},
		{"--relaxed", "Turn on the pump.", "1 hard", 1},
		{"--commit-msg", "# Ignore;", "0 hard", 0},
		{"--disable typo", "", "", 2},
		{"--baseline -1", "", "", 2},
	} {
		var buf bytes.Buffer
		code, err := run(strings.Fields(tc.args), strings.NewReader(tc.input), &buf)
		if code != tc.code || !strings.Contains(buf.String(), tc.contains) || (err != nil) != (code == 2) {
			t.Errorf("%q: %d %v %s", tc.args, code, err, buf.String())
		}
	}
}

func TestFiles(t *testing.T) {
	path := t.TempDir() + "/sample"
	if err := os.WriteFile(path, []byte("Open the directory;"), 0600); err != nil {
		t.Fatal(err)
	}
	var buf bytes.Buffer
	code, err := run([]string{"--json", path, "-"}, strings.NewReader("Open the folder."), &buf)
	var r report
	if code != 1 || err != nil || json.Unmarshal(buf.Bytes(), &r) != nil || r.Hard != 1 || r.Advisory != 0 || len(r.Findings) != 1 || r.Findings[0].File != path {
		t.Fatalf("%d %v %s", code, err, buf.String())
	}
}
