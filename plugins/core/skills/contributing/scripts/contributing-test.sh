#!/bin/bash
# Regression tests for contributing.sh.
# Needs Git and GnuPG. Makes all repositories and keys in a temporary directory.
# A copy of the script uses a test key in place of the owner key.
# A stub replaces gh. A Git wrapper adds failures and hooks.
# A fake SSH command serves git@github.com:test/repo.git from a local bare repository.
# Usage: bash contributing-test.sh
# The cd function below stops the test if cd fails.
# shellcheck disable=SC2164
set -u
cd() { builtin cd "$@" || exit 1; }
T=$(mktemp -d)
export GNUPGHOME="$T/gnupg"
trap 'gpgconf --kill gpg-agent 2>/dev/null; rm -rf "$T"' EXIT
mkdir -p "$T/wrap"; mkdir -m 700 "$GNUPGHOME"
REALGIT=$(command -v git)
gpg --batch --quiet --passphrase '' --quick-gen-key 'Test Owner <owner@test>' ed25519 cert never 2>/dev/null
OWNER=$(gpg --list-keys --with-colons owner@test | awk -F: '/^fpr/{print $10; exit}')
gpg --batch --quiet --passphrase '' --quick-add-key "$OWNER" ed25519 sign never 2>/dev/null
SUB=$(gpg --list-keys --with-colons owner@test | awk -F: '/^fpr/{n++} /^fpr/ && n==2 {print $10}')
gpg --batch --quiet --passphrase '' --quick-gen-key 'Other <other@test>' ed25519 sign never 2>/dev/null
OTHER=$(gpg --list-keys --with-colons other@test | awk -F: '/^fpr/{print $10; exit}')
export GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name 'Test Owner'; git config --global user.email owner@test
git config --global user.signingKey "$SUB!"; git config --global init.defaultBranch main
git config --global commit.gpgSign true; git config --global advice.detachedHead false
export CONTRIBUTING_CHECK=true
SCRIPT=$T/contributing.sh
sed "s/^owner_key=.*/owner_key=$OWNER/" "$(cd "$(dirname "$0")" && pwd)/contributing.sh" > "$SCRIPT"

# The Git wrapper runs a file $T/hook-<subcommand> once before that subcommand.
cat > "$T/wrap/git" <<W
#!/bin/sh
sub=
skip=
for a in "\$@"; do
  if [ -n "\$skip" ]; then skip=; continue; fi
  case \$a in -C|-c) skip=1 ;; -*) ;; *) sub=\$a; break ;; esac
done
if [ -f "$T/hook-\$sub" ]; then h="$T/hook-\$sub.run"; mv "$T/hook-\$sub" "\$h"; PATH=\${PATH#$T/wrap:} sh "\$h" >/dev/null 2>&1; fi
exec $REALGIT "\$@"
W
# The gh stub prints the line in $T/gh-pr. Without the file, it fails.
# For the PR state, it prints $T/gh-state or MERGED. The state FAIL makes it fail.
cat > "$T/wrap/gh" <<W
#!/bin/sh
case "\$*" in *'--jq .state'*) s=\$(cat "$T/gh-state" 2>/dev/null || echo MERGED); [ "\$s" != FAIL ] || exit 1; echo "\$s"; exit 0 ;; esac
[ -f "$T/gh-pr" ] && cat "$T/gh-pr"
W
# The fake SSH command runs the Git command on <root>/<path>. The file $T/ghroot holds the root.
mkdir -p "$T/ssh"
cat > "$T/ssh/ssh" <<W
#!/bin/sh
for a in "\$@"; do last=\$a; done
cmd=\${last%% *}
path=\${last#* }
path=\${path#\'}; path=\${path%\'}; path=\${path#/}
exec "\$cmd" "\$(cat "$T/ghroot")/\$path"
W
chmod +x "$T/wrap/git" "$T/wrap/gh" "$T/ssh/ssh"
export GIT_SSH_COMMAND="$T/ssh/ssh"
GH=git@github.com:test/repo.git

op() { PATH="$T/wrap:$PATH" sh "$SCRIPT" "$@"; }

pass=0; failn=0
record() { # record <label> <0|1>
  if [ "$2" = 0 ]; then pass=$((pass+1)); echo "PASS $1"; [ -z "${VERBOSE:-}" ] || grep -h "^contributing:" "$T/out" | tail -n 1 | sed "s/^/    /"; else failn=$((failn+1)); echo "FAIL $1"; sed 's/^/    /' "$T/out" | tail -n 4; fi
}
# expect <code|ok|fail> <label> <reason> <op arguments>
# The output must contain the reason, a fixed string. An empty reason skips this check.
expect() {
  want=$1 label=$2 reason=$3; shift 3
  code=0; op "$@" >"$T/out" 2>&1 || code=$?
  case $want in ok) [ $code -eq 0 ]; r=$? ;; fail) [ $code -ne 0 ]; r=$? ;; *) [ $code -eq "$want" ]; r=$? ;; esac
  if [ $r -eq 0 ] && [ -n "$reason" ] && ! grep -qF -- "$reason" "$T/out"; then r=1; fi
  cp "$T/out" "$T/last"; record "$label (exit $code)" $r
}
check() { label=$1; shift; if "$@" >"$T/out" 2>&1; then record "$label" 0; else record "$label" 1; fi; }
rsha() { git -C "$F/remote.git" rev-parse --verify --quiet "refs/heads/$1"; }
c() { git commit -q --allow-empty -m "$1"; }
cu() { git -c commit.gpgSign=false commit -q --allow-empty -m "$1"; }
co() { git -c user.signingKey="$OTHER!" commit -q --allow-empty -m "$1"; }
# ghpr <state> <base> <branch> <head> [<url>]: the PR that the gh stub shows.
ghpr() { printf '%s\t%s\t%s\t%s\t%s\tfalse\n' "${5:-https://github.com/test/repo/pull/1}" "$1" "$2" "$3" "$4" > "$T/gh-pr"; }
pub() { git push -q origin feat/pr; HEADSHA=$(git rev-parse HEAD); ghpr OPEN main feat/pr "$HEADSHA"; }

