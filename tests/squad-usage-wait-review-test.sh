#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/squad-usage-wait-test-lib.sh"

jq '. as $all | ($all | map(select(.id == "planner")) | first) as $base | $all + [
	["code-reviewer", "gpt-6.2-sol"], ["qa", "claude-sonnet-5-5"], ["ux-reviewer", "claude-fable-5-2"],
	["claude-code-reviewer", "claude-sonnet-5-5"], ["codex-code-reviewer", "gpt-6.2-sol"]
	| . as [$role, $model] | $base + {id: $role, name: ("demo-" + $role + "-test"), model: $model}]' "$test_dir/agents.json" >"$test_dir/agents.tmp"
mv "$test_dir/agents.tmp" "$test_dir/agents.json"
review_roster=(code-reviewer qa ux-reviewer orchestrator)
review_setup() {
	reset
	set_roster "${review_roster[@]}"
	usage "$@"
}
wake_lines() { jq -r '.instruction' "$test_dir/wakeups.jsonl"; }

review_setup 85 $((now + 100000)) 90 $((now + 3600)) 99 $((now + 100000)) true
run review code-reviewer qa
expect_status 0
expect_out $'ロール: code-reviewer code-reviewer\nロール: qa qa\n使用率の確認: review は待たない（頼むロール: code-reviewer、qa）。Codex 週 99%、Claude 週 85%・5 時間 90%'
[[ $(wakeup_count) == 0 && ! -s $test_dir/dispatch-calls ]]
echo 'PASS usage-wait review: 上限に近いだけ（80% 以上 100% 未満）なら待たずに終了 0'

review_setup 10 $((now + 100000)) 10 $((now + 3600)) 60 $((now + 100000)) false
run review code-reviewer --via request --commit "$(printf 'a%.0s' {1..40})"
expect_status 3
expect_out "使用率の待ち: review を $(iso $((now + 3600))) まで待つ。待ち始め: $(iso "$now")。上限に達した枠: Codex は利用不可（週 60%）（頼むロール: code-reviewer）"
[[ $(wakeup_count) == 1 ]]
wake_lines | grep -qxF '工程: review'
wake_lines | grep -qxF '経路: request'
wake_lines | grep -qxF '頼むロール: code-reviewer'
wake_lines | grep -qxF "確認するコミット: $(printf 'a%.0s' {1..40})"
wake_lines | grep -qF 'squad-review-next request test-issue'
run review code-reviewer --via request --commit "$(printf 'a%.0s' {1..40})"
expect_status 3
[[ $(wakeup_count) == 1 ]]
echo 'PASS usage-wait review: Codex が利用不可なら再開の予約を 1 つだけ置いて終了 3。指示に工程・経路・ロール・コミットを書く'

review_setup 10 $((now + 100000)) 10 $((now + 3600)) 60 $((now + 100000)) false
run review qa
expect_status 0
[[ $(<"$test_dir/out") == $'ロール: qa qa\n使用率の確認: review は待たない（頼むロール: qa）。Claude 週 10%・5 時間 10%' ]]
echo 'PASS usage-wait review: 頼むロールのランタイムだけを見る（Codex が利用不可でも Claude のロールは待たない）'

review_setup 100 $((now + 7200)) 100 $((now + 3000)) 100 $((now + 9000)) true
run review qa code-reviewer --via recover
expect_status 3
expect_out "使用率の待ち: review を $(iso $((now + 9000))) まで待つ。待ち始め: $(iso "$now")。上限に達した枠: Claude 週 100%・5 時間 100%、Codex 週 100%（頼むロール: code-reviewer、qa）"
wake_lines | grep -qxF '経路: recover'
wake_lines | grep -qF 'squad-review-wait recover test-issue'
echo 'PASS usage-wait review: 達した枠のリセット時刻の遅いほうまで待つ'

review_setup 20 $((now + 100000)) 10 $((now + 3600)) 20 $((now + 100000)) true
set_models "$(fable_row 100 $((now + 5000)))"
run review ux-reviewer
expect_status 3
expect_out "使用率の待ち: review を $(iso $((now + 5000))) まで待つ。待ち始め: $(iso "$now")。上限に達した枠: Claude Fable 週 100%（頼むロール: ux-reviewer）"
wake_lines | grep -qxF '経路: 手で書く依頼'
run review qa
expect_status 0
[[ $(wakeup_count) == 1 ]]
echo 'PASS usage-wait review: Fable の週の枠は Fable のロールだけに効く'

