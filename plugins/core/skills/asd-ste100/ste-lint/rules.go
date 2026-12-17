package main

import (
	"fmt"
	"sort"
	"strings"
	"unicode"
)

// Severity of a finding. A hard finding counts against the baseline.
type Severity string

const (
	Hard     Severity = "hard"
	Advisory Severity = "advisory"
)

// Rule ids.
const (
	RuleSemicolon       = "semicolon"
	RuleSentenceLength  = "sentence-length"
	RuleParagraphLength = "paragraph-length"
	RulePhrasalVerb     = "phrasal-verb"
	RuleNominalization  = "nominalization"
	RuleMarketing       = "marketing-adjective"
	RuleNounCluster     = "noun-cluster"
	RulePassive         = "passive-voice"
	RuleCompoundTense   = "compound-tense"
	RuleSynonym         = "synonym-rotation"
)

// AllRules lists every rule id with its default severity.
var AllRules = map[string]Severity{
	RuleSemicolon:       Hard,
	RuleSentenceLength:  Hard,
	RuleParagraphLength: Hard,
	RulePhrasalVerb:     Hard,
	RuleNominalization:  Hard,
	RuleMarketing:       Hard,
	RuleNounCluster:     Hard,
	RulePassive:         Advisory,
	RuleCompoundTense:   Advisory,
	RuleSynonym:         Advisory,
}

// wordChoiceRules become advisory at the relaxed level.
var wordChoiceRules = map[string]bool{RuleNominalization: true, RuleMarketing: true}

// Limits from the skill.
const (
	maxInstructionWords = 20
	maxDescriptionWords = 25
	maxParagraphSents   = 6
	maxNounCluster      = 3
)

// Finding is one problem in the input.
type Finding struct {
	File     string   `json:"file"`
	Line     int      `json:"line"`
	Col      int      `json:"col"`
	Rule     string   `json:"rule"`
	Severity Severity `json:"severity"`
	Message  string   `json:"message"`
	Match    string   `json:"match"`
}

// Options control one run of the linter.
type Options struct {
	Disabled  map[string]bool
	CommitMsg bool
	Relaxed   bool
}

type linter struct {
	file string
	opts Options
	out  []Finding
}

func (l *linter) add(rule string, p pos, msg, match string) {
	if l.opts.Disabled[rule] {
		return
	}
	sev := AllRules[rule]
	if l.opts.Relaxed && wordChoiceRules[rule] {
		sev = Advisory
	}
	l.out = append(l.out, Finding{File: l.file, Line: p.line, Col: p.col, Rule: rule, Severity: sev, Message: msg, Match: match})
}

// Lint checks one input and returns its findings in input order.
func Lint(file, src string, opts Options) []Finding {
	l := &linter{file: file, opts: opts}
	var blocks []*block
	if opts.CommitMsg {
		blocks = parseCommitMsg(src)
	} else {
		blocks = parseMarkdown(src)
	}
	syn := newSynonymTracker()
	for _, b := range blocks {
		l.checkSemicolons(b)
		toks := tokenize(b.text)
		sents := splitSentences(b, toks)
		if b.kind == kindParagraph && len(sents) > maxParagraphSents {
			l.add(RuleParagraphLength, b.at[sents[0].start],
				fmt.Sprintf("paragraph has %d sentences, limit is %d", len(sents), maxParagraphSents),
				excerpt(b, sents[0].toks))
		}
		for _, s := range sents {
			if b.kind != kindCommitHeader && b.kind != kindHeading {
				l.checkLength(b, s)
			}
			l.checkPhrasal(b, s.toks)
			l.checkNominal(b, s.toks)
			l.checkMarketing(b, s.toks)
			l.checkNounCluster(b, s.toks)
			l.checkPassive(b, s.toks)
			l.checkCompound(b, s.toks)
			syn.scan(b, s.toks)
		}
	}
	for _, f := range syn.findings() {
		l.add(RuleSynonym, f.p, f.msg, f.match)
	}
	sort.SliceStable(l.out, func(i, j int) bool {
		if l.out[i].Line != l.out[j].Line {
			return l.out[i].Line < l.out[j].Line
		}
		return l.out[i].Col < l.out[j].Col
	})
	return l.out
}

