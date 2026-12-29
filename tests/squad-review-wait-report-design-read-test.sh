#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"

fail() { printf '%s\n' "$*" >&2; exit 1; }

recheck=$SQUAD_READ_RANGE_DESIGN_RECHECK
design=$SQUAD_READ_RANGE_DESIGN
version=0123456789ab
newer=fedcba987654
older=aaaaaaaaaaaa
mismatch=$(printf '\xe7\x89\x88')が違う
whole="設計を読んだ範囲: 全体 ${newer}"
diff_line="設計を読んだ範囲: 差分 ${version}..${newer}"
both_line="設計を読んだ範囲: 差分と全体 ${version}..${newer}"
mismatch_line="設計を読んだ範囲: ${mismatch} ${newer}"
unreadable_line='設計を読んだ範囲: 読めない'
previous_whole="設計を読んだ範囲: 全体 ${version}"
roles="返事を待つロール: [@principal](mention://agent/principal) [@review](mention://agent/$a) [@security](mention://agent/security)"
role_ids=(principal "$a" security)

previous_request() {
	printf '見直しの種類: 設計の見直し\n設計の版: %s\n%s\n%s' "$1" "$roles" "$design"
}
current_request() {
	printf '見直しの種類: %s\n設計の版: %s\n%s\n%s' "${3:-設計の見直し}" "$1" "${4-$roles}" "$2"
}
previous_result() {
	printf '返事の回: prev\n確認したコミット: abc1234\n✅ %s: 問題なし\n設計への指摘: なし' "$1"
	[[ -z ${2-} ]] || printf '\n%s' "$2"
}
put() {
	local request=$1 skip=${2-} out sec=10 who
	out=$(with_raw prev orchestrator agent 10 "$(previous_request "$version")" <<<'[]')
	for who in "${role_ids[@]}"; do
		sec=$((sec + 1))
		[[ $who != "$skip" ]] || continue
		out=$(with_raw "result-prev-${who}" "$who" agent "$sec" "$(previous_result "$who" "$previous_whole")" <<<"$out")
	done
	printf '%s' "$(with_raw now orchestrator agent 100 "$request" <<<"$out")" >"$test_dir/comments.json"
}
write_result() {
	local mark=$1 line=${2-}
	printf '確認したコミット: abc1234\n%s demo: 結果\n設計への指摘: なし\n' "$mark" >"$test_dir/result.md"
	[[ -z $line ]] || printf '%s\n' "$line" >>"$test_dir/result.md"
}
run_report() {
	local who=$1 code=0
	reset_calls
	MULTICA_AGENT_ID=$who bash "$script" report test-issue now "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
	return "$code"
}
accept() {
	local who=$1 code=0
	run_report "$who" || code=$?
	[[ $(jq -rs '.[0].body // ""' "$test_dir/posted.jsonl") == /note* ]] \
		|| fail "投稿されるはずが投稿されなかった（終了 ${code}、標準エラー: $(<"$test_dir/error")、結果: $(<"$test_dir/result.md")）"
}
refuse() {
	local who=$1 reason=$2 code=0
	run_report "$who" || code=$?
	[[ $code == 1 && ! -s $test_dir/posted.jsonl ]] || fail "拒否のはずが、終了 ${code}・投稿 $(jq -s length "$test_dir/posted.jsonl") 件（標準エラー: $(<"$test_dir/error")、結果: $(<"$test_dir/result.md")）"
	grep -qxF "欠けた行: 設計を読んだ範囲（${reason}）" "$test_dir/error" \
		|| fail "理由「${reason}」を期待したが、標準エラーは「$(<"$test_dir/error")」（結果: $(<"$test_dir/result.md")）"
}
now_request=$(current_request "$newer" "$recheck")
fixture squad-member-list | jq --arg a "$a" '[. + {member_id: $a, member_type: "agent"}]' >"$test_dir/members.json"
cp "$test_dir/agents.json" "$test_dir/agents.base.json"
name_writer() {
	jq --arg a "$a" --arg name "demo-$1-squad" 'map(if .id == $a then .name = $name else . end)' "$test_dir/agents.base.json" >"$test_dir/agents.json"
}
name_writer claude-code-reviewer

put "$now_request"
for line in "$whole" "$both_line" "$diff_line" "$mismatch_line"; do
	write_result '❌' "$line"
	accept "$a"