N=0
# fixture: bare remote with a signed main, clone a (cwd) from $GH, clone b.
# remote.git is a link to the bare repository that the fake SSH command serves.
fixture() {
  rm -f "$T"/hook-* "$T/gh-pr" "$T/gh-state" "$T/once"
  N=$((N+1)); F="$T/f$N"; mkdir -p "$F/gh/test"; cd "$F"; echo "$F/gh" > "$T/ghroot"
  git init -q --bare gh/test/repo.git; ln -s gh/test/repo.git remote.git
  git clone -q "$GH" a 2>/dev/null; cd a; c init; git push -q origin main
  git clone -q "$F/remote.git" "$F/b" 2>/dev/null
}
# prfix: PR 1 from feat/pr with two signed commits on origin. Sets HEADSHA.
prfix() { fixture; git switch -q -c feat/pr; c "feat: one"; c "feat: two"; git push -q -u origin feat/pr; HEADSHA=$(git rev-parse HEAD); ghpr OPEN main feat/pr "$HEADSHA"; }
# mainwt: put main in a linked worktree.
mainwt() { git switch -q --detach; git worktree add -q "${1:-../mainwt}" main; }
advance_main() { (cd "$F/b"; git fetch -q; git switch -q main; git pull -q --ff-only; c "base: $1"; git push -q origin main); }
other_push() { (cd "$F/b"; git fetch -q; git switch -q feat/pr; git pull -q --ff-only; c "feat: $1"; git push -q origin feat/pr); }
# once <command>: a project check that runs the command on its first call only, then passes.
once() { printf 'if [ ! -e "%s/once" ]; then touch "%s/once"; %s; fi' "$T" "$T" "$1"; }
FMT='does not have the format'
NOSUP='The script does not support this fetch refspec'

echo "== names"
for n in feat/mise-dots fix/42-token-timeout feat/a-b-c-d-e fix/42-a-b-c-d-e feat/2fa; do fixture; expect ok "name $n" '' name "$n"; done
for n in feat/a-b-c-d-e-f fix/42-a-b-c-d-e-f aimuzov-vps-agents/x feat/Mise feat/mise_dots develop feature/x feat/ feat/a--b; do fixture; expect fail "name $n" "$FMT" name "$n"; done
fixture; expect fail "name with a newline" "$FMT" name "$(printf 'feat/ok\nbad')"
fixture; git switch -q -c feat/tagged; git tag feat/tagged
expect ok "current branch with a tag of the same name" '' name

echo "== rename"
fixture; git switch -q -c parent; c "parent extra"; git push -q origin parent
git worktree add -q -b aimuzov-vps-agents/child ../child parent; cd ../child
expect ok "orca new-child from a parent with an extra commit" '' rename aimuzov-vps-agents/child feat/child
check "renamed" test "$(git branch --show-current)" = feat/child
fixture; git switch -q -c aimuzov-vps-agents/w; c work
expect fail "branch with a commit" 'has commits after the start SHA' rename aimuzov-vps-agents/w feat/w
fixture; git switch -q -c aimuzov-vps-agents/pub; git push -q origin aimuzov-vps-agents/pub
expect fail "old name on origin" 'origin has aimuzov-vps-agents/pub' rename aimuzov-vps-agents/pub feat/pub
fixture; git push -q origin main:refs/heads/feat/taken; git switch -q -c aimuzov-vps-agents/t
expect fail "new name on origin" 'origin has feat/taken' rename aimuzov-vps-agents/t feat/taken
fixture; git push -q origin main:refs/heads/feat/short; git switch -q -c short
expect ok "feat/short does not block short" '' rename short fix/short
fixture; git push -q origin main:refs/heads/path/refs/heads/short; git switch -q -c short
expect ok "path/refs/heads/short does not block short" '' rename short fix/short
fixture; git switch -q -c aimuzov-vps-agents/off; git remote set-url origin "$F/missing.git"
expect fail "remote error (code 128) stops" 'failed with code 128' rename aimuzov-vps-agents/off feat/off
check "branch kept after the error" test "$(git branch --show-current)" = aimuzov-vps-agents/off
fixture; git switch -q -c aimuzov-vps-agents/x6
expect fail "proposed name with six words" "$FMT" rename aimuzov-vps-agents/x6 feat/a-b-c-d-e-f
fixture; git switch -q -c aimuzov-vps-agents/forged; git reflog expire --expire=now --all; c "branch: Created from HEAD"
expect fail "forged reflog entry 'commit: branch: Created from HEAD'" 'start SHA of aimuzov-vps-agents/forged is unknown' rename aimuzov-vps-agents/forged feat/forged
fixture; git switch -q -c own; git tag own
expect ok "branch with a tag of the same name" '' rename own feat/own

echo "== check"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/c; echo 1 > f; git add f; c "feat: one"; echo 2 > f; git commit -qam "feat: two"
CONTRIBUTING_CHECK="cat f >> '$T/marks'" expect ok "project check runs on each commit" '' check "$base"
check "the check saw both commits" test "$(tr -d '\n' < "$T/marks")" = 12
# shellcheck disable=SC2016 # The inner sh expands $(cat f).
CONTRIBUTING_CHECK='test "$(cat f)" = 2' expect fail "project check fails on the first commit" 'project check failed with code 1' check "$base"
CONTRIBUTING_CHECK='' expect fail "no CONTRIBUTING_CHECK" 'set CONTRIBUTING_CHECK' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/u; cu "feat: unsigned"
expect fail "check finds an unsigned commit" 'no valid signature' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/sparse; mkdir app other; echo 1 > app/f; echo 1 > other/g; git add app other; c "feat: files"
git sparse-checkout set other
expect fail "sparse checkout" 'is partial' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/showsig; c "feat: one"; git config log.showSignature true
expect ok "log.showSignature in the user settings" 'Push it with' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/w; c "feat: one"; W=$(git rev-parse HEAD)
Q="$T/skill dir with ' quote"; mkdir -p "$Q"; cp "$SCRIPT" "$Q/contributing.sh"
code=0; PATH="$T/wrap:$PATH" sh "$Q/contributing.sh" check "$base" >"$T/out" 2>&1 || code=$?
record "check in a path with a space and an apostrophe prints the push command (exit $code)" "$code"
check "the printed command runs" sh -c "$(sed -n 's/.*Push it with: //p' "$T/out")"
check "the printed command pushes the checked commit" test "$(rsha feat/w)" = "$W"

