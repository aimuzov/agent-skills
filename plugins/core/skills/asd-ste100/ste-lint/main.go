package main

import (
	"encoding/json"
	"flag"
	"fmt"
	"io"
	"os"
	"strings"
)

type finding struct {
	File     string `json:"file"`
	Line     int    `json:"line"`
	Col      int    `json:"col"`
	Rule     string `json:"rule"`
	Message  string `json:"message"`
	Match    string `json:"match"`
	Advisory bool   `json:"advisory"`
}

type report struct {
	Findings []finding `json:"findings"`
	Hard     int       `json:"hard"`
	Advisory int       `json:"advisory"`
}

func main() {
	code, err := run(os.Args[1:], os.Stdin, os.Stdout)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
	}
	os.Exit(code)
}

func run(args []string, in io.Reader, out io.Writer) (int, error) {
	flags := flag.NewFlagSet("ste-lint", flag.ContinueOnError)
	commit := flags.Bool("commit-msg", false, "check a Git commit message")
	jsonMode := flags.Bool("json", false, "write a JSON report")
	baseline := flags.Int("baseline", 0, "allow this many hard findings")
	disable := flags.String("disable", "", "omit the rules in a comma-separated list")
	relaxed := flags.Bool("relaxed", false, "treat word choice as advice")
	if err := flags.Parse(args); err != nil {
		if err == flag.ErrHelp {
			return 0, nil
		}
		return 2, err
	}
	if *baseline < 0 {
		return 2, fmt.Errorf("use a nonnegative baseline")
	}
	skip := map[string]bool{}
	if *disable != "" {
		for _, id := range strings.Split(*disable, ",") {
			id = strings.TrimSpace(id)
			if messages[id] == "" {
				return 2, fmt.Errorf("the rule %q does not exist", id)
			}
			skip[id] = true
		}
	}
	paths := flags.Args()
	if len(paths) == 0 {
		paths = []string{"-"}
	}
	r := report{Findings: []finding{}}
	for _, path := range paths {
		var data []byte
		var err error
		if path == "-" {
			data, err = io.ReadAll(in)
			path = "<stdin>"
		} else {
			data, err = os.ReadFile(path)
		}
		if err != nil {
			return 2, err
		}
		for _, f := range lint(path, string(data), *commit) {
			if skip[f.Rule] {
				continue
			}
			if *relaxed && (f.Rule == "nominalization" || f.Rule == "marketing-adjective") {
				f.Advisory = true
			}
			if f.Advisory {
				r.Advisory++
			} else {
				r.Hard++
			}
			r.Findings = append(r.Findings, f)
		}
	}
	var err error
	if *jsonMode {
		err = json.NewEncoder(out).Encode(r)
	} else {
		for _, f := range r.Findings {
			label := ""
			if f.Advisory {
				label = "(advisory) "
			}
			if _, err = fmt.Fprintf(out, "%s:%d:%d %s: %s%s [%s]\n", f.File, f.Line, f.Col, f.Rule, label, f.Message, f.Match); err != nil {
				return 2, err
			}
		}
		_, err = fmt.Fprintf(out, "%d hard, %d advisory\n", r.Hard, r.Advisory)
	}
	if err != nil {
		return 2, err
	}
	if r.Hard > *baseline {
		return 1, nil
	}
	return 0, nil
}
