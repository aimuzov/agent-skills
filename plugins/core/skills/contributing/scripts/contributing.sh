#!/bin/sh
# Git checks of the core:contributing skill.
#
#   contributing.sh name [<branch>]           check a branch name (default: the current branch)
#   contributing.sh start                     print the start SHA of the current branch
#   contributing.sh rename <old> <new>        rename a new local branch
#   contributing.sh clean                     check that the worktree is clean before a revert or a rebase
#   contributing.sh check <base>              check the signatures and run CONTRIBUTING_CHECK on <base>..HEAD
#   contributing.sh push <sha>                push the checked SHA of the current work branch
#   contributing.sh verify <pr-number> <head> check a PR before a merge
#   contributing.sh merge <pr-number> <head>  fast-forward main to <head> and push it
#
# Exit codes: 0 success, 1 a failed check or a Git error, 2 usage error,
# 3 origin/main is not an ancestor of <head>.
# Each function runs in a subshell, so its variables stay in the function.
# Trust boundary: the local clone is trusted. See "Trust boundary" in SKILL.md.
set -u

# The primary key fingerprint of the owner.
owner_key=BCA4500430870F7F8ACCD79D232B0FB88E7805FD
types='build|chore|ci|docs|feat|fix|perf|refactor|revert|style|test'

die() {
    echo "contributing: $*" >&2
    exit 1
}

usage() {
    sed -n '4,11p' "$0" >&2
    exit 2
}