echo "== clean"
# steps <autosquash|reword|revert>: the SKILL.md steps: clean, then the rebase on $B or the revert of $B.
# The reword selects reword for the first commit and keeps its message.
steps() {
  op clean >/dev/null 2>&1 || return 1
  case $1 in
    autosquash) GIT_SEQUENCE_EDITOR=: git rebase -q -i --autosquash --no-autostash --no-update-refs "$B" ;;
    reword) GIT_SEQUENCE_EDITOR='sed -i 1s/^pick/reword/' GIT_EDITOR=true git rebase -q -i --no-autostash --no-update-refs "$B" ;;
    revert) git revert --no-edit "$B" >/dev/null ;;
  esac
}
# envfix [<dir>]: the base has the rule .env and a tracked sample <dir>/.env. The branch adds readme,
# removes the sample and has a fixup! commit for readme. The worktree has a local <dir>/.env.
envfix() {
  E=${1:+$1/}.env
  fixture; mkdir -p "${1:-.}"; echo sample > "$E"; echo .env > .gitignore; git add -f "$E" .gitignore; c "base: env"; B=$(git rev-parse HEAD)
  git switch -q -c feat/env; echo one > readme; git add readme; c "feat: readme"
  git rm -q "$E"; c "feat: remove the sample"; echo two > readme; git commit -qam "fixup! feat: readme"
  mkdir -p "${1:-.}"; echo local > "$E"; H=$(git rev-parse HEAD); I=$(git write-tree)
}
# dirfix: envfix with secrets/.env and secrets/keep. The directory secrets has the mode 0300:
# the test process can write and search it, but it cannot read the list of files.
dirfix() { envfix secrets; echo keep > secrets/keep; chmod 0300 secrets; }
# casefix: envfix with secrets/.env. The branch also tracks secrets/.ENV, and core.ignoreCase is true.
# On a file system with case, the normal status does not show the local secrets/.env.
casefix() {
  envfix secrets; mv secrets/.env "$F/env.local"; echo upper > secrets/.ENV; git add secrets/.ENV; c "feat: upper"
  mv "$F/env.local" secrets/.env; git config core.ignoreCase true; H=$(git rev-parse HEAD); I=$(git write-tree)
}
# rsfix: the base has the file f and the rule f/. The branch adds readme and a fixup! commit.
# The worktree removes f in the index and has an ignored directory f with two local files.
rsfix() {
  fixture; echo base > f; echo 'f/' > .gitignore; git add f .gitignore; c "base: f"; B=$(git rev-parse HEAD)
  git switch -q -c feat/rs; echo one > readme; git add readme; c "feat: readme"; echo two > readme; git commit -qam "fixup! feat: readme"
  git rm -q f; mkdir f; echo local > f/settings; echo extra > f/extra; git config rebase.autoStash true
  H=$(git rev-parse HEAD); I=$(git write-tree)
}
# revfile: envfix. The revert of the commit "feat: remove the sample" restores the tracked .env.
# revdir: revfile with a local directory .env and the file .env/settings.
revfile() { envfix; B=$(git rev-parse HEAD~1); }
revdir() { revfile; rm .env; mkdir .env; echo local > .env/settings; }
for fix in envfix rsfix dirfix casefix revfile revdir; do
  kinds='autosquash reword'
  case $fix in rev*) kinds=revert ;; esac
  for kind in $kinds; do
    $fix
    if [ $fix = dirfix ] && { [ "$(id -u)" -eq 0 ] || ls secrets >/dev/null 2>&1; }; then
      echo "SKIP $fix, $kind: the test process can read a directory with the mode 0300, for example as root"
      chmod 0700 secrets; continue
    fi
    if [ $fix = casefix ] && [ "$(cat secrets/.env secrets/.ENV)" != "$(printf 'local\nupper')" ]; then
      echo "SKIP $fix, $kind: the file system ignores case, so secrets/.env and secrets/.ENV cannot both exist"
      continue
    fi
    expect fail "$fix, $kind: clean stops" 'Do not revert or rebase here. Use a separate clean worktree.' clean
    check "$fix, $kind: the steps stop before the $kind" eval "! steps $kind"
    case $fix in
      envfix | revfile) check "$fix, $kind: .env keeps its content" test "$(cat .env)" = local ;;
      rsfix) check "$fix, $kind: both local files keep their content" test "$(cat f/settings f/extra)" = "$(printf 'local\nextra')" ;;
      dirfix)
        check "$fix, $kind: clean shows the warning of Git" grep -q 'Permission denied' "$T/last"
        check "$fix, $kind: both local files keep their content" test "$(cat secrets/.env secrets/keep)" = "$(printf 'local\nkeep')"
        chmod 0700 secrets ;;
      casefix)
        check "$fix, $kind: clean shows the local file" grep -qF '!! secrets/.env' "$T/last"
        check "$fix, $kind: both files keep their content" test "$(cat secrets/.env secrets/.ENV)" = "$(printf 'local\nupper')" ;;
      revdir) check "$fix, $kind: .env/settings keeps its content" test "$(cat .env/settings)" = local ;;
    esac
    check "$fix, $kind: the index is unchanged" test "$(git write-tree)" = "$I"
    check "$fix, $kind: HEAD is unchanged" test "$(git rev-parse HEAD)" = "$H"
    check "$fix, $kind: no stash" test -z "$(git stash list)"
  done
