#!/bin/sh
# Git checks and steps of the core:contributing skill.
#
#   contributing.sh name [<branch>]          check a branch name (default: the current branch)
#   contributing.sh start                    print the start SHA of the current branch
#   contributing.sh rename <new-branch>      rename a new local branch
#   contributing.sh verify <pr-branch> <head>
#   contributing.sh rebase <pr-branch> <head>
#   contributing.sh merge <pr-branch> <head>
#
# Exit codes: 0 success, 1 a check or a Git command failed, 2 usage error,
# 3 origin/main is not in the PR head, so the PR branch needs a rebase.
#
# CONTRIBUTING_OWNER_KEY: the full fingerprint of the primary key of the owner.
# CONTRIBUTING_CHECK: an optional project check command. The rebase runs it
# in a temporary worktree for each new commit.
set -u

owner_key=${CONTRIBUTING_OWNER_KEY:-BCA4500430870F7F8ACCD79D232B0FB88E7805FD}
types='build|chore|ci|docs|feat|fix|perf|refactor|revert|style|test'

die() {
    echo "contributing: $*" >&2
    exit 1
}

usage() {
    sed -n '4,9p' "$0" >&2
    exit 2
}

is_sha() {
    case $1 in *[!0-9a-f]* | '') return 1 ;; esac
    [ ${#1} -eq 40 ] || [ ${#1} -eq 64 ]
}

check_name() {
    printf '%s\n' "$1" | grep -qxE "($types)/([0-9]+-)?[a-z0-9]+(-[a-z0-9]+){0,4}"
}

current_branch() {
    git symbolic-ref --quiet --short HEAD || die "HEAD is not on a branch"
}

# The first reflog entry of a branch records its creation.
start_sha() {
    log=$(git reflog show --format='%H %gs' "refs/heads/$1" --) || die "cannot read the reflog of $1"
    first=$(printf '%s\n' "$log" | tail -n 1)
    sha=${first%% *}
    entry=${first#* }
    is_sha "$sha" || die "the start SHA of $1 is unknown"
    case $entry in
        'branch: Created from '*) printf '%s\n' "$sha" ;;
        *) die "the start SHA of $1 is unknown" ;;
    esac
}

# Return 0 only if origin certainly has no branch with this name.
remote_absent() {
    ref=refs/heads/$1
    code=0
    out=$(git ls-remote --exit-code --heads origin "$ref") || code=$?
    case $code in
        2) return 0 ;;
        0) printf '%s\n' "$out" | awk -v ref="$ref" '$2 == ref { found = 1 } END { exit found }' ;;
        *) die "git ls-remote failed with code $code for $ref" ;;
    esac
}

# Set base and remote_head to the SHAs of main and of the PR branch on origin.
fetch() {
    git fetch --quiet --no-tags origin \
        "+refs/heads/main:refs/remotes/origin/main" \
        "+refs/heads/$1:refs/remotes/origin/$1" || die "cannot fetch main and $1 from origin"
    base=$(git rev-parse --verify --quiet 'refs/remotes/origin/main^{commit}') || die "origin has no main"
    remote_head=$(git rev-parse --verify --quiet "refs/remotes/origin/$1^{commit}") || die "origin has no $1"
}

# Check that the range has no merge commits. Return 3 if base is not in tip.
check_base() {
    fork=$(git merge-base "$1" "$2") || die "$1 and $2 have no merge base"
    merges=$(git rev-list --min-parents=2 "$fork..$2") || die "cannot list the commits of $fork..$2"
    [ -z "$merges" ] || die "the PR has merge commits: $merges"
    if [ "$fork" != "$1" ]; then
        echo "contributing: origin/main $1 is not in $2. Rebase the PR branch." >&2
        exit 3
    fi
}

# Check the owner signature of each commit in base..tip.
check_signatures() {
    commits=$(git rev-list --reverse "$1..$2") || die "cannot list the commits of $1..$2"
    [ -n "$commits" ] || die "$2 has no commits after $1"
    for commit in $commits; do
        sig=$(git log -1 --format='%G?:%GP' "$commit") || die "cannot read the signature of $commit"
        case $sig in
            "G:$owner_key" | "U:$owner_key") echo "$commit: signed by $owner_key" ;;
            *) die "$commit: no valid signature of $owner_key ($sig)" ;;
        esac
    done
}

patch_id() {
    patch=$(git show --format= --patch "$1") || die "cannot read $1"
    [ -z "$patch" ] || printf '%s\n' "$patch" | git patch-id --stable | cut -d ' ' -f 1
}

