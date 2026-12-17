package main

import "strings"

var messages = map[string]string{
	"semicolon":           "Use a period.",
	"sentence-length":     "Shorten the sentence.",
	"paragraph-length":    "Start a new paragraph before sentence seven.",
	"phrasal-verb":        "If the meaning stays the same, use one verb.",
	"nominalization":      "Use the verb for this action.",
	"marketing-adjective": "Remove the sales claim.",
	"noun-cluster":        "Check this group of four nouns.",
	"passive-voice":       "If the actor matters, name the actor.",
	"compound-tense":      "If the meaning stays the same, use a simple tense.",
	"synonym-rotation":    "Check whether these terms refer to the same thing.",
}

func words(s string) map[string]bool {
	set := map[string]bool{}
	for _, w := range strings.Fields(s) {
		set[w] = true
	}
	return set
}

var (
	commands    = words("add adjust apply attach avoid build call change check choose clean click close compare confirm connect copy create delete disconnect do download edit enter ensure examine find follow get give go hold if insert inspect install keep make move open perform place press pull push put read record remove replace reset restart return review run save select send set show start stop switch take test turn type update use verify wait when write")
	phrasal     = words("carry-out figure-out find-out set-up shut-down turn-off turn-on look-up fill-in put-off look-into bring-up throw-away take-apart back-up switch-off switch-on")
	marketing   = words("world-class best-in-class revolutionary groundbreaking incredible amazing cutting-edge game-changing unparalleled industry-leading state-of-the-art")
	actions     = words("inspection verification installation evaluation investigation calculation measurement replacement assessment analysis adjustment review")
	nouns       = words("access air aircraft assembly battery cable control data database door engine filter flow fuel housing inlet oil outlet panel pipe power pressure pump relay safety sensor supply switch system tank temperature test user unit valve water")
	participles = words("built broken done found given kept known lost made read run seen sent set shown taken told written")
	be          = words("am is are was were be been being")
	terms       = map[string]string{"folder": "directory", "directory": "folder", "filename": "file-name", "file-name": "filename", "hostname": "host-name", "host-name": "hostname"}
)

type checker struct {
	file     string
	findings []finding
	seen     map[string]string
}

func (c *checker) add(w word, id, match string) {
	advisory := id == "passive-voice" || id == "compound-tense" || id == "synonym-rotation"
	c.findings = append(c.findings, finding{c.file, w.line, w.col, id, messages[id], match, advisory})
}

func (c *checker) check(ws []word, subject bool) {
	limit := 25
	if commands[ws[0].lower] && (len(ws) < 2 || ws[1].lower != "you") {
		limit = 20
	}
	at := func(i int) string {
		if i < 0 || i >= len(ws) {
			return ""
		}
		return ws[i].lower
	}
	cluster := 0
	hedge := false
	for i, w := range ws {
		a, b, d := w.lower, at(i+1), at(i+2)
		if !subject && i == limit {
			c.add(w, "sentence-length", w.raw)
		}
		if marketing[a] {
			c.add(w, "marketing-adjective", w.raw)
		}
		if other := terms[a]; other != "" && c.seen[a] == "" {
			if first := c.seen[other]; first != "" {
				c.add(w, "synonym-rotation", first+" / "+w.raw)
			}
			c.seen[a] = w.raw
		}
		if w.breakBefore {
			cluster = 0
		}
		if nouns[a] && !(i == 0 && commands[a]) {
			cluster++
		} else {
			cluster = 0
		}
		match := func(n int) string {
			parts := make([]string, n)
			for j := range parts {
				parts[j] = ws[i+j].raw
			}
			return strings.Join(parts, " ")
		}
		if cluster == 4 {
			start := i - 3
			c.add(ws[start], "noun-cluster", ws[start].raw+" "+ws[start+1].raw+" "+ws[start+2].raw+" "+w.raw)
		}
		if b != "" && !ws[i+1].breakBefore && phrasal[a+"-"+b] {
			c.add(w, "phrasal-verb", match(2))
		}
		if a == "perform" || a == "conduct" || a == "make" {
			j := i + 1
			if b == "a" || b == "an" || b == "the" {
				j++
			}
			if actions[at(j)] {
				c.add(w, "nominalization", match(j-i+1))
			}
		}
		if a == "may" || a == "might" || a == "could" {
			hedge = true
		}
		if hedge {
			continue
		}
		span := 2
		if b == "not" || b == "already" || b == "just" {
			b = d
			span++
		}
		past := participles[b] || (len(b) > 4 && strings.HasSuffix(b, "ed"))
		if be[a] && past && b != "required" && b != "based" && b != "located" {
			c.add(w, "passive-voice", match(span))
		}
		perfect := (a == "have" || a == "has" || a == "had") && (past || b == "been")
		progressive := be[a] && len(b) > 5 && strings.HasSuffix(b, "ing") && b != "missing" && b != "during" && b != "nothing"
		if perfect || progressive {
			c.add(w, "compound-tense", match(span))
		}
	}
}
