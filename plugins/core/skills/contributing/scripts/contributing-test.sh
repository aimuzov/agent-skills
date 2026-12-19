#!/bin/bash
# The cd function below stops the test if cd fails.
# shellcheck disable=SC2164
# Regression tests for contributing.sh.
# Needs Git and GnuPG. Makes all repositories and keys in a temporary directory.
# Usage: bash contributing-test.sh
set -u
cd() { builtin cd "$@" || exit 1; }
SCRIPT=$(cd "$(dirname "$0")" && pwd)/contributing.sh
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
export CONTRIBUTING_OWNER_KEY=$OWNER
unset CONTRIBUTING_CHECK

# The Git wrapper: FAIL_GIT=<subcommand> makes it exit 128 without output.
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
chmod +x "$T/wrap/git"
cat > "$T/wrap/gh" <<'W'
#!/bin/sh
echo MERGED
W
chmod +x "$T/wrap/gh"

op() { PATH="$T/wrap:$PATH" sh "$SCRIPT" "$@"; }

pass=0; failn=0
record() { # record <label> <ok:0|1>
  if [ "$2" = 0 ]; then pass=$((pass+1)); echo "PASS $1"; else failn=$((failn+1)); echo "FAIL $1"; sed 's/^/    /' "$T/out" | tail -n 4; fi
}
# expect <code|ok|fail> <label> op...
expect() {
  want=$1 label=$2; shift 2
  code=0; op "$@" >"$T/out" 2>&1 || code=$?
  case $want in ok) [ $code -eq 0 ]; r=$? ;; fail) [ $code -ne 0 ]; r=$? ;; *) [ $code -eq "$want" ]; r=$? ;; esac
  record "$label (exit $code)" $r
}
check() { label=$1; shift; if "$@" >"$T/out" 2>&1; then record "$label" 0; else record "$label" 1; fi; }
rsha() { git -C "$F/remote.git" rev-parse --verify --quiet "refs/heads/$1"; }
c() { git commit -q --allow-empty -m "$1"; }
cu() { git -c commit.gpgSign=false commit -q --allow-empty -m "$1"; }
co() { git -c user.signingKey="$OTHER!" commit -q --allow-empty -m "$1"; }

N=0
# fixture: bare remote with a signed main, clone a (cwd), clone b.
fixture() {
  N=$((N+1)); F="$T/f$N"; mkdir -p "$F"; cd "$F"
  git init -q --bare remote.git
  git clone -q remote.git a 2>/dev/null; cd a; c init; git push -q origin main
  git clone -q "$F/remote.git" "$F/b" 2>/dev/null
}
# pr fixture: branch feat/pr with two signed commits on origin. Sets HEADSHA.
prfix() { fixture; git switch -q -c feat/pr; c "feat: one"; c "feat: two"; git push -q -u origin feat/pr; HEADSHA=$(git rev-parse HEAD); }
advance_main() { (cd "$F/b"; git fetch -q; git switch -q main; git pull -q --ff-only; c "base: $1"; git push -q origin main); }

echo "== names"
for n in feat/mise-dots fix/42-token-timeout feat/a-b-c-d-e fix/42-a-b-c-d-e feat/2fa; do fixture; expect ok "name $n" name "$n"; done
for n in feat/a-b-c-d-e-f fix/42-a-b-c-d-e-f aimuzov-vps-agents/x feat/Mise feat/mise_dots develop feature/x feat/ feat/a--b; do fixture; expect fail "name $n" name "$n"; done

echo "== rename"
fixture; git switch -q -c parent; c "parent extra"; git push -q origin parent
git worktree add -q -b aimuzov-vps-agents/child ../child parent; cd ../child
expect ok "orca new-child from a parent with an extra commit" rename feat/child
check "renamed" test "$(git branch --show-current)" = feat/child
fixture; git switch -q -c aimuzov-vps-agents/w; c work
expect fail "branch with a commit" rename feat/w
fixture; git switch -q -c aimuzov-vps-agents/pub; git push -q origin aimuzov-vps-agents/pub
expect fail "old name on origin" rename feat/pub
fixture; git push -q origin main:refs/heads/feat/taken; git switch -q -c aimuzov-vps-agents/t
expect fail "new name on origin" rename feat/taken
fixture; git push -q origin main:refs/heads/feat/short; git switch -q -c short
expect ok "feat/short does not block short" rename fix/short
fixture; git switch -q -c aimuzov-vps-agents/off; git remote set-url origin "$F/missing.git"
expect fail "remote error (code 128) stops" rename feat/off
check "branch kept after error" test "$(git branch --show-current)" = aimuzov-vps-agents/off

