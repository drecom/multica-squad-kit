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
    [[ "${@: -1}" == "+$CANDIDATE_SHA:refs/heads/candidate" ]]
    exec "$REAL_GIT" "$1" fetch -q --no-auto-maintenance --no-tags --depth=1 "file://$CANDIDATE_REPO" "${@: -1}"
fi
exec "$REAL_GIT" "$@"
FAKE
chmod +x "$scratch/bin/gh" "$scratch/bin/git"
export PATH="$scratch/bin:$PATH" REAL_GIT="$real_git" CANDIDATE_REPO="$candidate"
export RUNNER_TEMP="$scratch" GITHUB_OUTPUT="$scratch/outputs"
export POSTED="$scratch/posted"
export GITHUB_REPOSITORY=example/project GITHUB_SERVER_URL=https://github.com GITHUB_RUN_ID=42
runner="$root/tests/private-terms-pr.sh"

export CANDIDATE_PR=3 CANDIDATE_SHA="$clean" FORBIDDEN_TERMS=fixture-private-marker
git -C "$candidate" update-ref refs/pull/3/head "$blocked"
bash "$runner" scan
[[ $(cat "$GITHUB_OUTPUT") == state=success ]]
: > "$GITHUB_OUTPUT"

missing=$(printf '%040d' 1)
if CANDIDATE_SHA="$missing" bash "$runner" scan > "$scratch/scan.log" 2> /dev/null; then
    printf '%s\n' 'FAIL: head を取得できないのに成功した' >&2
    exit 1
fi
[[ ! -s "$GITHUB_OUTPUT" ]]
grep -Fq "::error::PR #3 の head $missing を取得できなかった" "$scratch/scan.log"
bash "$runner" scan
[[ $(cat "$GITHUB_OUTPUT") == state=success ]]

for CANDIDATE_SHA in "$blocked" "$link" "$blocked_path"; do
    : > "$GITHUB_OUTPUT"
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
CANDIDATE_SHA="$clean"
if FORBIDDEN_TERMS='' bash "$runner" scan; then
    printf '%s\n' 'FAIL: 一覧なしの検査が合格した' >&2
    exit 1
fi
[[ $(cat "$GITHUB_OUTPUT") == state=failure ]]

SCAN_STATE=success bash "$runner" publish
grep -Fq "statuses/$clean -f state=success -f context=private-terms-pr" "$POSTED"
printf '%s\n' 'PASS private-terms-pr: PR の head の SHA そのものを取得して検査し、その SHA にだけ結果を出す。参照が前のコミットのままでも検査し、取れなければ失敗する'
