---
name: commit-conventions
description: Before you write or edit commit messages, pull requests or documentation, use these rules in all repositories. Before you merge a PR, apply these rules. If commitlint, a commit-msg hook or a PR title check rejects a message, use this skill. Follow Conventional Commits 1.0.0 and ASD-STE100. For Russian documentation, adapt the STE rules to Russian. Omit AI and bot attribution.

metadata:
  origin: aimuzov
---

# Commit, PR and documentation conventions

These rules apply to all repositories of the owner, on all computers.
For writing rules, see [core:asd-ste100](../asd-ste100/SKILL.md).

Before you write a commit message, check the repository for these items.

- Find `commitlint.config.*`, `.commitlintrc*` or a `commitlint` key in `package.json`.
- Check for a commit-msg hook in `.husky/commit-msg`, `lefthook.yml` or `.pre-commit-config.yaml`.
- Check the directory that `git config core.hooksPath` specifies.
- Find a CI job that checks commit messages or PR titles.
- Find `CONTRIBUTING.md` or a PR template in `.github/`.

Follow the rules of the repository.
If they differ from this skill, give them priority.
Tell the owner about the difference.
If the repository has no checks, follow this skill.

## Commit message

Use [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):

```
<type>[(<scope>)][!]: <description>

[body]

[footers]
```

- Write the commit message, the PR title and the PR description in English.
- Use exactly one of these types. These are the types of
  `@commitlint/config-conventional`. Do not use other types.

  | type | use for |
  | --- | --- |
  | `build` | the build system, dependencies, packages or installers |
  | `chore` | other maintenance that does not change source or tests |
  | `ci` | CI configuration and CI scripts |
  | `docs` | a change to documentation only |
  | `feat` | a new function for users of the code or configuration |
  | `fix` | a bug fix |
  | `perf` | a performance improvement |
  | `refactor` | a code change that is not a fix and not a feature |
  | `revert` | a change that reverses an earlier commit |
  | `style` | a change to formatting only, with no change to behavior |
  | `test` | a change to tests only |

### Header

The scope is optional. There is no fixed list of scopes.

- If the commit changes one component, use its short name as the scope.
- Use the scopes that `git log` already shows.
- Write the scope in lowercase in parentheses. Examples include `fix(auth)`, `feat(cli)` and `build(docker)`.
- If the commit changes many components, omit the scope.
- Start the description with an imperative verb such as “add”. Avoid “added” and “adds”.
- Start with a lowercase letter. Avoid Sentence case, Start Case, PascalCase and UPPER CASE.
- Omit the final period.
- Limit the full header to 72 characters. The conventional commitlint configuration rejects headers above 100 characters.

### Body and footers

The body and footers are optional.

- Before the body, insert one blank line after the header.
- Explain the change and its purpose.
- Limit each line of the body to 100 characters.
- Before the footers, insert one blank line after the body.
- Use `Token: value` or `Token #value`. Examples include `Refs: #12` and `Closes #34`.
- For a breaking change, put `!` before the colon, as in `feat(api)!: ...`.
  You can also use the footer `BREAKING CHANGE: <what breaks and how to migrate>`.
  You can use both markers.
- Do not add AI or bot attribution. Omit `Co-authored-by:` trailers for agents or bots.
  Omit "Generated with ..." lines and robot emoji signatures.

### Revert a commit

1. Run `git revert --no-edit <sha>`.
2. Run `git commit --amend`.
3. Replace the default Git header `Revert "..."` with `revert: <header of the reverted commit>`.
4. Write `This reverts commit <full sha>.` in the body.

### Prepare a branch

Make one logical change in each commit.
The merge preserves each commit on main.
You can make `fixup!` and `squash!` commits locally.

- Before you push the branch, run `git rebase -i --autosquash`.
- Do not push `fixup!` commits.
- Keep merge commits out of the PR branch.
- To update the branch, use a rebase.

### Good messages

```
feat(cli): add the --dry-run option
fix(auth): retry the token refresh after a socket timeout
docs: add the rollback procedure
build(docker): pin buildx 0.39.1
ci: run commitlint on each commit in the pull request
refactor!: rename the configuration keys

feat(api)!: remove the v1 token endpoint

Clients must call /v2/token. The API no longer includes the v1 handler.

BREAKING CHANGE: /v1/token returns 404.
```

### Bad messages

```
Add docker support                      # no type
feature: add docker                     # the type is not in the list
feat: Add docker support                # the description is in Sentence case
feat(Docker) add docker                 # no colon after the scope
fix: handle timeout.                    # a period at the end
Revert "feat: x"                        # the default git revert header
Merge branch 'main' into feature        # a merge commit
fix: исправить таймаут                  # not English
fix: y                                  # AI attribution in the body:
                                        #   Co-authored-by: Claude <...>
```

