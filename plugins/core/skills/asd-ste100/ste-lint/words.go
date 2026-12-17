package main

import "strings"

// The word lists below are our own selection of common English words. They
// are not the ASD-STE100 dictionary. They are a direction for plain writing.

// set makes a lookup set from a space-separated list.
func set(words string) map[string]bool {
	m := map[string]bool{}
	for _, w := range strings.Fields(words) {
		m[w] = true
	}
	return m
}

// imperativeVerbs start an instruction. The list holds verbs that are rarely
// nouns at the start of a sentence, so the instruction limit is not applied
// to a description by mistake.
var imperativeVerbs = set(`add adjust apply ask avoid build call change check choose clean
clear close compare configure confirm connect copy create define delete describe disable do
download edit enable ensure examine find follow give go include install keep let list load
look make mark merge move name open pass prepare print publish push put read rebase record
remove rename repeat replace report restart restore return review run save see select send
set show sign skip sort split start state stop tell test try type update upgrade use verify
wait write never always`)

// conditionStarts open a condition clause before an instruction.
var conditionStarts = set(`if when before after unless while once until where`)

// modals and other words after which a verb follows.
var verbContext = set(`to can cannot could will would shall should may might must do does did
not never also then and or i we you they he she it that which who`)

// hedges are never reported.
var hedges = set(`may might could`)

// beForms are forms of "be" for the passive and progressive checks.
var beForms = set(`am is are was were be been being isn't aren't wasn't weren't`)

// haveForms start a perfect tense.
var haveForms = set(`has have had hasn't haven't hadn't`)

// modalBeforePerfect: a perfect tense after these words is kept, because the
// modal carries a hedge or another real meaning ("may have failed").
var modalBeforePerfect = set(`may might could should must would can't couldn't shouldn't wouldn't`)

// adverbs that can stand between an auxiliary and a participle.
var midAdverbs = set(`not also always never often still already just now then automatically
usually only all both each correctly successfully manually`)

// irregularParticiples are past participles that do not end in -ed.
var irregularParticiples = set(`been done gone seen taken given made written built sent found
kept left lost chosen broken spoken known shown grown thrown drawn driven ridden eaten fallen
forgotten gotten hidden begun become held brought bought caught taught thought fought sought
told sold paid said laid meant felt dealt slept spent lent bent met led fed fled stood
understood won struck stuck hung dug spun sung rung drunk shrunk sunk worn torn sworn frozen
woken stolen bitten beaten forbidden proven overridden rewritten withdrawn undone redone
mistaken shaken split shut hit cut put set let quit cast upset rebuilt rerun overwritten
inherited`)

// edNotParticiple are words that end in -ed but are not past participles.
var edNotParticiple = set(`need speed feed seed bed red shed hundred sacred naked wicked
kindred embed bred breed proceed exceed succeed indeed weed reed greed steed creed bleed`)

// adjectivalParticiples often act as adjectives after "be". The passive check
// does not report them.
var adjectivalParticiples = set(`based detailed advanced experienced complicated interested
tired concerned supposed used involved required allowed expected done finished gone
known called named located aligned enabled disabled installed signed merged closed opened
dated limited mixed related united varied certified licensed qualified dedicated sophisticated
outdated deprecated unused unknown unexpected unrelated unsigned unsupported supported
pinned scoped broken`)

// ingAdjectives often follow "be" without a progressive meaning.
var ingAdjectives = set(`missing pending existing following remaining interesting confusing
misleading ongoing outstanding amazing boring willing during nothing something anything
everything thing string matching corresponding failing passing running blocking breaking
leading trailing outgoing incoming upcoming coming`)