done
for mark in '✅' '⚠️'; do
	for line in "$whole" "$both_line"; do
		write_result "$mark" "$line"
		accept "$a"
	done
done
echo 'PASS report: 設計の見直しの回の結果は、4 つの形の行を 1 つだけ持てば投稿する。差分と確認できなかったとの行は ❌ のときだけ'

write_result '❌'
refuse "$a" '行がない'
write_result '✅' "  ${whole}"
refuse "$a" '行がない'
for mark in '❌' '✅'; do
	write_result "$mark" "$whole"$'\n'"$whole"
	refuse "$a" '行が 2 つ以上ある'
	write_result "$mark" "$whole"$'\n'"$mismatch_line"
	refuse "$a" '行が 2 つ以上ある'
done
for wrong in "設計を読んだ範囲: ${newer}" "設計を読んだ範囲: 全体 ${version}..${newer}" "設計を読んだ範囲: 差分 ${newer}" "設計を読んだ範囲: 全体 FEDCBA987654" \
	"設計を読んだ範囲: 全体 ${newer}（理由）" "設計を読んだ範囲: 差分と全体 ${newer}" "設計を読んだ範囲: ${mismatch} ${version}..${newer}" "設計を読んだ範囲: 確認できなかった"; do
	write_result '❌' "$wrong"
	refuse "$a" '行の形が違う'
done
echo 'PASS report: 行がない・2 つ以上ある・形が違う結果は、投稿せず欠けた行を出して終了 1'

for line in "設計を読んだ範囲: 全体 ${version}" "設計を読んだ範囲: ${mismatch} ${older}" "設計を読んだ範囲: 差分 ${version}..${version}" "設計を読んだ範囲: 差分と全体 ${older}..${version}"; do
	write_result '❌' "$line"
	refuse "$a" '今の設計の版が依頼の設計の版と違う'
done
write_result '❌' "設計を読んだ範囲: 差分 ${older}..${newer}"
refuse "$a" '前の設計の版が、前の回に確認した設計の版と違う'
write_result '❌' "設計を読んだ範囲: 差分と全体 ${newer}..${newer}"
refuse "$a" '前の設計の版が、前の回に確認した設計の版と違う'
echo 'PASS report: 今の設計の版が依頼の設計の版と違うか、前の設計の版が前の回に確認した設計の版と違う結果は投稿しない'

for mark in '✅' '⚠️'; do
	write_result "$mark" "$diff_line"
	refuse "$a" '差分は ❌ のときだけ返せる'
	write_result "$mark" "$mismatch_line"
	refuse "$a" "${mismatch}は ❌ のときだけ返せる"
done
echo 'PASS report: ✅ か ⚠️ の結果に、差分か確認できなかったとの行があれば投稿しない'

put "$now_request" security
write_result '❌' "$whole"
accept "$a"
write_result '❌' "$diff_line"
refuse "$a" '前の回にロール security の結果がない'
write_result '❌' "$both_line"
refuse principal '前の回にロール security の結果がない'
write_result '❌' "$mismatch_line"
accept "$a"
echo 'PASS report: 前の回がそろっていなければ差分は投稿せず、全体と確認できなかったとの行は投稿する'

put "$(current_request "$newer" "$design")"
write_result '❌' "$whole"
accept "$a"
write_result '✅' "$both_line"
refuse "$a" '前の回からの差分で読む回でない'
write_result '❌' "$diff_line"
refuse "$a" '前の回からの差分で読む回でない'
write_result '❌' "$mismatch_line"
accept "$a"
write_result '❌'
refuse "$a" '行がない'
echo 'PASS report: 今までの読む範囲の行の回でも行を求め、差分は投稿しない'

printf '%s' "$(with_raw now orchestrator agent 100 "$now_request" <<<'[]')" >"$test_dir/comments.json"
write_result '❌' "$diff_line"
refuse "$a" '前の設計の見直しの回がない'
write_result '❌' "$both_line"
refuse "$a" '前の設計の見直しの回がない'
write_result '✅' "$whole"
accept "$a"
write_result '❌'
refuse "$a" '行がない'
echo 'PASS report: 最初の回でも行を求め、差分は投稿しない'