done
envfix; git switch -q --detach; git worktree add -q ../clean feat/env; cd ../clean
expect ok "a separate clean worktree: clean passes" '' clean
check "a separate clean worktree: the autosquash passes" steps autosquash
check "a separate clean worktree: no fixup! commits" test -z "$(git log --format=%s "$B..HEAD" | grep fixup)"
cd ../a
check "a separate clean worktree: the local .env keeps its content" test "$(cat .env)" = local
for fix in revfile revdir; do
  $fix; L=$(find .env -type f -exec cat {} +); git switch -q --detach; git worktree add -q ../clean feat/env; cd ../clean
  check "$fix, a separate clean worktree: the revert passes" steps revert
  check "$fix, a separate clean worktree: amend --only corrects the message" \
    git commit -q --amend --only -m "revert(env): restore the sample" -m "This reverts commit $B."
  check "$fix, a separate clean worktree: the revert restores the sample" test "$(cat .env)" = sample
  check "$fix, a separate clean worktree: the new header" test "$(git log -1 --format=%s)" = "revert(env): restore the sample"
  cd ../a
  check "$fix, a separate clean worktree: the local data keeps its content" test "$(find .env -type f -exec cat {} +)" = "$L"
done
# statfix <on|off|skip>: the base has config. The branch feat/st adds readme, changes config
# and has a fixup! commit for readme. ../w is a worktree of feat/st that deletes config.
# on: core.ignoreStat=true before git worktree add. Git marks config as assume-unchanged.
# off: core.ignoreStat=false after git worktree add. The flag stays.
# skip: no core.ignoreStat. ../w marks config as skip-worktree outside a sparse checkout.
statfix() {
  fixture; echo base > config; git add config; c "base: config"; B0=$(git rev-parse HEAD)
  git switch -q -c feat/st; echo one > readme; git add readme; c "feat: readme"; echo next > config; git commit -qam "feat: next"; C2=$(git rev-parse HEAD)
  echo two > readme; git commit -qam "fixup! feat: readme"
  git switch -q --detach; [ "$1" = skip ] || git config core.ignoreStat true; git worktree add -q ../w feat/st
  [ "$1" != off ] || git config core.ignoreStat false
  cd ../w; W=$(pwd); [ "$1" != skip ] || git update-index --skip-worktree config
  rm config; FL=$(git ls-files -v); ST=$(git status --porcelain); H=$(git rev-parse HEAD); I=$(git write-tree)
}
for opt in on off skip; do
  for kind in revert reword autosquash; do
    for where in root subdirectory; do
      statfix $opt
      if [ $kind = revert ]; then B=$C2; else B=$B0; fi
      L="$opt, $kind, $where"
      check "$L: Git marks config as assume-unchanged or skip-worktree" grep -qxE '[hS] config' <<<"$FL"
      [ $where = root ] || { mkdir build; cd build; }
      expect fail "$L: clean stops" 'assume-unchanged or skip-worktree' clean
      check "$L: the steps stop before the $kind" eval "! steps $kind"
      cd "$W"
      check "$L: config stays absent" test ! -e config
      check "$L: the status is unchanged" test "$(git status --porcelain)" = "$ST"
      check "$L: the flags are unchanged" test "$(git ls-files -v)" = "$FL"
      check "$L: the index is unchanged" test "$(git write-tree)" = "$I"
      check "$L: HEAD is unchanged" test "$(git rev-parse HEAD)" = "$H"
    done
  done
done
# A sparse checkout of docs. The worktree has app/f with a local text outside docs.
fixture; mkdir app docs; echo shipped > app/f; echo d > docs/d; git add app docs; c "base: files"; git sparse-checkout set docs
mkdir app; echo private > app/f; cp .git/index "$F/index.before"
expect fail "a sparse checkout with a local file outside docs: clean stops" 'Do not revert or rebase here' clean
check "a sparse checkout: app/f keeps the local text" test "$(cat app/f)" = private
check "a sparse checkout: the index file does not change" cmp -s .git/index "$F/index.before"
fixture; mkdir app other; echo 1 > app/f; echo 1 > other/g; git add app other; c "base: files"; git sparse-checkout set other
expect ok "a sparse checkout: clean passes" '' clean
fixture; git config core.worktree "$F/missing"
expect fail "clean: Git cannot read the index" 'failed with code 128' clean
check "clean: the report shows the output of Git" grep -q '^fatal: ' "$T/last"

echo "== amend"
# The skill corrects only the message of the last commit with git commit --amend --only.
fixture; echo one > readme; git add readme; c "feat: readme"; TREE=$(git rev-parse 'HEAD^{tree}')
echo draft > draft; git add draft
check "amend --only: the command passes" git commit -q --amend --only -m "feat: add readme"
check "amend --only: the tree of the commit is unchanged" test "$(git rev-parse 'HEAD^{tree}')" = "$TREE"
check "amend --only: the draft stays in the index" test "$(git diff --cached --name-only)" = draft

