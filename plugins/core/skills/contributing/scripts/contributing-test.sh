#!/bin/bash
# Regression tests for contributing.sh.
# Needs Git and GnuPG. Makes all repositories and keys in a temporary directory.
# A copy of the script uses a test key in place of the owner key.
# A stub replaces gh. A Git wrapper adds failures and hooks.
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

# FAIL_GIT=<subcommand> makes Git exit 128 without output.
# A file $T/hook-<subcommand> runs once before that subcommand.
cat > "$T/wrap/git" <<W
#!/bin/sh
sub=
skip=
for a in "\$@"; do
  if [ -n "\$skip" ]; then skip=; continue; fi
  case \$a in -C|-c) skip=1 ;; -*) ;; *) sub=\$a; break ;; esac
done
if [ -n "\${FAIL_GIT:-}" ] && [ "\$sub" = "\$FAIL_GIT" ]; then exit 128; fi
if [ -f "$T/hook-\$sub" ]; then h="$T/hook-\$sub.run"; mv "$T/hook-\$sub" "\$h"; PATH=\${PATH#$T/wrap:} sh "\$h" >/dev/null 2>&1; fi
exec $REALGIT "\$@"
W
# The gh stub prints the line in $T/gh-pr. Without the file, it fails.
cat > "$T/wrap/gh" <<W
#!/bin/sh
case "\$*" in *'--jq .state'*) echo MERGED; exit 0 ;; esac
[ -f "$T/gh-pr" ] && cat "$T/gh-pr"
W
chmod +x "$T/wrap/git" "$T/wrap/gh"

op() { PATH="$T/wrap:$PATH" sh "$SCRIPT" "$@"; }

pass=0; failn=0
record() { # record <label> <0|1>
  if [ "$2" = 0 ]; then pass=$((pass+1)); echo "PASS $1"; [ -z "${VERBOSE:-}" ] || grep -h "^contributing:" "$T/out" | tail -n 1 | sed "s/^/    /"; else failn=$((failn+1)); echo "FAIL $1"; sed 's/^/    /' "$T/out" | tail -n 4; fi
}
# expect <code|ok|fail> <label> <op arguments>
expect() {
  want=$1 label=$2; shift 2
  code=0; op "$@" >"$T/out" 2>&1 || code=$?
  case $want in ok) [ $code -eq 0 ]; r=$? ;; fail) [ $code -ne 0 ]; r=$? ;; *) [ $code -eq "$want" ]; r=$? ;; esac
  cp "$T/out" "$T/last"; record "$label (exit $code)" $r
}
check() { label=$1; shift; if "$@" >"$T/out" 2>&1; then record "$label" 0; else record "$label" 1; fi; }
rsha() { git -C "$F/remote.git" rev-parse --verify --quiet "refs/heads/$1"; }
c() { git commit -q --allow-empty -m "$1"; }
cu() { git -c commit.gpgSign=false commit -q --allow-empty -m "$1"; }
co() { git -c user.signingKey="$OTHER!" commit -q --allow-empty -m "$1"; }
# ghpr <state> <base> <branch> <head> [<url>]: the PR that the gh stub shows.
ghpr() { printf '%s\t%s\t%s\t%s\t%s\tfalse\n' "${5:-$F/remote.git/pull/1}" "$1" "$2" "$3" "$4" > "$T/gh-pr"; }
pub() { git push -q origin feat/pr; HEADSHA=$(git rev-parse HEAD); ghpr OPEN main feat/pr "$HEADSHA"; }

N=0
# fixture: bare remote with a signed main, clone a (cwd), clone b.
fixture() {
  rm -f "$T"/hook-* "$T/gh-pr"
  N=$((N+1)); F="$T/f$N"; mkdir -p "$F"; cd "$F"
  git init -q --bare remote.git
  git clone -q remote.git a 2>/dev/null; cd a; c init; git push -q origin main
  git clone -q "$F/remote.git" "$F/b" 2>/dev/null
}
# prfix: PR 1 from feat/pr with two signed commits on origin. Sets HEADSHA.
prfix() { fixture; git switch -q -c feat/pr; c "feat: one"; c "feat: two"; git push -q -u origin feat/pr; HEADSHA=$(git rev-parse HEAD); ghpr OPEN main feat/pr "$HEADSHA"; }
# mainwt: put main in a linked worktree.
mainwt() { git switch -q --detach; git worktree add -q "${1:-../mainwt}" main; }
advance_main() { (cd "$F/b"; git fetch -q; git switch -q main; git pull -q --ff-only; c "base: $1"; git push -q origin main); }
other_push() { (cd "$F/b"; git fetch -q; git switch -q feat/pr; git pull -q --ff-only; c "feat: $1"; git push -q origin feat/pr); }

echo "== names"
for n in feat/mise-dots fix/42-token-timeout feat/a-b-c-d-e fix/42-a-b-c-d-e feat/2fa; do fixture; expect ok "name $n" name "$n"; done
for n in feat/a-b-c-d-e-f fix/42-a-b-c-d-e-f aimuzov-vps-agents/x feat/Mise feat/mise_dots develop feature/x feat/ feat/a--b; do fixture; expect fail "name $n" name "$n"; done
fixture; git switch -q -c feat/tagged; git tag feat/tagged
expect ok "current branch with a tag of the same name" name

