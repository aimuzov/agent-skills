---
name: contributing
description: Use these rules in all repositories for issues, branches, commits, pull requests, merges and the language of documentation. Before you change an issue or a branch, read these rules. Before you write a commit message or change or merge a pull request, read these rules. If commitlint, a commit-msg hook or a PR title check rejects a message, use this skill. The rules follow Conventional Commits 1.0.0 and omit AI and bot attribution.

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

Follow the rules of the repository.
If they differ from this skill, give them priority.
Tell the owner about the difference.
If the repository has no rules, follow this skill.

The script [scripts/contributing.sh](scripts/contributing.sh) does the Git checks of this skill.
In the commands below, `<skill>` is the directory of this skill.
[scripts/contributing-test.sh](scripts/contributing-test.sh) tests the script.

| command | needs | use |
| --- | --- | --- |
| `name`, `start`, `rename` | `sh`, Git | branch names |
| `clean` | `sh`, Git | the worktree before a revert or either rebase |
| `check <base>` | `sh`, Git, GnuPG with the public key of the owner, the checks of the project | each commit before a push |
| `push <sha>` | `sh`, Git | the push of a work branch |
| `verify`, `merge` | `sh`, Git, `gh`, GnuPG with the public key of the owner | a merge |

| exit code | meaning |
| --- | --- |
| 0 | success |
| 1 | a failed check or a Git error |
| 2 | a usage error |
| 3 | `origin/main` is not an ancestor of the head. All other checks before this point passed. |

The script does not sign commits. It disables push certificates for each push.
It never rebases and never force-pushes.
The `check` and `verify` commands stop in a shallow clone. `merge` runs `verify`, so this also applies to `merge`.

### Trust boundary

The script trusts the local clone: its Git configuration, hooks, refs and environment.
Only one agent works in the clone during an operation.

The script protects against honest mistakes and normal concurrent changes on `origin`.
Examples are another push to `main` or to the PR branch, a deleted branch and an old PR state.
It does not protect against deliberate changes to the local clone.

Server-side protection is a separate condition.
The owner can enable a GitHub branch rule for `main`.
This rule blocks force pushes, the deletion of `main` and unsigned commits.
The script does not change GitHub settings.
Without this rule, only the signature checks, the local fast-forward and the plain push protect `main`.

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
Each type has one label.
Research can end without a commit.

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
- To get all labels of the repository, read all pages of the list:
  `gh api --paginate 'repos/{owner}/{repo}/labels' --jq '.[].name'`.
- Use [the issue template](assets/issue.md). Keep all sections.
  If a section does not apply, write the reason.
- Some prompts in the template start with an issue type, for example `Bug:`.
  Use the general prompts and the prompts for your issue type.
  Delete the prompts for the other types.
- Do not state the result of a research issue in advance.
- Only if you have evidence, mark the criterion as done.

## Branch

Use the format `<type>/[<number>-]<description>` for work branches.
Examples include `feat/mise-dots` and `fix/42-token-timeout`.