func excerpt(b *block, toks []token) string {
	n := len(toks)
	if n > 6 {
		n = 6
	}
	var parts []string
	for _, t := range toks[:n] {
		parts = append(parts, t.text)
	}
	s := strings.Join(parts, " ")
	if len(toks) > n {
		s += " ..."
	}
	return s
}

// cleanExcerpt shows a masked span as <code> and joins runs of spaces.
func cleanExcerpt(s string) string {
	s = strings.ReplaceAll(s, string(maskRune), "<code>")
	return strings.Join(strings.Fields(s), " ")
}

func span(b *block, toks []token) string {
	return cleanExcerpt(string(b.text[toks[0].start:toks[len(toks)-1].end]))
}

func (l *linter) checkSemicolons(b *block) {
	for i, r := range b.text {
		if r != ';' {
			continue
		}
		// Skip HTML entities such as &amp;.
		k := i - 1
		for k >= 0 && (unicode.IsLetter(b.text[k]) || unicode.IsDigit(b.text[k]) || b.text[k] == '#') {
			k--
		}
		if k >= 0 && b.text[k] == '&' && k < i-1 {
			continue
		}
		// A semicolon at the end of a list item is list punctuation.
		if b.kind == kindListItem && strings.TrimSpace(string(b.text[i+1:])) == "" {
			continue
		}
		from, to := i-15, i+15
		if from < 0 {
			from = 0
		}
		if to > len(b.text) {
			to = len(b.text)
		}
		l.add(RuleSemicolon, b.at[i], "use two sentences or a list instead of a semicolon",
			cleanExcerpt(string(b.text[from:to])))
	}
}

// isInstruction tells if a sentence starts with an imperative verb, after an
// optional condition clause that ends with a comma.
func isInstruction(b *block, toks []token) bool {
	if len(toks) == 0 {
		return false
	}
	i := 0
	if conditionStarts[toks[0].lower] {
		// Skip to the first word after a comma.
		i = -1
		for k := 0; k+1 < len(toks); k++ {
			between := string(b.text[toks[k].end:toks[k+1].start])
			if strings.Contains(between, ",") {
				i = k + 1
				break
			}
		}
		if i < 0 {
			return false
		}
	}
	w := toks[i].lower
	if w == "do" && i+1 < len(toks) && toks[i+1].lower == "not" {
		return true
	}
	if w == "don't" {
		return true
	}
	if !imperativeVerbs[w] {
		return false
	}
	// "Set" or "List" followed by "of" is a noun.
	if i+1 < len(toks) && toks[i+1].lower == "of" {
		return false
	}
	return true
}

func (l *linter) checkLength(b *block, s sentence) {
	n := len(s.toks)
	limit, what := maxDescriptionWords, "descriptions"
	if isInstruction(b, s.toks) {
		limit, what = maxInstructionWords, "instructions"
	}
	if n > limit {
		l.add(RuleSentenceLength, b.at[s.start],
			fmt.Sprintf("sentence has %d words, limit is %d for %s", n, limit, what),
			excerpt(b, s.toks))
	}
}

// phrasalIndex maps each inflected verb form to the phrasal keys it starts.
var phrasalIndex = func() map[string][]string {
	idx := map[string][]string{}
	for key := range phrasalVerbs {
		verb := strings.SplitN(key, " ", 2)[0]
		forms := verbForms[verb]
		if forms == nil {
			forms = wordForms(verb)
		}
		for _, f := range forms {
			idx[f] = append(idx[f], key)
		}
	}
	for _, keys := range idx {
		sort.Strings(keys)
	}
	return idx
}()

// sameClause tells if no punctuation separates two tokens.
func sameClause(b *block, a, c token) bool {
	return strings.TrimSpace(string(b.text[a.end:c.start])) == ""
}