echo "== push"
# wbranch: a signed work branch feat/w with one commit. Sets W.
wbranch() { fixture; git switch -q -c feat/w; c "feat: one"; W=$(git rev-parse HEAD); }
wbranch; git remote set-url --add --push origin "$GH"; git remote set-url --add --push origin "$GH"
expect fail "push: two push URLs" 'more than one URL' push "$W"
check "push: origin has no feat/w (two URLs)" test -z "$(rsha feat/w)"
wbranch; git config push.followTags true; git config push.gpgSign true; git tag -a -m local local-only; git -C "$F/remote.git" config receive.certNonceSeed seed
# shellcheck disable=SC2016 # The hook expands $GIT_PUSH_CERT.
printf '#!/bin/sh\necho "${GIT_PUSH_CERT:-none}" > "%s/cert"\n' "$F" > "$F/remote.git/hooks/pre-receive"; chmod +x "$F/remote.git/hooks/pre-receive"
expect ok "push: push.followTags and push.gpgSign" "pushed $W to feat/w" push "$W"
check "push: origin has no tag local-only" test -z "$(git ls-remote --tags origin local-only)"
check "push: no push certificate" grep -qx none "$F/cert"
wbranch; git push -q origin feat/w; git commit -q --amend --allow-empty -m "feat: one again"; W2=$(git rev-parse HEAD)
expect fail "push: a rewritten published branch gives non-fast-forward" 'stop. Tell the owner' push "$W2"
check "push: origin keeps the published commit" test "$(rsha feat/w)" = "$W"
wbranch; c "feat: two"
expect fail "push: HEAD is not the checked SHA" "not the checked $W" push "$W"
fixture; M=$(git rev-parse HEAD)
expect fail "push: main is not a work branch" 'main is not a work branch' push "$M"
wbranch; git config push.recurseSubmodules only
expect fail "push: push.recurseSubmodules=only stops before the push" "push.recurseSubmodules is 'only'" push "$W"
check "push: origin has no feat/w (submodules)" test -z "$(rsha feat/w)"
wbranch; git config push.recurseSubmodules ''
expect fail "push: push.recurseSubmodules with an empty value" "push.recurseSubmodules is ''" push "$W"
wbranch; printf '[push]\n\trecurseSubmodules\n' >> .git/config
expect fail "push: push.recurseSubmodules without a value" "push.recurseSubmodules is ''" push "$W"
wbranch; git config push.recurseSubmodules no
expect ok "push: push.recurseSubmodules=no" "pushed $W to feat/w" push "$W"
wbranch; git branch save main; S=$(git rev-parse save); git config --add remote.origin.fetch +refs/heads/feat/w:refs/heads/save
expect fail "push: a fetch refspec to the local branch save" "$NOSUP" push "$W"
check "push: save keeps its SHA" test "$(git rev-parse save)" = "$S"
check "push: origin has no feat/w (refspec)" test -z "$(rsha feat/w)"
wbranch; git config --add remote.origin.fetch '+refs/heads/*:refs/heads/*'
expect fail "push: a fetch refspec pattern to local branches" "$NOSUP" push "$W"
check "push: origin has no feat/w (refspec pattern)" test -z "$(rsha feat/w)"
wbranch; git tag -a -m release release; R=$(git rev-parse release); git config remote.origin.fetch +refs/heads/feat/w:refs/tags/release
expect fail "push: a fetch refspec from a branch to a local tag" "$NOSUP" push "$W"
check "push: the tag release keeps its SHA" test "$(git rev-parse release)" = "$R"
check "push: the tag release is still an annotated tag" test "$(git cat-file -t release)" = tag
wbranch; git config --add remote.origin.fetch '+refs/pull/*/head:refs/pull/*'; git config --add remote.origin.fetch '+refs/notes/*:refs/notes/*'
expect ok "push: fetch refspecs for refs/pull and refs/notes" "pushed $W to feat/w" push "$W"
wbranch; git config remote.origin.fetch '+refs/heads/*:refs/remotes/*'
expect ok "push: a fetch refspec to refs/remotes/*" "pushed $W to feat/w" push "$W"
wbranch; git config --add remote.origin.fetch +refs/heads/feat/w:refs/remotes/single
expect ok "push: a fetch refspec to refs/remotes/single" "pushed $W to feat/w" push "$W"
wbranch; printf '#!/bin/sh\ngit update-ref refs/heads/feat/w refs/heads/main\n' > "$F/remote.git/hooks/post-receive"; chmod +x "$F/remote.git/hooks/post-receive"
expect fail "push: the server ref is not the pushed SHA: report" "origin feat/w is $(git rev-parse main) now" push "$W"

