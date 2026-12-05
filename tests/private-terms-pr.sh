#!/usr/bin/env bash
# The workflow runs this script from the trusted default branch.
set -euo pipefail

case "${1:-}" in
    select)
        # Query live PR metadata instead of relying on a possibly obsolete PR association.
        sha=$(jq -er '.workflow_run.head_sha | select(test("^[0-9a-f]{40}$"))' "$GITHUB_EVENT_PATH")
        head_id=$(jq -er '.workflow_run.head_repository.id | numbers' "$GITHUB_EVENT_PATH")
        head_branch=$(jq -er '.workflow_run.head_branch | strings' "$GITHUB_EVENT_PATH")
        numbers=$(gh api --method GET --paginate "repos/$GITHUB_REPOSITORY/pulls" \
            -f state=open -f base=main -F per_page=100 |
            jq -r --arg sha "$sha" --arg head_branch "$head_branch" --argjson head_id "$head_id" '
                .[] | select(.head.sha == $sha and .head.repo.id == $head_id and .head.ref == $head_branch)
                | .number | numbers
            ')
        [[ -n "$numbers" ]] || exit 0
        # If more than one PR has the same branch and head, either ref identifies the same tree.
        pr=${numbers%%$'\n'*}
        [[ "$pr" =~ ^[1-9][0-9]*$ ]]
        printf 'pr=%s\nsha=%s\n' "$pr" "$sha" >> "$GITHUB_OUTPUT"
        ;;
    scan)
        [[ "$CANDIDATE_PR" =~ ^[1-9][0-9]*$ ]]
        [[ "$CANDIDATE_SHA" =~ ^[0-9a-f]{40}$ ]]
        root=$(cd "$(dirname "$0")/.." && pwd)
        umask 077
        scratch=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/private-terms.XXXXXX")
        trap 'rm -rf -- "$scratch"' EXIT
        # Do not pass the Secret to Git. The candidate is never materialized as files.
        printf '%s\n' "$FORBIDDEN_TERMS" > "$scratch/terms"
        unset FORBIDDEN_TERMS
        git init -q --bare "$scratch/repo"
        git --git-dir="$scratch/repo" fetch -q --no-auto-maintenance --no-tags --depth=1 \
            "https://github.com/$GITHUB_REPOSITORY.git" "+refs/pull/$CANDIDATE_PR/head:refs/heads/candidate"
        actual=$(git --git-dir="$scratch/repo" rev-parse refs/heads/candidate)
        [[ "$actual" == "$CANDIDATE_SHA" ]] || exit 0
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
        printf '%s\n' 'select、scan、publish のいずれかを指定してください' >&2
        exit 2
        ;;
esac
