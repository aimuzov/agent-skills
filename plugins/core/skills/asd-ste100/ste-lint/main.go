// Command ste-lint checks English text for rules from the skill asd-ste100.
// The rules follow the public description of ASD-STE100 (Simplified Technical
// English). The word lists are our own and are not the STE dictionary.
package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"os"
	"sort"
	"strings"
)

const usage = `Usage: ste-lint [flags] [file ...]

Check English text for Simplified Technical English rules. With no file or
with "-", read standard input. Markdown code, URLs and tables are skipped.

Flags:
`

func main() {
	os.Exit(run(os.Args[1:], os.Stdin, os.Stdout, os.Stderr))
}

// run returns 0 when the hard findings do not exceed the baseline, 1 when
// they do, and 2 for a usage or input error.
func run(args []string, stdin io.Reader, stdout, stderr io.Writer) int {
	fs := flag.NewFlagSet("ste-lint", flag.ContinueOnError)
	fs.SetOutput(stderr)
	fs.Usage = func() {
		fmt.Fprint(stderr, usage)
		fs.PrintDefaults()
		fmt.Fprintf(stderr, "\nRules: %s\n", strings.Join(ruleIDs(), ", "))
	}
	asJSON := fs.Bool("json", false, "print the findings and the summary as JSON")
	disable := fs.String("disable", "", "comma-separated rule ids to skip")
	baseline := fs.Int("baseline", 0, "number of hard findings that are allowed")
	commitMsg := fs.Bool("commit-msg", false, "read the input as a git commit message")
	relaxed := fs.Bool("relaxed", false, "relaxed level: word-choice rules are advisory")
	quiet := fs.Bool("quiet", false, "print only hard findings and the summary")
	if err := fs.Parse(args); err != nil {
		if err == flag.ErrHelp {
			return 0
		}
		return 2
	}
	opts := Options{Disabled: map[string]bool{}, CommitMsg: *commitMsg, Relaxed: *relaxed}
	for _, id := range strings.Split(*disable, ",") {
		id = strings.TrimSpace(id)
		if id == "" {
			continue
		}
		if _, ok := AllRules[id]; !ok {
			fmt.Fprintf(stderr, "ste-lint: unknown rule %q (rules: %s)\n", id, strings.Join(ruleIDs(), ", "))
			return 2
		}
		opts.Disabled[id] = true
	}
	files := fs.Args()
	if len(files) == 0 {
		files = []string{"-"}
	}
	var all []Finding
	for _, f := range files {
		var data []byte
		var err error
		name := f
		if f == "-" {
			name = "<stdin>"
			data, err = io.ReadAll(stdin)
		} else {
			data, err = os.ReadFile(f)
		}
		if err != nil {
			fmt.Fprintf(stderr, "ste-lint: %v\n", err)
			return 2
		}
		all = append(all, Lint(name, string(data), opts)...)
	}
	hard, advisory := 0, 0
	for _, f := range all {
		if f.Severity == Hard {
			hard++
		} else {
			advisory++
		}
	}
	failed := hard > *baseline
	if *asJSON {
		out := struct {
			Findings []Finding `json:"findings"`
			Summary  struct {
				Files    int  `json:"files"`
				Hard     int  `json:"hard"`
				Advisory int  `json:"advisory"`
				Baseline int  `json:"baseline"`
				Failed   bool `json:"failed"`
			} `json:"summary"`
		}{Findings: all}
		if out.Findings == nil {
			out.Findings = []Finding{}
		}
		out.Summary.Files = len(files)
		out.Summary.Hard = hard
		out.Summary.Advisory = advisory
		out.Summary.Baseline = *baseline
		out.Summary.Failed = failed
		enc := json.NewEncoder(stdout)
		enc.SetIndent("", "  ")
		if err := enc.Encode(out); err != nil {
			fmt.Fprintf(stderr, "ste-lint: %v\n", err)
			return 2
		}
	} else {
		for _, f := range all {
			if *quiet && f.Severity != Hard {
				continue
			}
			msg := f.Message
			if f.Severity == Advisory {
				msg = "advisory: " + msg
			}
			fmt.Fprintf(stdout, "%s:%d:%d %s: %s [%s]\n", f.File, f.Line, f.Col, f.Rule, msg, f.Match)
		}
		status := "ok"
		if failed {
			status = "failed"
		}
		fmt.Fprintf(stdout, "ste-lint: %d hard, %d advisory, baseline %d: %s\n", hard, advisory, *baseline, status)
	}
	if failed {
		return 1
	}
	return 0
}

func ruleIDs() []string {
	var ids []string
	for id := range AllRules {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	return ids
}