echo "== verify"
prfix; git config log.showSignature true; git config color.ui always
expect ok "log.showSignature and color.ui in the user settings" '' verify 1 "$HEADSHA"
NOT='are not GitHub URLs of one repository'
prfix; git remote set-url origin https://evil.example/x/github.com/test/repo
expect fail "URL with a prefix before github.com" "$NOT" verify 1 "$HEADSHA"
prfix; git remote set-url --push origin https://github.com.evil.example/test/repo
expect fail "push URL on another host" "$NOT" verify 1 "$HEADSHA"
prfix; git remote set-url --push origin git@github.com:test/repo/extra.git
expect fail "push URL with three path segments" "$NOT" verify 1 "$HEADSHA"
prfix; git remote set-url --push origin https://user:secret@github.com/test/repo
expect fail "push URL with credentials" "$NOT" verify 1 "$HEADSHA"
check "the message does not show the credentials" sh -c "! grep -q secret '$T/last'"
prfix; git remote set-url origin ssh://git@github.com/test/repo.git; git remote set-url --push origin https://github.com/test/repo.git
expect ok "ssh:// fetch URL and https:// push URL" '' verify 1 "$HEADSHA"
prfix; git branch save main; S=$(git rev-parse save); git config --add remote.origin.fetch +refs/heads/feat/pr:refs/heads/save
expect ok "a fetch refspec to the branch save" '' verify 1 "$HEADSHA"
check "save keeps its SHA after verify" test "$(git rev-parse save)" = "$S"
prfix; git remote set-url origin gh:test/repo; git config url.git@github.com:test/repo.git.insteadOf gh:test/repo
expect ok "an insteadOf rewrite that Git does not apply again" '' verify 1 "$HEADSHA"
prfix; git fetch -q origin main; FH=$(cat .git/FETCH_HEAD)
expect ok "verify keeps FETCH_HEAD" '' verify 1 "$HEADSHA"
check "FETCH_HEAD did not change" test "$(cat .git/FETCH_HEAD)" = "$FH"
prfix; expect ok "signed head" '' verify 1 "$HEADSHA"
prfix; other_push other
expect fail "other clone pushed to the PR" "origin/feat/pr is" verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub
expect fail "unsigned commit" 'no valid signature' verify 1 "$HEADSHA"
prfix; co "feat: other key"; pub
expect fail "commit signed by a second key" 'no valid signature' verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub; git tag origin/main HEAD
expect fail "tag origin/main on an unsigned head" 'no valid signature' verify 1 "$HEADSHA"
prfix; git fetch -q; (cd "$F/b"; git push -q origin --delete feat/pr)
expect fail "PR branch deleted on origin" 'cannot fetch main and feat/pr' verify 1 "$HEADSHA"
prfix; advance_main lag
expect 3 "base lag gives code 3" 'is not an ancestor' verify 1 "$HEADSHA"
prfix; git switch -q main; git switch -q -c side; echo m > m.txt; git add m.txt; c "feat: side"; git switch -q feat/pr
git merge -q --no-ff -m "Merge side" side; pub
expect fail "merge commit in the PR" 'the PR has merge commits' verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub; advance_main lag
expect 1 "base lag and an unsigned commit give code 1" 'no valid signature' verify 1 "$HEADSHA"
prfix; expect 2 "the rebase command does not exist" '' rebase feat/pr "$HEADSHA"
prfix; ghpr CLOSED main feat/pr "$HEADSHA"
expect fail "PR is not open" 'is CLOSED, not OPEN' verify 1 "$HEADSHA"
prfix; ghpr OPEN dev feat/pr "$HEADSHA"
expect fail "PR base is not main" 'has the base dev' verify 1 "$HEADSHA"
prfix; ghpr OPEN main feat/pr "$(git rev-parse HEAD~1)"
expect fail "GitHub shows another head" 'GitHub shows the head' verify 1 "$HEADSHA"
prfix; ghpr OPEN main feat/pr "$HEADSHA" "https://github.com/someone/else/pull/1"
expect fail "PR in another repository" 'not the repository someone/else of PR 1' verify 1 "$HEADSHA"
prfix; rm -f "$T/gh-pr"
expect fail "gh fails" 'gh cannot read PR 1' verify 1 "$HEADSHA"
prfix; CONTRIBUTING_CHECK=false expect fail "project check fails" 'project check failed' verify 1 "$HEADSHA"
prfix; git remote set-url --push origin git@github.com:test/other.git
expect fail "push URL to another repository" "$NOT" verify 1 "$HEADSHA"
prfix; git remote set-url --add --push origin "$GH"; git remote set-url --add --push origin "$GH"
expect fail "two push URLs" 'more than one URL' verify 1 "$HEADSHA"
prfix; CONTRIBUTING_CHECK=$(once "cd '$F/b' && git push -q origin --delete feat/pr") expect fail "PR branch deleted during the project checks" 'cannot fetch main and feat/pr' verify 1 "$HEADSHA"
prfix; CONTRIBUTING_CHECK=$(once "printf '%s\tCLOSED\tmain\tfeat/pr\t%s\tfalse\n' 'https://github.com/test/repo/pull/1' '$HEADSHA' > '$T/gh-pr'") expect fail "PR closed during the project checks" 'is CLOSED, not OPEN' verify 1 "$HEADSHA"
prfix; CONTRIBUTING_CHECK=$(once "cd '$F/b' && git fetch -q && git push -q origin '$HEADSHA~1:refs/heads/main'") expect fail "origin main moves to a PR commit during the project checks" 'origin changed during the checks' verify 1 "$HEADSHA"