echo "== rename"
fixture; git switch -q -c parent; c "parent extra"; git push -q origin parent
git worktree add -q -b aimuzov-vps-agents/child ../child parent; cd ../child
expect ok "orca new-child from a parent with an extra commit" rename aimuzov-vps-agents/child feat/child
check "renamed" test "$(git branch --show-current)" = feat/child
fixture; git switch -q -c aimuzov-vps-agents/w; c work
expect fail "branch with a commit" rename aimuzov-vps-agents/w feat/w
fixture; git switch -q -c aimuzov-vps-agents/pub; git push -q origin aimuzov-vps-agents/pub
expect fail "old name on origin" rename aimuzov-vps-agents/pub feat/pub
fixture; git push -q origin main:refs/heads/feat/taken; git switch -q -c aimuzov-vps-agents/t
expect fail "new name on origin" rename aimuzov-vps-agents/t feat/taken
fixture; git push -q origin main:refs/heads/feat/short; git switch -q -c short
expect ok "feat/short does not block short" rename short fix/short
fixture; git push -q origin main:refs/heads/path/refs/heads/short; git switch -q -c short
expect ok "path/refs/heads/short does not block short" rename short fix/short
fixture; git switch -q -c aimuzov-vps-agents/off; git remote set-url origin "$F/missing.git"
expect fail "remote error (code 128) stops" rename aimuzov-vps-agents/off feat/off
check "branch kept after the error" test "$(git branch --show-current)" = aimuzov-vps-agents/off
fixture; git switch -q -c aimuzov-vps-agents/x6
expect fail "proposed name with six words" rename aimuzov-vps-agents/x6 feat/a-b-c-d-e-f
fixture; git switch -q -c aimuzov-vps-agents/forged; git reflog expire --expire=now --all; c "branch: Created from HEAD"
expect fail "forged reflog entry 'commit: branch: Created from HEAD'" rename aimuzov-vps-agents/forged feat/forged
fixture; git switch -q -c aimuzov-vps-agents/rl
FAIL_GIT=reflog expect fail "reflog failure stops" rename aimuzov-vps-agents/rl feat/rl
fixture; git switch -q -c invalid; echo "cd '$F/a'; git switch -q main" > "$T/hook-ls-remote"
expect fail "switch to main during the rename" rename invalid feat/new
check "main keeps its name" git rev-parse --verify --quiet refs/heads/main
check "invalid keeps its name" git rev-parse --verify --quiet refs/heads/invalid
fixture; git switch -q -c own; git tag own
expect ok "branch with a tag of the same name" rename own feat/own

echo "== check"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/c; echo 1 > f; git add f; c "feat: one"; echo 2 > f; git commit -qam "feat: two"
CONTRIBUTING_CHECK="cat f >> '$T/marks'" expect ok "project check runs on each commit" check "$base"
check "the check saw both commits" test "$(tr -d '\n' < "$T/marks")" = 12
CONTRIBUTING_CHECK='test "$(cat f)" = 2' expect fail "project check fails on the first commit" check "$base"
CONTRIBUTING_CHECK='' expect fail "no CONTRIBUTING_CHECK" check "$base"

echo "== verify"
prfix; expect ok "signed head" verify 1 "$HEADSHA"
prfix; other_push other
expect fail "other clone pushed to the PR" verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub
expect fail "unsigned commit" verify 1 "$HEADSHA"
prfix; co "feat: other key"; pub
expect fail "commit signed by a second key" verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub; git tag origin/main HEAD
expect fail "tag origin/main on an unsigned head" verify 1 "$HEADSHA"
prfix; git fetch -q; (cd "$F/b"; git push -q origin --delete feat/pr)
expect fail "PR branch deleted on origin" verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub
FAIL_GIT=rev-list expect fail "rev-list fails (unsigned PR)" verify 1 "$HEADSHA"
prfix; FAIL_GIT=rev-list expect fail "rev-list fails (signed PR)" verify 1 "$HEADSHA"
prfix; advance_main lag
expect 3 "base lag gives code 3" verify 1 "$HEADSHA"
prfix; FAIL_GIT=fetch expect 1 "Git error gives code 1" verify 1 "$HEADSHA"
prfix; git switch -q main; git switch -q -c side; echo m > m.txt; git add m.txt; c "feat: side"; git switch -q feat/pr
git merge -q --no-ff -m "Merge side" side; pub
expect fail "merge commit in the PR" verify 1 "$HEADSHA"
prfix; S=$(git rev-parse HEAD); cu "feat: unsigned"; pub; git replace "$HEADSHA" "$S"
expect fail "replace object hides an unsigned commit" verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; c "feat: signed"; pub; mkdir -p .git/info; echo "$HEADSHA $(git rev-parse HEAD~2)" > .git/info/grafts
expect fail "grafts file hides an unsigned commit" verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub; advance_main lag
expect 1 "base lag and an unsigned commit give code 1" verify 1 "$HEADSHA"
prfix; expect 2 "the rebase command does not exist" rebase feat/pr "$HEADSHA"
check "origin PR unchanged (rebase)" test "$(rsha feat/pr)" = "$HEADSHA"
prfix; ghpr CLOSED main feat/pr "$HEADSHA"
expect fail "PR is not open" verify 1 "$HEADSHA"
prfix; ghpr OPEN dev feat/pr "$HEADSHA"
expect fail "PR base is not main" verify 1 "$HEADSHA"
prfix; ghpr OPEN main feat/pr "$(git rev-parse HEAD~1)"
expect fail "GitHub shows another head" verify 1 "$HEADSHA"
prfix; ghpr OPEN main feat/pr "$HEADSHA" "https://github.com/someone/else/pull/1"
expect fail "PR in another repository" verify 1 "$HEADSHA"
prfix; rm -f "$T/gh-pr"
expect fail "gh fails" verify 1 "$HEADSHA"
prfix; CONTRIBUTING_CHECK=false expect fail "project check fails" verify 1 "$HEADSHA"

