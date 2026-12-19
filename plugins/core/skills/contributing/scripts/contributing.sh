#!/bin/sh
# Git checks of the core:contributing skill.
#
#   contributing.sh name [<branch>]           check a branch name (default: the current branch)
#   contributing.sh start                     print the start SHA of the current branch
#   contributing.sh rename <old> <new>        rename a new local branch
#   contributing.sh check <base>              check the signatures and run CONTRIBUTING_CHECK on <base>..HEAD
#   contributing.sh push <sha>                push the checked SHA of the current work branch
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

# Use a neutral output for the Git commands that the script reads.
# Add the settings after the settings of the caller.
n=${GIT_CONFIG_COUNT:-0}
for setting in log.showSignature=false color.ui=false; do
    export "GIT_CONFIG_KEY_$n=${setting%%=*}" "GIT_CONFIG_VALUE_$n=${setting#*=}"
    n=$((n + 1))
done
export GIT_CONFIG_COUNT="$n"

# The primary key fingerprint of the owner.
owner_key=BCA4500430870F7F8ACCD79D232B0FB88E7805FD
types='build|chore|ci|docs|feat|fix|perf|refactor|revert|style|test'

die() {
    echo "contributing: $*" >&2
    exit 1
}

usage() {
    sed -n '4,10p' "$0" >&2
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

# Print the commits of base..tip, oldest first. Stop if the list is empty.
commit_list() (
    commits=$(git rev-list --reverse "$1^{commit}..$2^{commit}") || die "cannot list the commits of $1..$2"
    [ -n "$commits" ] || die "$2 has no commits after $1"
    printf '%s\n' "$commits"
)

# Check the owner signature of each commit in the list.
check_signatures() (
    for commit in $1; do
        sig=$(git log -1 --format='%G?:%GP' "$commit^{commit}") || die "cannot read the signature of $commit"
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

# Check the commits of base..HEAD before a push. Print the push command for the checked SHA.
cmd_check() (
    check_graph || exit 1
    branch=$(current_branch) || exit 1
    base=$(git rev-parse --verify --quiet "$1^{commit}") || die "$1 is not a commit"
    tip=$(git rev-parse --verify --quiet 'HEAD^{commit}') || die "cannot read HEAD"
    commits=$(commit_list "$base" "$tip") || exit 1
    check_signatures "$commits" || exit 1
    check_commits "$commits" || exit 1
    now_branch=$(current_branch) || exit 1
    [ "$now_branch" = "$branch" ] || die "the branch changed from $branch to $now_branch during the checks"
    now=$(git rev-parse --verify --quiet 'HEAD^{commit}') || die "cannot read HEAD"
    [ "$now" = "$tip" ] || die "HEAD moved from $tip to $now during the checks"
    echo "checked $tip on $branch. Push it with: sh $0 push $tip"
)

# Push the checked SHA of the current work branch to the checked push URL of origin.
cmd_push() (
    sha=$1
    branch=$(current_branch) || exit 1
    check_name "$branch" || die "$branch is not a work branch. Push only a work branch with this command."
    tip=$(git rev-parse --verify --quiet 'HEAD^{commit}') || die "cannot read HEAD"
    [ "$tip" = "$sha" ] || die "HEAD is $tip, not the checked $sha"
    urls=$(origin_urls) || exit 1
    push_commit "${urls##* }" "$sha" "refs/heads/$branch" ||
        die "the push of $sha to $branch failed. If origin has other commits on $branch, for example after a rebase, stop. Tell the owner."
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
    # Check again just before the rename.
    [ "$(current_branch)" = "$old" ] || die "the current branch changed during the check"
    tip=$(git rev-parse --verify "refs/heads/$old") || die "cannot read $old"
    [ "$tip" = "$start" ] || die "$old changed during the check"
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

# Stop if a Git setting changes the URL in a fetch or a push:
# a url.<base>.insteadOf or pushInsteadOf value at the start of the URL (pattern $2),
# or a remote section with the URL as its name.
# A key has no newline, so each line of --name-only is one key. git config --get-all reads the values.
url_settings() (
    url=$1 pattern=$2
    msg="a url.<base>.insteadOf, url.<base>.pushInsteadOf or remote.<URL> setting changes a URL of origin. Stop. Tell the owner."
    set -f
    IFS='
'
    keys=$(git config --name-only --get-regexp "$pattern") || [ $? -eq 1 ] || die "cannot read the Git settings"
    for key in $keys; do
        values=$(git config --get-all "$key") || die "cannot read the Git settings"
        # An empty value matches each URL.
        case "
$values
" in *"

"*) die "$msg" ;; esac
        for value in $values; do
            case $url in "$value"*) die "$msg" ;; esac
        done
    done
    keys=$(git config --name-only --get-regexp '^remote\.') || [ $? -eq 1 ] || die "cannot read the Git settings"
    for key in $keys; do
        case $key in "remote.$url."*) die "$msg" ;; esac
    done
)

# Check the URLs of origin for each push and fetch: one fetch URL and one push URL
# of one GitHub repository, and no Git setting that changes them.
# Print "<owner/name> <fetch-url> <push-url>".
origin_urls() (
    fetch_url=$(git remote get-url --all origin) || die "cannot read the URLs of origin"
    push_url=$(git remote get-url --push --all origin) || die "cannot read the push URLs of origin"
    for u in "$fetch_url" "$push_url"; do
        [ "$(printf '%s\n' "$u" | wc -l)" -eq 1 ] || die "origin has more than one URL. Stop. Tell the owner."
    done
    repo=$(repo_path "$fetch_url")
    { [ -n "$repo" ] && [ "$(repo_path "$push_url")" = "$repo" ]; } ||
        die "the URLs of origin are not GitHub URLs of one repository. Stop. Tell the owner."
    url_settings "$fetch_url" '^url\..*\.insteadof$' || exit 1
    url_settings "$push_url" '^url\..*\.(push)?insteadof$' || exit 1
    printf '%s %s %s\n' "$repo" "$fetch_url" "$push_url"
)

# Push one commit to one ref of one URL with a plain push: no force, no tags, no push certificate.
# The expression <sha>^{commit} names the commit, also if a tag or a branch has the name of the SHA.
push_commit() {
    git push --quiet --no-follow-tags --no-signed "$1" "$2^{commit}:$3"
}

# Check the PR on GitHub and the URLs of origin. Fetch main and the PR branch.
# Print "<base> <branch> <push-url>".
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
    urls=$(origin_urls) || exit 1
    [ "${urls%% *}" = "$repo" ] || die "origin is ${urls%% *}, not the repository $repo of PR $number. Stop. Tell the owner."
    rest=${urls#* }
    fetch_url=${rest%% *}
    push_url=${rest#* }
    [ "$state" = OPEN ] || die "PR $number is $state, not OPEN"
    [ "$base_name" = main ] || die "PR $number has the base $base_name, not main"
    [ "$cross" = false ] || die "PR $number comes from a fork"
    [ "$gh_head" = "$head" ] || die "GitHub shows the head $gh_head, not $head"
    # Fetch from the URL with an empty refmap: only the two refs below change.
    # A symbolic ref would move its target, for example a local branch.
    # Exit code 1 means a direct ref or no ref.
    for ref in refs/remotes/origin/main "refs/remotes/origin/$pr"; do
        code=0
        git symbolic-ref --quiet "$ref" >/dev/null 2>&1 || code=$?
        case $code in
            1) ;;
            0) die "$ref is a symbolic ref. Remove it." ;;
            *) die "cannot read $ref" ;;
        esac
    done
    git fetch --quiet --no-tags --no-write-fetch-head --refmap= "$fetch_url" \
        "+refs/heads/main:refs/remotes/origin/main" \
        "+refs/heads/$pr:refs/remotes/origin/$pr" || die "cannot fetch main and $pr from origin"
    base=$(git rev-parse --verify --quiet 'refs/remotes/origin/main^{commit}') || die "origin has no main"
    remote_head=$(git rev-parse --verify --quiet "refs/remotes/origin/$pr^{commit}") || die "origin has no $pr"
    [ "$remote_head" = "$head" ] || die "origin/$pr is $remote_head, not $head"
    printf '%s %s %s\n' "$base" "$pr" "$push_url"
)

