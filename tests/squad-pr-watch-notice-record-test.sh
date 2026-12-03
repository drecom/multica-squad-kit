#!/usr/bin/env bash
# 作業先なしの知らせを済みと判定するときの、作者・スレッド・起点の照合を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
run_unlinked() { (cd "$test_dir" && bash "$script" unlinked-check test-issue orchestrator "$@"); }

# 同じ形の知らせでも、別の作者・記録のスレッドの外・起点より前・作者の種類が違うものは、知らせ済みに数えない。
body=$(printf '%s\n%s\n%s\n' "$no_repository_heading" "$no_repository_line" "$no_repository_next")
for case_name in other-author outside-thread before-origin member-author no-mark origin-missing; do
	no_repository_unlinked_fixture
	jq --arg key "$no_repository_mark" '.metadata[$key] = "origin-0"' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
	case $case_name in
	other-author) add_comment fake agent someone-else ci-thread 2026-11-10T12:30:00Z "$body" ;;
	outside-thread) add_comment fake agent orchestrator other-thread 2026-11-10T12:30:00Z "$body" ;;
	before-origin) add_comment fake agent orchestrator ci-thread 2026-11-10T11:30:00Z "$body" ;;
	member-author) add_comment fake member orchestrator ci-thread 2026-11-10T12:30:00Z "$body" ;;
	no-mark) add_comment fake agent orchestrator ci-thread 2026-11-10T12:30:00Z "$body"
		jq --arg key "$no_repository_mark" 'del(.metadata[$key])' "$test_dir/task.json" >"$test_dir/updated.json"
		mv "$test_dir/updated.json" "$test_dir/task.json" ;;
	origin-missing) add_comment fake agent orchestrator ci-thread 2026-11-10T12:30:00Z "$body"
		jq --arg key "$no_repository_mark" '.metadata[$key] = "deleted-comment"' "$test_dir/task.json" >"$test_dir/updated.json"
		mv "$test_dir/updated.json" "$test_dir/task.json" ;;
	esac
	run_unlinked monitor >/dev/null
	[[ $(posted_count) == 1 ]]
done
# 対照: リーダーが記録のスレッドに起点より新しく書いた同じ形のコメント（見張り役の書いたものを含む）は、知らせ済みに数える。
for author in orchestrator monitor; do
	no_repository_unlinked_fixture
	jq --arg key "$no_repository_mark" '.metadata[$key] = "origin-0"' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
	add_comment real agent "$author" ci-thread 2026-11-10T12:30:00Z "$body"
	run_unlinked monitor >/dev/null
	[[ $(posted_count) == 0 ]]
done
echo 'PASS unlinked-check: 別の作者・スレッドの外・起点より前・作者の種類が違う同形のコメントは知らせ済みに数えず、リーダーか見張り役の知らせは数える'

# 印の起点は ID と時刻の両方が合うコメントだけにする。ID が同じで時刻が違うコメントは起点とせず、知らせを書く。
set_mark() {
	jq --arg key "$no_repository_mark" --arg value "$1" '.metadata[$key] = $value' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
}
comment_reads() { jq -s '[.[] | select(.[0:3] == ["issue","comment","list"])]' "$test_dir/calls.jsonl"; }
# 対照: 時刻まで合う起点なら、起点より新しい知らせは知らせ済みに数え、重ねない。
no_repository_unlinked_fixture
set_mark 'origin-0 2026-11-10T12:00:00Z'
add_comment real agent orchestrator ci-thread 2026-11-10T12:30:00Z "$body"
run_unlinked monitor >/dev/null
[[ $(posted_count) == 0 ]]
# ID が同じで時刻が違う印（起点より後・前のどちらでも）は起点とせず、知らせを 1 回書く。
for mark_at in 2026-11-10T12:00:01Z 2026-11-10T11:59:59Z; do
	no_repository_unlinked_fixture
	set_mark "origin-0 $mark_at"
	add_comment real agent orchestrator ci-thread 2026-11-10T12:30:00Z "$body"
	run_unlinked monitor >/dev/null
	[[ $(posted_count) == 1 ]]
	assert_mark_before_notice
	assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "real 2026-11-10T12:30:00Z"' "$test_dir/task.json"
done
echo 'PASS unlinked-check: ID が同じで時刻が違うコメントは起点とせず、知らせを書く。時刻まで合う起点なら知らせ済みに数える'

# ID だけの前の印は時刻がないので、--since を付けずに全部のコメントを読み、今のとおり ID で起点を探して判定する。
no_repository_unlinked_fixture
set_mark origin-0
add_comment real agent orchestrator ci-thread 2026-11-10T12:30:00Z "$body"
: >"$test_dir/calls.jsonl"
run_unlinked monitor >/dev/null
[[ $(posted_count) == 0 ]]
assert_jq 'length == 1 and (.[0] | index("--since") == null)' <(comment_reads)
assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "origin-0"' "$test_dir/task.json"
# 知らせがなければ、ID だけの印でも全部のコメントを読んで知らせを 1 回書き、印を ID と時刻の形に書き直す。
no_repository_unlinked_fixture
set_mark origin-0
: >"$test_dir/calls.jsonl"
run_unlinked monitor >/dev/null
[[ $(posted_count) == 1 ]]
assert_jq 'length == 1 and (.[0] | index("--since") == null)' <(comment_reads)
assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "origin-0 2026-11-10T12:00:00Z"' "$test_dir/task.json"
assert_mark_before_notice
echo 'PASS unlinked-check: ID だけの前の印は --since なしで読み、今のとおり知らせ済みを判定して、ID と時刻の印へ書き直す'
