---
name: asd-ste100
description: Write all text in Simplified Technical English (ASD-STE100) style. This includes chat replies to the owner, documentation, commit messages, PR titles and bodies, code comments and agent prompts. Russian text follows the adapted rules. Use when you write or review any text, or when you run the ste-lint checker.
metadata:
  origin: local
---

# ASD-STE100: Simplified Technical English

The owner wants one plain style for all text. This skill gives the rules and a checker. The rules come from the public description of ASD-STE100 Issue 9. The official STE dictionary is not public for redistribution. Thus the word rules here give a direction. They are not a dictionary check.

## Scope

Use this style for all text that you write:

- Chat replies to the owner.
- Documentation, READMEs and skill files.
- Commit messages, PR titles and PR bodies.
- Code comments and error messages.
- Prompts for other agents.

When you write your own text, write in this style directly. Do not show a rule table for your own text. Show a table of findings only when the user asks for a review of a text.

## Two levels

| Level | Use for | Structural rules | Word rules |
| --- | --- | --- | --- |
| strict | commit messages, error messages, instructions, procedures, agent prompts | required | required |
| relaxed | PR bodies, READMEs, chat replies | required | advisory |

At the relaxed level, the structural rules stay strict. You can use a word outside the word rules when it is clearer for the reader.

## Keep the meaning

The style must not change the meaning of a text.

- Keep every condition, number, limit and unit.
- Keep every hedge. Do not change "may", "might" or "could" into a fact.
- Keep a negative as a negative.
- If a short form loses information, use two sentences.

## Structural rules

1. Write sentences of 20 words or fewer in instructions. Write sentences of 25 words or fewer in descriptions.
2. Write paragraphs of 6 sentences or fewer.
3. Write one instruction in one sentence.
4. Use the imperative for instructions: "Run the tests", not "You should run the tests".
5. Put a condition before the instruction: "If the test fails, read the log."
6. Use the active voice. Use the passive voice only when the actor is unknown or not important.
7. Use simple tenses: present, past and future. Keep a compound tense only when it carries real information. A hedge such as "may have failed" is real information.
8. Do not use phrasal verbs. Write "install" or "configure", not "set up". Write "find", not "find out".
9. Do not use semicolons. Write two sentences or a list.
10. Use 3 nouns in a row or fewer. Write "the length of the commit message header", not "the commit message header length".
11. Do not omit articles or verbs. Write "Open the file", not "Open file".
12. Use a numbered list for 3 or more steps in a sequence.

A heading, a table cell or a list item that is not a sentence can be short. The rules for articles and verbs apply to sentences.

## Word rules

1. Use one word for one meaning. For example, "clear" means "easy to see", so do not also use it for "delete".
2. Use one term for one thing. If the text says "directory", do not write "folder" later.
3. Use verbs, not nouns made from verbs. Write "install the package", not "perform the installation of the package".
4. Do not use marketing adjectives such as "seamless", "powerful", "robust" or "cutting-edge". Give a fact or a number.
5. Use plain, common words: "use", not "utilize". "Start", not "initiate". "Help", not "facilitate".
6. Keep technical names as they are: commands, flags, file names, product names and API names.

## Examples

| Not STE | STE |
| --- | --- |
| Set up the hook; then run the tests. | Install the hook. Then run the tests. |
| The file was deleted by the job. | The job deleted the file. |
| We have made a decision to remove the flag. | We removed the flag. |
| We will be running the tests. | We will run the tests. |
| A powerful, seamless linter. | A linter with 10 rules. |
| Check commit message header length. | Check the length of the commit message header. |

## Russian text

Линтер ste-lint проверяет только английский текст. Для русского текста правила ниже применяй сам.

- Пиши короткие предложения: до 20 слов в инструкции и до 25 слов в описании.
- Пиши одно действие в одной инструкции.
- Пиши инструкцию в повелительном наклонении: «Запусти тесты», а не «Необходимо осуществить запуск тестов».
- Пиши условие перед действием: «Если тест упал, прочитай лог».
- Пиши в активном залоге: «Скрипт удаляет файл», а не «Файл удаляется скриптом».
- Используй один термин для одного понятия во всём тексте.
- Не используй точку с запятой. Раздели мысль на два предложения или на список.
- Не пиши канцеляритом. Пиши глагол, а не отглагольное существительное: «проверь», а не «произведи проверку».
- Не пиши цепочки существительных в родительном падеже: «длина заголовка коммита», а не «проверка длины заголовка сообщения коммита».
- Для 3 и более шагов используй нумерованный список.
- Сохраняй смысл: все условия, числа и оговорки. Не превращай «может» в факт.

## The ste-lint checker

The `ste-lint` directory holds a checker in Go. It uses only the Go standard library. It checks English text only. It skips code blocks, inline code, URLs, Markdown tables and YAML front matter.

| Rule | Severity | What it finds |
| --- | --- | --- |
| `semicolon` | hard | a semicolon in prose |
| `sentence-length` | hard | more than 20 words in an instruction or 25 words in a description |
| `paragraph-length` | hard | more than 6 sentences in a paragraph |
| `phrasal-verb` | hard | a verb and a particle, such as "set up" |
| `nominalization` | hard | a verb and a noun made from a verb, such as "make a decision" |
| `marketing-adjective` | hard | a word of praise, such as "seamless" |
| `noun-cluster` | hard | more than 3 known nouns in a row |
| `passive-voice` | advisory | a form of "be" and a past participle |
| `compound-tense` | advisory | a perfect or a progressive tense |
| `synonym-rotation` | advisory | two words from one synonym group in one file |

The checker never reports a hedge: "may", "might" or "could". It finds fewer problems than a human reviewer. It prefers a missed problem to a wrong finding. Thus a clean result does not prove that the text is STE.

### Build and run

Go must be on the PATH. Use the directory of this SKILL.md as the skill directory.

```sh
cd <skill-dir>/ste-lint
go test ./...
go build -o "$HOME/.local/bin/ste-lint" .
```

Check files or standard input:

```sh
ste-lint README.md docs/*.md
git diff --cached --name-only -- '*.md' | xargs ste-lint
printf '%s\n' "Run the tests; then commit." | ste-lint
```

Check a commit message:

```sh
git log -1 --format=%B | ste-lint --commit-msg
ste-lint --commit-msg .git/COMMIT_EDITMSG
```

In `--commit-msg` mode, the checker skips comment lines and the text below the scissors line. It skips trailers such as `Signed-off-by: ...` and `Refs: #12`. It checks the description in the header, but the sentence rules do not check the length of the header. It checks the body.

### Flags and output

| Flag | Effect |
| --- | --- |
| `--json` | Print the findings and the summary as JSON. |
| `--disable rule1,rule2` | Do not run these rules. |
| `--baseline N` | Allow N hard findings. |
| `--commit-msg` | Read the input as a git commit message. |
| `--relaxed` | Make the word rules advisory. |
| `--quiet` | Print only the hard findings and the summary. |

Each finding has this format: `file:line:col rule: message [match]`. The last line gives the number of hard and advisory findings. The exit code is 1 when the number of hard findings is more than the baseline. The exit code is 2 for a usage error or an input error. Otherwise, the exit code is 0.

### How to review a text

When the user asks for a review, do these steps:

1. Run `ste-lint` on the text.
2. Read the text yourself. Find the problems that the checker cannot find.
3. Show a table with the line, the rule, the problem and a fix.
4. Make sure that each fix keeps the meaning.