// phrasalVerbs maps a verb plus particle to a suggestion. Each key is the base
// form. The check also finds -s, -ed and -ing forms and irregular forms.
var phrasalVerbs = map[string]string{
	"set up":      "install, configure or prepare",
	"find out":    "find, learn or identify",
	"carry out":   "do or perform",
	"figure out":  "find or calculate",
	"point out":   "show or tell",
	"fill out":    "complete",
	"fill in":     "write or complete",
	"look up":     "find",
	"look into":   "examine",
	"pick up":     "get or use",
	"turn on":     "start or enable",
	"turn off":    "stop or disable",
	"turn into":   "become",
	"give up":     "stop",
	"check out":   "examine, or switch to (git)",
	"come up":     "occur or find",
	"come across": "find",
	"go over":     "examine",
	"bring up":    "show or mention",
	"break down":  "divide or fail",
	"back up":     "copy or save a copy",
	"clean up":    "clean or remove",
	"end up":      "become",
	"get rid":     "remove",
	"hand over":   "give",
	"keep up":     "continue",
	"leave out":   "omit",
	"make up":     "form or invent",
	"put off":     "delay",
	"rule out":    "exclude",
	"run into":    "find or meet",
	"shut down":   "stop",
	"sort out":    "solve",
	"take over":   "replace or control",
	"throw away":  "discard",
	"try out":     "test",
	"turn out":    "become or show",
	"work out":    "calculate or solve",
	"write down":  "write",
	"spin up":     "start",
	"wrap up":     "finish",
	"boot up":     "start",
	"sign up":     "register",
	"hold off":    "wait",
	"call off":    "cancel",
	"put up":      "accept",
}

// verbForms gives the irregular forms of the verbs in phrasalVerbs.
var verbForms = map[string][]string{
	"set":    {"set", "sets", "setting"},
	"find":   {"find", "finds", "found", "finding"},
	"carry":  {"carry", "carries", "carried", "carrying"},
	"come":   {"come", "comes", "came", "coming"},
	"go":     {"go", "goes", "went", "gone", "going"},
	"bring":  {"bring", "brings", "brought", "bringing"},
	"break":  {"break", "breaks", "broke", "broken", "breaking"},
	"get":    {"get", "gets", "got", "gotten", "getting"},
	"keep":   {"keep", "keeps", "kept", "keeping"},
	"leave":  {"leave", "leaves", "left", "leaving"},
	"make":   {"make", "makes", "made", "making"},
	"put":    {"put", "puts", "putting"},
	"run":    {"run", "runs", "ran", "running"},
	"shut":   {"shut", "shuts", "shutting"},
	"take":   {"take", "takes", "took", "taken", "taking"},
	"throw":  {"throw", "throws", "threw", "thrown", "throwing"},
	"write":  {"write", "writes", "wrote", "written", "writing"},
	"spin":   {"spin", "spins", "spun", "spinning"},
	"give":   {"give", "gives", "gave", "given", "giving"},
	"hold":   {"hold", "holds", "held", "holding"},
	"try":    {"try", "tries", "tried", "trying"},
	"wrap":   {"wrap", "wraps", "wrapped", "wrapping"},
	"sign":   {"sign", "signs", "signed", "signing"},
	"call":   {"call", "calls", "called", "calling"},
	"end":    {"end", "ends", "ended", "ending"},
	"hand":   {"hand", "hands", "handed", "handing"},
	"back":   {"back", "backs", "backed", "backing"},
	"rule":   {"rule", "rules", "ruled", "ruling"},
	"sort":   {"sort", "sorts", "sorted", "sorting"},
	"work":   {"work", "works", "worked", "working"},
	"pick":   {"pick", "picks", "picked", "picking"},
	"turn":   {"turn", "turns", "turned", "turning"},
	"look":   {"look", "looks", "looked", "looking"},
	"fill":   {"fill", "fills", "filled", "filling"},
	"point":  {"point", "points", "pointed", "pointing"},
	"check":  {"check", "checks", "checked", "checking"},
	"clean":  {"clean", "cleans", "cleaned", "cleaning"},
	"figure": {"figure", "figures", "figured", "figuring"},
	"boot":   {"boot", "boots", "booted", "booting"},
}

