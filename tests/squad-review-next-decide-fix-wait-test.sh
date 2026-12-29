#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
reset

fix_body() {
	printf '%s PR の ❌ の指摘を直してください。\n前の回: round-1\n修正の依頼: %s 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$(mention "$1")" "$2" "$3" "$pr_url"
}

reset
set_metadata ci_wait_head "$sha"
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
printf '使用率の待ち: fix を 5 時間待つ。\n' >"$test_dir/pick-out"
echo 3 >"$test_dir/pick-status"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 使用率の待ち\n依頼: posted-comment' ]] || fail "待ちの出力が違う: $(<"$test_dir/out")"
[[ $(posted_body) == $'使用率の待ち: fix を 5 時間待つ。\n前の回: round-1' ]] || fail "待ちのコメントが違う: $(posted_body)"
expect_call_lacks pr-watch-calls ci-wait-clear
expect_no_calls status-calls
expect_no_calls watch-calls
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ✅ "$sha" なし
echo 1 >"$test_dir/pick-status"
run round-1
expect_failure 'ロールを選べない'
echo 'PASS review-next-decide: ロールを選べないとき、使用率の待ちは待ちのコメントだけを書き、想定外は書かずに失敗する'

human_setup() {
	reset
	add pr-made orchestrator "PR を作りました ${pr_url}"$'\n'"紐付けの失敗: PR をタスクに紐付けられませんでした。"$'\n'"GitHub 連携が見つかりません。" ""
	review_round round-1 "$sha" code-reviewer qa
	result round-1 code-reviewer ❌ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	printf '使用率の待ち: fix を通算 24 時間待った。\n' >"$test_dir/pick-out"
	echo 4 >"$test_dir/pick-status"
}
human_setup
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 人間の確認\n依頼: posted-comment' ]] || fail "人間の呼びの出力が違う: $(<"$test_dir/out")"
expect_calls status-calls 'issue status test-issue in_review'
expect_calls state-calls $'check レビュー 使用率の待ちの返事\nnow test-issue --turn human --human 使用率の待ちの返事 --comment posted-comment --stage レビュー\nissue status test-issue in_review'
body=$(posted_body)
expect_wait_choice() {
	local body=$1 wait_line=$2
	[[ $(merge_outside <<<"$body") == *$'\n'"$wait_line"$'\n前の回: round-1'* ]] || fail "使用率の待ちの固定の行がない: $body"
	[[ $body == *'data-squad-card="choice"'* ]] || fail "比較カードがない: $body"
	[[ $body == *'<kbd>待つ</kbd><kbd>進める</kbd><kbd>利用枠を足した</kbd>'* ]] || fail "返事の例がない: $body"
	"$test_dir/monitor/squad-card" count --human - <<<"$body"
}
expect_wait_choice "$body" '使用率の待ち: fix を通算 24 時間待った。'
[[ $body == *'<strong>使用率を読み直す</strong>'* ]] || fail "利用枠を足したときの動作がない: $body"
[[ $body == *'<h3>再開まで待つか、進めるか</h3>'* && $body == *'<b>背景:</b><ul><li>「待つ」「進める」はこのスクワッドの全タスクに効く</li><li>効くのは枠のリセットか記録の期限まで</li></ul>'* ]] || fail "見出しか背景が違う: $body"
human_setup
record_wait='使用率の待ち: fix は 2026-01-02T03:04:05Z まで待つと通算 24 時間を超える。待ち始め: 2026-01-01T00:00:00Z。上限のエラーの記録: Claude Fable は 2026-01-02T03:04:05Z まで'
printf '%s\n' "$record_wait" >"$test_dir/pick-out"
run round-1
expect_status 0
body=$(posted_body)
expect_wait_choice "$body" "$record_wait"
[[ $body == *'<li>「進める」でも記録のあるロールは選ばない</li></ul>'* && $body == *"上限のエラーの記録を外し、使用率を読み直す"* ]] || fail "上限のエラーを記録したときの案内がない: $body"
if grep -qE '^[[:space:]>]|^[-*+] ' <<<"$body"; then fail "人間の呼びに字下げ・引用・項目がある: $body"; fi
[[ $body != *'紐付けの失敗:'* && $body != *'GitHub 連携'* && $body != *'ワークスペースの設定'* && $body != *'PR がタスクに紐付いていません'* ]] || fail "紐付いているのに、紐付けの依頼か段落か連携の案内がある: $body"
expect_no_calls watch-calls
human_setup
printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
run round-1
expect_status 0
body=$(posted_body)
guide="PR がタスクに紐付いていません。タスクの画面の PR の欄で $pr_url を紐付けてください。"
integration_guide='ワークスペースの設定のコードの画面で、作業先のリポジトリが GitHub 連携につながっていることを確認してください。連携がないと、タスクの画面からも紐付けられません。'
[[ $(merge_outside <<<"$body") == *$'\n紐付けの失敗: PR をタスクに紐付けられませんでした。\nGitHub 連携が見つかりません。\n'"$guide$integration_guide" ]] || fail "紐付けの失敗の段落の末尾に案内がない: $body"
"$test_dir/monitor/squad-card" count --human - <<<"$body"
human_setup
printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
add pr-made2 orchestrator "PR の確認 ${pr_url}" ""
jq 'map(if .id == "pr-made" then .content = "PR を作りました https://github.com/demo/project/pull/7" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
run round-1
expect_status 0
body=$(posted_body)
[[ $(merge_outside <<<"$body") == *$'\n紐付けの失敗: '"PR がタスクに紐付いていません。タスクの画面の PR の欄で $pr_url を紐付けてください。" && $body != *'GitHub 連携'* ]] || fail "段落がないときの紐付けの案内が違う: $body"
human_setup
printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
jq 'map(if .id == "pr-made" then .content = "PR を作りました https://github.com/demo/project/pull/7\n紐付けの失敗: タイムアウトでした。\n再実行してください。" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
run round-1
body=$(posted_body)
[[ $(merge_outside <<<"$body") == *$'\n紐付けの失敗: タイムアウトでした。\n再実行してください。\n'"PR がタスクに紐付いていません。タスクの画面の PR の欄で $pr_url を紐付けてください。" &&
	$body != *'ワークスペースの設定'* ]] || fail "連携に触れない段落の扱いが違う: $body"