- Use the main type of the task from [Types](#types).
  Single commits in the branch can have other types from the list.
- Write the description as one to five words in lowercase. Use only letters and digits in a word.
  Put a hyphen between the words.
- You can put the issue number before the description. The number does not count as a word.
- Do not use Git Flow branches such as `develop`, `release/*` or `hotfix/*`.
  The main branch gets changes only through a local fast-forward. See [Merge](#merge-a-pull-request).

A work branch is a branch that gets commits for a task.
A service branch is a branch that a tool such as Claude Code, Orca or Renovate makes for its own use.
This skill gives no list of service branches.
If you are not sure about the kind of a branch, ask the owner.

The start SHA is the commit of the branch at its creation.
Git writes it in the first reflog entry of the branch, `branch: Created from ...`.
To show it, run `sh <skill>/scripts/contributing.sh start`.
If the entry is different or absent, the script stops.

### Check the name

Do this check at the start of the task and again before each push.
Use the same steps both times.

1. Get the name with `git symbolic-ref HEAD`. The output is `refs/heads/<name>`.
2. If the branch is `main`, skip the name check.
   You can push `main` only after a local fast-forward.
3. If the branch is a service branch, skip the name check.
   Do not commit to a service branch.
   Do not push a service branch.
4. Check the name of a work branch with `sh <skill>/scripts/contributing.sh name`.
5. If the check fails, apply the rules in [Rename a branch](#rename-a-branch).

### Rename a branch

An agent can rename a work branch only if all these conditions are true.

- The agent or its coordinator created the branch for the current task.
- The proposed name passes the name check.
- `HEAD` is at the start SHA. Thus the branch has no commits of the task.
- The remote has no branch with the old name or the proposed name.

Do not rename a service branch or a shared branch.
Do not rename a branch of a pull request or a branch of another person.
Do not rename a branch that the remote has.

Run `sh <skill>/scripts/contributing.sh rename <old-name> <new-name>`.
The script checks the proposed name, the start SHA and both names on `origin` before the rename.
It uses the same name check as `name`.
It reads `origin` with `git ls-remote --exit-code` and compares the full name of each branch.
If `git ls-remote` fails, the script stops.

The script renames the branch only in the local repository.
Do not do other work in this worktree during the rename.

If a condition is false or the script stops, do not rename the branch.
Do not push it.
Tell the owner the name and the reason.

### Branches from Orca

Orca can set the branch name of a worktree automatically.
`orca orchestration worker-start --worktree new-child` accepts `--name`, but not `--branch`.
Orca adds a prefix to the name, for example `aimuzov-vps-agents/mise-dots`.
The prefixed branch name fails the check.

A `new-child` branch can start from a parent branch with commits that are not on main.
Then the start SHA is the parent commit, not `origin/main`.
If the conditions in [Rename a branch](#rename-a-branch) are true, rename the branch before the first commit.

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

1. Before you revert a commit, check the worktree. See [Check the worktree](#check-the-worktree).
2. Run `git revert --no-edit <sha>`.
3. Follow the steps in [Check a message](#check-a-message) to correct the last commit message.
4. Replace the default Git header `Revert "..."` with a new header.
   Use the type `revert` and the rules in [Header](#header).
   For example, write `revert(core): restore the previous Git checks`.
   Do not copy the header of the reverted commit, because the result can be longer than 72 characters.
5. Write `This reverts commit <full sha>.` in the body.

### Prepare a branch

Make one logical change in each commit.
The merge preserves each commit on main.
You can make `fixup!` and `squash!` commits locally.

The base is the commit that your first commit of the task comes after.
Use the start SHA of the branch.
After a rebase on `origin/main`, use the output of `git rev-parse --verify refs/remotes/origin/main`.
Before you use the base, make sure that `git merge-base --is-ancestor <base> HEAD` returns 0.

Keep merge commits and `fixup!` commits out of the PR branch.
To update the branch, use a rebase.
Before each push of the branch, do these steps in this sequence:

1. Check the worktree. See [Check the worktree](#check-the-worktree).
2. Run `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash --no-autostash --no-update-refs <base>`.
3. Check the final message of each commit in `<base>..HEAD`.
   See [Check a message](#check-a-message).
4. Set `CONTRIBUTING_CHECK` to the check command of the project, for example `make test`.
   If the project has no checks, set it to `true`.
5. Run `sh <skill>/scripts/contributing.sh check <base>`.
6. If the script returns 0, run the push command that it prints:
   `sh <skill>/scripts/contributing.sh push <sha>`.

The `check` command makes one list of the commits in `<base>..HEAD`.
It checks the owner signature of each commit in the list.
Then it runs `CONTRIBUTING_CHECK` for each commit in a full temporary worktree.
If the temporary worktree is partial, for example after a sparse checkout, the script stops.
Do not use the worktree for other work during the checks.

The `push` command pushes only a work branch.
`HEAD` must be on that branch and at the checked SHA.
The command checks the URLs of `origin` as [Merge a pull request](#merge-a-pull-request) describes.
It checks the push settings and uses the same plain push as `merge`.
After the push, it reads the branch on `origin`. If the branch is not at the SHA, the command stops.

If the remote tip is not an ancestor of the new head, Git rejects the push.
This occurs, for example, after a rebase of a published branch.
Then the command stops. Tell the owner.
The owner decides how to continue.

If the owner selects a new branch, give it a new name that follows the branch rules.
Use the SHA of `origin/main` that the rebase used as the new base.
Then do the steps above again.

A rebase, an autosquash or a reword makes new commits.
Each new commit needs the signature of the owner key.
Only the owner rewrites a branch and signs the new commits.
An agent can do this only if the owner lets it use the owner key.
After the owner publishes the new commits, the new head needs a new review.

### Check the worktree

A revert or a rebase changes the worktree from the history.
It can replace or delete local files that Git does not track, for example `.env`.
This can occur with a clean index and the default settings of Git.
Before a revert or either rebase, check for staged changes, unstaged changes, untracked files and ignored files.
If Git reports any of them, stop.

Run `sh <skill>/scripts/contributing.sh clean`.
The command runs `git status --porcelain=v1 --untracked-files=all --ignored`.
Then it runs the same command with `git -c core.ignoreCase=false`.
With `core.ignoreCase=true`, the first status can hide a local file next to a tracked file with a different case.
If Git fails or writes to stdout or stderr, the command stops and shows the first lines.
For example, Git can return 0 and write a warning about a directory that it cannot read.

Before the status check, the command reads the index flags for the entire worktree.
It uses `git ls-files -v` in the root of the worktree, also if you run it from a subdirectory.
`git status` does not show changes to files with the flag assume-unchanged or skip-worktree.
With `core.ignoreStat=true`, Git sets assume-unchanged itself.
If Git marks a file as assume-unchanged or skip-worktree, the command stops.
In a sparse checkout, skip-worktree files do not stop the command.

The command does not change the flags. Tell the owner.
The status checks do not write the updated flags to the index.

If the project has local files, revert or rebase in a separate clean worktree:

1. In the current worktree, run `git switch --detach`.
   The files of the worktree do not change.
2. Run `git worktree add <path> <branch>`.
3. Do the steps in `<path>`. Do not copy local files into `<path>`.
4. Continue the work on the branch in `<path>`.

Each rebase command has the option `--no-autostash`.
The option overrides `rebase.autoStash`.
Use `--no-autostash` to prevent Git from moving local changes into a stash.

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

A rebase, an autosquash or a reword can skip the commit-msg hook.
Check each final message before you push.
To show the final messages, run `git log --reverse --format='%H%n%B' <base>..HEAD`.

If commitlint is in the dependencies of the repository, check the messages of the branch with it:

```sh
printf '%s\n' 'feat(x): add y' | npx --no-install commitlint
npx --no-install commitlint --from <base> --to HEAD
```

If the repository uses a different package manager, use it instead of `npx`.
If the repository has no commitlint, compare each final message with the rules above.
Do this also if the repository has a commit-msg hook.

To correct only the last commit message, run `git commit --amend --only`.
To correct an earlier commit, first check the worktree.
See [Check the worktree](#check-the-worktree).
Then run `git rebase -i --no-autostash --no-update-refs <base>`. Select `reword` for that commit.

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
- Do not copy text from bots into the PR body, for example the CodeRabbit summary.
  Do not write `@coderabbitai summary` in the body. CodeRabbit replaces this text with its summary.
- If a bot adds a block to the body, tell the owner.
  The owner decides about the settings of the repository.

## Merge a pull request

The owner signs each commit on main.
The commits of the PR branch must reach main with the same SHAs and the signature of the owner.
Merge a PR only with a local fast-forward.
Do not use the GitHub buttons "Squash and merge", "Rebase and merge" or "Create a merge commit".
Each of these buttons makes new commits without the signature of the owner.

The head is the full SHA of the PR head that the owner or the review checked.
The owner key has the primary fingerprint `BCA4500430870F7F8ACCD79D232B0FB88E7805FD`.
The script compares this fingerprint exactly with the primary key of each signature.
Only the owner changes this value in the script.

1. Set `CONTRIBUTING_CHECK` as in [Prepare a branch](#prepare-a-branch).
2. Run `sh <skill>/scripts/contributing.sh verify <pr-number> <head>`.
3. If the script returns 0, run `sh <skill>/scripts/contributing.sh merge <pr-number> <head>`.
4. If a command returns another code, stop. Tell the owner the output.

Code 3 means that `origin/main` is not an ancestor of the head.
It does not explain how the histories diverged.
The owner decides about a rebase.
The rules of [Prepare a branch](#prepare-a-branch) apply to the new commits.
After a rebase, the new head needs a new review.

`verify` does not push and does not change local branches.
It runs the project checks in temporary worktrees.
It fetches from `origin` with an empty refmap and without `FETCH_HEAD`.
Only `refs/remotes/origin/main` and `refs/remotes/origin/<branch>` change.
It checks these items:

- On GitHub, the PR is in the repository of `origin`, is open, has the base `main` and has the head.
- `origin` has one fetch URL and one push URL. Both point to the repository of the PR.
- `main` and the PR branch on `origin`. The PR branch must be at the head.
- No merge commits in the PR and a valid signature of the owner on each commit.
- `origin/main` is an ancestor of the head.
- `CONTRIBUTING_CHECK` passes on each commit.
- After the project checks, GitHub and `origin` show the same data again.

The script checks the URLs that Git returns for `origin`.
Git applies `url.<base>.insteadOf` and `url.<base>.pushInsteadOf` before it returns them.
The script accepts only these forms:

- `https://github.com/<owner>/<name>`
- `ssh://git@github.com/<owner>/<name>`
- `git@github.com:<owner>/<name>`

Each form can end with `.git`.
The script rejects all other URLs, for example a URL with a user name and a password.
The script omits URLs from its own messages. Git errors can include URLs.

`merge` uses the worktree of `main`.
If `main` is not in a worktree, run `git worktree add <path> main`.
Then run the command again.

The command runs `verify` again.
Before it changes `main`, it checks the push settings that `push` also checks:

- `push.recurseSubmodules` is absent or has the value `no`.
- Each fetch refspec of `origin` is in the supported set.
  After a push, Git updates local refs through these refspecs.
  A wrong refspec can move a local branch or replace an annotated tag.

The script supports these fetch refspecs:

- a destination of the form `refs/remotes/<ref>`, for example the Git default `+refs/heads/*:refs/remotes/origin/*` or `+refs/heads/main:refs/remotes/single`
- a source and a destination in a fixed namespace other than `refs/heads/` and `refs/tags/`, for example `+refs/pull/*/head:refs/pull/*` or `+refs/notes/*:refs/notes/*`
- a negative refspec or a refspec without a destination

For other refspecs, the script stops with "The script does not support this fetch refspec."

If a setting is different, the command stops. Tell the owner.

Local `main` must be an ancestor of the head.

Before the fast-forward, the command stops if the `main` worktree has changes to tracked files.
This includes staged changes and unstaged changes, for example a deleted file.
The command runs `git status --porcelain=v1 --untracked-files=no` in the `main` worktree, as [Check the worktree](#check-the-worktree) describes.
If Git fails or writes to stdout or stderr, the command stops and shows the first lines.
Untracked files and ignored files do not stop the command.

If Git marks a file as assume-unchanged, the command stops before the fast-forward.
The same rule applies to skip-worktree files outside a sparse checkout.

The command fast-forwards local `main` with `git merge --ff-only --no-squash --no-autostash --no-overwrite-ignore <head>^{commit}`.
The options override `branch.main.mergeOptions` and `merge.autoStash`.
Use `--no-squash` to prevent a squash.
Use `--no-autostash` to prevent Git from moving local changes into a stash.
Use `--no-overwrite-ignore` to protect ignored files during the fast-forward.

If the fast-forward would overwrite local edits, Git stops.
Then the command stops.

If local `main` is not the head after the fast-forward, the command stops before the push.
If local `main` is already the head, for example after a rejected push, the command continues.

Then the command pushes the head with a plain push:
`git push --no-follow-tags --no-signed --recurse-submodules=no origin <head>^{commit}:refs/heads/main`.
The push has no force, no tags, no submodules and no push certificate.

After the push, the command reads `main` on `origin`.
The value is a SHA, `absent` (`origin` has no `main`) or `unknown` (the command could not read `main`).

| result | output of the command | exit code |
| --- | --- | --- |
| the push fails | the value of `main` and the head that the command tried to push | 1 |
| the push succeeds, `main` is not the head | the value of `main`. The command does not read the PR. | 1 |
| `main` is the head, GitHub shows another PR state | the PR state | 1 |
| `main` is the head, `gh` cannot read the PR state | the `gh` error | 1 |
| `main` is the head, the PR is merged | a success message | 0 |

After a failed push, `main` on `origin` can already have the head, for example after an error of the connection.
Compare both SHAs before you run `merge` again.
Do not reset the changes of other people.
If the value of `main` is `unknown`, check `main` manually: `git ls-remote origin refs/heads/main`.
If the PR state is not `MERGED`, check the PR separately: `gh pr view <pr-number> --json state`.

The checks and the push are separate steps.
If the histories diverge, a plain push fails.
The script can miss other changes between the last check and the push. For example:

- Someone moved `main` on `origin` to a commit of the PR.
- Someone deleted `main`.
- Someone pushed a new head to the PR branch, deleted the PR branch or closed the PR.
  If GitHub does not show the PR as merged after the push, the command returns 1.

After an error, check `main` on `origin` before you run `merge` again.
A GitHub branch rule for `main` blocks force pushes and the deletion of `main`. See [Trust boundary](#trust-boundary).

## Documentation language

Write documentation in the language that the repository already uses for documentation.
If the repository has no documentation, ask the owner about the language.
Issues, commit messages and PRs are always in English.
For the style of English and Russian text, use [core:asd-ste100](../asd-ste100/SKILL.md).
