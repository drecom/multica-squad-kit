#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-wait-report-unreadable-test.sh で実行する。
# squad-review-wait report が、最新の回の候補が読めないとき、決める記録を書かず、decide も流さず、結果の保存・名乗り・知らせでリーダーを起こすことを確認する。
# 候補が round（回の候補）なら結果を回に付けずに保存し、record（次の依頼・決める記録・名乗りの候補）だけなら今のとおり最新の回に書く。
# 場面は docs/review-next-step.md の「本文の読み方のテスト」の表 2 の report の行。理由の出し方は「候補と読めないときの扱い」の表。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

export MULTICA_AGENT_ID=$b

round_ts=$((now - 120))
both='result:a:r1:5 result:b:r2:6'
own_record='decide:a:posted-2:90'

# 候補は、回より後に作者がエージェントで書かれ、返事を待つ役: を含むコメント。読めない書き方で置く（round の候補）。
# 3 つ目の引数は、回の返事の組（既定は両方が返した組）。返していない役がいても、読めない候補が優先される。
# 結果は回に付けずに保存し、名乗りと知らせを書く。終了は 0。
reason_body() { # 本文の JSON 文字列 「<行> 行目: <理由>」 [返事の組]
	local json=$1 line=$2 replies=${3:-$both}
	reset_calls
	# shellcheck disable=SC2086
	build_comments $replies | with_json x orchestrator agent 8 "$json" >"$test_dir/comments.json"
	claim_visible_at_3 x
	run_report
	assert_jq -s --arg line "$line" 'length == 3
		and .[0].body == "/note\nqa result\n返事の回: 未定（読めない依頼 x）\n"
		and .[1].body == "/note\n読めない制御記録の知らせ: x squad-test\n"
		and (.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました（x " + $line + "）。\n"))
		and (.[2].body | contains("\n読めない制御記録: x " + $line + "\n"))
		and (.[2].body | contains("\n保存した結果: posted-1\n"))
		and (.[2].body | contains("mention://agent/") | not)
		and all(.[]; .args | index("--parent") as $i | .[$i+1] == "trigger")' "$test_dir/posted.jsonl"
}

run_report() {
	code=0
	# 特殊な SECONDS を普通の変数にして、偽の sleep だけで時計を進める。
	bash -c 'unset SECONDS; SECONDS=0; source "$@"' report-test \
		"$script" report test-issue trigger "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
	[[ $code == 0 ]] || { printf '終了コード 0 を期待したが %s: %s\n' "$code" "$(<"$test_dir/error")" >&2; exit 1; }
	[[ $(posted_decide_count) == 0 ]] || { echo '決める記録を書いてはいけない' >&2; exit 1; }
	[[ -z $(decide_calls) ]] || { echo 'decide を流してはいけない' >&2; exit 1; }
	expect_slept_within 50
}

reason_body "$(jq -nc '"> 返事を待つ役: [@qa](mention://agent/a)\n確認するコミット: abc"')" '1 行目: 引用'
reason_body "$(jq -nc '"返事を待つ役: [@qa](mention://agent/a)\n  字下げ"')" '2 行目: 行頭の空白'
reason_body "$(jq -nc '"返事を待つ役: [@qa](mention://agent/a)\n<div>"')" '2 行目: HTML'
reason_body "$(jq -nc '"返事を待つ役: [@qa](mention://agent/a)\n```\n囲みが閉じない"')" '2 行目: 閉じない囲み'
echo 'PASS report: 最新の回の候補が読めなければ、結果は書き、決める記録も decide も書かず、理由つきの決まらない知らせでスクワッドのリーダーを起こす'
# 同じ回の返事がそろっていなくても（返していない役がいても）、読めない候補があれば、結果と知らせの 2 件を書く。
# 返していない役の返事を待たない。読めない候補は、役の返事では解けない。
for replies in 'result:a:r1:5' 'result:b:r2:6'; do
	reason_body "$(jq -nc '"> 返事を待つ役: [@qa](mention://agent/a)\n確認するコミット: abc"')" '1 行目: 引用' "$replies"
	reason_body "$(jq -nc '"返事を待つ役: [@qa](mention://agent/a)\n  字下げ"')" '2 行目: 行頭の空白' "$replies"
	reason_body "$(jq -nc '"返事を待つ役: [@qa](mention://agent/a)\n<div>"')" '2 行目: HTML' "$replies"
	reason_body "$(jq -nc '"返事を待つ役: [@qa](mention://agent/a)\n```\n囲みが閉じない"')" '2 行目: 閉じない囲み' "$replies"
done
echo 'PASS report: 返していない役がいる回でも、読めない候補を優先し、結果と理由つきの知らせを 1 回ずつ書く'

# 6-2: 最新の回の record の候補（前の回: round を含む次の依頼）だけが読めないとき、結果は今のとおり最新の回に書き、名乗りと知らせを書く。
# 結果は回に付け、知らせの「返した役」は report を流した役だけにする。
record_only() { # 返事の組
	reset_calls
	# shellcheck disable=SC2086
	build_comments $1 | with_json x orchestrator agent 8 "$(jq -nc '"修正の依頼: 直してください\n前の回: round\n  字下げ"')" >"$test_dir/comments.json"
	claim_visible_at_3 x
	run_report
	assert_jq -s 'length == 3
		and .[0].body == "/note\nqa result\n返事の回: round\n"
		and .[1].body == "/note\n読めない制御記録の知らせ: x squad-test\n"
		and (.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました（x 3 行目: 行頭の空白）。\n"))
		and (.[2].body | endswith("結果は今の回に書きました。読めない制御記録があるので、次の依頼は決めていません。\n返した役: demo-qa-test\n"))
		and (.[2].body | contains("\n読めない制御記録: x 3 行目: 行頭の空白\n") and contains("\n保存した結果: posted-1\n"))
		and (.[2].body | contains("demo-code-reviewer-test") | not)' "$test_dir/posted.jsonl"
}
record_only "$both"
record_only 'result:a:r1:5'
echo 'PASS report: record の候補だけが読めないときは、結果を最新の回に書き、知らせの形で終了 0 になる'

# 6-1: 最新の回に次の依頼・次へ回す記録・決める記録・知らせがあっても、新しい読めない候補は知らせる。知らせがなければ失敗する。
# 新しい依頼が読めないと、最新の認める回は前の回のままで、その回にはもう記録がある。
for existing in decide:b:d1:7 next:orch:n1:7 claim:orch:c1:7 ready:orch:k1:7; do
	reason_body "$(jq -nc '"> 返事を待つ役: [@qa](mention://agent/a)\n確認するコミット: abc"')" '1 行目: 引用' "$both $existing"
	reason_body "$(jq -nc '"返事を待つ役: [@qa](mention://agent/a)\n  字下げ"')" '2 行目: 行頭の空白' "result:a:r1:5 $existing"
	# record の候補。結果は最新の回に書く。
	reset_calls
	# shellcheck disable=SC2086
	build_comments $both $existing | with_json x orchestrator agent 8 "$(jq -nc '"修正の依頼: 直してください\n前の回: round\n  字下げ"')" >"$test_dir/comments.json"
	claim_visible_at_3 x
	run_report
	assert_jq -s 'length == 3
		and .[0].body == "/note\nqa result\n返事の回: round\n"
		and (.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました（x 3 行目: 行頭の空白）。\n"))' "$test_dir/posted.jsonl"
done
echo 'PASS report: 最新の回に記録や知らせがあっても、新しい読めない候補には結果の保存と知らせを書く'


# 5-2: 決める記録を書いたあとの読み直しで読めない候補が現れたら、decide を流さず、決める記録は消さず、知らせを書く。
# 取得の順: 1 回目が結果の投稿前、2 回目が結果の投稿後、3 回目が決める記録の投稿後（ここで読めない候補が現れる）。
reset_calls
build_comments $both >"$test_dir/comments.1.json"
cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
for n in 3 4 5; do
	build_comments $both "$own_record" | with_json x orchestrator agent 95 "$(jq -nc '"修正の依頼: 直してください\n前の回: round\n  字下げ"')" >"$test_dir/comments.$n.json"
done
with_claim posted-3 "$b" 96 x squad-test posted-1 <"$test_dir/comments.5.json" >"$test_dir/comments.json"
code=0
bash "$script" report test-issue trigger "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
[[ $code == 0 ]] || { printf '終了コード 0 を期待したが %s: %s\n' "$code" "$(<"$test_dir/error")" >&2; exit 1; }
[[ -z $(decide_calls) && $(posted_decide_count) == 1 ]] || { echo 'decide を流さず、決める記録は 1 つのまま残す' >&2; exit 1; }
[[ $(slept) == 20 ]] || { printf '名乗りの確認の待ちは 20 秒を 1 回: %s\n' "$(slept)" >&2; exit 1; }
expect_slept_within 50
assert_jq -s 'length == 4
	and .[0].body == "/note\nqa result\n返事の回: round\n"
	and .[1].body == "/note\n返事の待ち: 次の依頼を決めます\n"
	and .[2].body == "/note\n読めない制御記録の知らせ: x squad-test\n"
	and (.[3].body | startswith("[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました（x 3 行目: 行頭の空白）。\n"))
	and (.[3].body | contains("\n保存した結果: posted-1\n"))' "$test_dir/posted.jsonl"
echo 'PASS report: 決める記録を書いたあとに読めない候補が現れたら、decide を流さず、決める記録を残して知らせを書く'

# 8-1, 8-2: 名乗りと知らせの信頼。ほぼ同時・順に返しても知らせは 1 つ。選ばれた役が書かなければ引き継ぐ。
# 結果を書いていない作者の名乗りと知らせは数えない。60 秒より前の名乗りは飛ばす。
# 名乗りは 20 秒待って取得 3 回目で読む。別の役の知らせは、次の 20 秒と、期限までの残りで待つたびに読む。
cand_json=$(jq -nc '"返事を待つ役: [@qa](mention://agent/a)\n  字下げ"')
notice_text() { # 保存した結果の ID
	printf '[@demo-squad](mention://squad/squad-test) 読めない制御記録で止まりました（x 2 行目: 行頭の空白）。\n読めない制御記録: x 2 行目: 行頭の空白\n保存した結果: %s\n' "$1"
}
phase2_base() {
	reset_calls
	build_comments $both | with_json x orchestrator agent 8 "$cand_json" >"$test_dir/comments.json"
}
# 自分（b）の名乗りは 12 秒。ほかの名乗りの一覧は、標準入力から足したものを comments.3.json にする。
phase2_claims() { # 足す関数
	"$@" < <(with_claim posted-2 "$b" 12 x squad-test posted-1 <"$test_dir/comments.json") >"$test_dir/comments.3.json"
}
a_claim() { with_claim a-claim "$a" "$1" x squad-test a-res; }
posted_notice_count() {
	jq -s '[.[] | select(.body | startswith("[@demo-squad]"))] | length' "$test_dir/posted.jsonl"
}
expect_one_notice() { # 投稿数 sleep の並び
	assert_jq -s --argjson n "$1" 'length == $n and .[0].body == "/note\nqa result\n返事の回: 未定（読めない依頼 x）\n"
		and .[1].body == "/note\n読めない制御記録の知らせ: x squad-test\n"' "$test_dir/posted.jsonl"
	[[ $(slept) == "$2" ]] || { printf '待ちは %s を期待したが %s\n' "$2" "$(slept)" >&2; exit 1; }
}

# 最初の読み直しで候補の本文が直り、同じ ID が回と読める。
phase2_base
jq 'map(if .id == "x" then .content |= sub("\n  字下げ$"; "") else . end)' <"$test_dir/comments.json" \
	| with_claim posted-2 "$b" 12 x squad-test posted-1 >"$test_dir/comments.3.json"
run_report
expect_one_notice 2 20
[[ ! -s "$test_dir/error" ]]

# 自分の名乗りが読めないままでも、2 回目の読み直しで別の役の知らせが読めれば終える。
phase2_base
a_claim 11 <"$test_dir/comments.json" \
	| with_raw a-notice "$a" agent 13 "$(notice_text a-res)" run-a-res >"$test_dir/comments.4.json"
run_report
expect_one_notice 2 20,20
[[ ! -s "$test_dir/error" ]]

# 選ばれた役を待つ間に新しい回ができると、古い候補は読めないままでも候補一覧から外れる。
phase2_base
phase2_claims a_claim 11
with_raw new-round orchestrator agent 14 "返事を待つ役: [@qa](mention://agent/$b)" \
	<"$test_dir/comments.3.json" >"$test_dir/comments.4.json"
run_report
expect_one_notice 2 20,20
[[ ! -s "$test_dir/error" ]]
echo 'PASS report: 読み直しで候補が解消したり知らせ済みになったりしたら、知らせや引き継ぎをせずに終える'

# 先に名乗った a が知らせを書いて、待ったあとの読み直しで見えれば、b は書かない。
phase2_base
phase2_claims a_claim 11
with_raw a-notice "$a" agent 13 "$(notice_text a-res)" run-a-res <"$test_dir/comments.3.json" >"$test_dir/comments.4.json"
run_report
expect_one_notice 2 20,20
[[ $(posted_notice_count) == 0 ]] || { echo '先に名乗った役が書いたら、書いてはいけない' >&2; exit 1; }
# 先に名乗った a の知らせが 2 回目の読み直しで初めて見えても、b は書かない。
phase2_base
phase2_claims a_claim 11
cp "$test_dir/comments.3.json" "$test_dir/comments.4.json"
with_raw a-notice "$a" agent 13 "$(notice_text a-res)" run-a-res <"$test_dir/comments.4.json" >"$test_dir/comments.5.json"
run_report
expect_one_notice 2 20,20,10
[[ $(list_count) == 5 && $(posted_notice_count) == 0 ]] || { echo '2 回目の読み直しで先に名乗った役の知らせを確認したら、引き継がない' >&2; exit 1; }
echo 'PASS report: 選ばれた役の知らせが 2 回目の読み直しで見えれば、引き継がずに終わる'

# a の知らせが読めないままなら、b が引き継いで書く。
phase2_base
phase2_claims a_claim 11
run_report
expect_one_notice 3 20,20,10
[[ $(posted_notice_count) == 1 ]] || { echo '引き継いで知らせを 1 つ書く' >&2; exit 1; }
assert_jq -s '.[2].body | contains("\n保存した結果: posted-1\n") and contains("読めない制御記録: x 2 行目: 行頭の空白\n")' "$test_dir/posted.jsonl"
# a の名乗りが b より遅ければ、b が選ばれて、待たずに書く。
phase2_base
phase2_claims a_claim 13
run_report
expect_one_notice 3 20
[[ $(posted_notice_count) == 1 ]] || { echo 'b が知らせを 1 つ書く' >&2; exit 1; }
# 自分の名乗りより 60 秒より前の名乗りは飛ばして、自分が選ばれる。60 秒以内なら、a が選ばれて待つ。
for case in 'a_claim 15 3 20' 'a_claim 25 3 20,20,10'; do
	read -r fn at count waits <<<"$case"
	phase2_base
	with_claim posted-2 "$b" 80 x squad-test posted-1 <"$test_dir/comments.json" | "$fn" "$at" >"$test_dir/comments.3.json"
	run_report
	expect_one_notice "$count" "$waits"
done
# 結果を書いていない作者の名乗りは数えない。b が選ばれて、待たずに書く。
phase2_base
phase2_claims with_claim_only a-claim "$a" 11 x squad-test
run_report
expect_one_notice 3 20
# 結果を書いていない作者の知らせ（保存した結果が候補より前）は、知らせ済みに数えない。
phase2_base
# 候補より前のコメントを結果として指しても、知らせ済みにはならない。
phase2_claims with_raw a-notice "$a" agent 12 "$(notice_text r1)" run-r1
run_report
expect_one_notice 3 20
echo 'PASS report: 名乗りと知らせは結果を書いた作者のものだけを数え、60 秒より前の名乗りは飛ばし、選ばれた役が書かなければ引き継ぐ'

# 8-2: 依頼を同じ ID のまま直したあと、以前の結果・名乗り・知らせを残した回への返事。
reset_calls
round_comments
with_raw saved "$b" agent 9 $'/note\n以前の結果\n返事の回: 未定（読めない依頼 round）' <"$test_dir/comments.json" \
	| with_claim_only nomination "$b" 10 round squad-test \
	| with_raw notice "$b" agent 11 $'[@demo-squad](mention://squad/squad-test) 返事がそろいました。\n読めない制御記録: round 3 行目: 行頭の空白\n保存した結果: saved' \
	>"$test_dir/edited-round.json"
cp "$test_dir/edited-round.json" "$test_dir/comments.json"
with_result posted-1 "$a" 12 <"$test_dir/comments.json" >"$test_dir/comments.2.json"
run_report
assert_jq -s 'length == 1 and (.[0].body | endswith("返事の回: round\n"))' "$test_dir/posted.jsonl"
[[ $(slept) == 20 && $(list_count) == 3 ]] || { echo '直した依頼のもう一方の返事を待つ' >&2; exit 1; }

# 新しい結果が両方そろったら、読めない知らせは通知済みの印にせず、決める実行へ進む。
reset_calls
with_result fresh-a "$a" 12 <"$test_dir/edited-round.json" >"$test_dir/comments.json"
with_result posted-1 "$b" 13 <"$test_dir/comments.json" >"$test_dir/comments.2.json"
with_raw posted-2 "$b" agent 14 $'/note\n返事の待ち: 次の依頼を決めます' <"$test_dir/comments.2.json" >"$test_dir/comments.3.json"
bash "$script" report test-issue trigger "$test_dir/result.md"
[[ $(posted_decide_count) == 1 && $(decide_calls) == 'decide test-issue round' ]]
echo 'PASS report: 直した回の新しい結果だけを待ち、そろったら古い知らせがあっても decide を流す'
