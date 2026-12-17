# agent-skills

Install selected [ECC](https://github.com/affaan-m/ECC) workflows and local skills in Codex and Claude Code. The Mac profile uses core. The ai profile adds server. Claude Code reserves `agent-skills` for Anthropic, so its marketplace ID is `aimuzov-skills`. Codex uses `agent-skills`.

| Plugin | Skills |
| --- | --- |
| core | search-first, tdd-workflow, verification-loop, e2e-testing, frontend-a11y, golang-testing, asd-ste100 |
| server | python-testing, database-migrations, docker-patterns, api-design |

## Install after merge

These commands work in fish and Bash with Codex CLI 0.175.0 and Claude Code 2.1.346. Run from outside this checkout. Git needs read access via your existing HTTPS credential helper. Keep credentials out of URLs and config examples.

```sh
git ls-remote https://github.com/aimuzov/agent-skills.git refs/heads/main
codex plugin list
claude plugin list
```

Record existing entries and scopes before changing anything. If `ecc@ecc` is enabled in Codex, edit its existing table in `$CODEX_HOME/config.toml` (default `~/.codex/config.toml`). Preserve other keys.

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

Restart both clients. Check `codex plugin list` and the skills picker for `core:search-first`. Run `claude plugin details core@aimuzov-skills` and check for seven skills. On ai also check `server:api-design` and `claude plugin details server@aimuzov-skills` (four skills). On Mac the server catalog entry should remain uninstalled.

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

The skills are Markdown files. The asd-ste100 skill also ships the Go source of its `ste-lint` checker. There are no bundled hooks, agents, MCP servers, startup scripts or package installers. Treat examples as guidance and review commands before running them.

- **tdd-workflow** references an absent ECC detector. Skip the detector. Manually check `CLAUDE_PACKAGE_MANAGER`, project `.claude/package-manager.json`, `package.json` → `packageManager`, the lockfile, then `~/.claude/package-manager.json`, in that order. Match package-lock.json to npm, pnpm-lock.yaml to pnpm, yarn.lock to Yarn and bun.lock or bun.lockb to Bun. Confirm conflicting signals with the project owner. Default to npm if unspecified. Check `scripts.test` and the project's runner separately.
- **search-first** can use registry, GitHub or documentation access. Research agents and MCP tools are optional external capabilities. Search manually if unavailable.
- **verification-loop**, **e2e-testing** and **frontend-a11y** rely on the project's build, lint, test and coverage tools where applicable. Playwright needs browsers and a running application. Accessibility examples target React and Next.js.
- **golang-testing** needs Go for execution. **python-testing** uses pytest and optional coverage tooling. **database-migrations** needs the chosen database and migration tool. **docker-patterns** assumes Docker and Compose for live examples. **api-design** is reference material.
- **asd-ste100** is a local skill. It needs no tools for writing. Its `ste-lint` checker needs Go 1.26 or later to build and test. The checker uses only the Go standard library. It checks English text only.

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

The [MIT license](LICENSE) and all ten skill files are byte-for-byte copies from [affaan-m/ECC at 4adeee6732a12d1540f49a4d50a38ce8c97f9a53](https://github.com/affaan-m/ECC/tree/4adeee6732a12d1540f49a4d50a38ce8c97f9a53). Each local `plugins/<plugin>/skills/<name>/SKILL.md` comes from `skills/<name>/SKILL.md`. [SHA256SUMS](SHA256SUMS) records the exact files. The asd-ste100 skill is local, not an ECC copy, so SHA256SUMS does not include it. To change it, edit the files here and bump both core manifests. Run `shasum -a 256 -c SHA256SUMS` from the repository root.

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

For an approved update, copy the reviewed files from the same commit. Update the source link and SHA, and bump both manifests of each affected plugin. Regenerate the checksums with `shasum -a 256 LICENSE plugins/*/skills/*/SKILL.md | grep -v asd-ste100 > SHA256SUMS`. Verify the list still contains exactly eleven files. Revalidate both catalogs and test fresh Git installs before merging.