echo "== merge"
prfix; mainwt; (cd ../mainwt; cu "local extra")
expect fail "extra local main before the run" merge 1 "$HEADSHA"
check "origin main unchanged (extra)" test "$(rsha main)" = "$(git rev-parse origin/main)"
prfix; mainwt "../main wt"
expect ok "merge from a linked main worktree with a space" merge 1 "$HEADSHA"
check "origin main is head" test "$(rsha main)" = "$HEADSHA"
prfix; git switch -q --detach
expect fail "no main worktree" merge 1 "$HEADSHA"
prfix; mainwt; echo "cd '$F/mainwt'; git -c commit.gpgSign=false commit -q --allow-empty -m unrelated" > "$T/hook-push"
op merge 1 "$HEADSHA" >"$T/out" 2>&1
check "local main changes before the push: origin main is head" test "$(rsha main)" = "$HEADSHA"
prfix; mainwt; echo "cd '$F/b'; git fetch -q; git switch -q feat/pr; git commit -q --allow-empty -m 'feat: late'; git push -q origin feat/pr" > "$T/hook-push"
expect fail "PR branch moves before the push: report" merge 1 "$HEADSHA"
prfix; cu "feat: unsigned"; pub; git tag origin/main HEAD; mainwt
expect fail "tag origin/main: merge stops" merge 1 "$HEADSHA"
check "origin main unchanged (tag)" test "$(rsha main)" != "$HEADSHA"
prfix; git fetch -q; (cd "$F/b"; git push -q origin --delete feat/pr); mainwt
expect fail "deleted PR branch: merge stops" merge 1 "$HEADSHA"
check "origin main unchanged (deleted)" test "$(rsha main)" != "$HEADSHA"
prfix; cu "feat: unsigned"; pub; mainwt
FAIL_GIT=rev-list expect fail "rev-list fails: merge stops" merge 1 "$HEADSHA"
check "origin main unchanged (rev-list)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; rm -f "$T/gh-pr"
expect fail "gh fails: merge stops before the push" merge 1 "$HEADSHA"
check "origin main unchanged (gh)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; CONTRIBUTING_CHECK=false expect fail "project check fails: merge stops" merge 1 "$HEADSHA"
check "origin main unchanged (check)" test "$(rsha main)" != "$HEADSHA"
prfix; S=$(git rev-parse HEAD); cu "feat: unsigned"; pub; git replace "$HEADSHA" "$S"; mainwt
expect fail "replace object: merge stops" merge 1 "$HEADSHA"
check "origin main unchanged (replace)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; echo "cd '$F/b'; git fetch -q; git switch -q main; git commit -q --allow-empty -m 'base: race'; git push -q origin main" > "$T/hook-push"
expect fail "origin main moves before the push: plain push fails" merge 1 "$HEADSHA"
check "origin main keeps the race commit" test "$(git -C "$F/remote.git" log -1 --format=%s main)" = "base: race"
prfix; mainwt; echo "cd '$F/a'; git remote set-url origin '$F/missing.git'" > "$T/hook-ls-remote"
expect fail "origin cannot be read after the push: report" merge 1 "$HEADSHA"
check "the report says that main on origin is unknown" grep -q unknown "$T/last"

prfix; advance_main race; (cd "$F/b"; git fetch -q; git switch -q -c fake origin/main; git commit -q --allow-empty -m "feat: fake"); git fetch -q "$F/b" fake
git replace "$HEADSHA" FETCH_HEAD; mainwt
expect 3 "replace object makes a diverging head look current: merge stops" merge 1 "$HEADSHA"
check "origin main keeps the commit of the other clone" test "$(git -C "$F/remote.git" log -1 --format=%s main)" = "base: race"
prfix; mainwt; echo "cd '$F/b'; git push -q origin --delete feat/pr" > "$T/hook-push"
expect ok "PR branch deleted before the push" merge 1 "$HEADSHA"
check "the report asks to check the PR on GitHub" grep -q "Check on GitHub" "$T/last"

echo "passed=$pass failed=$failn"
[ "$failn" -eq 0 ]