fixture; git switch -q -c aimuzov-vps-agents/x6
expect fail "proposed name with six words" rename feat/a-b-c-d-e-f
fixture; git push -q origin main:refs/heads/path/refs/heads/short; git switch -q -c short
expect ok "path/refs/heads/short does not block short" rename fix/short
fixture; git switch -q -c aimuzov-vps-agents/forged; git reflog expire --expire=now --all; c "branch: Created from HEAD"
expect fail "forged reflog entry 'commit: branch: Created from HEAD'" rename feat/forged
fixture; git switch -q -c aimuzov-vps-agents/rl
FAIL_GIT=reflog expect fail "reflog failure stops" rename feat/rl

echo "== verify"
prfix; expect ok "signed head" verify feat/pr "$HEADSHA"
prfix; (cd "$F/b"; git fetch -q; git switch -q feat/pr; c "feat: other"; git push -q origin feat/pr)
expect fail "other clone pushed to the PR" verify feat/pr "$HEADSHA"
prfix; cu "feat: unsigned"; git push -q origin feat/pr
expect fail "unsigned commit" verify feat/pr "$(git rev-parse HEAD)"

prfix; co "feat: other key"; git push -q origin feat/pr
expect fail "commit signed by a second key" verify feat/pr "$(git rev-parse HEAD)"
prfix; cu "feat: unsigned"; git push -q origin feat/pr; U=$(git rev-parse HEAD); git tag origin/main HEAD
expect fail "tag origin/main on an unsigned head" verify feat/pr "$U"
prfix; git fetch -q; (cd "$F/b"; git push -q origin --delete feat/pr)
expect fail "PR branch deleted on origin" verify feat/pr "$HEADSHA"
prfix; cu "feat: unsigned"; git push -q origin feat/pr
FAIL_GIT=rev-list expect fail "rev-list fails (unsigned PR)" verify feat/pr "$(git rev-parse HEAD)"
prfix; FAIL_GIT=rev-list expect fail "rev-list fails (signed PR)" verify feat/pr "$HEADSHA"
prfix; advance_main lag
expect 3 "base lag gives code 3" verify feat/pr "$HEADSHA"
prfix; FAIL_GIT=fetch expect 1 "Git error gives code 1" verify feat/pr "$HEADSHA"
prfix; git switch -q main; git switch -q -c side; echo m > m.txt; git add m.txt; c "feat: side"; git switch -q feat/pr
git merge -q --no-ff -m "Merge side" side; git push -q origin feat/pr
expect fail "merge commit in the PR" verify feat/pr "$(git rev-parse HEAD)"

echo "== rebase"
prfix; (cd "$F/b"; git fetch -q; git switch -q feat/pr; c "feat: other"; git push -q origin feat/pr); O=$(rsha feat/pr)
expect fail "stale local branch" rebase feat/pr "$HEADSHA"
check "origin keeps the other commit" test "$(rsha feat/pr)" = "$O"
prfix; cu "feat: unsigned"; git push -q origin feat/pr; U=$(git rev-parse HEAD)
expect ok "rebase signs at the current base" rebase feat/pr "$U"
NEW=$(tail -n 1 "$T/out"); check "new head verifies" sh -c "[ \"\$(git -C '$F/remote.git' rev-parse refs/heads/feat/pr)\" = '$NEW' ]"
expect ok "verify of the new head" verify feat/pr "$NEW"
prfix; cat > "$T/hook-push" <<HK
cd "$F/b"; git fetch -q; git switch -q feat/pr; git commit -q --allow-empty -m "feat: race"; git push -q origin feat/pr
HK
expect fail "lease rejects a moved origin" rebase feat/pr "$HEADSHA"
check "origin keeps the race commit" test "$(git -C "$F/remote.git" log -1 --format=%s feat/pr)" = "feat: race"