put "$(current_request "$newer" "$recheck" 設計の見直し "$roles"$'\n'"代わりのロール: principal $a")"
write_result '❌' "$diff_line"
refuse "$a" '代わりのロールの行がある'
write_result '❌' "$whole"
accept "$a"
put "$now_request"
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg time "$(jq -nr --argjson ts "$((round_ts + 120))" '$ts | todateiso8601')" \
	'. + [$comment[0] + {id: "swap-now", author_type: "agent", author_id: "orchestrator", parent_id: "now", created_at: $time, content: "代わりのロール: security principal"}]' \
	"$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
for line in "$diff_line" "$both_line"; do
	write_result '❌' "$line"
	refuse "$a" '代わりのロールの行がある'
done
write_result '❌' "$whole"
accept "$a"
for swapped in "principal $a" 'qa performance'; do
	put "$now_request"
	jq --arg line "代わりのロール: ${swapped}" '(.[] | select(.id == "prev") | .content) += "\n" + $line' \
		"$test_dir/comments.json" >"$test_dir/comments.next.json"
	mv "$test_dir/comments.next.json" "$test_dir/comments.json"
	write_result '❌' "$diff_line"
	refuse "$a" '代わりのロールの行がある'
	write_result '❌' "$whole"
	accept "$a"
done
echo 'PASS report: 代わりのロールの行がある回では、差分は投稿しない'

put "$(current_request "$newer" "$recheck" '設計と PR の見直し')"
write_result '❌'
accept "$a"
write_result '✅' "$diff_line"
accept "$a"
put "$(printf '観点: qa（テスト）\n%s\n%s' "$roles" "$design")"
write_result '✅'
accept "$a"
echo 'PASS report: 設計の見直しでない回の結果は、設計を読んだ範囲の行を求めない'

without_version=$(printf '%s' "$now_request" | grep -v '^設計の版:')
malformed_version=$(current_request "${newer}（理由）" "$recheck")
for request in "$now_request" "$without_version" "$malformed_version" "$(current_request "$newer" "$design")"; do
	put "$request"
	write_result '❌' "$unreadable_line"
	accept "$a"
	for mark in '✅' '⚠️'; do
		write_result "$mark" "$unreadable_line"
		refuse "$a" '読めないは ❌ のときだけ返せる'
	done
done
printf '%s' "$(with_raw now orchestrator agent 100 "$now_request" <<<'[]')" >"$test_dir/comments.json"
write_result '❌' "$unreadable_line"
accept "$a"
put "$now_request"
for wrong in "${unreadable_line} ${newer}" "${unreadable_line} ${version}..${newer}" "${unreadable_line}（理由）" "設計を読んだ範囲: 全体 読めない"; do
	write_result '❌' "$wrong"
	refuse "$a" '行の形が違う'
done
write_result '❌' "$unreadable_line"$'\n'"$whole"
refuse "$a" '行が 2 つ以上ある'
write_result '❌' "  ${unreadable_line}"
refuse "$a" '行がない'
put "$without_version"
write_result '❌' "$whole"
refuse "$a" '依頼に設計の版の行がない'
echo 'PASS report: 読めないの行は、依頼に読める設計の版の行がなくても ❌ の結果だけ投稿し、うしろに何かを書いた形は投稿しない'

jq '. + [.[0] + {id: "squad-other", name: "other-squad", leader_id: "other-leader"}]' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
their_range="設計を読んだ範囲: 差分 ${older}..${newer}"
mixed() {
	local own_skip=$1 their_skip=$2 request_author=${3:-orchestrator} out='[]' sec=10 spec who skip round_version role
	for spec in "orchestrator:$own_skip" "other-leader:$their_skip"; do
		who=${spec%%:*}
		skip=${spec#*:}
		[[ $skip != absent ]] || continue
		case $who in
		orchestrator) round_version=$version ;;
		*) round_version=$older ;;
		esac
		out=$(with_raw "$who" "$who" agent "$sec" "$(previous_request "$round_version")" <<<"$out")
		for role in "${role_ids[@]}"; do
			sec=$((sec + 1))
			[[ $role != "$skip" && $skip != all ]] || continue
			out=$(with_raw "result-${who}-${role}" "$role" agent "$sec" "$(printf '返事の回: %s\n確認したコミット: abc1234\n✅ %s: 問題なし\n設計への指摘: なし\n設計を読んだ範囲: 全体 %s' "$who" "$role" "$round_version")" <<<"$out")
		done
		sec=$((sec + 30))
	done
	printf '%s' "$(with_raw now "$request_author" agent 100 "$now_request" <<<"$out")" >"$test_dir/comments.json"
}
mixed none all
write_result '❌' "$diff_line"
accept "$a"
write_result '❌' "$their_range"
refuse "$a" '前の設計の版が、前の回に確認した設計の版と違う'
mixed security none
for line in "$their_range" "$diff_line" "$both_line"; do
	write_result '❌' "$line"
	refuse "$a" '前の回にロール security の結果がない'