review_setup 10 $((now + 100000)) 10 $((now + 3600)) 60 $((now + 100000)) false
unread_usage
run review code-reviewer
expect_status 0
[[ $(<"$test_dir/out") == $'ロール: code-reviewer code-reviewer\n使用率の確認: review は待たない（頼むロール: code-reviewer）。上限に達した枠はない。使用率を読めないため、待たない: '* ]]
echo 'PASS usage-wait review: 使用率を読めなければ待たない'

review_setup 10 $((now + 100000)) 10 $((now + 3600)) 100 $((now + 100000)) true
run review code-reviewer
expect_status 4
[[ $(<"$test_dir/out") == "使用率の待ち: review は $(iso $((now + 100000))) まで待つと通算 24 時間を超える。"* && $(wakeup_count) == 0 ]]
echo 'PASS usage-wait review: 通算 24 時間を超えるなら終了 4'

review_setup 10 $((now + 100000)) 10 $((now + 3600)) 60 $((now + 100000)) false
add_comment agent orchestrator w1 $((now - 90000)) "使用率の待ち: review を $(iso $((now - 86400))) まで待つ。待ち始め: $(iso $((now - 90000)))。上限に達した枠: Codex は利用不可（週 60%）（頼むロール: code-reviewer）"
run review code-reviewer
expect_status 4
add_comment agent orchestrator r1 $((now - 80000)) "確認するコミット: $(printf 'a%.0s' {1..40})
返事を待つロール: [@demo-code-reviewer-test](mention://agent/code-reviewer)"
run review code-reviewer
expect_status 3
echo 'PASS usage-wait review: 待ちのあとにレビューの依頼があれば、待ち始めを数え直す'

review_setup 10 $((now + 100000)) 10 $((now + 3600)) 60 $((now + 100000)) true
for args in "review" "review code-reviewer --commit $(printf 'a%.0s' {1..40})" "review code-reviewer --via request" "review code-reviewer --via other" "implement --via request" "review code-reviewer --via recover --round r1"; do
	read -ra argv <<<"$args"
	run "${argv[@]}"
	expect_status 1
	[[ $(<"$test_dir/err") == 使い方:* ]] || fail "使い方を出していない: $args"
done
run review nobody
expect_status 1
grep -qF 'ロールの一覧に頼むロールがない: nobody' "$test_dir/err"
echo 'PASS usage-wait review: 引数の誤りと、ロールの一覧にないロールで終了 1'
run review code-reviewer nobody --via recover
expect_status 0
run review nobody --via recover
expect_status 0
expect_out '使用率の確認: review は待たない（ロールの一覧にない頼むロール: nobody）'
echo 'PASS usage-wait review: recover では、ロールの一覧にないロールを飛ばし、残りのロールだけを見る'

live_vias() { jq -r '[.[] | select(.enabled == true) | .instruction | split("\n")[] | select(startswith("経路: "))] | sort | join(",")' "$test_dir/rules.json"; }
review_setup 10 $((now + 100000)) 10 $((now + 3600)) 60 $((now + 100000)) false
run review code-reviewer
expect_status 3
[[ $(live_vias) == '経路: 手で書く依頼' ]] || fail "手で書く依頼の予約: $(live_vias)"
run review code-reviewer --via request --commit "$(printf 'a%.0s' {1..40})"
expect_status 3
[[ $(live_vias) == '経路: request' ]] || fail "request で置き直していない: $(live_vias)"
run review code-reviewer --via recover
expect_status 3
[[ $(live_vias) == '経路: recover,経路: request' ]] || fail "recover の予約を別に置いていない: $(live_vias)"
run review code-reviewer
expect_status 3
[[ $(live_vias) == '経路: recover,経路: 手で書く依頼' ]] || fail "手で書く依頼で置き直していない: $(live_vias)"
usage 10 $((now + 100000)) 10 $((now + 3600)) 60 $((now + 100000)) true
run review code-reviewer --via request --commit "$(printf 'a%.0s' {1..40})"
expect_status 0
[[ $(live_vias) == '経路: recover' ]] || fail "依頼の経路の予約を消していない: $(live_vias)"
echo 'PASS usage-wait review: 手で書く依頼と request は同じ組として置き直し・消し、recover の予約は残す'

both_roster=(claude-code-reviewer codex-code-reviewer qa orchestrator)
both_setup() {
	reset
	set_roster "${both_roster[@]}"
	usage 10 $((now + 100000)) 10 $((now + 3600)) 10 $((now + 100000)) true
	printf 'ロール: %s-reviewer\n振り分け: %s\n' "${1:-claude}" "${2:-選んだ}" >"$test_dir/dispatch-out"
	echo 0 >"$test_dir/dispatch-status"
}
result_comment() {
	add_comment agent orchestrator "$1" $((now - 5000)) "確認するコミット: $(printf 'a%.0s' {1..40})
返事を待つロール: [@demo-$2-test](mention://agent/$2)"
	add_comment agent "$2" "$3" $((now - 4000)) $'/note\n返事の回: '"$1"$'\n確認したコミット: '"$(printf 'a%.0s' {1..40})"$'\n✅ demo-'"$2"$'-test: 結果\n設計への指摘: なし'
}
set_failed_run() {
	jq -n --argjson base "$run_item" --arg agent "$1" --arg at "$(iso "$2")" --arg error "$3" --arg reason "$4" \
		'[$base + {agent_id: $agent, status: "failed", error: $error, failure_reason: $reason, created_at: $at, completed_at: $at}]' >"$test_dir/runs.json"
}
credit_error='Your workspace is out of credits. Ask your workspace owner to refill in order to continue.'
claude_error="You've hit your weekly limit · resets Dec 30, 9am"

both_setup claude
run review code-reviewer
expect_status 0
expect_out $'ロール: code-reviewer claude-code-reviewer\n振り分け: code-reviewer 選んだ\n使用率の確認: review は待たない（頼むロール: code-reviewer）。上限に達した枠はない'
[[ $(dispatch_calls) == review ]] || fail "dispatch-pick の引数: $(dispatch_calls)"
both_setup codex
run review claude-code-reviewer
expect_status 0
expect_out $'ロール: code-reviewer codex-code-reviewer\n振り分け: code-reviewer 選んだ\n使用率の確認: review は待たない（頼むロール: code-reviewer）。上限に達した枠はない'
run review codex-code-reviewer qa
expect_status 0
expect_out $'ロール: code-reviewer codex-code-reviewer\nロール: qa qa\n振り分け: code-reviewer 選んだ\n使用率の確認: review は待たない（頼むロール: code-reviewer、qa）。Claude 週 10%・5 時間 10%'
echo 'PASS usage-wait review: 両方の側のロールがある観点は pick review で側を決め、観点ごとに ロール: と 振り分け: の行を出す。ロールの ID やキーで渡しても同じ観点になる'

both_setup claude
result_comment r1 codex-code-reviewer res1
run review code-reviewer
expect_status 0
[[ $(dispatch_calls) == 'review --prefer Codex' ]] || fail "前の結果の側を渡していない: $(dispatch_calls)"
expect_out $'ロール: code-reviewer claude-code-reviewer\n前の結果: code-reviewer [res1](#comment-res1)\n振り分け: code-reviewer 選んだ\n使用率の確認: review は待たない（頼むロール: code-reviewer）。上限に達した枠はない'
both_setup codex
result_comment r1 codex-code-reviewer res1
run review code-reviewer
expect_status 0
expect_out $'ロール: code-reviewer codex-code-reviewer\n振り分け: code-reviewer 選んだ\n使用率の確認: review は待たない（頼むロール: code-reviewer）。上限に達した枠はない'
both_setup claude
result_comment r1 qa res1
run review code-reviewer
[[ $(dispatch_calls) == review ]] || fail "ロールの一覧にない観点の結果で側を決めている: $(dispatch_calls)"
echo 'PASS usage-wait review: 観点の最新の結果の側を --prefer に渡す。選んだ側が前の結果の側と違うときだけ 前の結果: の行を出す。観点が違う結果では決めない'

both_setup claude
set_failed_run codex-code-reviewer $((now - 600)) "$credit_error" agent_error.provider_quota_limit
run review code-reviewer
expect_status 0
[[ $(dispatch_calls) == "review --codex-limit-until $(iso $((now + 3000)))" ]] || fail "失敗の記録を渡していない: $(dispatch_calls)"
set_failed_run claude-code-reviewer $((now - 600)) "$claude_error" agent_error.provider_quota_limit
run review code-reviewer
[[ $(dispatch_calls) == "review --claude-limit-until $(iso $((now + 3000)))" ]] || fail "Claude の失敗の記録を渡していない: $(dispatch_calls)"
set_failed_run codex-code-reviewer $((now - 4000)) "$credit_error" agent_error.provider_quota_limit
run review code-reviewer
[[ $(dispatch_calls) == review ]] || fail "1 時間より前の失敗を記録にしている: $(dispatch_calls)"
set_failed_run codex-code-reviewer $((now - 600)) "$credit_error" agent_error.unknown
sed -i.bak 's/"agent_error.unknown"/"timeout"/' "$test_dir/runs.json" && rm -f "$test_dir/runs.json.bak"
run review code-reviewer
[[ $(dispatch_calls) == review ]] || fail "理由が agent_error でない失敗を記録にしている: $(dispatch_calls)"
set_failed_run codex-code-reviewer $((now - 600)) '別のエラー' agent_error.unknown
run review code-reviewer
[[ $(dispatch_calls) == review ]] || fail "上限のエラーでない失敗を記録にしている: $(dispatch_calls)"
set_failed_run qa $((now - 600)) "$credit_error" agent_error.provider_quota_limit
run review code-reviewer
[[ $(dispatch_calls) == review ]] || fail "観点のロールでない実行を記録にしている: $(dispatch_calls)"
set_failed_run codex-code-reviewer $((now - 600)) "$credit_error" agent_error.provider_quota_limit
touch "$test_dir/runs-fail"
run review code-reviewer
expect_status 0
grep -qF '振り分け: code-reviewer 選んだ。失敗の記録を読めなかった' "$test_dir/out" || fail "読めなかった注記がない: $(<"$test_dir/out")"
rm -f "$test_dir/runs-fail"
echo 'PASS usage-wait review: 直近 1 時間のレビューのロールの上限の失敗だけを、その側の記録にして期限つきで渡す。読めなければ記録なしで選び、注記する'

both_setup claude
set_failed_run claude-code-reviewer $((now - 600)) "$claude_error" agent_error.provider_quota_limit
run review claude-code-reviewer --via retry
expect_status 0
[[ $(dispatch_calls) == "review --prefer Claude --claude-limit-until $(iso $((now + 3000)))" ]] || fail "retry の引数: $(dispatch_calls)"
echo 'PASS usage-wait review: --via retry は失敗したロールの側を --prefer に渡し、失敗の記録がその側を除く'

both_setup claude
usage 100 $((now + 7200)) 100 $((now + 3000)) 100 $((now + 9000)) true
echo 2 >"$test_dir/dispatch-status"
echo '両方の側が上限に達した' >"$test_dir/dispatch-none-line"
: >"$test_dir/dispatch-out"
run review code-reviewer
expect_status 3
expect_out "使用率の待ち: review を $(iso "$(<"$test_dir/dispatch-resume")") まで待つ。待ち始め: $(iso "$now")。上限に達した枠: code-reviewer: 両方のランタイムが上限に達した（両方の側が上限に達した）（頼むロール: code-reviewer）"
[[ $(wakeup_count) == 1 ]]
both_setup claude
run review code-reviewer --via recover
expect_status 0
echo 'PASS usage-wait review: 両方の側に届いたら、ロールの行を出さずに今までどおり待って終了 3。recover は側を変えない'

pair_viewpoints=(code-reviewer ux-reviewer security-reviewer performance-reviewer)
jq '. as $all | ($all | map(select(.id == "planner")) | first) as $base | $all + [
	["claude-ux-reviewer", "claude-sonnet-5-5"], ["codex-ux-reviewer", "gpt-6.2-sol"],
	["claude-security-reviewer", "claude-sonnet-5-5"], ["codex-security-reviewer", "gpt-6.2-sol"],
	["claude-performance-reviewer", "claude-sonnet-5-5"], ["codex-performance-reviewer", "gpt-6.2-sol"],
	["codex-qa", "gpt-6.2-sol"]
	| . as [$role, $model] | $base + {id: $role, name: ("demo-" + $role + "-test"), model: $model}]' "$test_dir/agents.json" >"$test_dir/agents.tmp"
mv "$test_dir/agents.tmp" "$test_dir/agents.json"
cp "$root/common/monitor/squad-dispatch-pick" "$test_dir/monitor/squad-dispatch-pick"
implementers=(claude-implementer codex-implementer claude-fixer codex-fixer)
opposite_setup() {
	reset
	set_roster "${implementers[@]}" claude-code-reviewer codex-code-reviewer claude-ux-reviewer codex-ux-reviewer \
		claude-security-reviewer codex-security-reviewer claude-performance-reviewer codex-performance-reviewer qa codex-qa orchestrator
	usage "$1" $((now + 100000)) 10 $((now + 3600)) "$2" $((now + 100000)) true
}
chosen() { sed -n 's/^ロール: \([^ ]*\) \(.*\)/\2/p' "$test_dir/out" | paste -sd' ' -; }
expect_chosen() {
	expect_status 0
	[[ $(chosen) == "$*" ]] || fail "選んだロール: $(<"$test_dir/out")"
}
side_keys() { local side=$1 v; for v in "${pair_viewpoints[@]}"; do printf '%s-%s ' "$side" "$v"; done | sed 's/ $//'; }

opposite_setup 10 40
set_runs claude-implementer:completed
run review "${pair_viewpoints[@]}"
expect_chosen "$(side_keys codex)"
opposite_setup 40 10
set_runs codex-implementer:completed
run review "${pair_viewpoints[@]}"
expect_chosen "$(side_keys claude)"
echo 'PASS usage-wait review: 4 観点は、使用率の余裕に関係なく、実装した側と別の側を選ぶ（1-1）'

opposite_setup 10 40
set_runs claude-implementer:completed
run review "${pair_viewpoints[@]}" --design
expect_chosen "$(side_keys claude)"
opposite_setup 40 10
set_runs claude-implementer:completed
result_comment r1 claude-code-reviewer res1
run review code-reviewer --design
expect_chosen claude-code-reviewer
echo 'PASS usage-wait review: --design では、前の結果の側、なければ使用率の余裕が大きい側を選ぶ（1-2）'

opposite_setup 10 10
set_runs claude-implementer:completed
result_comment r1 claude-code-reviewer res1
run review code-reviewer
expect_chosen codex-code-reviewer
grep -qxF '前の結果: code-reviewer [res1](#comment-res1)' "$test_dir/out"
echo 'PASS usage-wait review: 前の結果が実装と同じ側でも、見直しは実装と別の側を選ぶ（2-1）'

opposite_setup 10 85
set_runs claude-implementer:completed
run review code-reviewer
expect_chosen claude-code-reviewer
grep -q '^振り分け: code-reviewer .*Codex は週の使用率が 80% 以上.*優先する側と別の側へ回した' "$test_dir/out" || fail "理由がない: $(<"$test_dir/out")"
echo 'PASS usage-wait review: 別の側だけが上限に近ければ同じ側を選び、理由に使用率と「優先する側と別の側へ回した」を書く（3-1）'

opposite_setup 10 40
set_runs claude-implementer:completed
run review qa
expect_chosen qa
opposite_setup 40 10
set_runs claude-implementer:completed
run review qa
expect_chosen codex-qa
set_runs codex-implementer:completed
run review qa
expect_chosen codex-qa
opposite_setup 10 40
set_runs codex-implementer:completed
run review qa
expect_chosen qa
echo 'PASS usage-wait review: E2E は実装した側に関係なく、使用率の余裕が大きい側を選ぶ（7-1）'

opposite_setup 10 40
set_runs claude-implementer:completed
set_roster "${implementers[@]}" claude-code-reviewer codex-code-reviewer orchestrator
touch "$test_dir/runs-fail"
run review code-reviewer
expect_chosen claude-code-reviewer
grep -q '^振り分け: code-reviewer .*実装した側を読めなかった' "$test_dir/out" || fail "読めなかった注記がない: $(<"$test_dir/out")"
run review code-reviewer --design
expect_status 0
! grep -qF '実装した側を読めなかった' "$test_dir/out"
echo 'PASS usage-wait review: 実装した側を読めなければ、今の決め方で選んで振り分けの行に書く'

opposite_setup 10 10
set_failed_run claude-code-reviewer $((now - 4000)) "$claude_error" agent_error.provider_quota_limit
run review claude-code-reviewer --via retry
expect_chosen claude-code-reviewer
echo 'PASS usage-wait review: --via retry は、実装した側に関係なく、失敗したロールの側を優先する'

opposite_setup 100 100
usage 100 $((now + 7200)) 10 $((now + 3600)) 100 $((now + 9000)) true
run review code-reviewer --design
expect_status 3
wake_lines | grep -qF 'squad-usage-wait pick test-issue review <頼むロール> --design'
for args in "review code-reviewer --design --via recover" "review code-reviewer --design --via retry" "review code-reviewer --design --via request --commit $(printf 'a%.0s' {1..40})" "implement --design" "fix --design"; do
	read -ra argv <<<"$args"
	run "${argv[@]}"
	expect_status 1
	[[ $(<"$test_dir/err") == 使い方:* ]] || fail "使い方を出していない: $args"
done
echo 'PASS usage-wait review: --design の待ちは --design を付けた依頼を指示し、--via やレビューでない工程との組は終了 1'