is_sha() (
    case $1 in *[!0-9a-f]* | '') exit 1 ;; esac
    [ ${#1} -eq 40 ] || [ ${#1} -eq 64 ]
)

check_name() (
    git check-ref-format "refs/heads/$1" || exit 1
    printf '%s\n' "$1" | grep -qxE "($types)/([0-9]+-)?[a-z0-9]+(-[a-z0-9]+){0,4}"
)

current_branch() (
    ref=$(git symbolic-ref --quiet HEAD) || die "HEAD is not on a branch"
    case $ref in
        refs/heads/*) printf '%s\n' "${ref#refs/heads/}" ;;
        *) die "HEAD is not on a branch: $ref" ;;
    esac
)

# A shallow clone hides commits.
check_shallow() (
    shallow=$(git rev-parse --is-shallow-repository) || die "cannot read the repository type"
    [ "$shallow" = false ] || die "the repository is shallow. Run git fetch --unshallow."
)

# The first reflog entry of a branch records its creation.
start_sha() (
    log=$(git reflog show --format='%H %gs' "refs/heads/$1" --) || die "cannot read the reflog of $1"
    first=$(printf '%s\n' "$log" | tail -n 1)
    sha=${first%% *}
    entry=${first#* }
    is_sha "$sha" || die "the start SHA of $1 is unknown"
    case $entry in
        'branch: Created from '*) printf '%s\n' "$sha" ;;
        *) die "the start SHA of $1 is unknown" ;;
    esac
)

# Print "absent" or "present" for a branch on origin.
remote_state() (
    ref=refs/heads/$1
    code=0
    out=$(git ls-remote --exit-code --heads origin "$ref") || code=$?
    case $code in
        2) echo absent ;;
        0) printf '%s\n' "$out" | awk -v ref="$ref" '$2 == ref { found = 1 } END { print found ? "present" : "absent" }' ;;
        *) die "git ls-remote failed with code $code for $ref" ;;
    esac
)

# Print the commits of base..tip, oldest first. Stop if the list is empty.
commit_list() (
    commits=$(git rev-list --reverse "$1^{commit}..$2^{commit}") || die "cannot list the commits of $1..$2"
    [ -n "$commits" ] || die "$2 has no commits after $1"
    printf '%s\n' "$commits"
)

# Check the owner signature of each commit in the list.
check_signatures() (
    for commit in $1; do
        sig=$(git -c log.showSignature=false log -1 --format='%G?:%GP' "$commit^{commit}") || die "cannot read the signature of $commit"
        case $sig in
            "G:$owner_key" | "U:$owner_key") echo "$commit: signed by $owner_key" ;;
            *) die "$commit: no valid signature of $owner_key ($sig)" ;;
        esac
    done
)

# Run CONTRIBUTING_CHECK in a full temporary worktree for each commit in the list.
check_commits() (
    [ -n "${CONTRIBUTING_CHECK:-}" ] ||
        die "set CONTRIBUTING_CHECK to the check command of the project, or to true if it has no checks"
    tmp=$(mktemp -d) || die "cannot make a temporary directory"
    for commit in $1; do
        git worktree add --quiet --detach "$tmp/tree" "$commit^{commit}" || die "cannot check out $commit"
        files=$(git -C "$tmp/tree" ls-files -t) || die "cannot list the files of $commit"
        if printf '%s\n' "$files" | grep -q '^S '; then
            git worktree remove --force "$tmp/tree"
            die "the checkout of $commit is partial (sparse checkout or skip-worktree). Disable it and run again."
        fi
        code=0
        (cd "$tmp/tree" && sh -c "$CONTRIBUTING_CHECK") || code=$?
        git worktree remove --force "$tmp/tree" || die "cannot remove $tmp/tree"
        [ "$code" -eq 0 ] || die "the project check failed with code $code for $commit"
        echo "$commit: project check passed"
    done
    rmdir "$tmp"
)

# require_status <dir> <message> <status options>: stop with the message if git status shows a line
# for the worktree of <dir>. The checks cover the entire worktree, also from a subdirectory.
# git status does not show changes to files with the flag assume-unchanged or skip-worktree.
# Git sets assume-unchanged itself with core.ignoreStat=true. A sparse checkout sets skip-worktree on purpose.
# Git can return 0 and write a warning to stderr, for example for a directory that it cannot read.
# core.ignoreCase=true can hide a local file next to a tracked file with another case. The second status shows it.
require_status() (
    message=$2
    dir=$(git -C "$1" rev-parse --show-toplevel 2>&1) || {
        code=$?
        printf '%s\n' "$dir" | head -n 5 >&2
        die "cannot find the root of the worktree. git rev-parse failed with code $code."
    }
    shift 2
    files=$(git -C "$dir" ls-files -v) || die "cannot list the files of the index. git ls-files failed with code $?."
    flags='^[a-z] '
    [ "$(git -C "$dir" config --bool core.sparseCheckout)" = true ] || flags='^([a-z]|S) '
    hidden=$(printf '%s\n' "$files" | LC_ALL=C grep -E "$flags")
    if [ -n "$hidden" ]; then
        printf '%s\n' "$hidden" | head -n 5 >&2
        die "Git marks files as assume-unchanged or skip-worktree, so git status can hide their changes. Stop. Tell the owner."
    fi
    # GIT_OPTIONAL_LOCKS=0: git status does not write the updated flags to the index.
    code=0
    status=$(GIT_OPTIONAL_LOCKS=0 git -C "$dir" status --porcelain=v1 "$@" 2>&1 &&
        GIT_OPTIONAL_LOCKS=0 git -C "$dir" -c core.ignoreCase=false status --porcelain=v1 "$@" 2>&1) || code=$?
    if [ "$code" -ne 0 ]; then
        printf '%s\n' "$status" | head -n 5 >&2
        die "cannot read the status of the worktree. git status failed with code $code."
    fi
    [ -z "$status" ] && exit 0
    printf '%s\n' "$status" | head -n 5 >&2
    die "$message"
)

# A revert or a rebase can replace or delete untracked and ignored files. Stop if Git shows a change or a file.
cmd_clean() {
    require_status . "git status shows local changes, untracked files, ignored files or a warning. Do not revert or rebase here. Use a separate clean worktree." \
        --untracked-files=all --ignored
}

# Check the commits of base..HEAD before a push. Print the push command for the checked SHA.
cmd_check() (
    check_shallow || exit 1
    branch=$(current_branch) || exit 1
    base=$(git rev-parse --verify --quiet "$1^{commit}") || die "$1 is not a commit"
    tip=$(git rev-parse --verify --quiet 'HEAD^{commit}') || die "cannot read HEAD"
    commits=$(commit_list "$base" "$tip") || exit 1
    check_signatures "$commits" || exit 1
    check_commits "$commits" || exit 1
    # Quote the script path for sh.
    path=$(printf '%s\n' "$0" | sed "s/'/'\\\\''/g")
    echo "checked $tip on $branch. Push it with: sh '$path' push $tip"
)

# Push the checked SHA of the current work branch to origin.
cmd_push() (
    sha=$1
    branch=$(current_branch) || exit 1
    check_name "$branch" || die "$branch is not a work branch. Push only a work branch with this command."
    tip=$(git rev-parse --verify --quiet 'HEAD^{commit}') || die "cannot read HEAD"
    [ "$tip" = "$sha" ] || die "HEAD is $tip, not the checked $sha"
    origin_repo >/dev/null || exit 1
    check_push_settings || exit 1
    push_commit "$sha" "refs/heads/$branch" ||
        die "the push of $sha to $branch failed. If origin has other commits on $branch, for example after a rebase, stop. Tell the owner."
    now=$(origin_ref "refs/heads/$branch")
    [ "$now" = "$sha" ] || die "the push of $sha to $branch passed, but origin $branch is $now now"
    echo "pushed $sha to $branch"
)

cmd_rename() (
    old=$1 new=$2
    [ "$(current_branch)" = "$old" ] || die "the current branch is not $old"
    check_name "$new" || die "$new does not have the format <type>/[<number>-]<one to five words>"
    start=$(start_sha "$old") || exit 1
    tip=$(git rev-parse --verify "refs/heads/$old") || die "cannot read $old"
    [ "$tip" = "$start" ] || die "$old has commits after the start SHA $start"
    for name in "$old" "$new"; do
        state=$(remote_state "$name") || exit 1
        [ "$state" = absent ] || die "origin has $name"
    done
    git branch -m "$old" "$new" || die "git branch -m failed"
)

# Print owner/name for a GitHub URL of a known form, or nothing.
repo_path() (
    case $1 in
        https://github.com/*) path=${1#https://github.com/} ;;
        ssh://git@github.com/*) path=${1#ssh://git@github.com/} ;;
        git@github.com:*) path=${1#git@github.com:} ;;
        *) exit 0 ;;
    esac
    path=${path%/}
    path=${path%.git}
    case $path in
        */*/* | /* | */ | *[!A-Za-z0-9._/-]*) ;;
        */*) printf '%s\n' "$path" ;;
    esac
)

# Check that origin has one fetch URL and one push URL of one GitHub repository.
# Git applies url.<base>.insteadOf and pushInsteadOf in get-url, as in a fetch or a push.
# Print <owner/name>.
origin_repo() (
    fetch_url=$(git remote get-url --all origin) || die "cannot read the URLs of origin"
    push_url=$(git remote get-url --push --all origin) || die "cannot read the push URLs of origin"
    for u in "$fetch_url" "$push_url"; do
        [ "$(printf '%s\n' "$u" | wc -l)" -eq 1 ] || die "origin has more than one URL. Stop. Tell the owner."
    done
    repo=$(repo_path "$fetch_url")
    { [ -n "$repo" ] && [ "$(repo_path "$push_url")" = "$repo" ]; } ||
        die "the URLs of origin are not GitHub URLs of one repository. Stop. Tell the owner."
    printf '%s\n' "$repo"
)

# Check the settings that change a push through origin. Run it before each push and before merge changes main.
# Git exit code 1 means that the key is absent.
check_push_settings() (
    # The script pushes without submodules. Only the value no agrees with this.
    code=0
    mode=$(git config push.recurseSubmodules) || code=$?
    case $code:$mode in
        1:* | 0:no) ;;
        0:*) die "push.recurseSubmodules is '$mode', but the script pushes without submodules. Stop. Tell the owner." ;;
        *) die "cannot read push.recurseSubmodules" ;;
    esac
    # After a push, Git updates local refs through the fetch refspecs of origin.
    # Supported: a destination refs/remotes/<ref>, or a source and a destination
    # in a fixed namespace other than refs/heads/ and refs/tags/, for example refs/pull/ or refs/notes/.
    specs=$(git config --get-all remote.origin.fetch) || [ $? -eq 1 ] || die "cannot read remote.origin.fetch"
    set -f
    IFS='
'
    for spec in $specs; do
        case $spec in ^*) continue ;; *:*) ;; *) continue ;; esac
        spec=${spec#+}
        src=${spec%%:*} dst=${spec#*:}
        case $dst in '' | refs/remotes/?*) continue ;; esac
        { other_namespace "$src" && other_namespace "$dst"; } ||
            die "remote.origin.fetch has $spec. The script does not support this fetch refspec. Stop. Tell the owner."
    done
)

# Succeed if a ref or a pattern is in a fixed namespace refs/<name>/ other than heads and tags.
other_namespace() (
    case $1 in refs/?*/*) ;; *) exit 1 ;; esac
    name=${1#refs/}
    name=${name%%/*}
    case $name in heads | tags | *\** ) exit 1 ;; esac
)

# Push one commit to one ref of origin with a plain push: no force, no tags, no submodules, no push certificate.
push_commit() {
    git push --quiet --no-follow-tags --no-signed --recurse-submodules=no origin "$1^{commit}:$2"
}

# Check the PR on GitHub and the URLs of origin. Fetch main and the PR branch.
# Print "<base> <branch>".
remote_check() (
    number=$1 head=$2
    info=$(gh pr view "$number" \
        --json url,state,baseRefName,headRefName,headRefOid,isCrossRepository \
        --jq '[.url, .state, .baseRefName, .headRefName, .headRefOid, .isCrossRepository] | @tsv') ||
        die "gh cannot read PR $number"
    tab=$(printf '\t')
    IFS=$tab read -r url state base_name pr gh_head cross <<EOF
$info
EOF
    repo=$(repo_path "${url%/pull/*}")
    [ -n "$repo" ] || die "GitHub gives an unknown URL for PR $number"
    origin=$(origin_repo) || exit 1
    [ "$origin" = "$repo" ] || die "origin is $origin, not the repository $repo of PR $number. Stop. Tell the owner."
    [ "$state" = OPEN ] || die "PR $number is $state, not OPEN"
    [ "$base_name" = main ] || die "PR $number has the base $base_name, not main"
    [ "$cross" = false ] || die "PR $number comes from a fork"
    [ "$gh_head" = "$head" ] || die "GitHub shows the head $gh_head, not $head"
    # An empty refmap: only the two refs below change.
    git fetch --quiet --no-tags --no-write-fetch-head --refmap= origin \
        "+refs/heads/main:refs/remotes/origin/main" \
        "+refs/heads/$pr:refs/remotes/origin/$pr" || die "cannot fetch main and $pr from origin"
    base=$(git rev-parse --verify --quiet 'refs/remotes/origin/main^{commit}') || die "origin has no main"
    remote_head=$(git rev-parse --verify --quiet "refs/remotes/origin/$pr^{commit}") || die "origin has no $pr"
    [ "$remote_head" = "$head" ] || die "origin/$pr is $remote_head, not $head"
    printf '%s %s\n' "$base" "$pr"
)

# Check a PR before a merge.
cmd_verify() (
    number=$1 head=$2
    check_shallow || exit 1
    first=$(remote_check "$number" "$head") || exit 1
    base=${first%% *}
    fork=$(git merge-base "$base^{commit}" "$head^{commit}") || die "$base and $head have no merge base"
    merges=$(git rev-list --min-parents=2 "$fork^{commit}..$head^{commit}") || die "cannot list the commits of $fork..$head"
    [ -z "$merges" ] || die "the PR has merge commits: $merges"
    commits=$(commit_list "$fork" "$head") || exit 1
    check_signatures "$commits" || exit 1
    if [ "$fork" != "$base" ]; then
        echo "contributing: origin/main $base is not an ancestor of $head. Stop. Tell the owner." >&2
        exit 3
    fi
    check_commits "$commits" || exit 1
    # The project checks can take long. Read GitHub and origin again.
    again=$(remote_check "$number" "$head") || exit 1
    [ "$again" = "$first" ] || die "origin changed during the checks: main and branch were $first, now $again"
)

# Print the SHA of a ref on origin, "absent" or "unknown".
origin_ref() (
    refs=$(git ls-remote origin "$1") || { echo unknown; exit 0; }
    sha=$(printf '%s\n' "$refs" | awk -v ref="$1" '$2 == ref { print $1 }')
    echo "${sha:-absent}"
)

cmd_merge() (
    number=$1 head=$2
    list=$(git worktree list --porcelain) || die "cannot list the worktrees"
    dir=$(printf '%s\n' "$list" |
        awk '/^worktree / { dir = substr($0, 10) } $0 == "branch refs/heads/main" { print dir }')
    [ -n "$dir" ] || die "main is not in a worktree. Run git worktree add <path> main."
    cmd_verify "$number" "$head" || exit
    check_push_settings || exit 1
    main=$(git rev-parse --verify --quiet 'refs/heads/main^{commit}') || die "cannot read main"
    git merge-base --is-ancestor "$main" "$head^{commit}" || die "local main $main is not an ancestor of $head"
    # A fast-forward can restore a tracked file that the main worktree deleted without staging.
    # Untracked and ignored files are not part of this check. The options below and the checks of Git protect them.
    require_status "$dir" "the main worktree $dir has changes to tracked files. Stop. Tell the owner." --untracked-files=no || exit 1
    # --no-squash and --no-autostash override branch.main.mergeOptions and merge.autoStash.
    # --no-overwrite-ignore keeps ignored local files.
    git -C "$dir" merge --quiet --ff-only --no-squash --no-autostash --no-overwrite-ignore "$head^{commit}" || die "local main cannot fast-forward to $head"
    main=$(git rev-parse --verify --quiet 'refs/heads/main^{commit}') || die "cannot read main"
    [ "$main" = "$head" ] || die "local main is $main after the fast-forward, not $head. Stop. Tell the owner."
    push_commit "$head" refs/heads/main ||
        die "the push of $head to main failed. origin main is $(origin_ref refs/heads/main). The script tried to push $head." \
            "Compare them before you run merge again. Do not reset the changes of other people."
    now=$(origin_ref refs/heads/main)
    [ "$now" = "$head" ] || die "the push of $head to main passed, but origin main is $now now"
    for _ in 1 2 3; do
        state=$(gh pr view "$number" --json state --jq .state) || state=
        [ "$state" != MERGED ] || { echo "origin main is $head. PR $number is merged."; exit 0; }
        sleep 2
    done
    [ -n "$state" ] || die "origin main is $head, but gh cannot read the state of PR $number. Check the PR."
    die "origin main is $head, but GitHub shows PR $number as $state. Check the PR."
)

[ $# -ge 1 ] || usage
command=$1
shift
case $command:$# in
    name:0) cmd=$(current_branch) || exit 1; check_name "$cmd" || die "$cmd does not have the format <type>/[<number>-]<one to five words>" ;;
    name:1) check_name "$1" || die "$1 does not have the format <type>/[<number>-]<one to five words>" ;;
    start:0) branch=$(current_branch) || exit 1; start_sha "$branch" ;;
    clean:0) cmd_clean ;;
    rename:2) cmd_rename "$1" "$2" ;;
    check:1) cmd_check "$1" ;;
    push:1) is_sha "$1" || die "$1 is not a full SHA"; cmd_push "$1" ;;
    verify:2 | merge:2)
        case $1 in '' | *[!0-9]*) die "$1 is not a PR number" ;; esac
        is_sha "$2" || die "$2 is not a full SHA"
        if [ "$command" = verify ]; then cmd_verify "$1" "$2"; else cmd_merge "$1" "$2"; fi
        ;;
    *) usage ;;
esac
