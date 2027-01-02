#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

source "$root/common/monitor/squad-cli-lib"
source "$root/common/monitor/squad-repeat-lib"
export SQUAD_CLI_VIEWPOINTS='{}'

roles='{"claude-code-reviewer":"cr","qa":"qa","claude-implementer":"im"}'
history='[]'
seq=0
important=false

reset_history() {
	history='[]'
	seq=0
}

add() {
	local at
	seq=$((seq + 1))
	at=$(printf '2026-11-10T12:%02d:%02dZ' $((seq / 60)) $((seq % 60)))
	history=$(jq -c --arg id "$1" --arg author "$2" --arg content "$3" --arg at "$at" \
		'. + [{id: $id, author_id: $author, author_type: "agent", content: $content, created_at: $at, source_task_id: "s"}]' <<<"$history")
}

add_round() {
	local id=$1 head=$2 lines=$'確認するコミット: abc1234\n観点: コード\n返事を待つロール: [@cr](mention://agent/cr) [@qa](mention://agent/qa)'
	[[ -z $head ]] || lines+=$'\n'"$head"
	add "$id" L "$lines"
}

add_result() {
	local id=$1 round=$2 items='' places='' number=0 place lines
	shift 2
	for place in "$@"; do
		number=$((number + 1))
		items+=$'\n'"- $number. 修正対象: 場所。影響: 失敗する"
		places+=$'\n'"指摘の箇所: $number $place"
	done
	lines="返事の回: $round"$'\n確認したコミット: abc1234\n❌ code: 指摘がある\n設計への指摘: なし\n'"指摘の一覧: $number 件$items"$'\n'"$places"
	add "$id" cr "$lines"
}

add_fix() {
	local id=$1 round=$2 extra=${3:-} lines
	lines="修正の依頼: 1 回目"$'\n'"前の回: $round"$'\n直す指摘: claude-code-reviewer（結果は PR のコメントにある）'
	[[ -z $extra ]] || lines+=$'\n'"$extra"
	add "$id" L "$lines"
}

count() {
	local judge
	judge=$(squad_cli_control analyze "$history" '["L"]' null)
	jq -n --argjson comments "$history" --argjson judge "$judge" --argjson roles "$roles" \
		--argjson important "$important" --argjson current "$1" \
		'{comments: $comments, judge: $judge, leaders: ["L"], roles: $roles, important: $important, current: $current}' |
		squad_repeat_count
}

expect() {
	local name=$1 current=$2 filter=$3 want=$4 out got
	out=$(count "$current")
	got=$(jq -c "$filter" <<<"$out")
	[[ $got == "$want" ]] || { printf '%s: %s を期待したが %s\n全体: %s\n' "$name" "$want" "$got" "$out" >&2; exit 1; }
}

hits='[.hits[] | [.kind, .target, .count, .destination]]'
findings() { printf '{"findings": true, "round": "%s"}' "$1"; }
failures() { printf '{"failures": [{"kind": "%s", "name": "%s"}]}' "$1" "$2"; }

add_round r1 ''
add_result s1 r1 'a:f 新しい'
expect '同じ箇所 1' "$(findings r1)" "$hits" '[["同じ箇所","a:f",1,"修正"]]'
expect '同じ箇所 1 の行' "$(findings r1)" '.lines' '["同じ箇所: a:f 1 回目"]'
add_fix f1 r1
add_round r2 '前の回: r1'
add_result s2 r2 'a:f 新しい'
expect '同じ箇所 2' "$(findings r2)" "$hits" '[["同じ箇所","a:f",2,"種類単位の修正"]]'
expect '同じ箇所 2 の行' "$(findings r2)" '.lines' '["同じ箇所: a:f 2 回目","頼む範囲: 種類単位（a:f）"]'
add_fix f2 r2
add_round r3 '前の回: r2'
add_result s3 r3 'a:f 入力違い s2#1'
expect '同じ箇所 3' "$(findings r3)" "$hits" '[["同じ箇所","a:f",3,"診断"]]'
add_fix f3 r3
add_round r4 '前の回: r3'
add_result s4 r4 'a:f 新しい'
expect '同じ箇所 4' "$(findings r4)" "$hits" '[["同じ箇所","a:f",4,"見直し"]]'
echo 'PASS repeat: 同じ箇所は 1 回目が修正、2 回目が種類単位の修正、3 回目が診断、4 回目が見直し'

