---
name: asd-ste100
description: Use this style for all text. Apply it to chat replies, documentation, commits, pull requests, code comments and agent prompts.
---

# Write clear technical text

Use this guide for all text that you write for the owner.
It follows principles from ASD-STE100 Issue 9.
For issue, branch, commit and pull request rules, see [core:contributing](../contributing/SKILL.md).
The official dictionary is unavailable for redistribution.
The word lists give guidance. They cannot verify compliance with the dictionary.

## Choose a level

- Use strict rules for commit messages, error messages, instructions, procedures and agent prompts.
- Use relaxed rules for chat replies, README files and pull request bodies.
- For other text, including code comments and pull request titles, use strict rules.

At both levels, apply all the rules for structure.
At the relaxed level, use the rules for word choice as advice.
For a procedure in a relaxed document, apply the strict rules to the procedure.

## Keep the meaning

Keep each condition, number, unit and exception.
Keep the same degree of certainty.
For example, “The test may have failed” describes a possibility.
“The test failed” states a fact.
Do not make this change.

Write your text in this style from the start.
If the user requests a text review, show a table of rules.
Otherwise, omit the table.
For each problem, give the original text, the rule and a correction.

## Structure

- Limit each instruction to 20 words.
- Limit each descriptive sentence to 25 words.
- Limit each paragraph to six sentences.
- Give one instruction per sentence.
- Start the action with an imperative verb.
- Put the condition before the action. For example, “If the light is red, stop the pump.”
- For three or more steps, use a numbered list.
- Use the active voice. If the actor is unknown or unimportant, you can use the passive voice.
- Use simple tenses. If a compound tense adds information, keep it. For example, keep “may have failed.”
- Avoid phrasal verbs. If the meaning stays the same, use “inspect” for “look over”.
- Do not use semicolons.
- Use a maximum of three nouns in a group. Use prepositions to show the relations between groups.
- Include all necessary articles and verbs.

## Word choice

Use one meaning for each word.
Use one term for each thing.
Choose common words.
Use a verb to describe an action. For example, write “Inspect the valve.”
Remove adjectives that promote a product.

## Тексты на русском языке

Применяйте эти правила в ответах владельцу и в документации на русском языке.
Сохраняйте все условия, числа и оговорки.
Если сбой возможен, не пишите, что он произошёл.

- Пишите короткими предложениями. В инструкции используйте до 20 слов, в описании — до 25.
- В одном абзаце пишите до шести предложений.
- В каждой инструкции укажите одно действие.
- Используйте повелительное наклонение.
- Сначала укажите условие. Например, «Если лампа горит, остановите насос».
- Для трёх и более шагов используйте нумерованный список.
- Если исполнитель известен и важен, используйте действительный залог.
- Для одного понятия используйте один термин.
- Избегайте канцелярита и цепочек существительных. Пишите «проверьте насос» вместо «осуществите проверку насоса».
- Не ставьте точку с запятой.

Программа проверяет только английский текст.

## Check English text

Use Go 1.26 or later.
From the root of the repository, run these commands.

```sh
cd plugins/core/skills/asd-ste100/ste-lint
go test ./...
go build -o ./ste-lint .
./ste-lint ../SKILL.md
./ste-lint --relaxed ../../../../../README.md
printf '%s\n' 'Inspect the pump.' | ./ste-lint --json
./ste-lint --commit-msg /path/to/COMMIT_EDITMSG
```

For files, specify their paths. For standard input, omit the paths.

The default level is strict.
Use `--relaxed` for advice about word choice.
Use `--disable nominalization,marketing-adjective` to omit both checks.
Use `--baseline N` to permit N hard findings. The default is zero.

The program returns 1 if the number of hard findings exceeds the limit.
It returns 2 for an input error or an invalid option.
Otherwise, it returns 0.
The checks for passive voice, compound tenses and changes in terms always give advice.

The program estimates sentence type and noun groups from common words.
It skips fenced code, inline code, URLs and most Markdown tables.
In commit mode, it skips Git comments and trailers.
It checks the description in a Conventional Commits header without a sentence limit.
It checks the body with the usual limits.

Read the text again.
Check the meaning, the order of conditions and the number of actions.
The program cannot check every rule.
