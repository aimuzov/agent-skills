#!/bin/sh
# Git checks of the core:contributing skill.
#
#   contributing.sh name [<branch>]           check a branch name (default: the current branch)
#   contributing.sh start                     print the start SHA of the current branch
#   contributing.sh rename <old> <new>        rename a new local branch
#   contributing.sh check <base>              check the signatures and run CONTRIBUTING_CHECK on <base>..HEAD
#   contributing.sh verify <pr-number> <head> check a PR before a merge
#   contributing.sh merge <pr-number> <head>  fast-forward main to <head> and push it
#
# Exit codes: 0 success, 1 a failed check or a Git error, 2 usage error,
# 3 origin/main is not an ancestor of <head>.
# Each function runs in a subshell, so its variables stay in the function.
set -u

# Read the real object graph: no replace objects. The script also stops on grafts.
GIT_NO_REPLACE_OBJECTS=1
export GIT_NO_REPLACE_OBJECTS

# The primary key fingerprint of the owner.
owner_key=BCA4500430870F7F8ACCD79D232B0FB88E7805FD
types='build|chore|ci|docs|feat|fix|perf|refactor|revert|style|test'

die() {
    echo "contributing: $*" >&2
    exit 1
}

usage() {
    sed -n '4,9p' "$0" >&2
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

# Stop if the local repository changes the commit graph.
check_graph() (
    dir=$(git rev-parse --git-common-dir) || die "cannot find the Git directory"
    [ ! -e "$dir/info/grafts" ] || die "$dir/info/grafts exists. Remove it."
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

# Check the owner signature of each commit of base..tip.
check_signatures() (
    commits=$(git rev-list --reverse "$1..$2") || die "cannot list the commits of $1..$2"
    [ -n "$commits" ] || die "$2 has no commits after $1"
    for commit in $commits; do
        sig=$(git log -1 --format='%G?:%GP' "$commit") || die "cannot read the signature of $commit"
        case $sig in
            "G:$owner_key" | "U:$owner_key") echo "$commit: signed by $owner_key" ;;
            *) die "$commit: no valid signature of $owner_key ($sig)" ;;
        esac
    done
)

# Run CONTRIBUTING_CHECK in a temporary worktree for each commit of base..tip.
check_commits() (
    [ -n "${CONTRIBUTING_CHECK:-}" ] ||
        die "set CONTRIBUTING_CHECK to the check command of the project, or to true if it has no checks"
    commits=$(git rev-list --reverse "$1..$2") || die "cannot list the commits of $1..$2"
    [ -n "$commits" ] || die "$2 has no commits after $1"
    tmp=$(mktemp -d) || die "cannot make a temporary directory"
    for commit in $commits; do
        git worktree add --quiet --detach "$tmp/tree" "$commit" || die "cannot check out $commit"
        code=0
        (cd "$tmp/tree" && sh -c "$CONTRIBUTING_CHECK") || code=$?
        git worktree remove --force "$tmp/tree" || die "cannot remove $tmp/tree"
        [ "$code" -eq 0 ] || die "the project check failed with code $code for $commit"
        echo "$commit: project check passed"
    done
    rmdir "$tmp"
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
    # Check again just before the rename.
    [ "$(current_branch)" = "$old" ] || die "the current branch changed during the check"
    tip=$(git rev-parse --verify "refs/heads/$old") || die "cannot read $old"
    [ "$tip" = "$start" ] || die "$old changed during the check"
    git branch -m "$old" "$new" || die "git branch -m failed"
)

# Print the URL path of a GitHub repository: owner/name.
repo_path() (
    path=${1#*github.com[:/]}
    path=${path%/}
    path=${path%.git}
    printf '%s\n' "$path"
)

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
    fetch_urls=$(git remote get-url --all origin) || die "cannot read the URLs of origin"
    push_urls=$(git remote get-url --push --all origin) || die "cannot read the push URLs of origin"
    for urls in "$fetch_urls" "$push_urls"; do
        [ "$(printf '%s\n' "$urls" | wc -l)" -eq 1 ] || die "origin has more than one URL. Stop. Tell the owner."
        [ "$(repo_path "$urls")" = "$repo" ] || die "origin URL $urls is not the repository of PR $number"
    done
    [ "$state" = OPEN ] || die "PR $number is $state, not OPEN"
    [ "$base_name" = main ] || die "PR $number has the base $base_name, not main"
    [ "$cross" = false ] || die "PR $number comes from a fork"
    [ "$gh_head" = "$head" ] || die "GitHub shows the head $gh_head, not $head"
    git fetch --quiet --no-tags origin \
        "+refs/heads/main:refs/remotes/origin/main" \
        "+refs/heads/$pr:refs/remotes/origin/$pr" || die "cannot fetch main and $pr from origin"
    base=$(git rev-parse --verify --quiet 'refs/remotes/origin/main^{commit}') || die "origin has no main"
    remote_head=$(git rev-parse --verify --quiet "refs/remotes/origin/$pr^{commit}") || die "origin has no $pr"
    [ "$remote_head" = "$head" ] || die "origin/$pr is $remote_head, not $head"
    printf '%s %s\n' "$base" "$pr"
)