echo "== merge"
prfix; mainwt; (cd ../mainwt; cu "local extra")
expect fail "extra local main before the run" 'is not an ancestor of' merge 1 "$HEADSHA"
check "origin main unchanged (extra)" test "$(rsha main)" = "$(git rev-parse origin/main)"
prfix; mainwt "../main wt"
expect ok "merge from a linked main worktree with a space" 'PR 1 is merged' merge 1 "$HEADSHA"
check "origin main is head" test "$(rsha main)" = "$HEADSHA"
prfix; git switch -q --detach
expect fail "no main worktree" 'main is not in a worktree' merge 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub; git tag origin/main HEAD; mainwt
expect fail "tag origin/main: merge stops" 'no valid signature' merge 1 "$HEADSHA"
check "origin main unchanged (tag)" test "$(rsha main)" != "$HEADSHA"
prfix; git fetch -q; (cd "$F/b"; git push -q origin --delete feat/pr); mainwt
expect fail "deleted PR branch: merge stops" 'cannot fetch main and feat/pr' merge 1 "$HEADSHA"
check "origin main unchanged (deleted)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; rm -f "$T/gh-pr"
expect fail "gh fails: merge stops before the push" 'gh cannot read PR 1' merge 1 "$HEADSHA"
check "origin main unchanged (gh)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; CONTRIBUTING_CHECK='echo check-output; exit 42' expect fail "project check fails: merge stops and keeps the output" 'check-output' merge 1 "$HEADSHA"
check "origin main unchanged (check)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; echo "cd '$F/b'; git fetch -q; git switch -q main; git commit -q --allow-empty -m 'base: race'; git push -q origin main" > "$T/hook-push"
expect fail "origin main moves before the push: plain push fails" 'the push of' merge 1 "$HEADSHA"
check "origin main keeps the race commit" test "$(git -C "$F/remote.git" log -1 --format=%s main)" = "base: race"
check "the report names the SHA of origin main" grep -q "origin main is $(rsha main)" "$T/last"
prfix; mainwt; printf '#!/bin/sh\necho "%s/none" > "%s/ghroot"\n' "$F" "$T" > "$F/remote.git/hooks/post-receive"; chmod +x "$F/remote.git/hooks/post-receive"
expect fail "origin cannot be read after the push: report" 'origin main is unknown now' merge 1 "$HEADSHA"
prfix; mainwt; echo OPEN > "$T/gh-state"
expect fail "GitHub does not show the PR as merged: report" 'shows PR 1 as OPEN' merge 1 "$HEADSHA"
prfix; mainwt; CONTRIBUTING_CHECK=$(once "cd '$F/b' && git push -q origin --delete feat/pr") expect fail "PR branch deleted during the project checks: merge stops" 'cannot fetch main and feat/pr' merge 1 "$HEADSHA"
check "origin main unchanged (deleted during checks)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; CONTRIBUTING_CHECK=$(once "cd '$F/b' && git fetch -q && git switch -q feat/pr && git pull -q --ff-only && git commit -q --allow-empty -m 'feat: late' && git push -q origin feat/pr") expect fail "PR branch moves during the project checks: merge stops" 'origin/feat/pr is' merge 1 "$HEADSHA"
check "origin main unchanged (moved during checks)" test "$(rsha main)" != "$HEADSHA"
prfix; git config push.followTags true; git tag -a -m local local-only; mainwt
expect ok "push.followTags: only main is published" '' merge 1 "$HEADSHA"
check "origin has no tag local-only" test -z "$(git ls-remote --tags origin local-only)"
prfix; mainwt; printf '#!/bin/sh\nexit 1\n' > "$F/remote.git/hooks/pre-receive"; chmod +x "$F/remote.git/hooks/pre-receive"
expect fail "the server rejects the push: report" 'Do not reset the changes of other people' merge 1 "$HEADSHA"
rm "$F/remote.git/hooks/pre-receive"
expect ok "merge again after the server accepts" 'PR 1 is merged' merge 1 "$HEADSHA"
prfix; git config push.gpgSign true; git -C "$F/remote.git" config receive.certNonceSeed seed
# shellcheck disable=SC2016 # The hook expands $GIT_PUSH_CERT.
printf '#!/bin/sh\necho "${GIT_PUSH_CERT:-none}" > "%s/cert"\n' "$F" > "$F/remote.git/hooks/pre-receive"; chmod +x "$F/remote.git/hooks/pre-receive"; mainwt
expect ok "push.gpgSign and a server that accepts push certificates" 'PR 1 is merged' merge 1 "$HEADSHA"
check "the push has no push certificate" grep -qx none "$F/cert"
prfix; git config push.recurseSubmodules only; mainwt; M=$(git rev-parse main)
expect fail "push.recurseSubmodules=only: merge stops before main changes" "push.recurseSubmodules is 'only'" merge 1 "$HEADSHA"
check "local main unchanged (submodules)" test "$(git rev-parse main)" = "$M"
check "origin main unchanged (submodules)" test "$(rsha main)" = "$M"
prfix; git config push.recurseSubmodules ''; mainwt; M=$(git rev-parse main)
expect fail "push.recurseSubmodules with an empty value: merge stops before main changes" "push.recurseSubmodules is ''" merge 1 "$HEADSHA"
check "local main unchanged (empty submodule mode)" test "$(git rev-parse main)" = "$M"
prfix; git branch save main; S=$(git rev-parse save); git config --add remote.origin.fetch +refs/heads/main:refs/heads/save; mainwt; M=$(git rev-parse main)
expect fail "a fetch refspec to the local branch save: merge stops before main changes" "$NOSUP" merge 1 "$HEADSHA"
check "save keeps its SHA (merge)" test "$(git rev-parse save)" = "$S"
check "local main unchanged (refspec)" test "$(git rev-parse main)" = "$M"
check "origin main unchanged (refspec)" test "$(rsha main)" = "$M"
prfix; git tag -a -m release release; R=$(git rev-parse release); git config remote.origin.fetch +refs/heads/main:refs/tags/release; mainwt; M=$(git rev-parse main)
expect fail "a fetch refspec from main to a local tag: merge stops before main changes" "$NOSUP" merge 1 "$HEADSHA"
check "the tag release keeps its SHA (merge)" test "$(git rev-parse release)" = "$R"
check "the tag release is still an annotated tag (merge)" test "$(git cat-file -t release)" = tag
check "local main unchanged (tag refspec)" test "$(git rev-parse main)" = "$M"
prfix; git config --add remote.origin.fetch '+refs/pull/*/head:refs/pull/*'; mainwt
expect ok "a fetch refspec for refs/pull: merge passes" 'PR 1 is merged' merge 1 "$HEADSHA"
prfix; git config remote.origin.fetch '+refs/heads/*:refs/remotes/*'; git config --add remote.origin.fetch +refs/heads/main:refs/remotes/single; mainwt
expect ok "fetch refspecs to refs/remotes/* and refs/remotes/single: merge passes" 'PR 1 is merged' merge 1 "$HEADSHA"
# The PR adds the file settings. Local main has an ignored file settings with other content.
for rule in exclude gitignore; do
  prfix; echo shipped > settings; git add settings; c "feat: settings"; pub; mainwt; M=$(git rev-parse main); O=$(rsha main)
  echo local > ../mainwt/settings
  if [ "$rule" = exclude ]; then echo settings >> .git/info/exclude; else echo settings > ../mainwt/.gitignore; fi
  expect fail "an ignored local file ($rule): merge stops" 'local main cannot fast-forward' merge 1 "$HEADSHA"
  check "the ignored file keeps its content ($rule)" test "$(cat ../mainwt/settings)" = local
  check "local main unchanged (ignored file, $rule)" test "$(git rev-parse main)" = "$M"
  check "origin main unchanged (ignored file, $rule)" test "$(rsha main)" = "$O"