## Pull request

- Write the title as a Conventional Commits header in English. The rules
  above apply to the title. If the PR has one commit, use the header of
  that commit.
- Write the description in English, in ASD-STE100. Do not add AI or bot
  attribution. If the repository has a PR template, use it. If the
  repository has no PR template, use this template:

```markdown
## Summary

<What the PR changes and why. Use 1 to 3 sentences.>

## Changes

- <change>
- <change>

## Testing

- <the command that you ran and its result>

## Rollback

<How to undo the change, or "Revert the commits.">

<!-- Optional: Depends on #<n>. Closes #<n>. Breaking changes and migration. -->
```

## Merge a pull request

The owner signs each commit on main. Merge a PR only with a local
fast-forward. Do not use the GitHub squash, rebase or merge buttons. These
buttons make new commits without the signature of the owner.

```sh
git fetch origin
git switch <pr-branch>
git rebase --gpg-sign origin/main
git push --force-with-lease
git switch main
git merge --ff-only origin/main
git merge --ff-only <pr-branch>
git push origin main
```

The rebase signs the commits again. If the branch already starts at
`origin/main`, the rebase changes nothing. After the push, GitHub shows
the PR as merged.

## English text: ASD-STE100

Write all English text in ASD-STE100 Simplified Technical English. This
includes commit messages, PR titles, PR descriptions and English
documentation.

| rule | limit |
| --- | --- |
| sentence length in procedures (instructions) | 20 words or fewer |
| sentence length in descriptions | 25 words or fewer |
| paragraph length | 6 sentences or fewer |
| instructions per sentence | one |
| noun clusters | 3 words or fewer |

- Use the imperative for instructions: "Run the test." Put a condition
  before the instruction: "If the check fails, read the log."
- Use the active voice in procedures.
  In descriptions, if you do not know the actor, you can use the passive voice.
- Use simple tenses for the present, past and future.
  Do not use forms such as `has been`, `is doing` and `would have`.
- Use one word for one meaning. Use one term for one thing throughout the text.
  For example, if you choose “directory”, do not switch to `folder`.
- Avoid phrasal verbs. If the meaning stays the same, use “start” for `set up` or `kick off`.
- For `get rid of`, use “remove”. For `look into`, use “examine”.

- You can use technical names: commands, file names, products, options.
- Use articles ("the", "a") and short words. Do not use slang or idioms.
- No tool checks the STE dictionary. Check these rules yourself.

| bad | good |
| --- | --- |
| The token is being refreshed by the helper which has been set up so that it kicks off a retry when the socket times out. | The helper refreshes the token. If the socket reaches its timeout, the helper tries again. |
| Set up and run the tests. | Install the dependencies. Then run the tests. |
| fix: tokens got messed up after restart | fix(auth): keep the token after a restart |
| Implement GitHub App installation token cache invalidation logic | Remove expired GitHub App tokens from the cache |
| It might be a good idea to maybe check the logs. | You could examine the logs. |

## Documentation language

Write documentation in the language that the repository already uses for
documentation. If the repository has no documentation, ask the owner about
the language. Commit messages and PRs are always in English. For English
documentation, use ASD-STE100.

If the documentation is in Russian, use the STE rules adapted to Russian.
A more precise Russian standard can replace these rules later.

- В инструкциях пишите до 20 слов в предложении, в описаниях — до 25.
- В каждой инструкции укажите одно действие.
- Используйте повелительное наклонение. Например, «Запустите тест».
  Избегайте фразы «Нужно будет запустить тест».
- Сначала укажите условие. Например, «Если проверка не прошла, откройте журнал».
- Используйте действительный залог. Например, «Хук отклоняет коммит».
  Избегайте фразы «Коммит отклоняется хуком».
- Для одного понятия используйте один термин во всём тексте.
  Не меняйте «каталог» на «папку» или «директорию».
- В каждом абзаце пишите до шести предложений.
- Избегайте канцелярита и цепочек существительных.
  Пишите «проверка подписи» вместо «осуществление проверки наличия подписи».
- Сохраняйте технические имена команд, файлов и параметров.

## Check a message

If the repository has a commit-msg hook, the hook checks each commit. If
commitlint is in the dependencies of the repository, you can check the
messages of the branch manually:

```sh
printf '%s\n' 'feat(x): add y' | npx --no-install commitlint
npx --no-install commitlint --from origin/main --to HEAD
```

If the repository uses a different package manager, use it instead of
`npx`. If the repository has no checks, compare each message with the
rules above.

To correct the last commit, run `git commit --amend`. To correct an earlier
commit, run `git rebase -i`. Select `reword` for that commit.