# Compare each new commit with the old commit at the same position.
check_changes() {
    old=$1
    new=$(git rev-list --reverse "$2..$3") || die "cannot list the commits of $2..$3"
    # Split the list of SHAs into positional parameters.
    # shellcheck disable=SC2086
    set -- $old
    for commit in $new; do
        [ $# -gt 0 ] || die "the rebase added $commit"
        [ "$(patch_id "$1")" = "$(patch_id "$commit")" ] || die "$commit changes other lines than $1"
        shift
    done
    [ $# -eq 0 ] || die "the rebase dropped $1"
}

check_project() {
    if [ -z "${CONTRIBUTING_CHECK:-}" ]; then
        echo "contributing: CONTRIBUTING_CHECK is not set. Project checks: not run." >&2
        return 0
    fi
    commits=$(git rev-list --reverse "$1..$2") || die "cannot list the commits of $1..$2"
    tmp=$(mktemp -d) || die "cannot make a temporary directory"
    for commit in $commits; do
        git worktree add --quiet --detach "$tmp/tree" "$commit" || die "cannot check out $commit"
        (cd "$tmp/tree" && sh -c "$CONTRIBUTING_CHECK") || {
            git worktree remove --force "$tmp/tree"
            die "the project check failed for $commit"
        }
        git worktree remove --force "$tmp/tree" || die "cannot remove $tmp/tree"
    done
    rmdir "$tmp"
}

verify() {
    fetch "$1"
    [ "$remote_head" = "$2" ] || die "origin/$1 is $remote_head, not $2"
    check_base "$base" "$2"
    check_signatures "$base" "$2"
}

cmd_name() {
    name=${1:-$(current_branch)}
    check_name "$name" || die "$name does not have the format <type>/[<number>-]<one to five words>"
}

cmd_rename() {
    old=$(current_branch)
    check_name "$1" || die "$1 does not have the format <type>/[<number>-]<one to five words>"
    start=$(start_sha "$old") || exit 1
    head=$(git rev-parse --verify HEAD) || die "cannot read HEAD"
    [ "$head" = "$start" ] || die "$old has commits after the start SHA $start"
    remote_absent "$old" || die "origin has $old"
    remote_absent "$1" || die "origin has $1"
    git branch -m "$1" || die "git branch -m failed"
}

cmd_rebase() {
    pr=$1 head=$2
    fetch "$pr"
    [ "$(current_branch)" = "$pr" ] || die "the current branch is not $pr"
    local_head=$(git rev-parse --verify HEAD) || die "cannot read HEAD"
    [ "$local_head" = "$head" ] || die "$pr is at $local_head, not $head"
    [ "$remote_head" = "$head" ] || die "origin/$pr is $remote_head, not $head"
    status=$(git status --porcelain --untracked-files=no) || die "git status failed"
    [ -z "$status" ] || die "the worktree has changes"
    fork=$(git merge-base "$base" "$head") || die "$base and $head have no merge base"
    merges=$(git rev-list --min-parents=2 "$fork..$head") || die "cannot list the commits of $fork..$head"
    [ -z "$merges" ] || die "the PR has merge commits: $merges"
    old=$(git rev-list --reverse "$fork..$head") || die "cannot list the commits of $fork..$head"
    git rebase --quiet --gpg-sign --force-rebase "$base" || {
        git rebase --abort
        die "the rebase failed"
    }
    new=$(git rev-parse --verify HEAD) || die "cannot read HEAD"
    if ! (check_signatures "$base" "$new" && check_changes "$old" "$base" "$new" &&
        check_project "$base" "$new"); then
        git reset --quiet --keep "$head"
        die "the new commits failed the checks. $pr is at $head again."
    fi
    git push --quiet --force-with-lease="refs/heads/$pr:$head" origin "$new:refs/heads/$pr" ||
        die "the push failed"
    verify "$pr" "$new"
    echo "$new"
}

cmd_merge() {
    pr=$1 head=$2
    list=$(git worktree list --porcelain) || die "cannot list the worktrees"
    dir=$(printf '%s\n' "$list" |
        awk '/^worktree / { dir = substr($0, 10) } $0 == "branch refs/heads/main" { print dir }')
    [ -n "$dir" ] || die "main is not in a worktree. Run git worktree add <path> main."
    verify "$pr" "$head"
    git -C "$dir" merge --quiet --ff-only "$base" || die "main cannot move to origin/main $base"
    main=$(git rev-parse --verify refs/heads/main) || die "cannot read main"
    [ "$main" = "$base" ] || die "main is $main, not origin/main $base"
    git -C "$dir" merge --quiet --ff-only "$head" || die "main cannot move to $head"
    main=$(git rev-parse --verify refs/heads/main) || die "cannot read main"
    [ "$main" = "$head" ] || die "main is $main, not $head"
    git push --quiet --force-with-lease="refs/heads/main:$base" origin "$head:refs/heads/main" ||
        die "the push of $head to main failed"
    refs=$(git ls-remote origin refs/heads/main "refs/heads/$pr") || die "cannot read origin after the push"
    remote_main=$(printf '%s\n' "$refs" | awk '$2 == "refs/heads/main" { print $1 }')
    [ "$remote_main" = "$head" ] || die "origin main is ${remote_main:-absent}, not $head"
    remote_pr=$(printf '%s\n' "$refs" | awk -v ref="refs/heads/$pr" '$2 == ref { print $1 }')
    [ -z "$remote_pr" ] || [ "$remote_pr" = "$head" ] ||
        die "origin main is $head, but origin/$pr is $remote_pr, not $head"
    for _ in 1 2 3 4 5; do
        state=$(gh pr view "$pr" --json state --jq .state 2>/dev/null) && [ "$state" = MERGED ] && {
            echo "main is $head. The PR is merged."
            return 0
        }
        sleep 3
    done
    die "main is $head, but GitHub does not show the PR as merged (${state:-unknown})"
}

[ $# -ge 1 ] || usage
command=$1
shift
case $command:$# in
    name:0 | name:1) cmd_name "$@" ;;
    start:0) start_sha "$(current_branch)" ;;
    rename:1) cmd_rename "$1" ;;
    verify:2 | rebase:2 | merge:2)
        is_sha "$2" || die "$2 is not a full SHA"
        case $command in
            verify) verify "$1" "$2" ;;
            rebase) cmd_rebase "$1" "$2" ;;
            merge) cmd_merge "$1" "$2" ;;
        esac
        ;;
    *) usage ;;
esac
