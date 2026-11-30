#!/usr/bin/env bash
# 返事を待つ途中で読めない候補に気づいたときの期限を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

export MULTICA_AGENT_ID=$b
both='result:a:r1:5 result:b:r2:6'

# 5-1: どの道でも、偽の sleep の合計は 50 秒以下。期限（60 秒）から取り置き（10 秒）を引いた時刻までしか待たない。
# 上のどの場面の run_report でも、合計を確認している。ここでは、返事の待ちを 2 回使ったあとに読めない候補が見える道を使う。
# 取得の順: 1 回目が結果の投稿前、2 回目が結果の投稿後、3 回目が決める記録の投稿後、4 回目が 2 回目の settle。
# 決める記録が 3 回目と 4 回目の読み直しで見えず、5 回目で読めない候補が現れる。20 秒待つのが 2 回で、40 秒になる。
# 返事の待ちが 20,20 のあと、名乗りの待ちは残りの秒数（最大 10）で切る。実際の経過秒も SECONDS に入るので、3 つ目の秒数は実行の速さで変わる。
# 残りがなければ 3 つ目は待たない。どちらでも、合計は 40 秒以上 50 秒以下で、1 回の待ちは 20 秒を超えない。
expect_waits_cut_at_deadline() {
	local total
	total=$(slept_total)
	[[ $(slept) == 20,20 || $(slept) == 20,20,[0-9] || $(slept) == 20,20,10 ]] && ((total >= 40 && total <= 50)) || {
		printf '待ちは 20,20 のあと、残りの 10 秒以内だけ: %s\n' "$(slept)" >&2
		exit 1
	}
}
unreadable_after_waits() { # 名乗りが見える取得の番号（なければ空）
	reset_calls
	local n
	for n in 1 2 3 4; do build_comments $both >"$test_dir/comments.$n.json"; done
	for n in 5 6 7; do
		build_comments $both | with_json x orchestrator agent 8 "$(jq -nc '"修正の依頼: 直してください\n前の回: round\n  字下げ"')" >"$test_dir/comments.$n.json"
	done
	cp "$test_dir/comments.7.json" "$test_dir/comments.json"
	if [[ -n $1 ]]; then
		with_claim posted-3 "$b" 12 x squad-test posted-1 <"$test_dir/comments.7.json" >"$test_dir/comments.$1.json"
		cp "$test_dir/comments.$1.json" "$test_dir/comments.json"
	fi
	code=0
	bash "$script" report test-issue trigger "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
	[[ -z $(decide_calls) ]] || { echo 'decide を流してはいけない' >&2; exit 1; }
	expect_slept_within 50
}
unreadable_after_waits 8
[[ $code == 0 ]] || { printf '終了コード 0 を期待したが %s: %s\n' "$code" "$(<"$test_dir/error")" >&2; exit 1; }
expect_waits_cut_at_deadline
assert_jq -s 'length == 4
	and .[0].body == "/note\nqa result\n返事の回: round\n"
	and .[1].body == "/note\n返事の待ち: 次の依頼を決めます\n"
	and .[2].body == "/note\n読めない制御記録の知らせ: x squad-test\n"
	and (.[3].body | startswith("[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました（x 3 行目: 行頭の空白）。\n"))' "$test_dir/posted.jsonl"
# 名乗りが 1 回目の読み直しで見えなければ、残りがないので、もう待たない。知らせは書かず、終了 1 になる。
unreadable_after_waits ''
[[ $code == 1 ]] || { printf '終了コード 1 を期待したが %s: %s\n' "$code" "$(<"$test_dir/error")" >&2; exit 1; }
expect_waits_cut_at_deadline
[[ $(<"$test_dir/error") == *'名乗りが読み直しで見えません'* && $(<"$test_dir/error") == *'squad-handoff'* ]] || { printf '名乗りが見えないときの案内: %s\n' "$(<"$test_dir/error")" >&2; exit 1; }
assert_jq -s 'length == 3 and (.[2].body | startswith("/note\n読めない制御記録の知らせ:"))' "$test_dir/posted.jsonl"
echo 'PASS report: 返事の待ちのあとに読めない候補が見えても、待ちは開始から 50 秒までで、知らせを書くか終了 1 になる'