prfix; advance_main x; git config user.signingKey "$OTHER!"
expect fail "second key with a lagging base: no push" rebase feat/pr "$HEADSHA"
check "origin PR unchanged (lag)" test "$(rsha feat/pr)" = "$HEADSHA"
check "local PR back at head (lag)" test "$(git rev-parse HEAD)" = "$HEADSHA"
prfix; git config user.signingKey "$OTHER!"
expect fail "second key at the current base: no push" rebase feat/pr "$HEADSHA"
check "origin PR unchanged (current)" test "$(rsha feat/pr)" = "$HEADSHA"
prfix; git switch -q main; git switch -q -c side; echo m > m.txt; git add m.txt; c "feat: side"; git switch -q feat/pr
git merge -q --no-ff --no-commit side; echo in-merge > mm.txt; git add mm.txt; git commit -q -m "Merge side"; git push -q origin feat/pr; M=$(git rev-parse HEAD)
expect fail "merge commit: no rebase" rebase feat/pr "$M"
check "origin PR unchanged (merge)" test "$(rsha feat/pr)" = "$M"
check "file from the merge commit kept on origin" git -C "$F/remote.git" cat-file -e feat/pr:mm.txt
prfix; advance_main y
expect ok "rebase on a moved base" rebase feat/pr "$HEADSHA"
NEW=$(tail -n 1 "$T/out")
check "origin PR is the printed head" test "$(rsha feat/pr)" = "$NEW"
expect ok "verify of the new head" verify feat/pr "$NEW"
prfix; advance_main z
CONTRIBUTING_CHECK=false expect fail "project check fails: no push" rebase feat/pr "$HEADSHA"
check "origin PR unchanged (check)" test "$(rsha feat/pr)" = "$HEADSHA"
prfix; echo same > s.txt; git add s.txt; c "feat: add s"; git push -q origin feat/pr; S=$(git rev-parse HEAD)
(cd "$F/b"; git fetch -q; git switch -q main; git pull -q --ff-only; echo same > s.txt; git add s.txt; c "fix: add s"; git push -q origin main)
expect fail "rebase drops a commit: no push" rebase feat/pr "$S"
check "origin PR unchanged (drop)" test "$(rsha feat/pr)" = "$S"

echo "== merge"
prfix; git switch -q --detach; git worktree add -q ../mainwt main; (cd ../mainwt; cu "local extra")
expect fail "extra local main before the run" merge feat/pr "$HEADSHA"
check "origin main unchanged" test "$(rsha main)" = "$(git rev-parse origin/main)"
prfix; git switch -q --detach; git worktree add -q "../main wt" main
expect ok "merge from a linked main worktree with a space" merge feat/pr "$HEADSHA"
check "origin main is head" test "$(rsha main)" = "$HEADSHA"
prfix; git switch -q --detach
expect fail "no main worktree" merge feat/pr "$HEADSHA"

prfix; git switch -q --detach; git worktree add -q ../mainwt main
echo "cd '$F/mainwt'; git -c commit.gpgSign=false commit -q --allow-empty -m unrelated" > "$T/hook-push"
op merge feat/pr "$HEADSHA" >"$T/out" 2>&1
check "local main changes before the push: origin main is head" test "$(rsha main)" = "$HEADSHA"
prfix; git switch -q --detach; git worktree add -q ../mainwt main
cat > "$T/hook-push" <<HK
cd "$F/b"; git fetch -q; git switch -q feat/pr; git commit -q --allow-empty -m "feat: late"; git push -q origin feat/pr
HK
expect fail "PR branch moves before the push: report" merge feat/pr "$HEADSHA"
prfix; cu "feat: unsigned"; git push -q origin feat/pr; U=$(git rev-parse HEAD); git tag origin/main HEAD
git switch -q --detach; git worktree add -q ../mainwt main
expect fail "tag origin/main: merge stops" merge feat/pr "$U"
check "origin main unchanged" test "$(rsha main)" != "$U"
prfix; git fetch -q; (cd "$F/b"; git push -q origin --delete feat/pr); git switch -q --detach; git worktree add -q ../mainwt main
expect fail "deleted PR branch: merge stops" merge feat/pr "$HEADSHA"
check "origin main unchanged" test "$(rsha main)" != "$HEADSHA"
prfix; cu "feat: unsigned"; git push -q origin feat/pr; U=$(git rev-parse HEAD); git switch -q --detach; git worktree add -q ../mainwt main
FAIL_GIT=rev-list expect fail "rev-list fails: merge stops" merge feat/pr "$U"
check "origin main unchanged" test "$(rsha main)" != "$U"

echo "passed=$pass failed=$failn"
[ "$failn" -eq 0 ]