first=$(count "$(findings r4)")
second=$(count "$(findings r4)")
history=$(jq -c 'reverse' <<<"$history")
third=$(count "$(findings r4)")
[[ $first == "$second" && $first == "$third" ]] || { printf '同じ履歴で結果が違う:\n%s\n%s\n%s\n' "$first" "$second" "$third" >&2; exit 1; }
echo 'PASS repeat: 同じ履歴は、何度渡しても、並びを入れ替えても同じ数えと行き先になる'

reset_history
add_round r1 ''
add_result s1 r1 'a:f 新しい'
add_fix f1 r1
add_round r2 '前の回: r1'
add_result s2 r2 'a:f 同じ s1#1'
expect '同じ誤り 1' "$(findings r2)" "$hits" '[["同じ誤り","a:f",1,"診断"]]'
expect '同じ誤り 1 の行' "$(findings r2)" '.lines' '["同じ誤り: a:f 1 回目"]'
add_fix f2 r2
add_round r3 '前の回: r2'
add_result s3 r3 'a:f 同じ s2#1'
expect '同じ誤り 2' "$(findings r3)" "$hits" '[["同じ誤り","a:f",2,"見直し"]]'
expect '同じ誤りは同じ箇所に数えない' "$(findings r3)" '.places' '{"a:f":1}'
add_fix f3 r3
add_round r4 '前の回: r3'
add_result s4 r4 'a:f 同じ s3#1'
expect '同じ誤り 3' "$(findings r4)" "$hits" '[["同じ誤り","a:f",3,"見直し"]]'
echo 'PASS repeat: 同じ誤りは 1 回目が診断、2 回目以上が見直し'

confirm() {
	local round=$1 judge
	judge=$(squad_cli_control analyze "$history" '["L"]' null)
	jq -n --argjson comments "$history" --argjson judge "$judge" --argjson roles "$roles" --arg round "$round" \
		'{comments: $comments, judge: $judge, leaders: ["L"], roles: $roles, confirm: {round: $round}}' |
		squad_repeat_count | jq -c '.resets'
}

add_pass() {
	add "$1" "$2" "返事の回: $3"$'\n確認したコミット: abc1234\n✅ '"$2"$': 通った\n設計への指摘: なし'
}

expect_confirm() {
	local name=$1 round=$2 want=$3 got
	got=$(confirm "$round")
	[[ $got == "$want" ]] || { printf '%s: %s を期待したが %s\n' "$name" "$want" "$got" >&2; exit 1; }
}

repeated_finding() {
	reset_history
	add_round r1 ''
	add_result s1 r1 'a:f 新しい'
	add_fix f1 r1
	add_round r2 '前の回: r1'
	add_result s2 r2 'a:f 同じ s1#1'
	add_fix f2 r2
	add_round r3 '前の回: r2'
}

gone='["数え直し: 同じ誤り a:f。理由: 直った（次のレビューに同じ指摘がない）"]'
repeated_finding
add_pass s3 cr r3
expect_confirm '指摘が消えた' r3 "$gone"
expect_confirm '修正の依頼より前の回' r2 '[]'
repeated_finding
add_result s3 r3 'a:f 同じ s2#1'
expect_confirm '指摘が残る' r3 '[]'
repeated_finding
add_pass s3 qa r3
expect_confirm '同じ観点の返事がない' r3 '[]'
repeated_finding
add_result s3 r3 'b:g 新しい'
expect_confirm '別の指摘だけ' r3 "$gone"
add n1 L '数え直し: 同じ誤り a:f。理由: 直った（次のレビューに同じ指摘がない）'
expect_confirm '数え直した対象' r3 '[]'
echo 'PASS repeat: 修正のあとの同じ観点のレビューに同じ指摘がない対象だけを直ったにする'

