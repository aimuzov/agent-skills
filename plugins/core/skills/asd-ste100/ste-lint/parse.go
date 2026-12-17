package main

import (
	"regexp"
	"strings"
	"unicode"
)

// maskRune replaces the first rune of code spans and URLs. The tokenizer reads
// it as one word, so a masked span counts as one word in a sentence.
const maskRune = '￼'

// pos is a 1-based line and column (in runes) in the input.
type pos struct{ line, col int }

// blockKind tells the rules what a block of prose is.
type blockKind int

const (
	kindParagraph blockKind = iota
	kindListItem
	kindHeading
	kindCommitHeader
)

// block is a unit of prose: a paragraph, one list item or one heading.
// text and at have the same length: at[i] is the input position of text[i].
type block struct {
	kind blockKind
	text []rune
	at   []pos
}

func (b *block) addLine(line []rune, lineNo, startCol int) {
	if len(b.text) > 0 {
		last := b.at[len(b.at)-1]
		b.text = append(b.text, ' ')
		b.at = append(b.at, pos{last.line, last.col + 1})
	}
	for i, r := range line {
		b.text = append(b.text, r)
		b.at = append(b.at, pos{lineNo, startCol + i})
	}
}

var (
	fenceRe       = regexp.MustCompile("^\\s*(```+|~~~+)")
	headingRe     = regexp.MustCompile(`^\s{0,3}#{1,6}\s+`)
	listRe        = regexp.MustCompile(`^(\s*)([-*+]|\d{1,3}[.)])\s+`)
	tableRe       = regexp.MustCompile(`^\s*\|`)
	linkDefRe     = regexp.MustCompile(`^\s{0,3}\[[^\]]+\]:\s`)
	quoteRe       = regexp.MustCompile(`^\s{0,3}(>\s?)+`)
	htmlLineRe    = regexp.MustCompile(`^\s*</?[A-Za-z][^>]*>\s*$`)
	ruleLineRe    = regexp.MustCompile(`^\s{0,3}([-*_]\s*){3,}$`)
	urlRe         = regexp.MustCompile(`(?i)\b(?:https?|ftp|ssh|git|file)://[^\s<>()\[\]]+|\bwww\.[^\s<>()\[\]]+|<[^\s<>]+@[^\s<>]+>|<https?://[^>]+>`)
	linkTargetRe  = regexp.MustCompile(`\]\([^)\s]*(?:\s+"[^"]*")?\)`)
	trailerRe     = regexp.MustCompile(`^[A-Za-z][A-Za-z0-9-]*(: | #)\S`)
	ccHeaderRe    = regexp.MustCompile(`^[A-Za-z]+(\([^)]*\))?!?:\s+`)
	breakingRe    = regexp.MustCompile(`^BREAKING[ -]CHANGE:\s*`)
	scissorsRe    = regexp.MustCompile(`^# -+ >8 -+`)
	frontMatterRe = regexp.MustCompile(`^---\s*$`)
)

// maskSpan replaces runes [from,to) with one mask rune and spaces.
func maskSpan(line []rune, from, to int) {
	for i := from; i < to && i < len(line); i++ {
		if i == from {
			line[i] = maskRune
		} else {
			line[i] = ' '
		}
	}
}

// blankSpan replaces runes [from,to) with spaces.
func blankSpan(line []rune, from, to int) {
	for i := from; i < to && i < len(line); i++ {
		line[i] = ' '
	}
}

// runeIndex converts a byte offset in s to a rune offset.
func runeIndex(s string, b int) int { return len([]rune(s[:b])) }

// maskInline hides inline code, URLs, link targets, HTML tags and
// emphasis markers. The rune count does not change, so columns stay correct.
func maskInline(s string) []rune {
	line := []rune(s)
	// Inline code: a run of backticks closes with a run of the same length.
	for i := 0; i < len(line); {
		if line[i] != '`' {
			i++
			continue
		}
		n := 0
		for i+n < len(line) && line[i+n] == '`' {
			n++
		}
		closeAt := -1
		for j := i + n; j < len(line); j++ {
			if line[j] != '`' {
				continue
			}
			m := 0
			for j+m < len(line) && line[j+m] == '`' {
				m++
			}
			if m == n {
				closeAt = j
				break
			}
			j += m - 1
		}
		if closeAt < 0 {
			i += n
			continue
		}
		maskSpan(line, i, closeAt+n)
		i = closeAt + n
	}
	maskQuotes(line)
	str := string(line)
	for _, m := range linkTargetRe.FindAllStringIndex(str, -1) {
		blankSpan(line, runeIndex(str, m[0]), runeIndex(str, m[1]))
	}
	str = string(line)
	for _, m := range urlRe.FindAllStringIndex(str, -1) {
		maskSpan(line, runeIndex(str, m[0]), runeIndex(str, m[1]))
	}
	// Simple HTML tags such as <br> or <kbd>.
	for i := 0; i < len(line); i++ {
		if line[i] != '<' || i+1 >= len(line) || !(unicode.IsLetter(line[i+1]) || line[i+1] == '/') {
			continue
		}
		for j := i + 1; j < len(line); j++ {
			if line[j] == '>' {
				blankSpan(line, i, j+1)
				break
			}
			if line[j] == '<' {
				break
			}
		}
	}
	for i, r := range line {
		switch r {
		case '*', '_', '[', ']':
			// Keep underscores inside identifiers such as snake_case.
			if r == '_' && i > 0 && i+1 < len(line) && isWordRune(line[i-1]) && isWordRune(line[i+1]) {
				continue
			}
			line[i] = ' '
		}
	}
	return line
}

