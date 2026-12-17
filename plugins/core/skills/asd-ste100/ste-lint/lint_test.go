package main

import (
	"strings"
	"testing"
)

// ruleHits returns the findings of one rule.
func ruleHits(fs []Finding, rule string) []Finding {
	var out []Finding
	for _, f := range fs {
		if f.Rule == rule {
			out = append(out, f)
		}
	}
	return out
}

type ruleCase struct {
	name  string
	text  string
	want  int    // number of findings of the rule
	match string // optional: the match of the first finding
}

func runRuleCases(t *testing.T, rule string, opts Options, cases []ruleCase) {
	t.Helper()
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := ruleHits(Lint("test.md", tc.text, opts), rule)
			if len(got) != tc.want {
				t.Fatalf("%s: got %d findings, want %d: %+v", rule, len(got), tc.want, got)
			}
			if tc.match != "" && got[0].Match != tc.match {
				t.Errorf("match = %q, want %q", got[0].Match, tc.match)
			}
		})
	}
}

func words(n int, w string) string {
	return strings.TrimSpace(strings.Repeat(w+" ", n))
}

func TestSemicolon(t *testing.T) {
	runRuleCases(t, RuleSemicolon, Options{}, []ruleCase{
		{"bad: semicolon in prose", "Run the tests; then commit the change.", 1, "Run the tests; then commit t"},
		{"bad: two semicolons", "Open the file; read it; close it.", 2, ""},
		{"good: two sentences", "Run the tests. Then commit the change.", 0, ""},
		{"good: inline code", "Use `a; b` in the shell.", 0, ""},
		{"good: fenced code", "Run this command.\n\n```sh\na; b\n```\n", 0, ""},
		{"good: table", "| a; b | c |\n| --- | --- |\n", 0, ""},
		{"good: URL", "Read https://example.com/a;b for the rules.", 0, ""},
		{"good: HTML entity", "Use a&nbsp;space here.", 0, ""},
		{"good: end of a list item", "- the first item;\n- the second item.\n", 0, ""},
		{"bad: inside a list item", "- the first; the second item\n", 1, ""},
		{"good: quoted example", "Do not write \"a; b\" or “c; d” in prose.", 0, ""},
		{"bad: unclosed quote is prose", "Do not write \"a; b in prose.", 1, ""},
	})
}

func TestSentenceLength(t *testing.T) {
	runRuleCases(t, RuleSentenceLength, Options{}, []ruleCase{
		{"good: description of 25 words", "The " + words(24, "file") + ".", 0, ""},
		{"bad: description of 26 words", "The " + words(25, "file") + ".", 1, ""},
		{"good: instruction of 20 words", "Run " + words(19, "tests") + ".", 0, ""},
		{"bad: instruction of 21 words", "Run " + words(20, "tests") + ".", 1, ""},
		{"bad: instruction after condition", "If the test fails, run " + words(17, "it") + ".", 1, ""},
		{"good: condition then short instruction", "If the test fails, run the test again with the flag.", 0, ""},
		{"good: code counts as one word", "Run `go test -race -count=1 ./... -run TestA -v -timeout 30s` now.", 0, ""},
		{"good: abbreviation does not split", "Use a short word, e.g. stop. Write it.", 0, ""},
		{"good: list items are sentences", "- " + words(20, "item") + "\n- " + words(20, "item") + "\n", 0, ""},
		{"good: heading is not checked", "# " + words(30, "word") + "\n", 0, ""},
		{"good: noun after Set", "Set of " + words(22, "rules") + ".", 0, ""},
	})
}

func TestParagraphLength(t *testing.T) {
	six := strings.Repeat("The test passes. ", 6)
	runRuleCases(t, RuleParagraphLength, Options{}, []ruleCase{
		{"good: six sentences", six, 0, ""},
		{"bad: seven sentences", six + "The build passes.", 1, ""},
		{"good: two paragraphs", six + "\n\n" + six, 0, ""},
		{"good: sentences over many lines", "The test passes.\nThe test passes.\nThe test passes.", 0, ""},
	})
}

func TestPhrasalVerb(t *testing.T) {
	runRuleCases(t, RulePhrasalVerb, Options{}, []ruleCase{
		{"bad: set up", "Set up the server.", 1, "Set up"},
		{"bad: inflected form", "The agent found out the cause.", 1, "found out"},
		{"bad: pronoun between", "Set it up before the release.", 1, "Set it up"},
		{"bad: carried out", "The team carried out the test.", 1, "carried out"},
		{"bad: shut down", "Shut down the server.", 1, ""},
		{"good: noun setup", "Read the setup guide.", 0, ""},
		{"good: article before noun", "Do a back up of the data.", 0, ""},
		{"good: run out of", "The disk ran out of space.", 0, ""},
		{"good: up to", "Keep up to five files.", 0, ""},
		{"good: comma between", "Set the flag, up to you.", 0, ""},
		{"good: plain verb", "Install the server.", 0, ""},
		{"good: get rid needs of", "Get the rid tool.", 0, ""},
	})
}

