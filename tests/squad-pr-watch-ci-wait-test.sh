#!/usr/bin/env bash
# CLI と時計を差し替え、CI 待ちの規則・期限・解除・重複防止を確認する。
# この部分は、取り消し・スキップ・混在・終わった PR・実行中の CI の待ちを確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-ci-wait-lib.sh"

# 取り消しは失敗ではないが成功でもない。同じ head で待っても変わらないので、待たずに行を出して終える（期限の前後でも同じ）。
for age in none 0 7199 7200; do
	wait_fixture
	if [[ $age != none ]]; then old_wait "$age"; fi
	status_pr CANCELLED
	wait_output "CI $head: 判断が要る結果あり（CANCELLED 1 件）"
	assert_cleared
	[[ ! -s $test_dir/wakeups.jsonl && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done
echo 'PASS ci-wait: 全チェックの取り消しは判断が要る結果ありを出して待たず、規則も失敗の記録も作らない'

for mixed in success external pending failure all-success; do
	wait_fixture
	old_wait
	status_pr CANCELLED
	jq --arg mixed "$mixed" --slurpfile base "$test_dir/check-prototype.json" '
		.statusCheckRollup += [if $mixed=="external" or $mixed=="all-success" then
			{__typename:"StatusContext",state:"SUCCESS",context:"external"}
		else $base[0] + {status:(if $mixed=="pending" then "IN_PROGRESS" else "COMPLETED" end),
			conclusion:(if $mixed=="pending" then null elif $mixed=="failure" then "FAILURE" else "SUCCESS" end),
			workflowName:"CI",name:"test"} end]
		| if $mixed=="all-success" then .statusCheckRollup[0].conclusion="SUCCESS" else . end' "$test_dir/pr.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/pr.json"
	case $mixed in
	success | external) expected="CI $head: 判断が要る結果あり（CANCELLED 1 件）" ;;
	pending) expected="CI $head: 実行中" ;;
	failure) expected=$(printf 'CI %s: 失敗あり\nCI / test' "$head") ;;
	all-success) expected="CI $head: 成功" ;;
	esac
	wait_output "$expected"
	case $mixed in
	pending) assert_jq -s 'length==1' "$test_dir/wakeups.jsonl" ;;
	*) assert_cleared; [[ ! -s $test_dir/wakeups.jsonl ]] ;;
	esac
	if [[ $mixed == failure ]]; then
		assert_jq -s 'length==1 and (.[0].body | contains("保留した失敗をリーダーが引き継ぎで受けた"))' "$test_dir/posted.jsonl"
	else [[ ! -s $test_dir/posted.jsonl ]]; fi
done
echo 'PASS ci-wait: 取り消しと成功の混在は判断が要る結果あり、実行中と失敗の混在は各分岐、両形式とも成功なら成功とする'