done
mixed absent none
for line in "$their_range" "設計を読んだ範囲: 差分と全体 ${older}..${newer}"; do
	write_result '❌' "$line"
	refuse "$a" '前の設計の見直しの回がない'
done
write_result '❌' "$whole"
accept "$a"
mixed none none other-leader
write_result '❌' "$their_range"
accept "$a"
write_result '❌' "$diff_line"
refuse "$a" '前の設計の版が、前の回に確認した設計の版と違う'
echo 'PASS report: 2 つのスクワッドのリーダーの回が混じるタスクでは、依頼と同じリーダーの回の確認した設計の版だけを差分の起点にする'

put "$now_request"
write_result '❌' "$whole"
code=0
MULTICA_AGENT_ID=other-agent bash "$script" report test-issue now "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
[[ $code == 1 ]] || fail "待つロールにいないロールは拒否されるはずが、終了 ${code}"
echo 'PASS report: 待つロールにいないロールは投稿できない'

put "$now_request"
for key in claude-planner codex-planner; do
	name_writer "$key"
	for mark in '✅' '⚠️' '❌'; do
		write_result "$mark"
		accept "$a"
	done
done
echo 'PASS report: 要件を決めるロールの結果は、設計を読んだ範囲の行がなくても投稿する'

for key in designer claude-code-reviewer codex-principal; do
	name_writer "$key"
	write_result '✅'
	refuse "$a" '行がない'
done
echo 'PASS report: 要件を決めるロールでないロールの行のない結果は投稿しない'

name_writer claude-planner
write_result '✅' "$whole"
accept "$a"
write_result '✅' "設計を読んだ範囲: 全体 ${version}"
refuse "$a" '今の設計の版が依頼の設計の版と違う'
write_result '✅' "$diff_line"
refuse "$a" '差分は ❌ のときだけ返せる'
write_result '❌' "設計を読んだ範囲: ${newer}"
refuse "$a" '行の形が違う'
write_result '❌' "$whole"$'\n'"$whole"
refuse "$a" '行が 2 つ以上ある'
echo 'PASS report: 要件を決めるロールが書いた行は、ほかのロールと同じに照らす'

for unreadable in 'squad member list' "agent get $a"; do
	printf '%s' "$unreadable" >"$test_dir/fail"
	write_result '✅'
	refuse "$a" '行がない。ロールを決められない'
	write_result '✅' "$whole"
	accept "$a"
done
rm -f "$test_dir/fail"
printf '[]' >"$test_dir/members.json"
write_result '✅'
refuse "$a" '行がない。ロールを決められない'
echo 'PASS report: ロールの一覧を読めないか、ID が一覧になければ、行のない結果は投稿しない'

fixture squad-member-list | jq --arg a "$a" '[. + {member_id: $a, member_type: "agent"}]' >"$test_dir/members.json"
put "$now_request"
jq --slurpfile comment "$test_dir/comment-prototype.json" --arg time "$(jq -nr --argjson ts "$((round_ts + 200))" '$ts | todateiso8601')" --arg content "$now_request" \
	'. + [$comment[0] + {id: "later", author_type: "agent", author_id: "orchestrator", parent_id: null, created_at: $time, content: $content}]' \
	"$test_dir/comments.json" >"$test_dir/comments.next.json"
mv "$test_dir/comments.next.json" "$test_dir/comments.json"
write_result '✅'
accept "$a"
jq '. + [.[0] + {id: "squad-twin", name: "twin-squad"}]' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
refuse "$a" '行がない。ロールを決められない'
echo 'PASS report: 回のスクワッドを決められなければ、行のない結果は投稿しない'