reset_history
expect 'コンフリクトの最初' "$(failures conflict '')" "$hits" '[["同じ誤り","コンフリクト",0,"修正"]]'
expect 'コンフリクトの最初の行' "$(failures conflict '')" '.lines' '["直す失敗: コンフリクト"]'
add c1 L $'修正の依頼: 1 回目\n直す失敗: コンフリクト'
expect 'コンフリクト 1' "$(failures conflict '')" "$hits" '[["同じ誤り","コンフリクト",1,"修正の頼み直し"]]'
add c2 L $'修正の依頼: 2 回目\n同じ誤り: コンフリクト 1 回目'
expect 'コンフリクト 2' "$(failures conflict '')" "$hits" '[["同じ誤り","コンフリクト",2,"診断"]]'
add c3 L $'同じ誤り: コンフリクト 2 回目'
expect 'コンフリクト 3' "$(failures conflict '')" "$hits" '[["同じ誤り","コンフリクト",3,"見直し"]]'
echo 'PASS repeat: コンフリクトは 1 回目が修正の頼み直し、2 回目が診断、3 回目以上が見直し'

reset_history
add c1 L $'修正の依頼: 1 回目\n直す失敗: CI の build'
expect 'CI 1' "$(failures ci build)" "$hits" '[["同じ誤り","CI の build",1,"診断"]]'
expect 'テストは別の対象' "$(failures test a-test)" "$hits" '[["同じ誤り","テスト a-test",0,"修正"]]'
add d1 L $'見直しの種類: 診断\n診断の依頼: 1 回目。失敗: 同じ誤り CI の build'
expect '検証待ちの再発' "$(failures ci build)" "$hits" '[["同じ誤り","CI の build",1,"見直し"]]'
expect '診断の回数' '{}' '.diagnosis_times' '1'
add n1 L '数え直し: 同じ誤り CI の build。理由: 直った（同じジョブが通った）'
expect '直った' "$(failures ci build)" "$hits" '[["同じ誤り","CI の build",0,"修正"]]'
echo 'PASS repeat: CI とテストは対象ごとに数え、診断の検証待ちの再発は見直し、直った対象は 0 に戻る'

reset_history
add c1 L $'同じ誤り: CI の build 1 回目\n同じ誤り: テスト t 1 回目'
add d1 L $'診断の依頼: 2 回目。失敗: 同じ誤り CI の build'
add n1 L '数え直し: 同じ誤りのすべて。理由: 設計のやり直し'
expect '設計のやり直し' '{}' '[.errors, .pending, .diagnosis_times]' '[{},[["同じ誤り","CI の build"]],2]'
add n2 L $'数え直し: 同じ誤りのすべて。理由: 人間の再開\n診断の数え直し: 人間の再開'
expect '人間の再開' '{}' '[.errors, .pending, .diagnosis_times]' '[{},[],0]'
add c2 L $'数え直し: 同じ誤りのすべて。理由: 設計のやり直し\n同じ誤り: テスト t 1 回目'
expect '同じコメントの数え直し' '{}' '.errors' '{"テスト t":1}'
echo 'PASS repeat: 設計のやり直しは検証待ちを残し、人間の再開は検証待ちと診断の回数も戻す'

reset_history
expect '記録の欠け 1' "$(failures record 2)" "$hits" '[["組み直しの記録の欠け","組み直しの記録 フェーズ 2",1,"記録の欠けの頼み直し"]]'
expect '記録の欠け 1 の行' "$(failures record 2)" '.lines' '["記録の欠け: フェーズ 2"]'
add note L '記録の欠け: フェーズ 2 作業の記録'
expect '依頼にない欠けは数えない' "$(failures record 2)" '[.hits[].count]' '[1]'
add g1 L $'[@im](mention://agent/im) 組み直してください。\n組み直し: フェーズ 2\n記録の欠け: フェーズ 2 作業の記録\n記録の欠け: フェーズ 2 戻りの記録'
expect '記録の欠け 2' "$(failures record 2)" "$hits" '[["組み直しの記録の欠け","組み直しの記録 フェーズ 2",2,"診断"]]'
expect '記録の欠けは同じ誤りに数えない' '{}' '.errors' '{}'
expect '記録の欠けはフェーズごと' "$(failures record 3)" '[.hits[].count]' '[1]'
add a1 L '設計の確認: 通った claude-principal abcdef123456'
expect '設計の確認のあとは数え直す' "$(failures record 2)" '[.hits[].count]' '[1]'
add d1 L $'診断の依頼: 1 回目。失敗: 同じ誤り 組み直しの記録 フェーズ 2'
expect '記録の欠けの検証待ち' "$(failures record 2)" '[.hits[].destination]' '["見直し"]'
echo 'PASS repeat: 組み直しの記録の欠けは、1 回目が頼み直し、2 回目が診断'

