#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

source "$root/tests/dependabot-merge-test-lib.sh"
source "$root/tests/dependabot-merge-advance-test-lib.sh"

for failure in api empty malformed binary; do
	advance_fixture
	edit_pr '.mergeStateStatus = "BEHIND"'
	case $failure in
	api) printf 'repos/example/template/pulls/1 -H\n' >"$test_dir/fail" ;;
	empty) : >"$test_dir/pr.diff" ;;
	malformed) printf '{"message":"Unavailable"}\n' >"$test_dir/pr.diff" ;;
	binary) printf 'diff --git a/logo.png b/logo.png\nindex 1111111..2222222 100644\nBinary files a/logo.png and b/logo.png differ\n' >"$test_dir/pr.diff" ;;
	esac
	run_advance waiting
	run_advance waiting
	[[ $(jq length "$test_dir/comments.json") == 1 ]]
	jq -e --arg head "$reviewed" '.[0].body | startswith("@dependabot rebase\n") and contains("<!-- squad-dependabot-merger head: " + $head + " -->")
		and (contains("diff:") | not)' "$test_dir/comments.json" >/dev/null
	add_pr 2 dependabot/go_modules/api/example "$(metadata patch)"
	head2=$(printf '%040d' 2)
	edit_pr ".headRefOid = \"$head2\" | .mergeStateStatus = \"CLEAN\""
	rm -f "$test_dir/fail"
	run_advance changed
	reviewed=$head2
	run_advance merged
done
echo 'PASS advance: head が安定したまま依頼前の差分を比べられなくても、ハッシュなしで依頼し、反映後は changed を経て進む'

advance_fixture
edit_pr '.mergeStateStatus = "BEHIND"'
touch "$test_dir/changed-head"
run_advance changed
no_writes
echo 'PASS advance: 依頼前の差分取得中に head が変わったら changed、書き込みなし'