// maskQuotes hides text in double quotes on one line. Quoted text is often an
// example of a word or a bad sentence, not prose of the author.
func maskQuotes(line []rune) {
	for i := 0; i < len(line); i++ {
		var closer rune
		switch line[i] {
		case '"':
			closer = '"'
		case '“':
			closer = '”'
		default:
			continue
		}
		for j := i + 1; j < len(line); j++ {
			if line[j] == closer {
				maskSpan(line, i, j+1)
				i = j
				break
			}
		}
	}
}

func isWordRune(r rune) bool {
	return unicode.IsLetter(r) || unicode.IsDigit(r) || r == maskRune
}

func leadingSpaces(s string) int {
	n := 0
	for _, r := range s {
		switch r {
		case ' ':
			n++
		case '\t':
			n += 4
		default:
			return n
		}
	}
	return n
}

// parseMarkdown splits Markdown or plain text into prose blocks.
// It skips front matter, fenced and indented code, tables, link definitions,
// HTML lines and thematic breaks.
func parseMarkdown(src string) []*block {
	lines := strings.Split(strings.ReplaceAll(src, "\r\n", "\n"), "\n")
	var blocks []*block
	var cur *block
	flush := func() {
		if cur != nil && len(strings.TrimSpace(string(cur.text))) > 0 {
			blocks = append(blocks, cur)
		}
		cur = nil
	}
	start := 0
	if len(lines) > 0 && frontMatterRe.MatchString(lines[0]) {
		for i := 1; i < len(lines); i++ {
			if frontMatterRe.MatchString(lines[i]) || strings.TrimSpace(lines[i]) == "..." {
				start = i + 1
				break
			}
		}
	}
	inFence := ""
	prevBlank := true
	inList := false
	for idx := start; idx < len(lines); idx++ {
		raw := lines[idx]
		lineNo := idx + 1
		if inFence != "" {
			if m := fenceRe.FindStringSubmatch(raw); m != nil && strings.HasPrefix(m[1], inFence[:1]) && len(m[1]) >= len(inFence) {
				inFence = ""
			}
			continue
		}
		if m := fenceRe.FindStringSubmatch(raw); m != nil {
			flush()
			inFence = m[1]
			continue
		}
		if strings.TrimSpace(raw) == "" {
			flush()
			prevBlank = true
			continue
		}
		indent := leadingSpaces(raw)
		if indent >= 4 && prevBlank && !inList {
			// Indented code block.
			continue
		}
		prevBlank = false
		if tableRe.MatchString(raw) || linkDefRe.MatchString(raw) || htmlLineRe.MatchString(raw) || ruleLineRe.MatchString(raw) {
			flush()
			continue
		}
		if strings.HasPrefix(strings.TrimSpace(raw), "<!--") {
			flush()
			for idx < len(lines) && !strings.Contains(lines[idx], "-->") {
				idx++
			}
			continue
		}
		col := 1
		body := raw
		if m := quoteRe.FindString(body); m != "" {
			col += len([]rune(m))
			body = body[len(m):]
		}
		if m := headingRe.FindString(body); m != "" {
			flush()
			inList = false
			text := strings.TrimRight(body[len(m):], "# \t")
			cur = &block{kind: kindHeading}
			cur.addLine(maskInline(text), lineNo, col+len([]rune(m)))
			flush()
			continue
		}
		if m := listRe.FindStringSubmatch(body); m != nil {
			flush()
			inList = true
			prefix := len([]rune(m[0]))
			cur = &block{kind: kindListItem}
			cur.addLine(maskInline(body[len(m[0]):]), lineNo, col+prefix)
			continue
		}
		trimmed := strings.TrimLeft(body, " \t")
		col += len([]rune(body)) - len([]rune(trimmed))
		if cur == nil {
			inList = inList && indent > 0
			cur = &block{kind: kindParagraph}
		}
		cur.addLine(maskInline(trimmed), lineNo, col)
	}
	flush()
	return blocks
}

