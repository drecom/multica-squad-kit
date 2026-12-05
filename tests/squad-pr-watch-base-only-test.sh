#!/usr/bin/env bash
# base-only が第 1 の親と base の祖先、正規化した差分を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"

export BASE_ONLY_REVIEWED=1234567abcdef0123456789abcdef0123456789a
export BASE_ONLY_MERGE1="a${BASE_ONLY_REVIEWED:1}"
export BASE_ONLY_MERGE2="b${BASE_ONLY_REVIEWED:1}"
export BASE_ONLY_OTHER="c${BASE_ONLY_REVIEWED:1}"
export BASE_ONLY_BASE="d${BASE_ONLY_REVIEWED:1}"
export BASE_ONLY_OLDER_BASE="e${BASE_ONLY_REVIEWED:1}"
export BASE_ONLY_FORK_POINT="f${BASE_ONLY_REVIEWED:1}"
url=https://github.com/example/repo/pull/67

cat >"$test_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
stub="$PR_WATCH_TEST_ROOT/tests/cli-stub.py"
record() { python3 "$stub" none "$dir" gh gh-calls.jsonl record -- "$@"; }
emit() { python3 "$stub" pr-watch "$dir" gh gh-calls.jsonl emit "$@"; }
case "$*" in
	'--version') echo 'gh fixture-version' ;;
	'api --help')
		cat <<'HELP'
FLAGS
  -H, --header key:value   Add an HTTP request header
      --paginate           Make additional requests for all pages

HELP
		;;
	'pr view https://github.com/example/repo/pull/67 --json state,author,headRefOid,baseRefOid,mergeStateStatus,mergeable,headRepository')
		emit gh-pr-branch-state "$dir/branch-state.json" -- "$@" ;;
	'api repos/example/repo/pulls/67/commits?per_page=100 --paginate')
		emit gh-pr-commits "$dir/commits.json" -- "$@" ;;
	'api repos/example/repo/pulls/67')
		emit gh-pr-commit-count "$dir/commit-count.json" -- "$@" ;;
	"api repos/example/repo/compare/$BASE_ONLY_BASE...$BASE_ONLY_REVIEWED?per_page=1 --jq "*)
		emit gh-compare-position "$dir/old-base.json" -- "$@" ;;
	"api repos/example/repo/compare/$BASE_ONLY_BASE...$BASE_ONLY_MERGE1?per_page=1 --jq "* | \
	"api repos/example/repo/compare/$BASE_ONLY_BASE...$BASE_ONLY_MERGE2?per_page=1 --jq "*)
		emit gh-compare-position "$dir/new-base.json" -- "$@" ;;
	"api repos/example/repo/compare/$BASE_ONLY_FORK_POINT...$BASE_ONLY_BASE --jq "*)
		emit gh-compare-position "$dir/advance.json" -- "$@" ;;
	"api repos/example/repo/compare/$BASE_ONLY_OLDER_BASE...$BASE_ONLY_BASE?per_page=1")
		emit gh-compare "$dir/ancestry.json" -- "$@" ;;
	"api repos/example/repo/compare/$BASE_ONLY_BASE...$BASE_ONLY_REVIEWED -H Accept: application/vnd.github.diff")
		record "$@"
		cat "$dir/reviewed.diff" ;;
	"api repos/example/repo/compare/$BASE_ONLY_BASE...$BASE_ONLY_MERGE1 -H Accept: application/vnd.github.diff" | \
	"api repos/example/repo/compare/$BASE_ONLY_BASE...$BASE_ONLY_MERGE2 -H Accept: application/vnd.github.diff")
		record "$@"
		cat "$dir/head.diff" ;;
	*) printf 'Unexpected gh call: %s\n' "$*" >&2; exit 1 ;;
esac
EOF

commit_fixture() {
	local sha=$1
	shift
	fixture gh-pr-commits | jq --arg sha "$sha" --args '
		.parents[0] as $parent | .sha = $sha
		| .parents = [$ARGS.positional[] | . as $oid | $parent + {sha:$oid}]
	' "$@"
}