func (l *linter) checkPhrasal(b *block, toks []token) {
	for i, t := range toks {
		keys := phrasalIndex[t.lower]
		if keys == nil {
			continue
		}
		// "a set up" or "the back up" are nouns.
		if i > 0 && (toks[i-1].lower == "a" || toks[i-1].lower == "the") {
			continue
		}
		for _, key := range keys {
			particle := strings.SplitN(key, " ", 2)[1]
			j := i + 1
			if j < len(toks) && particleObjects[toks[j].lower] && j+1 < len(toks) && toks[j+1].lower == particle && sameClause(b, toks[j], toks[j+1]) && sameClause(b, t, toks[j]) {
				j++
			}
			if j >= len(toks) || toks[j].lower != particle || !sameClause(b, toks[j-1], toks[j]) {
				continue
			}
			// "out of" and "up to" are prepositions: "run out of", "up to 5".
			if j+1 < len(toks) && ((particle == "out" && toks[j+1].lower == "of") || (particle == "up" && toks[j+1].lower == "to") || (particle == "on" && toks[j+1].lower == "to")) && sameClause(b, toks[j], toks[j+1]) {
				continue
			}
			// "get rid" needs "of".
			if key == "get rid" && (j+1 >= len(toks) || toks[j+1].lower != "of") {
				continue
			}
			l.add(RulePhrasalVerb, b.at[t.start],
				fmt.Sprintf("phrasal verb %q, use %s", key, phrasalVerbs[key]),
				span(b, toks[i:j+1]))
			break
		}
	}
}

var determiners = set(`a an the`)

func (l *linter) checkNominal(b *block, toks []token) {
	for i, t := range toks {
		// Light verb + optional determiner + action noun.
		if base, ok := lightVerbForms[t.lower]; ok {
			j := i + 1
			if j < len(toks) && (determiners[toks[j].lower] || (base == "take" && toks[j].lower == "into")) {
				j++
			}
			if j < len(toks) && sameClause(b, toks[j-1], toks[j]) {
				noun := toks[j].lower
				verb, isNom := nominalizations[noun]
				allowed := lightVerbs[base]
				if isNom && (allowed == "" || set(allowed)[noun]) {
					// "make use of" is the only pattern with "use".
					if noun == "use" && (j+1 >= len(toks) || toks[j+1].lower != "of") {
						continue
					}
					// "do the update" needs the noun; "do update" is a verb chain.
					if base == "do" && j == i+1 {
						continue
					}
					end := j + 1
					if noun == "use" {
						end++
					}
					l.add(RuleNominalization, b.at[t.start],
						fmt.Sprintf("use the verb %q instead of a verb and a noun", verb),
						span(b, toks[i:end]))
					continue
				}
			}
		}
		// Determiner + action noun + "of": "the installation of the package".
		if determiners[t.lower] && i+2 < len(toks) && toks[i+2].lower == "of" {
			noun := toks[i+1].lower
			if verb, ok := nominalizations[noun]; ok && !lightVerbOnly[noun] && sameClause(b, toks[i], toks[i+1]) && sameClause(b, toks[i+1], toks[i+2]) {
				l.add(RuleNominalization, b.at[t.start],
					fmt.Sprintf("use the verb %q instead of %q", verb, "the "+noun+" of"),
					span(b, toks[i:i+3]))
			}
		}
	}
}

func (l *linter) checkMarketing(b *block, toks []token) {
	for _, t := range toks {
		if marketingAdjectives[t.lower] {
			l.add(RuleMarketing, b.at[t.start],
				"marketing word gives no technical information, state a fact or remove it", t.text)
		}
	}
}

func isAcronym(w string) bool {
	if len(w) < 2 || len(w) > 5 {
		return false
	}
	for _, r := range w {
		if !unicode.IsUpper(r) && !unicode.IsDigit(r) {
			return false
		}
	}
	return unicode.IsUpper([]rune(w)[0])
}