// particleObjects may stand between a verb and its particle: "set it up".
var particleObjects = set(`it them this that these those everything something`)

// lightVerbs carry a nominalization: "make a decision" instead of "decide".
// The value tells which nouns the verb is checked with: "" means all nouns in
// nominalizations, otherwise a space-separated list.
var lightVerbs = map[string]string{
	"make": "", "perform": "", "conduct": "", "undertake": "", "effect": "",
	"do":      "review check search analysis update installation verification validation comparison assessment evaluation examination calculation investigation inspection cleanup",
	"give":    "explanation description approval confirmation notification recommendation consideration",
	"provide": "explanation description confirmation notification recommendation",
	"take":    "decision consideration measurement",
	"have":    "discussion",
}

// lightVerbForms maps each inflected form to its base in lightVerbs.
var lightVerbForms = map[string]string{
	"make": "make", "makes": "make", "made": "make", "making": "make",
	"perform": "perform", "performs": "perform", "performed": "perform", "performing": "perform",
	"conduct": "conduct", "conducts": "conduct", "conducted": "conduct", "conducting": "conduct",
	"undertake": "undertake", "undertakes": "undertake", "undertook": "undertake", "undertaken": "undertake",
	"effect": "effect", "effects": "effect", "effected": "effect",
	"do": "do", "does": "do", "did": "do", "doing": "do", "done": "do",
	"give": "give", "gives": "give", "gave": "give", "given": "give", "giving": "give",
	"provide": "provide", "provides": "provide", "provided": "provide", "providing": "provide",
	"take": "take", "takes": "take", "took": "take", "taken": "take", "taking": "take",
	"have": "have", "has": "have", "had": "have", "having": "have",
}

// nominalizations maps an action noun to the verb that says the same thing.
var nominalizations = map[string]string{
	"decision": "decide", "installation": "install", "verification": "verify",
	"validation": "validate", "comparison": "compare", "analysis": "analyze",
	"assessment": "assess", "adjustment": "adjust", "selection": "select",
	"explanation": "explain", "description": "describe", "consideration": "consider",
	"discussion": "discuss", "attempt": "try", "calculation": "calculate",
	"modification": "change", "investigation": "examine", "recommendation": "recommend",
	"examination": "examine", "evaluation": "evaluate", "determination": "determine",
	"implementation": "implement", "configuration": "configure", "deletion": "delete",
	"removal": "remove", "creation": "create", "execution": "run",
	"utilization": "use", "completion": "complete", "preparation": "prepare",
	"cancellation": "cancel", "submission": "submit", "termination": "stop",
	"insertion": "insert", "activation": "activate", "deactivation": "deactivate",
	"initialization": "initialize", "optimization": "optimize", "generation": "generate",
	"correction": "correct", "inspection": "inspect", "measurement": "measure",
	"approval": "approve", "confirmation": "confirm", "notification": "notify",
	"replacement": "replace", "reduction": "reduce", "addition": "add",
	"establishment": "establish", "identification": "identify", "migration": "migrate",
	"review": "review", "check": "check", "change": "change", "update": "update",
	"use": "use", "reference": "refer", "cleanup": "clean", "request": "request", "search": "search",
	"recovery": "recover", "conversion": "convert", "allocation": "allocate",
}

// lightVerbOnly marks nouns that are common as plain nouns. They are reported
// only after a light verb ("make a change"), not before "of".
var lightVerbOnly = set(`review check change update use reference request search attempt
decision description discussion approval addition configuration migration analysis
recommendation explanation selection comparison`)

// marketingAdjectives are words of praise that give no technical information.
var marketingAdjectives = set(`seamless seamlessly powerful robust cutting-edge
state-of-the-art best-in-class world-class revolutionary innovative game-changing
blazing blazingly lightning-fast effortless effortlessly elegant elegantly stunning amazing
awesome incredible incredibly delightful magical next-generation next-gen industry-leading
leading-edge unparalleled unprecedented ultimate intuitive sleek breathtaking turnkey
best-of-breed enterprise-grade battle-tested bulletproof supercharge supercharged
streamlined holistic world-leading first-class top-notch hassle-free superb fantastic
groundbreaking`)