# 成功に SKIPPED か NEUTRAL を足しても成功。すべて SKIPPED か NEUTRAL なら成功にせず、チェックなしと同じに待たず終える。
conclusion_pr() { # 結論を空白で区切って渡す。1 つずつ COMPLETED の CheckRun にする
	jq --slurpfile base "$test_dir/check-prototype.json" --arg list "$*" '
		.statusCheckRollup = [($list | split(" ")[]) as $c | $base[0] + {status:"COMPLETED",conclusion:(if $c=="EMPTY" then "" else $c end),workflowName:"CI",name:"job-\($c)"}]' \
		"$test_dir/pr.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/pr.json"
}
for conclusions in 'SUCCESS SKIPPED' 'SUCCESS NEUTRAL' 'SUCCESS SKIPPED NEUTRAL SUCCESS'; do
	wait_fixture
	old_wait
	conclusion_pr $conclusions
	wait_output "CI $head: 成功"
	assert_cleared
	[[ ! -s $test_dir/wakeups.jsonl && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done
echo 'PASS ci-wait: 成功に SKIPPED か NEUTRAL を足しても成功とし、待ちを終える'

for conclusions in 'SKIPPED' 'NEUTRAL' 'SKIPPED NEUTRAL'; do
	for age in none 0 7200; do
		wait_fixture
		if [[ $age != none ]]; then old_wait "$age"; fi
		conclusion_pr $conclusions
		wait_output "CI $head: チェックなし（すべて SKIPPED か NEUTRAL）"
		assert_cleared
		[[ ! -s $test_dir/wakeups.jsonl && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	done
done
echo 'PASS ci-wait: すべて SKIPPED か NEUTRAL は成功にせず、理由を括弧で添えたチェックなしの行で待たずに終え、規則と待ちの記録を作らない'

# 失敗も実行中もなく、成功にも通るものにも数えない結論が残るときは、結論ごとの件数を添えて待たずに終える。
while IFS='|' read -r conclusions expected; do
	for age in none 7200; do
		wait_fixture
		if [[ $age != none ]]; then old_wait "$age"; fi
		conclusion_pr $conclusions
		wait_output "CI $head: 判断が要る結果あり（${expected}）"
		assert_cleared
		[[ ! -s $test_dir/wakeups.jsonl && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	done
done <<'CASES'
CANCELLED|CANCELLED 1 件
ACTION_REQUIRED|ACTION_REQUIRED 1 件
STALE|STALE 1 件
SUCCESS SKIPPED CANCELLED|CANCELLED 1 件
CANCELLED ACTION_REQUIRED CANCELLED STALE ACTION_REQUIRED|CANCELLED 2 件、ACTION_REQUIRED 2 件、STALE 1 件
CASES
echo 'PASS ci-wait: CANCELLED・ACTION_REQUIRED・STALE は判断が要る結果ありを出し、成功にも失敗ありにもならず、規則を作らない'

# 結論が空か表にない値のチェックも、判断が要る結果に入れる。
while IFS='|' read -r conclusions expected; do
	wait_fixture
	old_wait
	conclusion_pr $conclusions
	wait_output "CI $head: 判断が要る結果あり（${expected}）"
	assert_cleared
	[[ ! -s $test_dir/wakeups.jsonl && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done <<'CASES'
EMPTY|結論を読めない 1 件
FUTURE_VALUE|結論を読めない 1 件
SUCCESS EMPTY STALE|STALE 1 件、結論を読めない 1 件
CASES
echo 'PASS ci-wait: 結論が空か表にない値のチェックは、結論を読めない件として判断が要る結果ありに入る'

# 判定の順は変えない。失敗があれば失敗あり、終わっていないチェックがあれば実行中を、取り消しより先に返す。
wait_fixture
old_wait
conclusion_pr CANCELLED FAILURE
wait_output "$(printf 'CI %s: 失敗あり\nCI / job-FAILURE' "$head")"
assert_cleared
assert_jq -s 'length==1 and (.[0].body | contains("保留した失敗をリーダーが引き継ぎで受けた"))' "$test_dir/posted.jsonl"
wait_fixture
old_wait
conclusion_pr CANCELLED SKIPPED
jq '.statusCheckRollup += [.statusCheckRollup[0] + {status:"IN_PROGRESS",conclusion:null,name:"job-running"}]' "$test_dir/pr.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/pr.json"
wait_output "CI $head: 実行中"
assert_jq -s 'length==1' "$test_dir/wakeups.jsonl"
[[ ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS ci-wait: 取り消しと失敗の混在は失敗あり、取り消しと実行中の混在は実行中を先に返す'

# 終了状態は CI の結果や期限より優先し、待ちの規則だけを解除する。
for ended in CLOSED MERGED done cancelled; do
	for age in none 0 7200; do
		wait_fixture
		if [[ $age != none ]]; then old_wait "$age"; fi
		case $ended in
		CLOSED | MERGED)
			jq --arg state "$ended" '.state=$state' "$test_dir/pr.json" >"$test_dir/updated.json"
			mv "$test_dir/updated.json" "$test_dir/pr.json"
			expected="CI $head: PR がマージ済みか閉じている"
			;;
		done | cancelled)
			jq --arg state "$ended" '.status=$state | .status_category=$state' "$test_dir/task.json" >"$test_dir/updated.json"
			mv "$test_dir/updated.json" "$test_dir/task.json"
			# 終了タスクは PR が読めなくても待たない。
			touch "$test_dir/fail-gh"
			expected='CI 待ち: タスクが終わっている'
			;;
		esac
		wait_output "$expected"
		assert_cleared
		if [[ $age != none ]]; then
			assert_jq 'length==2 and all(.[]; .id=="monitor-rule" or .id=="conflicts-rule")' "$test_dir/rules.json"
		fi
		assert_jq --arg ended "$ended" 'if $ended=="done" or $ended=="cancelled" then .status==$ended and .status_category==$ended else .status=="in_progress" end' "$test_dir/task.json"
		[[ ! -s $test_dir/wakeups.jsonl && ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
		assert_jq -s 'all(.[]; .[0:3]!=["issue","metadata","set"] and .[0:2]!=["issue","status"])' "$test_dir/calls.jsonl"
	done
done
echo 'PASS ci-wait: 終了済み PR と終了・取り消し済みタスクでは、期限にかかわらず依頼も状態変更もせず待ちだけを解除する'

# 規則を作った直後に PR が終わったときも、新しい規則を残さない。
for ended in CLOSED MERGED; do
	wait_fixture
	jq --arg state "$ended" '.state=$state' "$test_dir/pr.json" >"$test_dir/pr-after-first.json"
	wait_output "CI $head: PR がマージ済みか閉じている"
	assert_cleared
	assert_jq -s 'length==1' "$test_dir/wakeups.jsonl"
	[[ ! -s $test_dir/posted.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
done
echo 'PASS ci-wait: 規則の登録直後に PR が終了した場合も、再読で規則を解除する'

for status in SUCCESS none FAILURE; do
	wait_fixture
	old_wait
	status_pr "$status"
	case $status in SUCCESS) expected="CI $head: 成功" ;; none) expected="CI $head: チェックなし" ;; FAILURE) expected=$(printf 'CI %s: 失敗あり\nCI / test' "$head") ;; esac
	wait_output "$expected"
	assert_cleared
	assert_jq 'length==2 and all(.[]; .id=="monitor-rule" or .id=="conflicts-rule")' "$test_dir/rules.json"
	[[ ! -s $test_dir/wakeups.jsonl ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	if [[ $status == FAILURE ]]; then
		assert_jq -s 'length==1 and .[0].body=="/note\nCI abcdef0: 保留した失敗をリーダーが引き継ぎで受けた\n"' "$test_dir/posted.jsonl"
		# 同じ失敗をもう一度受けた記録にしない。
		wait_output "$expected"
		assert_jq -s 'length==1' "$test_dir/posted.jsonl"
	else [[ ! -s $test_dir/posted.jsonl ]]; fi
done
echo 'PASS ci-wait: 成功・チェックなし・失敗を判定し、失敗を一度受け、待ちだけを解除する'

for status in running external; do
	wait_fixture
	old_wait
	[[ $status == running ]] || status_pr external
	wait_output "CI $head: 実行中" old-wait
	assert_jq -s 'length==1 and (.[0].args | index("--expires-in") as $i | .[$i+1]=="1800s")
		and (.[0].args | index("--agent-id") as $i | .[$i+1]=="orchestrator")
		and (.[0].args | index("--until-pr") as $i | .[$i+1]=="checks")
		and (.[0].args | index("--mode") as $i | .[$i+1]=="once")
		and (.[0].args | index("--on-timeout") as $i | .[$i+1]=="wake")
		and (.[0].args | index("--parent") as $i | .[$i+1]=="trigger-comment")
		and (.[0].body | contains("規則の ID"))' "$test_dir/wakeups.jsonl"
	assert_jq '.metadata.ci_wait_since==10000 and .metadata.ci_wait_head=="abcdef0123456789abcdef0123456789abcdef0123" and .metadata.ci_wait_rule!= "old-wait"' "$test_dir/task.json"
	assert_jq '[.[] | select(.id=="old-wait")] | length==0' "$test_dir/rules.json"
done
echo 'PASS ci-wait: 実行中は古い規則を消し、リーダーを最長 30 分後に 1 回起こす'