// nounBase returns the singular base of a noun in the list and whether the
// word was a plural form.
func nounBase(w string) (string, bool, bool) {
	if nouns[w] {
		return w, false, true
	}
	if strings.HasSuffix(w, "ies") && nouns[w[:len(w)-3]+"y"] {
		return w[:len(w)-3] + "y", true, true
	}
	if strings.HasSuffix(w, "es") && nouns[w[:len(w)-2]] {
		return w[:len(w)-2], true, true
	}
	if strings.HasSuffix(w, "s") && nouns[w[:len(w)-1]] {
		return w[:len(w)-1], true, true
	}
	return "", false, false
}

func (l *linter) checkNounCluster(b *block, toks []token) {
	var run []token
	runStartsSentence := false
	flush := func() {
		r := run
		run = nil
		if len(r) == 0 {
			return
		}
		// Drop a leading word that can be a verb in this position.
		first, _, _ := nounBase(r[0].lower)
		startIdx := -1
		for k, t := range toks {
			if t.start == r[0].start {
				startIdx = k
			}
		}
		prevVerbContext := runStartsSentence || (startIdx > 0 && verbContext[toks[startIdx-1].lower])
		if prevVerbContext && verbishNouns[first] {
			r = r[1:]
		}
		if len(r) > maxNounCluster {
			l.add(RuleNounCluster, b.at[r[0].start],
				fmt.Sprintf("%d nouns in a row, limit is %d: use a preposition or a relative clause", len(r), maxNounCluster),
				span(b, r))
		}
	}
	for i, t := range toks {
		if len(run) > 0 && !sameClause(b, run[len(run)-1], t) {
			flush()
		}
		if t.code {
			flush()
			continue
		}
		_, plural, ok := nounBase(t.lower)
		if !ok && !isAcronym(t.text) {
			flush()
			continue
		}
		// A capitalized word inside a sentence is a name. Names are not counted.
		if i > 0 && !isAcronym(t.text) && unicode.IsUpper([]rune(t.text)[0]) {
			flush()
			continue
		}
		if len(run) == 0 {
			runStartsSentence = i == 0
		}
		run = append(run, t)
		// Only the last noun of a cluster is plural. A plural is often a verb.
		if plural {
			flush()
		}
	}
	flush()
}

func isParticiple(w string) bool {
	if irregularParticiples[w] {
		return true
	}
	return len(w) > 4 && strings.HasSuffix(w, "ed") && !edNotParticiple[w]
}

// prevIsHedge tells if a hedge word comes right before index i.
func prevIsHedge(toks []token, i int) bool {
	return i > 0 && (hedges[toks[i-1].lower] || modalBeforePerfect[toks[i-1].lower])
}

func (l *linter) checkPassive(b *block, toks []token) {
	for i, t := range toks {
		if !beForms[t.lower] || prevIsHedge(toks, i) {
			continue
		}
		// Keep the hedge before "not": "may not be".
		if i > 1 && toks[i-1].lower == "not" && hedges[toks[i-2].lower] {
			continue
		}
		j := i + 1
		for j < len(toks) && midAdverbs[toks[j].lower] {
			j++
		}
		if j >= len(toks) || !sameClause(b, toks[j-1], toks[j]) {
			continue
		}
		w := toks[j].lower
		if !isParticiple(w) || adjectivalParticiples[w] || toks[j].code {
			continue
		}
		l.add(RulePassive, b.at[t.start],
			"passive voice: use the active voice when the actor is known and important",
			span(b, toks[i:j+1]))
	}
}