reset_history
add_round r1 ''
expect 'コミットの不一致 1' '{"round": "r1", "failures": [{"kind": "commit", "name": "qa"}]}' "$hits" '[["確認したコミットの不一致","qa",1,"頼み直し"]]'
add_round r2 $'コミットが合わず頼み直すロール: qa\n前の回: r1'
expect 'コミットの不一致 2' '{"round": "r2", "failures": [{"kind": "commit", "name": "qa"}]}' "$hits" '[["確認したコミットの不一致","qa",2,"診断"]]'
expect 'コミットの不一致はロールごと' '{"round": "r2", "failures": [{"kind": "commit", "name": "claude-code-reviewer"}]}' '[.hits[].count]' '[1]'
add d1 L $'診断の依頼: 1 回目。失敗: 同じ誤り 実行 確認したコミットの不一致（qa）'
expect 'コミットの不一致の診断のあと' '{"round": "r2", "failures": [{"kind": "commit", "name": "qa"}]}' '[.hits[].destination]' '["見直し"]'
echo 'PASS repeat: 確認したコミットの不一致は、続けて合わなかった回で、頼み直し、診断、見直しになる'

fix_of() {
	local requests=$1 number
	reset_history
	for ((number = 1; number <= requests; number++)); do
		add "f$number" L "修正の依頼: $number 回目"
	done
	count '{}' | jq -c '[.fix.number, .fix.destination]'
}
check_fix() {
	local got
	important=$3
	got=$(fix_of "$1")
	[[ $got == "$2" ]] || { printf '修正の依頼 %s 件（重要 %s）: %s を期待したが %s\n' "$1" "$3" "$2" "$got" >&2; exit 1; }
}
check_fix 2 '[3,null]' false
check_fix 3 '[4,"リーダー"]' false
check_fix 3 '[4,"リーダー"]' true
check_fix 6 '[7,"見直し"]' false
check_fix 6 '[7,"診断"]' true
check_fix 7 '[8,null]' false
check_fix 9 '[10,"診断"]' false
check_fix 10 '[11,null]' false
check_fix 12 '[13,"診断"]' false
important=false
echo 'PASS repeat: 修正の依頼は、次が 4 回目でリーダー、7 回目で見直し（重要は診断）、10 回目と以後 3 回ごとに診断'

auto_history() {
	reset_history
	add_round r1 ''
	add_result s1 r1 'a:f 新しい'
	add q1 qa $'返事の回: r1\n確認したコミット: abc1234\n✅ qa: 通った\n設計への指摘: なし'
	add q2 qa '返事の待ち: 次の依頼を決めます'
	add x1 "$1" $'修正の依頼: 1 回目\n前の回: r1\n直す指摘: claude-code-reviewer（結果は PR のコメントにある）'
}
auto_history qa
expect 'QA の自動の依頼' '{}' '[.fix_requests, .places, .rejected]' '[1,{"a:f":1},[]]'
add x2 qa $'見直しの種類: 診断\n前の回: r1\n診断の依頼: 1 回目。失敗: 同じ箇所 a:f'
expect 'QA の自動の診断' '{}' '[.diagnosis_times, .pending]' '[1,[["同じ箇所","a:f"]]]'
auto_history cr
expect '投稿者が合わない依頼' '{}' '[.fix_requests, .places, [.rejected[] | [.id, .line]]]' '[0,{},[["x1","修正の依頼: 1 回目"]]]'
echo 'PASS repeat: 決める実行のロールが出した自動の依頼は数え、投稿者が合わない依頼は数えない'

reset_history
add_round r1 ''
add_result s1 r1 'a:f 新しい' 'b:g 新しい'
add h1 L $'修正の依頼: 1 回目\n直す指摘: 1 件（指示: m1）\n- claude-code-reviewer 2. 修正対象: 場所。影響: 失敗する（結果: [s1](#comment-s1)）'
expect '人が番号を選んだ依頼' '{}' '.places' '{"b:g":1}'

