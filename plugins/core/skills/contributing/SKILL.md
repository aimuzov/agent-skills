---
name: contributing
description: Use these rules in all repositories for issues, branches, commits, pull requests, merges and the language of documentation. Use them before you create or edit an issue or name, rename or push a branch. Also use them before you write a commit message or open, edit or merge a pull request. If commitlint, a commit-msg hook or a PR title check rejects a message, use this skill. The rules follow Conventional Commits 1.0.0 and omit AI and bot attribution.

metadata:
  origin: aimuzov
---

# Issue, branch, commit, PR and merge rules

These rules apply to all repositories of the owner, on all computers.
For writing rules, see [core:asd-ste100](../asd-ste100/SKILL.md).

Before you start, check the repository for these items.

- Find `commitlint.config.*`, `.commitlintrc*` or a `commitlint` key in `package.json`.
- Check for a commit-msg hook in `.husky/commit-msg`, `lefthook.yml` or `.pre-commit-config.yaml`.
- Check the directory that `git config core.hooksPath` specifies.
- Find a CI job that checks commit messages, PR titles or branch names.
- Find `CONTRIBUTING.md`, issue templates or a PR template in `.github/`.
- Run `gh label list` to see the labels of the repository.

Follow the rules of the repository.
If they differ from this skill, give them priority.
Tell the owner about the difference.
If the repository has no rules, follow this skill.

## Types

Use exactly one of these types in commit headers, PR titles and branch names.
These are the types of `@commitlint/config-conventional`.
Do not use other types.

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

## Issue

Write the title and the body in English.
Use one of four issue types.
Each type has one label and one commit type for the work that closes the issue.

| issue type | label | title | commit type | body content |
| --- | --- | --- | --- | --- |
| Bug | `bug` | the symptom and its trigger | `fix` | environment, version, steps, actual and expected result |
| Feature | `feature` | the user action and its result | `feat` | the need, the user action, the result and edge cases |
| Refactoring | `refactoring` | `Refactor <component> to <goal>` | `refactor` | the reason, the contracts to keep and the parity check |
| Research | `research` | the question to answer | `docs` or none | the decision, the comparison method and the deliverable |

- Write the title as a phrase in Sentence case, with no type prefix and no final period.
- Limit the title to 72 characters.
  Examples include “Token refresh fails after a socket timeout” and “Add a dry-run option to the CLI”.
- Add exactly one type label.
  If the repository has a different label for the same type, such as `enhancement`, use it.
  If the repository has no such label, ask the owner before you create it.
- Use [the issue template](assets/issue.md). Keep all sections.
  If a section does not apply, write the reason.
- Do not state the result of a research issue in advance.
- Mark a criterion as done only if you have evidence.

## Branch

Use the format `<type>/<short-kebab-description>` for work branches, for example `feat/mise-dots`.

- Use the main type of the task from [Types](#types).
  Single commits in the branch can have other types from the list.
- Use lowercase letters, digits and hyphens. Limit the description to five words.
- You can add the issue number, for example `fix/42-token-timeout`.
- Do not use Git Flow branches such as `develop`, `release/*` or `hotfix/*`.
  The main branch gets changes only through a local fast-forward. See [Merge](#merge-a-pull-request).

A work branch is a branch that gets commits for a task.
A service branch is a branch that a tool such as Claude Code, Orca or Renovate makes for its own use.
This skill gives no list of service branches.
If you are not sure about the kind of a branch, ask the owner.

### Check the name

Do this check at the start of the task and again before each push.
Use the same steps both times.

1. Get the name with `git branch --show-current`.
2. If the branch is `main`, skip the name check.
   You can push `main` only after a local fast-forward.
3. If the branch is a service branch, skip the name check.
   Do not commit to a service branch.
   Do not push a service branch.
4. Check the name of a work branch:

   ```sh
   git branch --show-current |
     grep -qE '^(build|chore|ci|docs|feat|fix|perf|refactor|revert|style|test)/[a-z0-9]+(-[a-z0-9]+)*$'
   ```

5. If the check fails, apply the rename rules below.

An agent can rename a branch only if all these conditions are true.

- The agent created the branch for the current task.
- The branch has no commits after its base: `git rev-list --count origin/main..HEAD` gives 0.
- The branch is not on the remote: `git ls-remote --heads origin <name>` gives no output.

To rename the branch, run `git branch -m <type>/<short-kebab-description>`.
Do this rename only in the local repository.

Do not rename a branch of a pull request, a branch of another person or a shared branch.
If the remote already has the branch, do not rename it.
If a work branch has a wrong name and you cannot rename it, do not push.
Tell the owner the name and the reason.

### Branches from Orca

Orca can set the branch name of a worktree automatically.
`orca orchestration worker-start --worktree new-child` accepts `--name`, but not `--branch`.
Orca adds a prefix to the name, for example `aimuzov-vps-agents/mise-dots`.
This name fails the check.
If the branch is new and has no commits, the worker renames it to `feat/mise-dots` or a similar name.

`orca worktree create` accepts `--branch`.
If you create the worktree yourself, give the correct name with `--branch`.

## Commit message

Use [Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):

```
<type>[(<scope>)][!]: <description>

[body]

[footers]
```

Write the commit message, the PR title and the PR description in English.
Use a type from [Types](#types).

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

### Check a message

If the repository has a commit-msg hook, the hook checks each commit.
If commitlint is in the dependencies of the repository, you can check the messages of the branch manually:

```sh
printf '%s\n' 'feat(x): add y' | npx --no-install commitlint
npx --no-install commitlint --from origin/main --to HEAD
```

If the repository uses a different package manager, use it instead of `npx`.
If the repository has no checks, compare each message with the rules above.

To correct the last commit, run `git commit --amend`.
To correct an earlier commit, run `git rebase -i`. Select `reword` for that commit.

## Pull request

- Write the title as a Conventional Commits header in English.
  The rules for the header apply to the title.
  If the PR has one commit, use the header of that commit.
- Write the description in English. Do not add AI or bot attribution.
- If the repository has a PR template, use it.
  If the repository has no PR template, use [the PR template](assets/pull-request.md).
- Compare each item in Changes with the diff.
- Do not invent test results. If you did not run a check, write `Not run`.
  If you ran a check but have no result, write `Results unavailable`.
- Use `Closes #<n>` only if the PR must close the issue. Otherwise, use `Refs #<n>`.

## Merge a pull request

The owner signs each commit on main.
The commits of the PR branch must reach main with the same SHAs and the signature of the owner.
Merge a PR only with a local fast-forward.
Do not use the GitHub buttons "Squash and merge", "Rebase and merge" or "Create a merge commit".
Each of these buttons makes new commits without the signature of the owner.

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

The rebase signs the commits again.
If the branch already starts at `origin/main`, the rebase changes nothing.
After the push, GitHub shows the PR as merged.

## Documentation language

Write documentation in the language that the repository already uses for documentation.
If the repository has no documentation, ask the owner about the language.
Issues, commit messages and PRs are always in English.
For the style of English and Russian text, use [core:asd-ste100](../asd-ste100/SKILL.md).