func TestNominalization(t *testing.T) {
	runRuleCases(t, RuleNominalization, Options{}, []ruleCase{
		{"bad: make a decision", "Make a decision before the release.", 1, "Make a decision"},
		{"bad: perform the installation", "Perform the installation.", 1, "Perform the installation"},
		{"bad: the X of", "Start the installation of the package.", 1, "the installation of"},
		{"bad: make use of", "Make use of the cache.", 1, "Make use of"},
		{"bad: take into consideration", "Take into consideration the limits.", 1, ""},
		{"good: verb", "Install the package.", 0, ""},
		{"good: plain noun", "The installation takes two minutes.", 0, ""},
		{"good: noun with have", "The skill has a description.", 0, ""},
		{"good: the review of is a common noun", "Read the review of the code.", 0, ""},
		{"good: do with no determiner", "Do update the file.", 0, ""},
		{"good: make use without of", "Make use the default.", 0, ""},
	})
}

func TestMarketingAdjective(t *testing.T) {
	runRuleCases(t, RuleMarketing, Options{}, []ruleCase{
		{"bad: seamless", "The tool gives a seamless flow.", 1, "seamless"},
		{"bad: two words", "A powerful and robust linter.", 2, ""},
		{"bad: hyphenated", "A cutting-edge parser.", 1, "cutting-edge"},
		{"good: facts", "The linter checks 10 rules in 5 ms.", 0, ""},
		{"good: in code", "Set `robust: true` in the file.", 0, ""},
	})
	t.Run("relaxed level makes it advisory", func(t *testing.T) {
		got := ruleHits(Lint("t.md", "A seamless flow.", Options{Relaxed: true}), RuleMarketing)
		if len(got) != 1 || got[0].Severity != Advisory {
			t.Fatalf("got %+v, want one advisory finding", got)
		}
	})
}

func TestNounCluster(t *testing.T) {
	runRuleCases(t, RuleNounCluster, Options{}, []ruleCase{
		{"bad: four nouns", "Check the commit message header length.", 1, "commit message header length"},
		{"bad: five nouns", "The user session cache entry size is small.", 1, ""},
		{"good: three nouns", "Read the commit message header.", 0, ""},
		{"good: preposition", "Check the length of the commit message header.", 0, ""},
		{"good: verb after modal", "The server can log user session errors.", 0, ""},
		{"good: plural verb breaks", "The server logs user session errors.", 0, ""},
		{"good: imperative at start", "Update user session cache.", 0, ""},
		{"good: names are not counted", "The Release Server Config File is old.", 0, ""},
		{"good: code breaks", "The file path `x` name value is set.", 0, ""},
	})
}

func TestPassiveVoice(t *testing.T) {
	runRuleCases(t, RulePassive, Options{}, []ruleCase{
		{"bad: was deleted", "The file was deleted by the job.", 1, "was deleted"},
		{"bad: irregular", "The key is kept in the vault.", 1, "is kept"},
		{"bad: adverb between", "The file is not deleted.", 1, "is not deleted"},
		{"good: active", "The job deletes the file.", 0, ""},
		{"good: hedge may", "The file may be deleted.", 0, ""},
		{"good: hedge might not", "The file might not be deleted.", 0, ""},
		{"good: adjective", "The flag is required.", 0, ""},
		{"good: not a participle", "The disk is red.", 0, ""},
	})
	t.Run("advisory", func(t *testing.T) {
		got := ruleHits(Lint("t.md", "The file was deleted.", Options{}), RulePassive)
		if len(got) != 1 || got[0].Severity != Advisory {
			t.Fatalf("got %+v", got)
		}
	})
}

func TestCompoundTense(t *testing.T) {
	runRuleCases(t, RuleCompoundTense, Options{}, []ruleCase{
		{"bad: perfect", "The job has failed.", 1, "has failed"},
		{"bad: progressive", "The job is deleting the file.", 1, "is deleting"},
		{"bad: will have", "The job will have finished.", 1, "will have finished"},
		{"good: hedge may have", "The job may have failed.", 0, ""},
		{"good: hedge could have", "The job could have failed.", 0, ""},
		{"good: simple past", "The job failed.", 0, ""},
		{"good: have to", "You have to stop the job.", 0, ""},
		{"good: has a", "The job has a name.", 0, ""},
		{"good: adjective ing", "The file is missing.", 0, ""},
		{"good: passive left to passive rule", "The file has been deleted.", 0, ""},
	})
}

