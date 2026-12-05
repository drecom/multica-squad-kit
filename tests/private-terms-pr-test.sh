#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
scratch=$(mktemp -d "$root/tmp/private-terms-pr-test.XXXXXX")
trap 'rm -rf -- "$scratch"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid
real_git=$(command -v git)
git -C "$scratch" init -q candidate
candidate="$scratch/candidate"

printf '%s\n' 'harmless text' > "$candidate/plain"
printf '%s\n' 'hidden export-ignore' > "$candidate/.gitattributes"
git -C "$candidate" add -- .
git -C "$candidate" commit -qm clean
clean=$(git -C "$candidate" rev-parse HEAD)

printf '%s\n' 'fixture-private-marker' > "$candidate/hidden"
git -C "$candidate" add -- hidden
git -C "$candidate" commit -qm blocked
blocked=$(git -C "$candidate" rev-parse HEAD)

git -C "$candidate" rm -q -- hidden
ln -s plain "$candidate/symlink"
git -C "$candidate" add -- symlink
git -C "$candidate" commit -qm symlink
link=$(git -C "$candidate" rev-parse HEAD)
git -C "$candidate" rm -q -- symlink
git -C "$candidate" mv plain fixture-private-marker.txt
git -C "$candidate" commit -qm blocked-path
blocked_path=$(git -C "$candidate" rev-parse HEAD)

mkdir "$scratch/bin"
cat > "$scratch/bin/gh" <<'FAKE'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
    'api --method GET --paginate repos/example/project/pulls '*)
        cat "$PR_RESPONSES"
        ;;
    "api --method POST repos/example/project/statuses/${CANDIDATE_SHA} "*)
        printf '%s\n' "$*" > "$POSTED"
        ;;
    *) exit 2 ;;
esac
FAKE
cat > "$scratch/bin/git" <<'FAKE'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${2:-}" == fetch ]]; then
    [[ ! ${FORBIDDEN_TERMS+x} ]]
    [[ "${4:-}" == --no-auto-maintenance ]]
    exec "$REAL_GIT" "$1" fetch -q --no-auto-maintenance --no-tags --depth=1 "file://$CANDIDATE_REPO" "${@: -1}"
fi
exec "$REAL_GIT" "$@"
FAKE
chmod +x "$scratch/bin/gh" "$scratch/bin/git"
export PATH="$scratch/bin:$PATH" REAL_GIT="$real_git" CANDIDATE_REPO="$candidate"
export RUNNER_TEMP="$scratch" GITHUB_EVENT_PATH="$scratch/event.json" GITHUB_OUTPUT="$scratch/outputs"
export PR_RESPONSES="$scratch/prs.json" POSTED="$scratch/posted"
export GITHUB_REPOSITORY=example/project GITHUB_SERVER_URL=https://github.com GITHUB_RUN_ID=42
jq -n --arg sha "$clean" '{workflow_run: {head_sha: $sha, head_repository: {id: 19}, head_branch: "topic", pull_requests: []}}' > "$GITHUB_EVENT_PATH"
jq -n --arg sha "$clean" '[
  {number: 1, head: {sha: $sha, ref: "topic", repo: {id: 8}}},
  {number: 2, head: {sha: $sha, ref: "elsewhere", repo: {id: 19}}},
  {number: 3, head: {sha: $sha, ref: "topic", repo: {id: 19}}}
]' > "$PR_RESPONSES"

runner="$root/tests/private-terms-pr.sh"
bash "$runner" select
[[ $(cat "$GITHUB_OUTPUT") == "$(printf 'pr=3\nsha=%s' "$clean")" ]]
printf '[]\n' > "$PR_RESPONSES"
: > "$GITHUB_OUTPUT"
bash "$runner" select
[[ ! -s "$GITHUB_OUTPUT" ]]

export CANDIDATE_PR=3 CANDIDATE_SHA="$clean" FORBIDDEN_TERMS=fixture-private-marker
git -C "$candidate" update-ref refs/pull/3/head "$blocked"
bash "$runner" scan
[[ ! -s "$GITHUB_OUTPUT" ]]

git -C "$candidate" update-ref refs/pull/3/head "$clean"
bash "$runner" scan
[[ $(cat "$GITHUB_OUTPUT") == state=success ]]

for CANDIDATE_SHA in "$blocked" "$link" "$blocked_path"; do
    : > "$GITHUB_OUTPUT"
    git -C "$candidate" update-ref refs/pull/3/head "$CANDIDATE_SHA"
    if bash "$runner" scan > "$scratch/scan.log" 2>&1; then
        printf '%s\n' 'FAIL: 検査が混入のある木を合格にした' >&2
        exit 1
    fi
    [[ $(cat "$GITHUB_OUTPUT") == state=failure ]]
    if rg -q 'fixture-private-marker' "$scratch/scan.log"; then
        printf '%s\n' 'FAIL: 検査が一致した語を出した' >&2
        exit 1
    fi
done

: > "$GITHUB_OUTPUT"
git -C "$candidate" update-ref refs/pull/3/head "$clean"
CANDIDATE_SHA="$clean"
if FORBIDDEN_TERMS='' bash "$runner" scan; then
    printf '%s\n' 'FAIL: 一覧なしの検査が合格した' >&2
    exit 1
fi
[[ $(cat "$GITHUB_OUTPUT") == state=failure ]]

SCAN_STATE=success bash "$runner" publish
grep -Fq "statuses/$clean -f state=success -f context=private-terms-pr" "$POSTED"
printf '%s\n' 'PASS private-terms-pr: PR の head を照合し、検査した SHA にだけ結果を出す'
