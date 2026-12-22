#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
    scan)
        [[ "$CANDIDATE_PR" =~ ^[1-9][0-9]*$ ]]
        [[ "$CANDIDATE_SHA" =~ ^[0-9a-f]{40}$ ]]
        root=$(cd "$(dirname "$0")/.." && pwd)
        umask 077
        scratch=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/private-terms.XXXXXX")
        trap 'rm -rf -- "$scratch"' EXIT
        printf '%s\n' "$FORBIDDEN_TERMS" > "$scratch/terms"
        unset FORBIDDEN_TERMS
        git init -q --bare "$scratch/repo"
        if ! git --git-dir="$scratch/repo" fetch -q --no-auto-maintenance --no-tags --depth=1 \
            "https://github.com/$GITHUB_REPOSITORY.git" "+$CANDIDATE_SHA:refs/heads/candidate"; then
            printf '::error::PR #%s の head %s を取得できなかった\n' "$CANDIDATE_PR" "$CANDIDATE_SHA"
            exit 1
        fi
        actual=$(git --git-dir="$scratch/repo" rev-parse refs/heads/candidate)
        [[ "$actual" == "$CANDIDATE_SHA" ]]
        if python3 -I "$root/tests/check-content.py" --commit "$CANDIDATE_SHA" "$scratch/repo" "$scratch/terms"; then
            printf 'state=success\n' >> "$GITHUB_OUTPUT"
        else
            printf 'state=failure\n' >> "$GITHUB_OUTPUT"
            exit 1
        fi
        ;;
    publish)
        [[ "$CANDIDATE_SHA" =~ ^[0-9a-f]{40}$ ]]
        [[ "$SCAN_STATE" == success || "$SCAN_STATE" == failure ]]
        gh api --method POST "repos/$GITHUB_REPOSITORY/statuses/$CANDIDATE_SHA" \
            -f state="$SCAN_STATE" -f context=private-terms-pr \
            -f target_url="$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID" \
            --silent
        ;;
    *)
        printf '%s\n' 'scan、publish のいずれかを指定してください' >&2
        exit 2
        ;;
esac