func TestSynonymRotation(t *testing.T) {
	runRuleCases(t, RuleSynonym, Options{}, []ruleCase{
		{"bad: folder and directory", "Open the folder.\n\nClose the directory.", 1, "directory"},
		{"bad: delete and remove", "Delete the file. Then remove the folder.", 1, "remove"},
		{"bad: make sure and ensure", "Make sure the test passes. Ensure the build passes.", 1, "Ensure"},
		{"good: one term", "Delete the file. Then delete the folder.", 0, ""},
		{"good: inflected forms of one term", "Delete the file. The job deletes logs.", 0, ""},
		{"good: code is ignored", "Delete the file with `rm --remove`.", 0, ""},
	})
}

func TestHedgesAreNeverReported(t *testing.T) {
	text := "The job may have failed. The file might be deleted. The test could have passed. It may not be safe."
	if got := Lint("t.md", text, Options{}); len(got) != 0 {
		t.Fatalf("got %+v, want no findings", got)
	}
}

func TestPositions(t *testing.T) {
	text := "# Title\n\nThe first line is fine.\nThe second; line.\n"
	got := ruleHits(Lint("t.md", text, Options{}), RuleSemicolon)
	if len(got) != 1 || got[0].Line != 4 || got[0].Col != 11 {
		t.Fatalf("got %+v, want line 4 col 11", got)
	}
}

func TestMarkdownSkips(t *testing.T) {
	text := `---
name: x
description: one; two
---

    indented; code

<!-- a; b -->
[ref]: https://example.com/a;b

> Quote is checked; yes.
`
	got := ruleHits(Lint("t.md", text, Options{}), RuleSemicolon)
	if len(got) != 1 || got[0].Line != 11 {
		t.Fatalf("got %+v, want one finding on line 11", got)
	}
}

func TestDisable(t *testing.T) {
	got := Lint("t.md", "Run the tests; set up the server.", Options{Disabled: map[string]bool{RuleSemicolon: true}})
	if len(ruleHits(got, RuleSemicolon)) != 0 || len(ruleHits(got, RulePhrasalVerb)) != 1 {
		t.Fatalf("got %+v", got)
	}
}

func TestCommitMsg(t *testing.T) {
	long := words(30, "word")
	cases := []struct {
		name string
		msg  string
		want map[string]int
	}{
		{"header length is not a sentence rule", "feat(core): add the " + long + "\n", map[string]int{RuleSentenceLength: 0}},
		{"header description is checked", "fix: set up the hook; add tests\n", map[string]int{RulePhrasalVerb: 1, RuleSemicolon: 1}},
		{"comments are skipped", "feat: add the rule\n\n# Please enter; set up the message\n", map[string]int{RuleSemicolon: 0, RulePhrasalVerb: 0}},
		{"trailers are skipped", "feat: add the rule\n\nAdd the check.\n\nRefs: #12; #13\nSigned-off-by: A B <a@b.c>\n", map[string]int{RuleSemicolon: 0}},
		{"body is checked", "feat: add the rule\n\nAdd the check; run it.\n", map[string]int{RuleSemicolon: 1}},
		{"body sentence length", "feat: add the rule\n\nThe " + long + ".\n", map[string]int{RuleSentenceLength: 1}},
		{"breaking change text is checked", "feat!: drop the flag\n\nBREAKING CHANGE: set up the hook again.\n", map[string]int{RulePhrasalVerb: 1}},
		{"scissors line ends the message", "feat: add the rule\n# ------------------------ >8 ------------------------\ndiff; set up\n", map[string]int{RuleSemicolon: 0, RulePhrasalVerb: 0}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := Lint("COMMIT_EDITMSG", tc.msg, Options{CommitMsg: true})
			for rule, n := range tc.want {
				if h := ruleHits(got, rule); len(h) != n {
					t.Errorf("%s: got %d, want %d: %+v", rule, len(h), n, h)
				}
			}
		})
	}
	t.Run("positions in body", func(t *testing.T) {
		got := ruleHits(Lint("m", "feat: x\n# c\n\nA b; c.\n", Options{CommitMsg: true}), RuleSemicolon)
		if len(got) != 1 || got[0].Line != 4 || got[0].Col != 4 {
			t.Fatalf("got %+v", got)
		}
	})
}