// nouns is a list of common technical nouns for the noun-cluster check. A word
// outside this list breaks a cluster, so the check misses clusters rather than
// report a false one.
var nouns = set(`file config configuration server user session cache error message commit branch
request response token key data test build release version plugin skill hook database
table column row index log rule check status code path name value type field service
cluster node network port address process job queue task worker policy access permission
account password credential certificate input output report result page link image list
item event time date size limit count number line string word sentence paragraph text
document folder directory system setting option flag mode level state change update
manager handler model store source target script command tool package module library
function method class object interface endpoint header body payload client host container
volume backup storage memory disk cpu load balancer gateway proxy schema migration query
transaction lock timeout retry connection socket stream buffer pipeline deployment
environment variable secret signature review approval merge conflict owner team project
repository repo issue ticket feature bug fix performance security monitoring alert metric
dashboard health length width height format template name author email id url uri
marketplace catalog manifest checksum linter lint hash entry entries summary baseline
argument parameter header footer trailer scope subject description title prompt agent
chat reply comment documentation`)

// verbishNouns are nouns in the list above that are also common verbs. A
// cluster does not start with one of them after a word that comes before a verb.
var verbishNouns = set(`build test check log run update change fix report review merge
index list store access release lock load push pull commit cache stream queue process name
type set sign hook request query filter sort track match call return link alert format
lint hash comment reply prompt entry time count limit fix backup`)

// synonymGroups are groups of words that a text should not mix. The first
// word in each group is the suggested term only by convention.
var synonymGroups = [][]string{
	{"folder", "directory"},
	{"repository", "repo"},
	{"delete", "remove", "erase"},
	{"choose", "select", "pick"},
	{"show", "display"},
	{"get", "fetch", "retrieve", "obtain"},
	{"make sure", "ensure"},
	{"use", "utilize", "employ"},
	{"stop", "halt", "terminate"},
	{"start", "launch", "initiate"},
	{"help", "assist"},
	{"fix", "repair"},
	{"change", "modify", "alter"},
	{"need", "require"},
	{"buy", "purchase"},
	{"try", "attempt"},
	{"tell", "inform", "notify"},
}

// wordForms returns the inflected forms of a regular English verb or noun.
func wordForms(base string) []string {
	if strings.Contains(base, " ") {
		parts := strings.SplitN(base, " ", 2)
		var out []string
		for _, f := range wordForms(parts[0]) {
			out = append(out, f+" "+parts[1])
		}
		return out
	}
	forms := []string{base}
	switch {
	case strings.HasSuffix(base, "e"):
		forms = append(forms, base+"s", base+"d", base[:len(base)-1]+"ing")
	case strings.HasSuffix(base, "y") && !strings.ContainsAny(base[len(base)-2:len(base)-1], "aeiou"):
		forms = append(forms, base[:len(base)-1]+"ies", base[:len(base)-1]+"ied", base+"ing")
	case strings.HasSuffix(base, "h") || strings.HasSuffix(base, "s") || strings.HasSuffix(base, "x"):
		forms = append(forms, base+"es", base+"ed", base+"ing")
	default:
		forms = append(forms, base+"s", base+"ed", base+"ing")
	}
	switch base {
	case "stop":
		forms = append(forms, "stopped", "stopping")
	case "show":
		forms = append(forms, "shown")
	case "get":
		forms = []string{"get", "gets", "got", "gotten", "getting"}
	case "buy":
		forms = []string{"buy", "buys", "bought", "buying"}
	case "tell":
		forms = []string{"tell", "tells", "told", "telling"}
	case "fix":
		forms = []string{"fix", "fixes", "fixed", "fixing"}
	case "start":
		// "start" is the plain word, keep regular forms.
	}
	return forms
}
