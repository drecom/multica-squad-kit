#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-wait-report-notice-fixture.sh"
printf '/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n' >"$test_dir/result.md"

reset_calls
build_comments result:a:r1:5 result:b:r2:6 | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record round
with_raw posted-4 "$b" agent 90 $'/note\n返事の待ち: 次の依頼を決めます\n' run-posted-4 <"$test_dir/comments.3.json" >"$test_dir/comments.5.json"
run_report round
expect_exit 0
assert_jq -s 'length == 4
	and .[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: round\n"
	and .[1].body == "/note\n数えない行の知らせ: bad-record squad-test\n"
	and (.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 数えない行があります（bad-record、1 行）。\n"))
	and .[3].body == "/note\n返事の待ち: 次の依頼を決めます\n"' "$test_dir/posted.jsonl"
[[ $(decide_calls) == 'decide test-issue round' ]] || { printf 'decide を 1 回実行する: %s\n' "$(decide_calls)" >&2; exit 1; }
echo 'PASS report: 最後のロールが返した回に候補があれば、結果を回に付け、知らせを書いてから、決める記録を書いて decide を実行する'

reset_calls
build_comments result:a:r1:5 | with_raw bad-record orchestrator agent 10 "$bad_body" >"$test_dir/comments.json"
nominated_at_3 bad-record round
run_report round
expect_exit 0
expect_notice_posts round bad-record "${bad_line}:${reason}"
expect_no_decide
echo 'PASS report: 返していないロールがいる回では、結果と知らせを書き、決める記録も decide も書かない'

reset_calls
build_comments result:a:r1:5 | with_raw other-round orchestrator agent 10 "返事を待つロール: [@qa](mention://agent/agent-a)" >"$test_dir/comments.json"
run_report other-round
expect_exit 1
[[ ! -s $test_dir/posted.jsonl && $(<"$test_dir/error") == *'返事を待つロールの登録がありません'* ]] || { printf '書かずに案内を出す: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
echo 'PASS report: P の回にこのロールの名前がなければ、書かずに終了 1 になり、案内を出す'

expect_refused() {
	reset_calls
	build_comments result:a:r1:5 >"$test_dir/comments.json"
	printf "$1" >"$test_dir/result.md"
	run_report round
	expect_exit 1
	[[ ! -s $test_dir/posted.jsonl ]] || { echo '読めない結果は投稿しない' >&2; exit 1; }
	grep -qx "欠けた行: $2" "$test_dir/error" || { printf '欠けた行は %s: %s\n' "$2" "$(<"$test_dir/error")" >&2; exit 1; }
	expect_no_decide
}

expect_refused '## 結果\n\n| 条件 | 結果 |\n| --- | --- |\n| 1 | ok |\n' '確認したコミット、マークの行、設計への指摘（あり か なし）'
echo 'PASS report: 見出しと表だけの結果は、投稿せず、欠けた行を出して終了 1'

expect_refused '確認したコミット: abc\n設計への指摘: なし\n' 'マークの行'
echo 'PASS report: マークの行だけが欠けた結果は投稿しない'

expect_refused '確認したコミット: abc\n✅ demo-qa-test: ok\n' '設計への指摘（あり か なし）'
echo 'PASS report: 設計への指摘の行だけが欠けた結果は投稿しない'

reset_calls
build_comments result:a:r1:5 >"$test_dir/comments.json"
printf '確認したコミット: abc\n⚠️ demo-qa-test: 未実行\n設計への指摘: なし\n未実行: 検証スキルが未記入\n' >"$test_dir/result.md"
run_report round
expect_exit 0
assert_jq -s 'length == 1 and .[0].body == "/note\n確認したコミット: abc\n⚠️ demo-qa-test: 未実行\n設計への指摘: なし\n未実行: 検証スキルが未記入\n\n返事の回: round\n"' "$test_dir/posted.jsonl"
echo 'PASS report: 正しい未実行の返事は投稿する'
