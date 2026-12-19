# agent-skills

Install selected [ECC](https://github.com/affaan-m/ECC) workflows and local skills in Codex and Claude Code. The Mac profile uses core. The ai profile adds server. Claude Code reserves `agent-skills` for Anthropic, so its marketplace ID is `aimuzov-skills`. Codex uses `agent-skills`.

| Plugin | Skills |
| --- | --- |
| core | search-first, tdd-workflow, verification-loop, e2e-testing, frontend-a11y, golang-testing, contributing, asd-ste100 |
| server | python-testing, database-migrations, docker-patterns, api-design |

## Install after merge

These commands work in fish and Bash with Codex CLI 0.175.0 and Claude Code 2.1.346. Run from outside this checkout. Git needs read access via your existing HTTPS credential helper. Keep credentials out of URLs and config examples.

```sh
git ls-remote https://github.com/aimuzov/agent-skills.git refs/heads/main
codex plugin list
claude plugin list
```

Record existing entries and scopes before changing anything. If the Codex settings enable `ecc@ecc`, edit its existing table in `$CODEX_HOME/config.toml` (default `~/.codex/config.toml`). Preserve other keys.

```toml
[plugins."ecc@ecc"]
enabled = false
```

If enabled in Claude Code, run `claude plugin disable ecc@ecc` (use `--scope user`, `--scope project` or `--scope local` to disambiguate). This sets `"ecc@ecc": false` under `enabledPlugins` in the corresponding settings. Skip absent plugins. Separately installed loose skills remain independent.

### Mac (fish) and ai (Bash)

Run this shared block on both machines. Omit lines for any client you do not use.

```sh
codex plugin marketplace add https://github.com/aimuzov/agent-skills.git --ref main
codex plugin add core@agent-skills
claude plugin marketplace add https://github.com/aimuzov/agent-skills.git#main
claude plugin install core@aimuzov-skills
```

### ai only (Bash)

```bash
codex plugin add server@agent-skills
claude plugin install server@aimuzov-skills
```

1. Restart both clients.
2. Run `codex plugin list`.
3. Check the skills picker for `core:search-first`.
4. Run `claude plugin details core@aimuzov-skills`.
5. Check that the list contains eight skills.

On ai, also check for `server:api-design`.
Run `claude plugin details server@aimuzov-skills`.
Check that the list contains four skills.
On Mac, do not install the server plugin.

### Expected user settings

The CLIs install the files and write these entries. Use these snippets for comparison. Omit the server table and JSON key on Mac. Preserve unrelated settings.

```toml
[marketplaces.agent-skills]
source_type = "git"
source = "https://github.com/aimuzov/agent-skills.git"
ref = "main"

[plugins."core@agent-skills"]
enabled = true

[plugins."server@agent-skills"]
enabled = true
```

Claude Code uses `$CLAUDE_CONFIG_DIR/settings.json` (default `~/.claude/settings.json`).

```json
{
  "extraKnownMarketplaces": {
    "aimuzov-skills": {
      "source": {
        "source": "git",
        "url": "https://github.com/aimuzov/agent-skills.git",
        "ref": "main"
      }
    }
  },
  "enabledPlugins": {
    "core@aimuzov-skills": true,
    "server@aimuzov-skills": true
  }
}
```

## Dependencies and limitations

The plugins contain Markdown skills, the Go source for `ste-lint` and the shell script `contributing.sh`. There are no bundled hooks, agents, MCP servers, startup scripts or package installers. Use the examples as guidance. Before you run a command, review it.

- **tdd-workflow** references an absent ECC detector. Skip the detector. Manually check `CLAUDE_PACKAGE_MANAGER`, project `.claude/package-manager.json`, `package.json` → `packageManager`, the lockfile, then `~/.claude/package-manager.json`, in that order. Match package-lock.json to npm, pnpm-lock.yaml to pnpm, yarn.lock to Yarn and bun.lock or bun.lockb to Bun. Confirm conflicting signals with the project owner. Default to npm if unspecified.

  Check `scripts.test` and the project's runner separately.
- **search-first** can use registry, GitHub or documentation access. Research agents and MCP tools are optional external capabilities. Search manually if unavailable.
- **verification-loop**, **e2e-testing** and **frontend-a11y** rely on the project's build, lint, test and coverage tools where applicable. Playwright needs browsers and a running application. Accessibility examples target React and Next.js.
- **contributing** is local reference material for issues, branches, commits, PRs, merges and documentation language. Its branch commands need `sh` and Git. Its `check`, `verify` and `merge` commands also need GnuPG with the public key of the owner, and `verify` and `merge` need `gh`. Issues need `gh`. The commit-msg hook or the commitlint configuration of a repository takes priority. If the repository includes commitlint, use that version for manual checks.
- **asd-ste100** gives rules for English and Russian text. Its optional checker needs Go 1.26 or later to build. It checks English only.
- **golang-testing** needs Go for execution. **python-testing** uses pytest and optional coverage tooling. **database-migrations** needs the chosen database and migration tool. **docker-patterns** assumes Docker and Compose for live examples. **api-design** is reference material.

## Refresh or roll back

Refresh catalogs with `codex plugin marketplace upgrade agent-skills` and `claude plugin marketplace update aimuzov-skills`. For changed plugins, remove and add again in Codex and run `claude plugin update core@aimuzov-skills` (repeat for server on ai). Restart and verify the installed versions.

To undo this installation, remove only entries introduced above. Skip the first two lines on Mac. Keep any marketplace that was already present.

```sh
codex plugin remove server@agent-skills
claude plugin uninstall server@aimuzov-skills
codex plugin remove core@agent-skills
claude plugin uninstall core@aimuzov-skills
codex plugin marketplace remove agent-skills
claude plugin marketplace remove aimuzov-skills --scope user
```

Restore the previous Codex `enabled` value for `ecc@ecc` and run `claude plugin enable ecc@ecc` in its original scope only if previously enabled. Restart and check both plugin lists.

## Provenance and selective updates

We maintain [contributing](plugins/core/skills/contributing/SKILL.md) here.
We adapted its commit rules from `home/dot_agents/skills/commit-conventions/SKILL.md` in aimuzov/dotfiles-server for use across repositories.
Its issue rules and templates come from the GitHub Editor draft standard in aimuzov/infra-handbook.
In version 2.0.0 of core, `core:commit-conventions` became `core:contributing`.

We also maintain [asd-ste100](plugins/core/skills/asd-ste100/SKILL.md) here.
Exclude both local skills from the ECC checksums.
If you change either skill, increase the version in both core manifests.

The [MIT license](LICENSE) and the ten skills in [SHA256SUMS](SHA256SUMS) are byte-for-byte copies from [affaan-m/ECC at 4adeee6732a12d1540f49a4d50a38ce8c97f9a53](https://github.com/affaan-m/ECC/tree/4adeee6732a12d1540f49a4d50a38ce8c97f9a53).
Each listed `plugins/<plugin>/skills/<name>/SKILL.md` comes from `skills/<name>/SKILL.md`.
[SHA256SUMS](SHA256SUMS) records the exact files.
From the repository root, run `shasum -a 256 -c SHA256SUMS`.

To compare a candidate commit, replace the SHA below with its full hash. This manual Bash check downloads only the license and selected skills into a temporary directory. Review every diff as untrusted text.

```bash
set -eu
sha=4adeee6732a12d1540f49a4d50a38ce8c97f9a53
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
while read -r hash file; do
  path=${file#plugins/*/}
  curl -fsSL "https://raw.githubusercontent.com/affaan-m/ECC/$sha/$path" -o "$tmp/candidate"
  diff -u "$file" "$tmp/candidate" || test "$?" -eq 1
done < SHA256SUMS
```

After approval, follow these steps.

1. Copy the reviewed files from the same commit.
2. Update the source link and SHA.
3. Increase the version in both manifests of each affected plugin.
4. Regenerate the checksums with `cut -c 67- SHA256SUMS | xargs shasum -a 256 > SHA256SUMS.new`.
5. Verify that the new list contains eleven files.
6. Replace `SHA256SUMS` with `SHA256SUMS.new`.
7. Validate both catalogs.
8. Before the merge, test fresh Git installs.