set_head() {
	current_head=$1
	fixture gh-pr-branch-state | jq --arg head "$1" --arg base "$BASE_ONLY_BASE" '
		.headRefOid = $head | .baseRefOid = $base
	' >"$test_dir/branch-state.json"
}

check_one() {
	check_output "head の取り込み: base の取り込みだけ（確認したコミット $BASE_ONLY_REVIEWED から 1 回、PR の差分は同じ） PR: $url head: $current_head" \
		base-only test-issue "$url" "$current_head" "$BASE_ONLY_REVIEWED"
}

check_mismatch() {
	local reason=$1
	shift
	if (($# == 0)); then set -- "$BASE_ONLY_REVIEWED"; fi
	check_output "head の取り込み: 一致しない（${reason}）" base-only test-issue "$url" "$current_head" "$@"
}

reset_fixture
commit_fixture "$BASE_ONLY_REVIEWED" "$BASE_ONLY_OTHER" >"$test_dir/reviewed.json"
commit_fixture "$BASE_ONLY_MERGE1" "$BASE_ONLY_REVIEWED" "$BASE_ONLY_OLDER_BASE" >"$test_dir/merge1.json"
commit_fixture "$BASE_ONLY_MERGE2" "$BASE_ONLY_MERGE1" "$BASE_ONLY_BASE" >"$test_dir/merge2.json"
commit_fixture "$BASE_ONLY_OTHER" "$BASE_ONLY_MERGE2" >"$test_dir/other.json"
fixture gh-compare | jq '.status = "ahead"' >"$test_dir/ancestry.json"
fixture gh-compare-position | jq --arg fork "$BASE_ONLY_FORK_POINT" '.merge_base_commit.sha = $fork' >"$test_dir/old-base.json"
fixture gh-compare-position | jq --arg base "$BASE_ONLY_BASE" '.merge_base_commit.sha = $base' >"$test_dir/new-base.json"
fixture gh-compare-position | jq '.commits = [] | .files[0] |= (.filename = "example" | .patch = "@@ -0,0 +1,6 @@\n+a\n+b\n+c\n+d\n+e\n+f")' >"$test_dir/advance.json"

cat >"$test_dir/reviewed.diff" <<'EOF'
diff --git a/example b/example
index 1111111..2222222 100644
--- a/example
+++ b/example
@@ -1,2 +1,2 @@ section
 context
-before
+after
EOF
sed 's/1111111..2222222/3333333..4444444/; s/-1,2 +1,2/-7,2 +7,2/' "$test_dir/reviewed.diff" >"$test_dir/head.diff"

set_head "$BASE_ONLY_MERGE1"
jq -s . "$test_dir/reviewed.json" "$test_dir/merge1.json" >"$test_dir/commits.json"
check_one

set_head "$BASE_ONLY_MERGE2"
# 一覧の順ですぐ前の要素を親とせず、SHA で第 1 の親をたどる。
jq -s . "$test_dir/merge1.json" "$test_dir/merge2.json" "$test_dir/reviewed.json" >"$test_dir/commits.json"
check_output "head の取り込み: base の取り込みだけ（確認したコミット $BASE_ONLY_REVIEWED から 2 回、PR の差分は同じ） PR: $url head: $current_head" \
	base-only test-issue "$url" "$current_head" 1234567AB 1234567abcdef
echo 'PASS base-only: base の取り込み 1 回・2 回を認め、短い SHA がすべて当たる完全な SHA を出す'

set_head "$BASE_ONLY_OTHER"
jq -s . "$test_dir/reviewed.json" "$test_dir/merge1.json" "$test_dir/merge2.json" "$test_dir/other.json" >"$test_dir/commits.json"
check_mismatch '取り込みでないコミットがある'

set_head "$BASE_ONLY_MERGE2"
jq -s . "$test_dir/merge1.json" "$test_dir/merge2.json" >"$test_dir/commits.json"
check_mismatch '照合先にたどり着かない' 1234567 1234568
jq -s . "$test_dir/reviewed.json" "$test_dir/merge1.json" "$test_dir/merge2.json" >"$test_dir/commits.json"
fixture gh-compare | jq '.status = "diverged"' >"$test_dir/ancestry.json"
check_mismatch '取り込みでないコミットがある'
fixture gh-compare | jq '.status = "ahead"' >"$test_dir/ancestry.json"
echo 'PASS base-only: 取り込み後の別のコミット、照合先に届かない履歴、base に含まれない第 2 の親は一致しない'

for change in content context; do
	case $change in
		content) sed 's/^+after/+edited/' "$test_dir/reviewed.diff" >"$test_dir/head.diff" ;;
		context) sed 's/^ context/ edited context/' "$test_dir/reviewed.diff" >"$test_dir/head.diff" ;;
	esac
	check_mismatch 'PR の差分が違う'