# Check a PR before a merge. If a file is given, write the checked push URL to it.
cmd_verify() (
    number=$1 head=$2 url_file=${3:-}
    check_graph || exit 1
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
    [ "$again" = "$first" ] || die "origin changed during the checks: main and branch were ${first% *}, now ${again% *}"
    [ -z "$url_file" ] || printf '%s\n' "${first##* }" > "$url_file" || die "cannot write $url_file"
)

# Print the SHA of main at the URL, "absent" or "unknown".
origin_main() (
    refs=$(git ls-remote "$1" refs/heads/main) || { echo unknown; exit 0; }
    sha=$(printf '%s\n' "$refs" | awk '$2 == "refs/heads/main" { print $1 }')
    echo "${sha:-absent}"
)

cmd_merge() (
    number=$1 head=$2
    list=$(git worktree list --porcelain) || die "cannot list the worktrees"
    dir=$(printf '%s\n' "$list" |
        awk '/^worktree / { dir = substr($0, 10) } $0 == "branch refs/heads/main" { print dir }')
    [ -n "$dir" ] || die "main is not in a worktree. Run git worktree add <path> main."
    file=$(mktemp) || die "cannot make a temporary file"
    cmd_verify "$number" "$head" "$file" || { code=$?; rm -f "$file"; exit "$code"; }
    url=$(cat "$file")
    rm -f "$file"
    [ -n "$url" ] || die "verify gave no push URL"
    main=$(git rev-parse --verify refs/heads/main) || die "cannot read main"
    git merge-base --is-ancestor "$main^{commit}" "$head^{commit}" || die "local main $main is not an ancestor of $head"
    ref=$(git -C "$dir" symbolic-ref --quiet HEAD) || die "the worktree $dir is not on a branch now"
    [ "$ref" = refs/heads/main ] || die "the worktree $dir is on $ref now, not on main"
    git -C "$dir" merge --quiet --ff-only "$head^{commit}" || die "local main cannot move to $head"
    main=$(git rev-parse --verify refs/heads/main) || die "cannot read main"
    [ "$main" = "$head" ] || die "local main is $main, not $head"
    # Check the URLs again just before the push. Push to the checked URL: no remote settings apply.
    urls=$(origin_urls) || exit 1
    [ "${urls##* }" = "$url" ] || die "the push URL of origin changed after verify. Stop. Tell the owner."
    push_commit "$url" "$head" refs/heads/main ||
        die "the push of $head to main failed. origin main is $(origin_main "$url"). The script tried to push $head." \
            "Compare them before you run merge again. Do not reset the changes of other people."
    now=$(origin_main "$url")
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
[ -z "${GIT_GRAFT_FILE+set}" ] || die "GIT_GRAFT_FILE is set. Unset it."
command=$1
shift
case $command:$# in
    name:0) cmd=$(current_branch) || exit 1; check_name "$cmd" || die "$cmd does not have the format <type>/[<number>-]<one to five words>" ;;
    name:1) check_name "$1" || die "$1 does not have the format <type>/[<number>-]<one to five words>" ;;
    start:0) branch=$(current_branch) || exit 1; start_sha "$branch" ;;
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
