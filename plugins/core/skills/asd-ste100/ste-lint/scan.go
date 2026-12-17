package main

import (
	"regexp"
	"strings"
	"unicode/utf8"
)

var (
	header   = regexp.MustCompile("^[a-zA-Z][a-zA-Z0-9-]*(\\([^)]*\\))?!?:[ \\t]+")
	trailer  = regexp.MustCompile("^(?:[A-Za-z][A-Za-z0-9-]*|BREAKING CHANGE):[ \\t]+")
	list     = regexp.MustCompile("^\\s*(?:[-*+]|[0-9]+[.)])\\s+")
	omit     = regexp.MustCompile("``[^`]*``|`[^`]*`|https?://[^\\s)]+|www\\.[^\\s)]+|\\]\\([^)]*\\)")
	token    = regexp.MustCompile("[\\pL\\pN]+(?:['’-][\\pL\\pN]+)*|[;.!?]")
	cyrillic = regexp.MustCompile("\\p{Cyrillic}")
)

type word struct {
	raw, lower  string
	line, col   int
	breakBefore bool
}

func lint(file, src string, commit bool) []finding {
	c := checker{file: file, seen: map[string]string{}}
	var sentence []word
	count := 0
	subject := false
	finish := func() {
		if len(sentence) == 0 {
			return
		}
		count++
		if count == 7 {
			c.add(sentence[0], "paragraph-length", sentence[0].raw)
		}
		c.check(sentence, subject)
		sentence = nil
	}
	paragraph := func() { finish(); count = 0 }
	first := true
	fence := ""
	lines := strings.Split(strings.ReplaceAll(src, "\r\n", "\n"), "\n")
	// Only the last paragraph can contain Git trailers.
	tail := len(lines)
	if commit {
		for tail > 0 && (strings.TrimSpace(lines[tail-1]) == "" || strings.HasPrefix(lines[tail-1], "#")) {
			tail--
		}
		for tail > 0 && (trailer.MatchString(lines[tail-1]) || strings.HasPrefix(lines[tail-1], "#")) {
			tail--
		}
		if tail == 0 || (tail < len(lines) && strings.TrimSpace(lines[tail-1]) != "") {
			tail = len(lines)
		}
	}
	for i, line := range lines[:tail] {
		trim := strings.TrimSpace(line)
		if commit && strings.HasPrefix(line, "#") {
			continue
		}
		if fence != "" {
			if strings.HasPrefix(trim, fence) && strings.Trim(trim, fence[:1]) == "" {
				fence = ""
			}
			continue
		}
		if strings.HasPrefix(trim, "```") || strings.HasPrefix(trim, "~~~") {
			paragraph()
			fence = trim[:len(trim)-len(strings.TrimLeft(trim, trim[:1]))]
			continue
		}
		if trim == "" || strings.HasPrefix(line, "    ") || strings.HasPrefix(line, "\t") || (strings.HasPrefix(trim, "|") && strings.Count(trim, "|") >= 2) || strings.Contains(trim, " | ") {
			paragraph()
			continue
		}
		subject = commit && first && header.MatchString(line)
		first = false
		heading := strings.HasPrefix(trim, "#")
		if heading || list.MatchString(line) {
			paragraph()
		}
		if subject {
			line = header.ReplaceAllStringFunc(line, blank)
		} else {
			line = list.ReplaceAllStringFunc(line, blank)
		}
		clean := omit.ReplaceAllStringFunc(line, func(s string) string {
			if strings.HasSuffix(s, ".") {
				return blank(s[:len(s)-1]) + "."
			}
			return blank(s)
		})
		// Keep source byte offsets until we calculate the column.
		prev := 0
		lastEnd := 0
		col := 1
		for _, span := range token.FindAllStringIndex(clean, -1) {
			start, end := span[0], span[1]
			col += utf8.RuneCountInString(line[prev:start])
			prev = start
			raw := clean[start:end]
			w := word{raw, strings.ToLower(raw), i + 1, col, strings.ContainsAny(clean[lastEnd:start], ",;:/()")}
			lastEnd = end
			switch raw {
			case ".", "!", "?":
				if end == len(clean) || strings.ContainsAny(clean[end:end+1], " \t\"')*") {
					finish()
				}
			case ";":
				if !cyrillic.MatchString(clean) {
					c.add(w, "semicolon", raw)
				}
			default:
				if cyrillic.MatchString(raw) {
					paragraph()
					continue
				}
				sentence = append(sentence, w)
			}
		}
		if heading || subject {
			paragraph()
		}
	}
	paragraph()
	return c.findings
}

func blank(s string) string { return strings.Repeat(" ", len(s)) }