done
for side in reviewed head; do
	(
		cp "$test_dir/$side.diff" "$test_dir/saved.diff"
		trap 'mv "$test_dir/saved.diff" "$test_dir/$side.diff"' EXIT
		printf 'diff --git a/logo b/logo\nBinary files a/logo and b/logo differ\n' >"$test_dir/$side.diff"
		check_mismatch 'バイナリの差分がある'
		: >"$test_dir/$side.diff"
		check_mismatch '差分を読めない'
	)
done
echo 'PASS base-only: マージの中の手の変更、文脈の変更、バイナリ、空の差分を拒む'

set_head "$BASE_ONLY_MERGE1"
sed 's/-1,2 +1,2/-7,2 +7,2/' "$test_dir/reviewed.diff" >"$test_dir/head.diff"
# 一覧は 250 件で切れる。総数が 250 件なら照合でき、251 件なら一致しない。
jq -s '.[0] as $sample | [range(248) | . as $i | $sample + {sha: ("f" + ("0" * 36) + ("000" + ($i | tostring) | .[-3:]))}] + .' \
	"$test_dir/reviewed.json" "$test_dir/merge1.json" >"$test_dir/commits.json"
fixture gh-pr-commit-count | jq '.commits = 250' >"$test_dir/commit-count.json"
check_one
fixture gh-pr-commit-count | jq '.commits = 251' >"$test_dir/commit-count.json"
check_mismatch 'コミットが多すぎる'
echo 'PASS base-only: 一覧が 250 件のときは総数を確認し、上限を超える PR を拒む'


fixture gh-pr-commit-count | jq '.commits = 250' >"$test_dir/commit-count.json"
sed 's/-1,2 +1,2/-8,2 +8,2/' "$test_dir/reviewed.diff" >"$test_dir/head.diff"
check_mismatch '変更の位置が違う'
sed 's/-1,2 +1,2/-7,2 +7,2/' "$test_dir/reviewed.diff" >"$test_dir/head.diff"
jq --arg ancestor "$BASE_ONLY_OLDER_BASE" '.commits = [{sha:$ancestor}]' "$test_dir/advance.json" >"$test_dir/with-ancestor.json"
mv "$test_dir/with-ancestor.json" "$test_dir/advance.json"
: >"$test_dir/gh-calls.jsonl"
check_one
assert_jq -s --arg fallback "repos/example/repo/compare/$BASE_ONLY_OLDER_BASE...$BASE_ONLY_BASE?per_page=1" 	'all(.[]; .[1] != $fallback)' "$test_dir/gh-calls.jsonl"
echo 'PASS base-only: base の追加行を補正し、変更の移動を拒み、一覧にある祖先の個別比較を省く'

check_output "head の取り込み: やり直す（head が変わった） head: $current_head" \
	base-only test-issue "$url" "$BASE_ONLY_MERGE2" "$BASE_ONLY_REVIEWED"
echo 'PASS base-only: 渡された head と今の head が違えば照合をやり直す'

assert_jq -s 'length > 0 and all(.[]; . == ["issue","get","test-issue","--output","json"])' "$test_dir/calls.jsonl"
echo 'PASS base-only: タスクに書き込まず、GitHub の読み取りだけで照合する'
