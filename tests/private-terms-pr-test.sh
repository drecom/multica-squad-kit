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
    echo x >> "$FETCHES"
    status=0
    "$REAL_GIT" "$1" fetch -q --no-auto-maintenance --no-tags --depth=1 "file://$CANDIDATE_REPO" "${@: -1}" || status=$?
    if [[ -s "$ADVANCE" ]]; then
        "$REAL_GIT" -C "$CANDIDATE_REPO" update-ref refs/pull/3/head "$(cat "$ADVANCE")"
        : > "$ADVANCE"
    fi
    exit "$status"
fi
exec "$REAL_GIT" "$@"
FAKE
chmod +x "$scratch/bin/gh" "$scratch/bin/git"
export PATH="$scratch/bin:$PATH" REAL_GIT="$real_git" CANDIDATE_REPO="$candidate"
export RUNNER_TEMP="$scratch" GITHUB_OUTPUT="$scratch/outputs"
export POSTED="$scratch/posted" FETCHES="$scratch/fetches" ADVANCE="$scratch/advance"
export PRIVATE_TERMS_FETCH_INTERVAL=0
: > "$ADVANCE"
export GITHUB_REPOSITORY=example/project GITHUB_SERVER_URL=https://github.com GITHUB_RUN_ID=42
runner="$root/tests/private-terms-pr.sh"

export CANDIDATE_PR=3 CANDIDATE_SHA="$clean" FORBIDDEN_TERMS=fixture-private-marker
git -C "$candidate" update-ref refs/pull/3/head "$blocked"
: > "$FETCHES"
bash "$runner" scan > "$scratch/scan.log"
[[ ! -s "$GITHUB_OUTPUT" ]]
[[ $(wc -l < "$FETCHES") -eq 6 ]]
grep -Fq "::notice::PR #3 の head は $blocked で、検査する $clean と違うので結果を出さない" "$scratch/scan.log"

: > "$FETCHES"
printf '%s\n' "$clean" > "$ADVANCE"
bash "$runner" scan
[[ $(cat "$GITHUB_OUTPUT") == state=success ]]
[[ $(wc -l < "$FETCHES") -eq 2 ]]
: > "$GITHUB_OUTPUT"

git -C "$candidate" update-ref -d refs/pull/3/head
: > "$FETCHES"
printf '%s\n' "$clean" > "$ADVANCE"
bash "$runner" scan 2> /dev/null
[[ $(cat "$GITHUB_OUTPUT") == state=success ]]
[[ $(wc -l < "$FETCHES") -eq 2 ]]
: > "$GITHUB_OUTPUT"

git -C "$candidate" update-ref -d refs/pull/3/head
if PRIVATE_TERMS_FETCH_ATTEMPTS=3 bash "$runner" scan > "$scratch/scan.log" 2> /dev/null; then
    printf '%s\n' 'FAIL: head を取得できないのに成功した' >&2
    exit 1
fi
[[ ! -s "$GITHUB_OUTPUT" ]]
grep -Fq '::error::PR #3 の head を 3 回取得できなかった' "$scratch/scan.log"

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
printf '%s\n' 'PASS private-terms-pr: PR の head を照合し、検査した SHA にだけ結果を出す。head が追いつくまで取り直し、取れなければ失敗し、追いつかなければ理由を出して結果を出さない'