reset_history
add_round r1 ''
add_fix f1 r1
add_result s1 r1 'a:f 新しい'
expect '依頼のあとの結果' '{}' '.places' '{}'

reset_history
add_round r1 ''
add_result s1 r1 'a:f 新しい' 'b:g 新しい'
add_fix f1 r1 $'同じ箇所: a:f 1 回目\n同じ箇所: b:g 1 回目\n同じ箇所: 別の名前 1 回目'
expect '箇所の行があれば二重に数えない' '{}' '.places' '{"a:f":1,"b:g":1}'

reset_history
add f1 L $'修正の依頼: 1 回目\n同じ箇所: a:f 2 回目\n同じ誤り: b:g 1 回目'
expect '前の行をそのまま数える' '{}' '[.places, .errors]' '[{"a:f":2},{"b:g":1}]'

reset_history
add_round r1 ''
add s1 cr $'返事の回: r1\n確認したコミット: abc1234\n❌ code: 指摘がある\n設計への指摘: なし\n指摘の一覧: 1 件\n- 1. 修正対象: 場所。影響: 失敗する'
add_fix f1 r1
expect '数えなかった回' '{}' '[.places, [.skipped[].round]]' '[{},["r1"]]'
add_round r2 '前の回: r1'
add s2 cr $'返事の回: r2\n確認したコミット: abc1234\n❌ code: 指摘がある\n設計への指摘: なし\n指摘の一覧: 1 件\n- 1. 修正対象: 場所。影響: 失敗する'
expect '指摘の箇所がない回は数えずに行を残す' "$(findings r2)" '[.hits, .lines]' '[[],["数えなかった回: r2"]]'
echo 'PASS repeat: 人が番号を選んだ依頼は選んだ指摘だけを数え、依頼のあとに来た結果は数えない'
echo 'PASS repeat: 更新の前の行はそのまま数え、指摘の箇所: があれば二重にせず、どちらもない回は数えない'

verify_repeat() {
	local trigger=$1 reason=$2 url=${3:-https://github.com/demo/project/pull/7} judge
	judge=$(squad_cli_control analyze "$history" '["L"]' null)
	jq -n --argjson comments "$history" --argjson judge "$judge" --argjson roles "$roles" --arg trigger "$trigger" \
		--arg reason "$reason" --arg url "$url" --argjson kinds "$SQUAD_VERIFY_RETRY" \
		'{comments: $comments, judge: $judge, leaders: ["L"], roles: $roles,
		  verify: {url: $url, number: 7, trigger: $trigger, reason: $reason,
		    runs: [{id: "s", agent_id: "im", trigger_comment_id: "retry"}], kinds: ($kinds | keys)}}' |
		squad_repeat_count
}

reset_history
add stop L '検証が止まりました。'
add retry L $'[@im](mention://agent/im) 検査をやり直してください。\n対象の PR: https://github.com/demo/project/pull/7\n検証のやり直し: 7 0123456789012345678901234567890123456789 no-result stop'
add returned im '検査をやり直しました。'
jq -e '.repeated and (.written | not)' <<<"$(verify_repeat returned no-result)" >/dev/null
jq -e '(.repeated | not) and (.written | not)' <<<"$(verify_repeat returned unreadable-result)" >/dev/null
jq -e '(.repeated | not) and (.written | not)' <<<"$(verify_repeat returned no-result https://github.com/demo/other/pull/7)" >/dev/null
jq -e '.resolved == ["検証 https://github.com/demo/project/pull/7 no-result"]' <<<"$(verify_repeat returned '')" >/dev/null
add reset L '数え直し: 同じ誤り 検証 https://github.com/demo/project/pull/7 no-result。理由: 直った（レビュー前の検証の停止が解けた）'
add later im '検査の結果を返しました。'
jq -e '(.repeated | not) and (.pending | not)' <<<"$(verify_repeat later no-result)" >/dev/null
jq -e '.reply == null' <<<"$(verify_repeat '' '')" >/dev/null
echo 'PASS repeat: 検証のやり直しへの返しを同じ PR と理由で照合し、通ったあとは連続を解く'