done
# autostash: main has the file f and the rule f/ in .gitignore. Cases:
# dir: the PR replaces f with f/settings. The main worktree removes f and has an ignored directory f with two local files.
# readme: the PR changes only readme. The main worktree has an untracked file notes and an ignored file cache.
# tracked: the PR changes readme. The main worktree also changes readme.
astfix() {
  fixture; echo base > f; echo 'f/' > .gitignore; echo one > readme; git add f .gitignore readme; c "base: files"; git push -q origin main
  git switch -q -c feat/pr
  if [ "$1" = dir ]; then git rm -q f; mkdir f; echo shipped > f/settings; git add -f f/settings; c "feat: dir"
  else echo two > readme; git commit -qam "feat: readme"; fi
  pub; mainwt
  case $1 in
    dir) (cd ../mainwt; git rm -q f; mkdir f; echo local > f/settings; echo extra > f/extra) ;;
    readme) echo note > ../mainwt/notes; echo local > ../mainwt/cache; echo cache >> .git/info/exclude ;;
    tracked) echo local > ../mainwt/readme ;;
  esac
  M=$(git rev-parse main); O=$(rsha main); I=$(git -C ../mainwt write-tree)
}
for mode in autoStash mergeOptions both; do
  for case in dir readme tracked; do
    astfix "$case"
    [ "$mode" = mergeOptions ] || git config merge.autoStash true
    [ "$mode" = autoStash ] || git config branch.main.mergeOptions --autostash
    if [ "$case" = readme ]; then
      expect ok "$mode, $case: the fast-forward passes" 'PR 1 is merged' merge 1 "$HEADSHA"
      check "$mode, $case: local main is head" test "$(git rev-parse main)" = "$HEADSHA"
      check "$mode, $case: the untracked and the ignored file keep their content" test "$(cat ../mainwt/notes ../mainwt/cache)" = "$(printf 'note\nlocal')"
    else
      expect fail "$mode, $case: merge stops" 'has changes to tracked files' merge 1 "$HEADSHA"
      check "$mode, $case: the index is unchanged" test "$(git -C ../mainwt write-tree)" = "$I"
      check "$mode, $case: local main unchanged" test "$(git rev-parse main)" = "$M"
      check "$mode, $case: origin main unchanged" test "$(rsha main)" = "$O"
    fi
    case $case in
      dir) check "$mode, $case: both local files keep their content" test "$(cat ../mainwt/f/settings ../mainwt/f/extra)" = "$(printf 'local\nextra')" ;;
      tracked) check "$mode, $case: readme keeps the local change" test "$(cat ../mainwt/readme)" = local ;;
    esac
    check "$mode, $case: no stash" test -z "$(git stash list)"
  done
done
# The PR changes the tracked file config. The main worktree deletes config without a change to the index.
fixture; echo base > config; git add config; c "base: config"; git push -q origin main
git switch -q -c feat/pr; echo new > config; git commit -qam "feat: config"; pub; mainwt
rm ../mainwt/config; M=$(git rev-parse main); O=$(rsha main); I=$(git -C ../mainwt write-tree); ST=$(git -C ../mainwt status --porcelain)
expect fail "an unstaged deletion in the main worktree: merge stops" 'has changes to tracked files' merge 1 "$HEADSHA"
check "the deleted file stays absent" test ! -e ../mainwt/config
check "the status is unchanged (deletion)" test "$(git -C ../mainwt status --porcelain)" = "$ST"
check "the status shows the deletion" test "$ST" = ' D config'
check "the index is unchanged (deletion)" test "$(git -C ../mainwt write-tree)" = "$I"
check "local main unchanged (deletion)" test "$(git rev-parse main)" = "$M"
check "origin main unchanged (deletion)" test "$(rsha main)" = "$O"
# The same deletion with core.ignoreStat=true before git worktree add. off: false after it, the flag stays.
for opt in on off; do
  fixture; echo base > config; git add config; c "base: config"; git push -q origin main
  git switch -q -c feat/pr; echo new > config; git commit -qam "feat: config"; pub
  git config core.ignoreStat true; mainwt; [ $opt = on ] || git config core.ignoreStat false
  rm ../mainwt/config; FL=$(git -C ../mainwt ls-files -v); ST=$(git -C ../mainwt status --porcelain)
  M=$(git rev-parse main); O=$(rsha main); I=$(git -C ../mainwt write-tree)
  check "ignoreStat $opt: Git marks config as assume-unchanged in the main worktree" grep -qx 'h config' <<<"$FL"
  expect fail "ignoreStat $opt: merge stops" 'assume-unchanged or skip-worktree' merge 1 "$HEADSHA"
  check "ignoreStat $opt: config stays absent" test ! -e ../mainwt/config
  check "ignoreStat $opt: the status is unchanged" test "$(git -C ../mainwt status --porcelain)" = "$ST"
  check "ignoreStat $opt: the flags are unchanged" test "$(git -C ../mainwt ls-files -v)" = "$FL"
  check "ignoreStat $opt: the index is unchanged" test "$(git -C ../mainwt write-tree)" = "$I"
  check "ignoreStat $opt: local main unchanged" test "$(git rev-parse main)" = "$M"
  check "ignoreStat $opt: origin main unchanged" test "$(rsha main)" = "$O"
done
prfix; mainwt; (cd ../mainwt; git merge -q --ff-only "$HEADSHA"; cu "local extra"); M=$(git rev-parse main); O=$(rsha main)
expect fail "local main contains the head and an extra commit: merge stops" "local main $M is not an ancestor of $HEADSHA" merge 1 "$HEADSHA"
check "origin main unchanged (head plus extra)" test "$(rsha main)" = "$O"
prfix; git config branch.main.mergeOptions --squash; mainwt
expect ok "branch.main.mergeOptions=--squash: merge still fast-forwards" 'PR 1 is merged' merge 1 "$HEADSHA"
check "local main is head (mergeOptions)" test "$(git rev-parse main)" = "$HEADSHA"
check "the main worktree has no staged changes (mergeOptions)" git -C ../mainwt diff --cached --quiet
prfix; mainwt; echo FAIL > "$T/gh-state"
expect fail "gh cannot read the PR state after the push: report" 'gh cannot read the state of PR 1' merge 1 "$HEADSHA"

echo "passed=$pass failed=$failn"
[ "$failn" -eq 0 ]