// parseCommitMsg splits a commit message into prose blocks. It skips comment
// lines, everything below the scissors line and trailers. The header becomes a
// block of its own without the Conventional Commits prefix.
func parseCommitMsg(src string) []*block {
	lines := strings.Split(strings.ReplaceAll(src, "\r\n", "\n"), "\n")
	var kept []string
	var nums []int
	for i, l := range lines {
		if scissorsRe.MatchString(l) {
			break
		}
		if strings.HasPrefix(l, "#") {
			continue
		}
		kept = append(kept, l)
		nums = append(nums, i+1)
	}
	headerAt := -1
	for i, l := range kept {
		if strings.TrimSpace(l) != "" {
			headerAt = i
			break
		}
	}
	if headerAt < 0 {
		return nil
	}
	var blocks []*block
	h := kept[headerAt]
	prefix := len(ccHeaderRe.FindString(h))
	hb := &block{kind: kindCommitHeader}
	hb.addLine(maskInline(h[prefix:]), nums[headerAt], 1+runeIndex(h, prefix))
	blocks = append(blocks, hb)

	// Rebuild the body with the original line numbers, so that the Markdown
	// parser reports correct positions. Skipped lines become blank lines.
	bodyLines := make([]string, nums[len(nums)-1])
	for i := headerAt + 1; i < len(kept); i++ {
		l := kept[i]
		if trailerRe.MatchString(l) {
			continue
		}
		if m := breakingRe.FindString(l); m != "" {
			// No-break spaces keep the columns and do not make an indented code block.
			l = strings.Repeat("\u00a0", len(m)) + l[len(m):]
		}
		bodyLines[nums[i]-1] = l
	}
	return append(blocks, parseMarkdown(strings.Join(bodyLines, "\n"))...)
}

// token is a word in a block.
type token struct {
	text  string // as written
	lower string
	start int // index in block.text
	end   int
	code  bool // a masked span: inline code or a URL
}

// tokenize finds words: letters and digits, with inner hyphens and apostrophes.
func tokenize(text []rune) []token {
	var toks []token
	for i := 0; i < len(text); {
		r := text[i]
		if r == maskRune {
			toks = append(toks, token{text: "<code>", lower: "<code>", start: i, end: i + 1, code: true})
			i++
			continue
		}
		if !unicode.IsLetter(r) && !unicode.IsDigit(r) {
			i++
			continue
		}
		j := i + 1
		for j < len(text) {
			c := text[j]
			if unicode.IsLetter(c) || unicode.IsDigit(c) {
				j++
				continue
			}
			if (c == '-' || c == '\'' || c == '’' || c == '_' || c == '.' || c == '/') && j+1 < len(text) && (unicode.IsLetter(text[j+1]) || unicode.IsDigit(text[j+1])) {
				// A dot or slash joins only when no space follows, as in 1.2.0 or and/or.
				j += 2
				continue
			}
			break
		}
		w := string(text[i:j])
		w = strings.ReplaceAll(w, "’", "'")
		toks = append(toks, token{text: w, lower: strings.ToLower(w), start: i, end: j})
		i = j
	}
	return toks
}

// sentence is a range of tokens in a block.
type sentence struct {
	toks  []token
	start int // index in block.text
}

var abbrev = map[string]bool{
	"e.g": true, "i.e": true, "etc": true, "vs": true, "cf": true, "approx": true,
	"mr": true, "mrs": true, "ms": true, "dr": true, "no": true, "fig": true, "st": true,
	"min": true, "max": true, "e.g.": true, "i.e.": true, "a.k.a": true,
}

// splitSentences splits a block at '.', '!' and '?' when a space or the end of
// the block follows. It does not split after common abbreviations.
func splitSentences(b *block, toks []token) []sentence {
	var out []sentence
	text := b.text
	ends := map[int]bool{}
	for i, r := range text {
		if r != '.' && r != '!' && r != '?' {
			continue
		}
		j := i + 1
		for j < len(text) && strings.ContainsRune(`)"'”’`, text[j]) {
			j++
		}
		if j < len(text) && !unicode.IsSpace(text[j]) {
			continue
		}
		if r == '.' {
			// Find the word before the dot.
			k := i
			for k > 0 && (unicode.IsLetter(text[k-1]) || text[k-1] == '.') {
				k--
			}
			w := strings.ToLower(string(text[k:i]))
			if abbrev[w] || abbrev[strings.TrimSuffix(w, ".")] {
				next := j
				for next < len(text) && unicode.IsSpace(text[next]) {
					next++
				}
				if w != "etc" || next >= len(text) || !unicode.IsUpper(text[next]) {
					continue
				}
			}
			if i+2 < len(text) && text[i+1] == '.' {
				continue
			}
		}
		ends[i] = true
	}
	var cur []token
	start := 0
	for _, t := range toks {
		if len(cur) == 0 {
			start = t.start
		}
		cur = append(cur, t)
		// Close the sentence when an end mark lies between this token and the next.
		closed := false
		for k := t.end; k < len(text); k++ {
			if ends[k] {
				closed = true
				break
			}
			if isWordRune(text[k]) {
				break
			}
		}
		if closed {
			out = append(out, sentence{toks: cur, start: start})
			cur = nil
		}
	}
	if len(cur) > 0 {
		out = append(out, sentence{toks: cur, start: start})
	}
	return out
}