sample_choice() {
	python3 -I - "$root/common/skills/squad-handoff/references/leader-dispatch.md" "$1" <<'PY'
import json
import re
import sys

path, record = sys.argv[1:]
with open(path, encoding="utf-8") as file:
    section = file.read().split("### 使用率の待ちで人間を呼ぶ文\n")[1].split("\n## ")[0]
card = json.loads(section.split("```json\n")[1].split("\n```")[0])
if record:
    rule = re.search(r"^行に `上限のエラーの記録:` があるときは.*$", section, re.M).group(0)
    _, _, item, _, resume = re.findall(r"`([^`]*)`", rule)
    card["background"].append(item)
    next(option for option in card["options"] if option["name"] == "利用枠を足した")["content"] = resume
print(json.dumps(card, ensure_ascii=False))
PY
}
for record in '' 1; do
	for link in linked unlinked; do
		human_setup
		[[ -z $record ]] || printf '%s\n' "$record_wait" >"$test_dir/pick-out"
		[[ $link == linked ]] || printf '紐付け: 紐付いていない pr: %s\n' "$pr_url" >"$test_dir/link-out"
		run round-1
		expect_status 0
		body=$(posted_body)
		background='<li>「待つ」「進める」はこのスクワッドの全タスクに効く</li><li>効くのは枠のリセットか記録の期限まで</li>'
		[[ -z $record ]] || background+='<li>「進める」でも記録のあるロールは選ばない</li>'
		[[ $body == *"<b>背景:</b><ul>$background</ul>"* && $body == *'<td>スクワッドの人間がこの語だけを返すと効く</td>'* ]] ||
			fail "使用率の待ちのカードの文が違う（記録: ${record:-なし}、${link}）: $body"
		card=$(awk '/^```html$/ {in_card = 1} in_card; in_card && /^```$/ {exit}' <<<"$body")
		sample=$("$test_dir/monitor/squad-card" choice "$(sample_choice "$record")")
		[[ $card == "$sample" ]] ||
			fail "leader-dispatch.md の見本（リーダーが写して投稿する入力）と squad-review-next のカードが違う（記録: ${record:-なし}、${link}）: $card"
	done
done
echo 'PASS review-next-decide: 使用率の待ちのカードは、記録と紐付けのどの組でも、leader-dispatch.md の見本から作ったカードと同じになる'
human_setup
set_metadata ci_wait_head "$sha"
run round-1
expect_status 0
expect_call_has pr-watch-calls 'ci-wait-clear test-issue'
human_setup
set_metadata ci_wait_head "$sha"
echo 1 >"$test_dir/clear-status"
run round-1
expect_failure 'CI の待ちの規則を消せない'
expect_no_calls status-calls
human_setup
cp "$test_dir/human-members.json" "$test_dir/human-members.orig"
printf '[]\n' >"$test_dir/human-members.json"
run round-1
expect_failure '呼ぶ人間の名前を読めない'
mv "$test_dir/human-members.orig" "$test_dir/human-members.json"
human_setup
touch "$test_dir/post-fail"
run round-1
expect_failure 'コメントの投稿に失敗した'
expect_no_calls status-calls
echo 'PASS review-next-decide: 24 時間を超えた待ちは、3 つの答えを示す人間を呼ぶコメントを書いてから in_review にする'
human_setup
echo '本文を読めない' >"$test_dir/state-fail"
run round-1
expect_status 0
[[ $(<"$test_dir/out") == $'次の依頼: 人間の確認\n依頼: posted-comment' &&
	$(<"$test_dir/err") == *'今の状態のセクションを書けない: 本文を読めない'* ]] || fail "セクションを書けないときの出力が違う: $(<"$test_dir/out")"
expect_calls status-calls 'issue status test-issue in_review'
echo 'PASS review-next-decide: 人間を呼ぶ回は、セクションがなければレビューを起点に書いてから in_review にし、書けなくても呼ぶ'
source "$root/tests/task-state-real-lib.sh"
human_setup
use_real_task_state
run round-1
expect_status 0
grep -qxF '今の状態: レビュー（人間の番）。人間がすること: 使用率の待ちの返事（[依頼](mention://comment/'"$posted_id"')）' "$task_body" || fail "セクションのない回で、人間の番の行がない: $(<"$task_body")"
grep -q '^| レビュー | ▶ |' "$task_body" || fail "レビューを起点にしていない: $(<"$task_body")"
grep -q '^| 実装 | ⏭ | セクションを作る前（記録なし） |' "$task_body" || fail "前の工程が ⏭ でない: $(<"$task_body")"
grep -qxF '依頼の本文。' "$task_body" || fail "もとの本文が消えた: $(<"$task_body")"
echo 'PASS review-next-decide: セクションのないタスクで人間を呼ぶと、レビューを起点にしたセクションができて人間の番になる'