cmd_verify() (
    number=$1 head=$2
    check_graph || exit 1
    first=$(remote_check "$number" "$head") || exit 1
    base=${first%% *}
    fork=$(git merge-base "$base" "$head") || die "$base and $head have no merge base"
    merges=$(git rev-list --min-parents=2 "$fork..$head") || die "cannot list the commits of $fork..$head"
    [ -z "$merges" ] || die "the PR has merge commits: $merges"
    check_signatures "$fork" "$head" || exit 1
    if [ "$fork" != "$base" ]; then
        echo "contributing: origin/main $base is not an ancestor of $head. Stop. Tell the owner." >&2
        exit 3
    fi
    check_commits "$base" "$head" || exit 1
    # The project checks can take long. Read GitHub and origin again.
    again=$(remote_check "$number" "$head") || exit 1
    [ "$again" = "$first" ] || die "origin changed during the checks: main and branch were $first, now $again"
)

# Print the SHA of main on origin, "absent" or "unknown".
origin_main() (
    refs=$(git ls-remote origin refs/heads/main) || { echo unknown; exit 0; }
    sha=$(printf '%s\n' "$refs" | awk '$2 == "refs/heads/main" { print $1 }')
    echo "${sha:-absent}"
)

cmd_merge() (
    number=$1 head=$2
    list=$(git worktree list --porcelain) || die "cannot list the worktrees"
    dir=$(printf '%s\n' "$list" |
        awk '/^worktree / { dir = substr($0, 10) } $0 == "branch refs/heads/main" { print dir }')
    [ -n "$dir" ] || die "main is not in a worktree. Run git worktree add <path> main."
    out=$(mktemp) || die "cannot make a temporary file"
    code=0
    cmd_verify "$number" "$head" >"$out" || code=$?
    cat "$out"
    rm -f "$out"
    [ "$code" -eq 0 ] || exit "$code"
    main=$(git rev-parse --verify refs/heads/main) || die "cannot read main"
    git merge-base --is-ancestor "$main" "$head" || die "local main $main is not an ancestor of $head"
    ref=$(git -C "$dir" symbolic-ref --quiet HEAD) || die "the worktree $dir is not on a branch now"
    [ "$ref" = refs/heads/main ] || die "the worktree $dir is on $ref now, not on main"
    git -C "$dir" merge --quiet --ff-only "$head" || die "local main cannot move to $head"
    main=$(git rev-parse --verify refs/heads/main) || die "cannot read main"
    [ "$main" = "$head" ] || die "local main is $main, not $head"
    git push --quiet --no-follow-tags origin "$head:refs/heads/main" ||
        die "the push of $head to main failed. origin main is $(origin_main). Local main is $head." \
            "Compare them before you run merge again. Do not reset the changes of other people."
    now=$(origin_main)
    [ "$now" = "$head" ] || die "the push of $head to main passed, but origin main is $now now"
    for _ in 1 2 3; do
        state=$(gh pr view "$number" --json state --jq .state) || state=unknown
        [ "$state" != MERGED ] || { echo "origin main is $head. PR $number is merged."; exit 0; }
        sleep 2
    done
    die "origin main is $head, but GitHub shows PR $number as $state. Check the PR."
)

[ $# -ge 1 ] || usage
[ -z "${GIT_GRAFT_FILE+set}" ] || die "GIT_GRAFT_FILE is set. Unset it."
command=$1
shift
case $command:$# in
    name:0) cmd=$(current_branch) || exit 1; check_name "$cmd" || die "$cmd does not have the format <type>/[<number>-]<one to five words>" ;;
    name:1) check_name "$1" || die "$1 does not have the format <type>/[<number>-]<one to five words>" ;;
    start:0) branch=$(current_branch) || exit 1; start_sha "$branch" ;;
    rename:2) cmd_rename "$1" "$2" ;;
    check:1) check_graph && check_signatures "$1" HEAD && check_commits "$1" HEAD ;;
    verify:2 | merge:2)
        case $1 in '' | *[!0-9]*) die "$1 is not a PR number" ;; esac
        is_sha "$2" || die "$2 is not a full SHA"
        if [ "$command" = verify ]; then cmd_verify "$1" "$2"; else cmd_merge "$1" "$2"; fi
        ;;
    *) usage ;;
esac
