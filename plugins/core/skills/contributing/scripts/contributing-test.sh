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
fixture; git switch -q -c aimuzov-vps-agents/rl
FAIL_GIT=reflog expect fail "reflog failure stops" 'cannot read the reflog' rename aimuzov-vps-agents/rl feat/rl
fixture; git switch -q -c invalid; echo "cd '$F/a'; git switch -q main" > "$T/hook-ls-remote"
expect fail "switch to main during the rename" 'the current branch changed during the check' rename invalid feat/new
check "main keeps its name" git rev-parse --verify --quiet refs/heads/main
check "invalid keeps its name" git rev-parse --verify --quiet refs/heads/invalid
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
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/g; c "feat: one"
GIT_GRAFT_FILE=/dev/null expect fail "GIT_GRAFT_FILE is set" 'GIT_GRAFT_FILE is set' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/late; c "feat: one"
CONTRIBUTING_CHECK=$(once "cd '$F/a' && git commit -q --allow-empty -m 'feat: late'") expect fail "a commit on HEAD during the checks" 'HEAD moved from' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/sparse; mkdir app other; echo 1 > app/f; echo 1 > other/g; git add app other; c "feat: files"
git sparse-checkout set other
expect fail "sparse checkout" 'is partial' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/showsig; c "feat: one"; git config log.showSignature true
expect ok "log.showSignature in the user settings" 'Push it with' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/same; c "feat: one"
CONTRIBUTING_CHECK=$(once "cd '$F/a' && git switch -q -c feat/other") expect fail "a switch to another branch with the same SHA during the checks" 'the branch changed from feat/same to feat/other' check "$base"
fixture; base=$(git rev-parse HEAD); git switch -q -c feat/w; c "feat: one"; W=$(git rev-parse HEAD); cu "feat: unsigned"; git tag "$W" HEAD; git reset -q --hard HEAD~1
expect ok "check prints the push command for the checked commit" "Push it with: sh $SCRIPT push $W" check "$base"
check "the printed command runs" sh -c "$(sed -n 's/.*Push it with: //p' "$T/last")"
check "the printed command pushes the checked commit despite a tag with its name" test "$(rsha feat/w)" = "$W"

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
wbranch; git init -q --bare "$F/gh/test/second.git"; git remote set-url --push origin "$GH"; git config url.git@github.com:test/second.git.pushInsteadOf "$GH"
expect fail "push: pushInsteadOf rewrites the push URL" 'setting changes a URL of origin' push "$W"
check "push: the second repository has no feat/w" test -z "$(git -C "$F/gh/test/second.git" rev-parse --verify --quiet refs/heads/feat/w)"
wbranch; git push -q origin feat/w; git commit -q --amend --allow-empty -m "feat: one again"; W2=$(git rev-parse HEAD)
expect fail "push: a rewritten published branch gives non-fast-forward" 'stop. Tell the owner' push "$W2"
check "push: origin keeps the published commit" test "$(rsha feat/w)" = "$W"
wbranch; c "feat: two"
expect fail "push: HEAD is not the checked SHA" "not the checked $W" push "$W"
fixture; M=$(git rev-parse HEAD)
expect fail "push: main is not a work branch" 'main is not a work branch' push "$M"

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
prfix; git branch save main; S=$(git rev-parse save); git symbolic-ref refs/remotes/origin/feat/pr refs/heads/save
expect fail "origin/feat/pr is a symbolic ref to the branch save" 'refs/remotes/origin/feat/pr is a symbolic ref' verify 1 "$HEADSHA"
check "save keeps its SHA after the symbolic ref" test "$(git rev-parse save)" = "$S"
SET='setting changes a URL of origin'
prfix; git config "remote.$GH.fetch" +refs/heads/feat/pr:refs/heads/save
expect fail "a remote section with the URL of origin as its name" "$SET" verify 1 "$HEADSHA"
prfix; git remote set-url origin gh:test/repo; git config url.git@github.com:test/repo.git.insteadOf gh:test/repo
expect ok "an insteadOf rewrite that Git does not apply again" '' verify 1 "$HEADSHA"
git config url.git@github.com:test/second.git.insteadOf git@github.com:test/repo
expect fail "a second insteadOf rewrite of the checked URL" "$SET" verify 1 "$HEADSHA"
prfix; git remote set-url --push origin "$GH"; git config url.git@github.com:test/second.git.pushInsteadOf ''
expect fail "a pushInsteadOf rule with an empty value" "$SET" verify 1 "$HEADSHA"
prfix; FAIL_GIT=config expect fail "git config fails: verify stops before the fetch" 'cannot read the Git settings' verify 1 "$HEADSHA"
prfix; git branch save main; S=$(git rev-parse save); git symbolic-ref refs/remotes/origin/feat/pr refs/heads/save
FAIL_GIT=symbolic-ref expect fail "symbolic-ref fails: verify stops before the fetch" 'cannot read refs/remotes/origin/main' verify 1 "$HEADSHA"
check "save keeps its SHA after the symbolic-ref error" test "$(git rev-parse save)" = "$S"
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
prfix; cu "feat: unsigned"; pub
FAIL_GIT=rev-list expect fail "rev-list fails (unsigned PR)" 'cannot list the commits' verify 1 "$HEADSHA"
prfix; FAIL_GIT=rev-list expect fail "rev-list fails (signed PR)" 'cannot list the commits' verify 1 "$HEADSHA"
prfix; advance_main lag
expect 3 "base lag gives code 3" 'is not an ancestor' verify 1 "$HEADSHA"
prfix; FAIL_GIT=fetch expect 1 "Git error gives code 1" 'cannot fetch' verify 1 "$HEADSHA"
prfix; git switch -q main; git switch -q -c side; echo m > m.txt; git add m.txt; c "feat: side"; git switch -q feat/pr
git merge -q --no-ff -m "Merge side" side; pub
expect fail "merge commit in the PR" 'the PR has merge commits' verify 1 "$HEADSHA"
prfix; S=$(git rev-parse HEAD); cu "feat: unsigned"; pub; git replace "$HEADSHA" "$S"
expect fail "replace object hides an unsigned commit" 'no valid signature' verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; c "feat: signed"; pub; mkdir -p .git/info; echo "$HEADSHA $(git rev-parse HEAD~2)" > .git/info/grafts
expect fail "grafts file hides an unsigned commit" 'info/grafts exists' verify 1 "$HEADSHA"
prfix; cu "feat: unsigned"; c "feat: signed"; pub; echo "$HEADSHA $(git rev-parse HEAD~2)" > "$F/grafts"
GIT_GRAFT_FILE="$F/grafts" expect fail "GIT_GRAFT_FILE hides an unsigned commit" 'GIT_GRAFT_FILE is set' verify 1 "$HEADSHA"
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
prfix; mainwt; echo "cd '$F/mainwt'; git -c commit.gpgSign=false commit -q --allow-empty -m unrelated" > "$T/hook-push"
op merge 1 "$HEADSHA" >"$T/out" 2>&1
check "local main changes before the push: origin main is head" test "$(rsha main)" = "$HEADSHA"
prfix; cu "feat: unsigned"; pub; git tag origin/main HEAD; mainwt
expect fail "tag origin/main: merge stops" 'no valid signature' merge 1 "$HEADSHA"
check "origin main unchanged (tag)" test "$(rsha main)" != "$HEADSHA"
prfix; git fetch -q; (cd "$F/b"; git push -q origin --delete feat/pr); mainwt
expect fail "deleted PR branch: merge stops" 'cannot fetch main and feat/pr' merge 1 "$HEADSHA"
check "origin main unchanged (deleted)" test "$(rsha main)" != "$HEADSHA"
prfix; cu "feat: unsigned"; pub; mainwt
FAIL_GIT=rev-list expect fail "rev-list fails: merge stops" 'cannot list the commits' merge 1 "$HEADSHA"
check "origin main unchanged (rev-list)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; rm -f "$T/gh-pr"
expect fail "gh fails: merge stops before the push" 'gh cannot read PR 1' merge 1 "$HEADSHA"
check "origin main unchanged (gh)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; CONTRIBUTING_CHECK='echo check-output; exit 42' expect fail "project check fails: merge stops and keeps the output" 'check-output' merge 1 "$HEADSHA"
check "origin main unchanged (check)" test "$(rsha main)" != "$HEADSHA"
prfix; S=$(git rev-parse HEAD); cu "feat: unsigned"; pub; git replace "$HEADSHA" "$S"; mainwt
expect fail "replace object: merge stops" 'no valid signature' merge 1 "$HEADSHA"
check "origin main unchanged (replace)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; echo "cd '$F/b'; git fetch -q; git switch -q main; git commit -q --allow-empty -m 'base: race'; git push -q origin main" > "$T/hook-push"
expect fail "origin main moves before the push: plain push fails" 'the push of' merge 1 "$HEADSHA"
check "origin main keeps the race commit" test "$(git -C "$F/remote.git" log -1 --format=%s main)" = "base: race"
check "the report names the SHA of origin main" grep -q "origin main is $(rsha main)" "$T/last"
prfix; mainwt; FAIL_GIT=ls-remote expect fail "origin cannot be read after the push: report" 'origin main is unknown now' merge 1 "$HEADSHA"
prfix; advance_main race; (cd "$F/b"; git fetch -q; git switch -q -c fake origin/main; git commit -q --allow-empty -m "feat: fake"); git fetch -q "$F/b" fake
git replace "$HEADSHA" FETCH_HEAD; mainwt
expect 3 "replace object makes a diverging head look current: merge stops" 'is not an ancestor' merge 1 "$HEADSHA"
check "origin main keeps the commit of the other clone" test "$(git -C "$F/remote.git" log -1 --format=%s main)" = "base: race"
prfix; mainwt; echo OPEN > "$T/gh-state"
expect fail "GitHub does not show the PR as merged: report" 'shows PR 1 as OPEN' merge 1 "$HEADSHA"
prfix; mainwt; CONTRIBUTING_CHECK=$(once "cd '$F/b' && git push -q origin --delete feat/pr") expect fail "PR branch deleted during the project checks: merge stops" 'cannot fetch main and feat/pr' merge 1 "$HEADSHA"
check "origin main unchanged (deleted during checks)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; CONTRIBUTING_CHECK=$(once "cd '$F/b' && git fetch -q && git switch -q feat/pr && git pull -q --ff-only && git commit -q --allow-empty -m 'feat: late' && git push -q origin feat/pr") expect fail "PR branch moves during the project checks: merge stops" 'origin/feat/pr is' merge 1 "$HEADSHA"
check "origin main unchanged (moved during checks)" test "$(rsha main)" != "$HEADSHA"
prfix; mainwt; echo "cd '$F/mainwt'; git switch -q -c unrelated" > "$T/hook-fetch"; U=$(git rev-parse main)
expect fail "main worktree switches to another branch: merge stops" 'not on main' merge 1 "$HEADSHA"
check "the other branch did not move" test "$(git rev-parse unrelated)" = "$U"
prfix; git config push.followTags true; git tag -a -m local local-only; mainwt
expect ok "push.followTags: only main is published" '' merge 1 "$HEADSHA"
check "origin has no tag local-only" test -z "$(git ls-remote --tags origin local-only)"
prfix; mainwt; printf '#!/bin/sh\nexit 1\n' > "$F/remote.git/hooks/pre-receive"; chmod +x "$F/remote.git/hooks/pre-receive"
expect fail "the server rejects the push: report" 'Do not reset the changes of other people' merge 1 "$HEADSHA"
rm "$F/remote.git/hooks/pre-receive"
expect ok "merge again after the server accepts" 'PR 1 is merged' merge 1 "$HEADSHA"
prfix; cu "feat: unsigned"; U=$(git rev-parse HEAD); git reset -q --hard HEAD~1; git tag "$HEADSHA" "$U"; mainwt
expect ok "a tag with the name of the head SHA" 'PR 1 is merged' merge 1 "$HEADSHA"
check "origin main is the checked head (tag)" test "$(rsha main)" = "$HEADSHA"
prfix; cu "feat: unsigned"; U=$(git rev-parse HEAD); git reset -q --hard HEAD~1; git branch "$HEADSHA" "$U"; mainwt
expect ok "a branch with the name of the head SHA" 'PR 1 is merged' merge 1 "$HEADSHA"
check "origin main is the checked head (branch)" test "$(rsha main)" = "$HEADSHA"
prfix; git branch save main; S=$(git rev-parse save); git config --add remote.origin.fetch +refs/heads/feat/pr:refs/heads/save
git config --add remote.origin.push +refs/heads/save:refs/heads/save; mainwt
expect ok "fetch and push refspecs to the branch save" 'PR 1 is merged' merge 1 "$HEADSHA"
check "save keeps its SHA after the merge" test "$(git rev-parse save)" = "$S"
check "origin has no branch save" test -z "$(rsha save)"
prfix; git config push.gpgSign true; git -C "$F/remote.git" config receive.certNonceSeed seed
# shellcheck disable=SC2016 # The hook expands $GIT_PUSH_CERT.
printf '#!/bin/sh\necho "${GIT_PUSH_CERT:-none}" > "%s/cert"\n' "$F" > "$F/remote.git/hooks/pre-receive"; chmod +x "$F/remote.git/hooks/pre-receive"; mainwt
expect ok "push.gpgSign and a server that accepts push certificates" 'PR 1 is merged' merge 1 "$HEADSHA"
check "the push has no push certificate" grep -qx none "$F/cert"
prfix; git init -q --bare "$F/gh/test/second.git"; git remote set-url --push origin "$GH"
git config url.git@github.com:test/second.git.pushInsteadOf "$GH"; mainwt
expect fail "pushInsteadOf rewrites the checked push URL: merge stops" "$SET" merge 1 "$HEADSHA"
check "the second repository has no main" test -z "$(git -C "$F/gh/test/second.git" rev-parse --verify --quiet refs/heads/main)"
check "origin main unchanged (pushInsteadOf)" test "$(rsha main)" != "$HEADSHA"
prfix; git init -q --bare "$F/gh/test/second repo.git"; git remote set-url --push origin "$GH"
git config "url.git@github.com:test/second repo.git.pushInsteadOf" "$GH"; mainwt
expect fail "pushInsteadOf with a space in the base: merge stops" "$SET" merge 1 "$HEADSHA"
check "the second repository has no main (space)" test -z "$(git -C "$F/gh/test/second repo.git" rev-parse --verify --quiet refs/heads/main)"
prfix; git init -q --bare "$F/gh/test/second.git"; mainwt
CONTRIBUTING_CHECK='echo push-url=git@github.com:test/second.git' expect ok "the project check prints a push-url line" 'PR 1 is merged' merge 1 "$HEADSHA"
check "origin main is head (push-url line)" test "$(rsha main)" = "$HEADSHA"
check "the second repository has no main (push-url line)" test -z "$(git -C "$F/gh/test/second.git" rev-parse --verify --quiet refs/heads/main)"
prfix; mainwt; echo FAIL > "$T/gh-state"
expect fail "gh cannot read the PR state after the push: report" 'gh cannot read the state of PR 1' merge 1 "$HEADSHA"

echo "passed=$pass failed=$failn"
[ "$failn" -eq 0 ]