func (l *linter) checkCompound(b *block, toks []token) {
	for i, t := range toks {
		if prevIsHedge(toks, i) {
			continue
		}
		if i > 1 && toks[i-1].lower == "not" && hedges[toks[i-2].lower] {
			continue
		}
		if t.lower == "have" && i > 0 && toks[i-1].lower == "will" {
			continue
		}
		if haveForms[t.lower] || (t.lower == "will" && i+1 < len(toks) && toks[i+1].lower == "have") {
			j := i + 1
			if t.lower == "will" {
				j++
			}
			for j < len(toks) && midAdverbs[toks[j].lower] {
				j++
			}
			if j >= len(toks) || !sameClause(b, toks[j-1], toks[j]) {
				continue
			}
			w := toks[j].lower
			// "have used" yes, "have to" and "has a" no.
			if !isParticiple(w) {
				continue
			}
			// "has been deleted" is a passive. The passive check reports it.
			if w == "been" && j+1 < len(toks) && isParticiple(toks[j+1].lower) && !adjectivalParticiples[toks[j+1].lower] {
				continue
			}
			// "had" can be a past tense of "have" with an object: "had fixed costs".
			if j+1 < len(toks) && t.lower == "had" && nouns[toks[j+1].lower] {
				continue
			}
			l.add(RuleCompoundTense, b.at[t.start],
				"perfect tense: use a simple tense unless the tense carries real information",
				span(b, toks[i:j+1]))
			continue
		}
		if beForms[t.lower] && t.lower != "being" && t.lower != "been" && t.lower != "be" {
			j := i + 1
			for j < len(toks) && midAdverbs[toks[j].lower] {
				j++
			}
			if j >= len(toks) || !sameClause(b, toks[j-1], toks[j]) {
				continue
			}
			w := toks[j].lower
			if len(w) > 5 && strings.HasSuffix(w, "ing") && !ingAdjectives[w] && !toks[j].code {
				// "is something" or "is a thing": skip if a determiner follows.
				l.add(RuleCompoundTense, b.at[t.start],
					"progressive tense: use a simple tense unless the tense carries real information",
					span(b, toks[i:j+1]))
			}
		}
	}
}

// synonym tracking per file.
type synHit struct {
	term  string
	p     pos
	match string
}

type synFinding struct {
	p     pos
	msg   string
	match string
}

type synonymTracker struct {
	formToTerm map[string][2]int // form -> group, term index
	firstOne   map[int]map[int]synHit
	order      []int
}

func newSynonymTracker() *synonymTracker {
	st := &synonymTracker{formToTerm: map[string][2]int{}, firstOne: map[int]map[int]synHit{}}
	for g, group := range synonymGroups {
		for k, term := range group {
			for _, f := range wordForms(term) {
				st.formToTerm[f] = [2]int{g, k}
			}
		}
	}
	return st
}

func (st *synonymTracker) record(g, k int, h synHit) {
	m := st.firstOne[g]
	if m == nil {
		m = map[int]synHit{}
		st.firstOne[g] = m
		st.order = append(st.order, g)
	}
	if _, seen := m[k]; !seen {
		m[k] = h
	}
}

func (st *synonymTracker) scan(b *block, toks []token) {
	for i, t := range toks {
		if t.code {
			continue
		}
		if i+1 < len(toks) && sameClause(b, t, toks[i+1]) {
			two := t.lower + " " + toks[i+1].lower
			if gk, ok := st.formToTerm[two]; ok {
				st.record(gk[0], gk[1], synHit{synonymGroups[gk[0]][gk[1]], b.at[t.start], span(b, toks[i:i+2])})
				continue
			}
		}
		if gk, ok := st.formToTerm[t.lower]; ok {
			st.record(gk[0], gk[1], synHit{synonymGroups[gk[0]][gk[1]], b.at[t.start], t.text})
		}
	}
}

func (st *synonymTracker) findings() []synFinding {
	var out []synFinding
	for _, g := range st.order {
		m := st.firstOne[g]
		if len(m) < 2 {
			continue
		}
		var hits []synHit
		for _, h := range m {
			hits = append(hits, h)
		}
		sort.Slice(hits, func(i, j int) bool {
			if hits[i].p.line != hits[j].p.line {
				return hits[i].p.line < hits[j].p.line
			}
			return hits[i].p.col < hits[j].p.col
		})
		var terms []string
		for _, h := range hits {
			terms = append(terms, fmt.Sprintf("%q (line %d)", h.term, h.p.line))
		}
		second := hits[1]
		out = append(out, synFinding{second.p,
			fmt.Sprintf("one term for one meaning: the file uses %s", strings.Join(terms, ", ")),
			second.match})
	}
	return out
}
