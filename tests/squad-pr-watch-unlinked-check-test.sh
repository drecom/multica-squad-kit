#!/usr/bin/env bash
# 定期確認の停止条件、通知先、重複の防止、一覧を読めないときの継続を確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
pr=https://github.com/example/repo/pull/67
other=https://github.com/example/repo/pull/68
mark='紐付いていない PR のマージ待ちの見張りで起きました。'
# 要素の実物は未採取なので、宣言された必須欄だけをケースに使う。
assert_jq '.entries["issue-pull-requests"].items.fields == [{path:"html_url",class:"required",nullable:false}]' "$test_dir/contracts.json"
update_task() {
	jq "$1" "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
}
update_pr() {
	jq "$1" "$test_dir/mergeable.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/mergeable.json"
}
linked_urls() {
	jq -n --args '{pull_requests: [$ARGS.positional[] | {html_url:.}]}' -- "$@" >"$test_dir/pulls.json"
}
reset_unlinked() {
	reset_fixture
	update_task ".status = \"in_review\" | .metadata.pr_url = \"$pr\""
	fixture issue-wakeups | jq --arg mark "$mark" '. as $base | [$base + {id:"mine",instruction:($mark + "\n確認")},
		$base + {id:"other",instruction:"PR の CI が終わりました。"}]' >"$test_dir/rules.json"
}
run_unlinked() { (cd "$test_dir" && bash "$script" unlinked-check test-issue orchestrator "$@"); }
assert_mine_deleted() { assert_jq 'map(.id) == ["other"]' "$test_dir/rules.json"; }

for value in done cancelled merged closed in-progress linked; do
	reset_unlinked
	case $value in
	done | cancelled) update_task ".status_category = \"$value\"" ;;
	merged | closed) update_pr ".state = \"$(printf '%s' "$value" | tr '[:lower:]' '[:upper:]')\"" ;;
	in-progress) update_task '.status = "in_progress"' ;;
	linked) linked_urls "$other" "$pr" ;;
	esac
	line=$(run_unlinked monitor)
	[[ $line == /note$'\n止めた: '* && $line != *'CI abcdef0:'* && $line != *'コンフリクト:'* ]]
	assert_mine_deleted
	[[ ! -s $test_dir/posted.jsonl ]]
	assert_jq -s 'all(.[]; .[4] == "state,headRefOid,mergeable")' "$test_dir/gh-calls.jsonl"
done
echo 'PASS unlinked-check: 終了・PR終了・マージ待ちからの離脱・紐付けで自分の規則だけを消し、CIを確認しない'

reset_unlinked
update_pr '.mergeable = "CONFLICTING"'
line=$(run_unlinked monitor)
[[ $line == $'/note\nCI abcdef0: 失敗をリーダーに知らせた\nコンフリクト: CONFLICTING head: abcdef0123456789 知らせ: 書いた' ]]
assert_jq -s 'length == 2 and all(.[]; (.body | contains("mention://squad/test-squad")))
	and (.[1].body | startswith("head: abcdef0\nコンフリクトを検出しました。\n"))
	and (.[1].body | contains("PR: https://github.com/example/repo/pull/67\nコンフリクト: CONFLICTING head: abcdef0123456789"))' "$test_dir/posted.jsonl"
line=$(run_unlinked monitor)
[[ $line == $'/note\nCI abcdef0: 失敗は知らせ済み\nコンフリクト: CONFLICTING head: abcdef0123456789 知らせ: 知らせ済み' ]]
assert_jq -s 'length == 2' "$test_dir/posted.jsonl"
update_pr '.headRefOid = "123456789abcdef0"'
jq '.headRefOid = "123456789abcdef0"' "$test_dir/pr.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/pr.json"
line=$(run_unlinked monitor)
[[ $line == *'CI 1234567: 失敗をリーダーに知らせた'* && $line == *'知らせ: 書いた' ]]
assert_jq -s 'length == 4' "$test_dir/posted.jsonl"
echo 'PASS unlinked-check: CIとコンフリクトをスクワッドへ知らせ、同じheadは重ねず、新しいheadは知らせる'

reset_unlinked
update_pr '.mergeable = "CONFLICTING"'
line=$(run_unlinked)
[[ $line == $'/note\nCI abcdef0: 失敗あり\nコンフリクト: CONFLICTING head: abcdef0123456789 知らせ: 書いた' ]]
assert_jq -s 'length == 2 and all(.[]; (.body | contains("mention://") | not))' "$test_dir/posted.jsonl"
line=$(run_unlinked)
[[ $line == *'知らせ: 知らせ済み' ]]
assert_jq -s 'length == 2' "$test_dir/posted.jsonl"
echo 'PASS unlinked-check: 見張り役がなければメンションなしで記録し、書いた・知らせ済みを行で返す'

for monitor in monitor none; do
	reset_unlinked
	linked_urls "$other"
	args=()
	if [[ $monitor != none ]]; then args=(monitor); fi
	line=$(run_unlinked ${args[@]+"${args[@]}"})
	[[ $line == "/note"$'\n'"紐付け: 食い違い pr: $pr 紐付いた PR: $other" ]]
	assert_mine_deleted
	assert_jq -s 'length == 1 and (.[0].body | startswith("紐付けの食い違いを検出しました。\n紐付け: 食い違い pr:"))
		and (.[0].body | contains("https://github.com/example/repo/pull/67"))
		and (.[0].body | contains("https://github.com/example/repo/pull/68"))' "$test_dir/posted.jsonl"
	if [[ $monitor == monitor ]]; then
		assert_jq -s '.[0].body | contains("mention://squad/test-squad")' "$test_dir/posted.jsonl"
	else
		assert_jq -s '.[0].body | contains("mention://") | not' "$test_dir/posted.jsonl"
	fi
	assert_jq -s 'length == 1' "$test_dir/gh-calls.jsonl"
done
echo 'PASS unlinked-check: 食い違いは両方のURLを書き、見張り役に応じて通知し、CIとコンフリクトを確認しない'

reset_unlinked
linked_urls "$other"
echo 'issue wakeup delete' >"$test_dir/fail"
for attempt in 1 2; do
	status=0
	run_unlinked monitor >"$test_dir/output" 2>"$test_dir/error" || status=$?
	[[ $status == 1 ]]
	assert_jq -s 'length == 1' "$test_dir/posted.jsonl"
done
rm "$test_dir/fail"
linked_urls https://github.com/example/repo/pull/69
line=$(run_unlinked monitor)
assert_jq -s 'length == 2' "$test_dir/posted.jsonl"
assert_mine_deleted
echo 'PASS unlinked-check: 規則を消せず再実行しても食い違いを重ねず、一覧が変われば新しく知らせる'

for value in cli missing-field missing-url; do
	reset_unlinked
	case $value in
	cli) echo 'issue pull-requests test-issue' >"$test_dir/fail" ;;
	missing-field) echo '{}' >"$test_dir/pulls.json" ;;
	missing-url) echo '{"pull_requests":[{}]}' >"$test_dir/pulls.json" ;;
	esac
	line=$(run_unlinked monitor)
	[[ $line == /note$'\n紐付け: 未確認 '* && $line == *'CI abcdef0: 失敗をリーダーに知らせた'* && $line == *'コンフリクト: MERGEABLE head: abcdef0123456789 知らせ: なし' ]]
	assert_jq 'length == 2' "$test_dir/rules.json"
done
echo 'PASS unlinked-check: 一覧の読み取りや欄の検証が失敗しても、未確認を添えてCIとコンフリクトを確認する'

reset_unlinked
touch "$test_dir/fail-conflicts"
status=0
run_unlinked monitor >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 ]]
assert_jq -s 'length == 1 and (.[0].body | contains("CI の失敗を検出しました。"))' "$test_dir/posted.jsonl"
if grep -q 'コンフリクト:' "$test_dir/output"; then exit 1; fi
reset_unlinked
echo 'issue runs test-issue' >"$test_dir/fail"
status=0
run_unlinked monitor >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && ! -s $test_dir/posted.jsonl ]]
echo 'PASS unlinked-check: CI・コンフリクトのCLI失敗は非0で返し、確認できたという行に置き換えない'

# 見張り役がない部分失敗でも、取得済みの行を扱ってからエラーを記録する。
reset_unlinked
(cd "$test_dir" && MULTICA_AGENT_ID=orchestrator bash "$script" unlinked test-issue trigger-comment) >"$test_dir/register-output"
assert_jq -s 'length == 1 and (.[0].body | contains("0 以外で終わったときも、取得できた行を下の指示のとおり扱ってから"))
	and (.[0].body | contains("CI <SHA>: 失敗あり で始まり、保留でなければ"))' "$test_dir/wakeups.jsonl"
for initial in read failed; do
	reset_unlinked
	touch "$test_dir/fail-conflicts"
	# 終了判定の読み取りから失敗しても、取得できる CI は確認する。
	if [[ $initial == failed ]]; then touch "$test_dir/mergeable-read"; fi
	status=0
	run_unlinked >"$test_dir/output" 2>"$test_dir/error" || status=$?
	[[ $status == 1 ]]
	grep -qx 'CI abcdef0: 失敗あり' "$test_dir/output"
	if grep -q 'コンフリクト:' "$test_dir/output"; then exit 1; fi
	assert_jq -s 'length == 1 and (.[0].body | contains("mention://") | not)' "$test_dir/posted.jsonl"
	rm "$test_dir/fail-conflicts"
	line=$(run_unlinked)
	[[ $line == *'CI abcdef0: 失敗は知らせ済み'* && $line == *'コンフリクト: MERGEABLE'* ]]
	assert_jq -s 'length == 1' "$test_dir/posted.jsonl"
done
reset_unlinked
echo 'issue runs test-issue' >"$test_dir/fail"
status=0
run_unlinked >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && ! -s $test_dir/posted.jsonl ]]
grep -qx 'コンフリクト: MERGEABLE head: abcdef0123456789 知らせ: なし' "$test_dir/output"
rm "$test_dir/fail"
line=$(run_unlinked)
[[ $line == *'CI abcdef0: 失敗あり'* && $line == *'コンフリクト: MERGEABLE'* ]]
assert_jq -s 'length == 1' "$test_dir/posted.jsonl"
echo 'PASS unlinked-check: 見張り役なしで片方が失敗しても取得済みの行を出し、回復後は CI を重ねない'

# 作業先なし: 4 行の知らせを、印を先に書いてから 1 回だけ書き、GitHub を読まず、規則を消して終わる。
no_repository_body=$(printf '%s\n%s\n%s\n%s' "$no_repository_heading" "$no_repository_line" "$no_repository_next" '[@Demo](mention://squad/test-squad)')
prepare_no_repository() {
	no_repository_fixture
	fixture issue-wakeups | jq --arg mark "$mark" '. as $base | [$base + {id:"mine",instruction:($mark + "\n確認")},
		$base + {id:"other",instruction:"PR の CI が終わりました。"}]' >"$test_dir/rules.json"
}
posted_count() { jq -s 'length' "$test_dir/posted.jsonl"; }
reset_unlinked
prepare_no_repository
for second in {0..8}; do
	add_comment "earlier-$second" member reader '' "2026-11-10T11:59:0${second}Z" '起点より前のコメント'
done
line=$(run_unlinked monitor)
[[ $line == $'/note\n'"$no_repository_line" ]]
assert_mine_deleted
[[ ! -s $test_dir/gh-calls.jsonl ]]
assert_jq -s --arg body "$no_repository_body" 'length == 1 and .[0].body == ($body + "\n")
	and (.[0].body | split("\n") | map(select(. != "")) | length == 4)
	and (.[0].body | contains("mention://member") | not) and (.[0].body | contains("pr_url") | not)
	and (.[0].args | index("--parent") as $i | .[$i+1] == "ci-thread")' "$test_dir/posted.jsonl"
assert_jq 'any(.[]; .id == "posted-10" and .created_at == "2027-01-01T00:01:00Z")' "$test_dir/comments.json"
assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "origin-0 2026-11-10T12:00:00Z"' "$test_dir/task.json"
assert_mark_before_notice
# 同じ状態の 2 回目は、知らせ済みとして重ねない。
line=$(run_unlinked monitor)
[[ $line == $'/note\n'"$no_repository_line" && $(posted_count) == 1 ]]
echo 'PASS unlinked-check: 作業先なしは 4 行の知らせを、印を先に書いて 1 回だけ書き、GitHub を読まず、人間を呼ばない'

prepare_no_repository
update_task 'del(.metadata.ci_watch_thread)'
status=0
run_unlinked monitor >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/posted.jsonl && ! -s $test_dir/gh-calls.jsonl ]]
[[ $(<"$test_dir/error") == "$no_repository_line"$'\n'"$no_repository_next" ]]
assert_jq 'map(.id) == ["mine","other"]' "$test_dir/rules.json"
echo 'PASS unlinked-check: 記録のスレッドもないときは、作業先なしとリーダーの再確認の手順を出す'

# 知らせの投稿が返る前に、知らせを受けたリーダーが復旧し、見張りを入れ直す。
prepare_no_repository
linked_urls
touch "$test_dir/strict-wakeup-delete"
cat >"$test_dir/after-comment-add" <<'SH'
set -euo pipefail
watch="$PR_WATCH_TEST_ROOT/common/monitor/squad-pr-watch"
multica issue metadata set test-issue --key repository --value example/repo >/dev/null
line=$(bash "$watch" link-check test-issue)
[[ $line == '紐付け: 紐付いていない '* ]]
bash "$watch" unlinked test-issue ci-thread monitor --leader orchestrator >/dev/null
SH
line=$(run_unlinked monitor)
[[ $line == $'/note\n'"$no_repository_line" && $(posted_count) == 1 ]]
assert_jq --slurpfile created "$test_dir/wakeup-prototype.json" 'map(.id) == ["other", $created[0].id]' "$test_dir/rules.json"
assert_jq --arg key "$no_repository_mark" '.metadata | has($key) | not' "$test_dir/task.json"
echo 'PASS unlinked-check: 知らせのあとに復旧して入れ直した規則を、古い確認は消さない'

# 遅い確認へ古い一覧を返し、先に完了する確認の知らせと link-check の復旧を挟む。
prepare_no_repository
linked_urls
cat >"$test_dir/after-comment-list" <<'SH'
set -euo pipefail
watch="$PR_WATCH_TEST_ROOT/common/monitor/squad-pr-watch"
bash "$watch" unlinked-check test-issue orchestrator monitor >/dev/null
multica issue metadata set test-issue --key repository --value example/repo >/dev/null
bash "$watch" link-check test-issue >/dev/null
SH
line=$(run_unlinked monitor)
[[ $line == $'/note\n'"$no_repository_line" && $(posted_count) == 1 ]]
assert_jq --arg key "$no_repository_mark" '.metadata | has($key) | not' "$test_dir/task.json"
update_task 'del(.metadata.repository)'
run_unlinked monitor >/dev/null
[[ $(posted_count) == 2 ]]
echo 'PASS unlinked-check: 復旧を挟む二つの確認で古い印が戻らず、再び作業先がなくなると知らせる'
rm "$test_dir/strict-wakeup-delete"

# 見張り役がなければ、知らせは 3 行でメンションがない。
prepare_no_repository
line=$(run_unlinked)
[[ $line == $'/note\n'"$no_repository_line" ]]
assert_jq -s --arg body "$(printf '%s\n%s\n%s' "$no_repository_heading" "$no_repository_line" "$no_repository_next")" \
	'length == 1 and .[0].body == ($body + "\n") and (.[0].body | contains("mention://") | not)' "$test_dir/posted.jsonl"
echo 'PASS unlinked-check: 作業先なしで見張り役がなければ、メンションのない知らせを書く'

# 同じ形の知らせでも、別の作者・記録のスレッドの外・起点より前・作者の種類が違うものは、知らせ済みに数えない。
body=$(printf '%s\n%s\n%s\n' "$no_repository_heading" "$no_repository_line" "$no_repository_next")
for case_name in other-author outside-thread before-origin member-author no-mark origin-missing; do
	prepare_no_repository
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
	prepare_no_repository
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
prepare_no_repository
set_mark 'origin-0 2026-11-10T12:00:00Z'
add_comment real agent orchestrator ci-thread 2026-11-10T12:30:00Z "$body"
run_unlinked monitor >/dev/null
[[ $(posted_count) == 0 ]]
# ID が同じで時刻が違う印（起点より後・前のどちらでも）は起点とせず、知らせを 1 回書く。
for mark_at in 2026-11-10T12:00:01Z 2026-11-10T11:59:59Z; do
	prepare_no_repository
	set_mark "origin-0 $mark_at"
	add_comment real agent orchestrator ci-thread 2026-11-10T12:30:00Z "$body"
	run_unlinked monitor >/dev/null
	[[ $(posted_count) == 1 ]]
	assert_mark_before_notice
	assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "real 2026-11-10T12:30:00Z"' "$test_dir/task.json"
done
echo 'PASS unlinked-check: ID が同じで時刻が違うコメントは起点とせず、知らせを書く。時刻まで合う起点なら知らせ済みに数える'

# ID だけの前の印は時刻がないので、--since を付けずに全部のコメントを読み、今のとおり ID で起点を探して判定する。
prepare_no_repository
set_mark origin-0
add_comment real agent orchestrator ci-thread 2026-11-10T12:30:00Z "$body"
: >"$test_dir/calls.jsonl"
run_unlinked monitor >/dev/null
[[ $(posted_count) == 0 ]]
assert_jq 'length == 1 and (.[0] | index("--since") == null)' <(comment_reads)
assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "origin-0"' "$test_dir/task.json"
# 知らせがなければ、ID だけの印でも全部のコメントを読んで知らせを 1 回書き、印を ID と時刻の形に書き直す。
prepare_no_repository
set_mark origin-0
: >"$test_dir/calls.jsonl"
run_unlinked monitor >/dev/null
[[ $(posted_count) == 1 ]]
assert_jq 'length == 1 and (.[0] | index("--since") == null)' <(comment_reads)
assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "origin-0 2026-11-10T12:00:00Z"' "$test_dir/task.json"
assert_mark_before_notice
echo 'PASS unlinked-check: ID だけの前の印は --since なしで読み、今のとおり知らせ済みを判定して、ID と時刻の印へ書き直す'

# 知らせ → 回復 → 作業先なし、の順では、印を消すので新しい知らせを書く。
for recovery in unlinked-check ci-check link-check; do
	prepare_no_repository
	run_unlinked monitor >/dev/null
	[[ $(posted_count) == 1 ]]
	assert_jq --arg key "$no_repository_mark" '.metadata | has($key)' "$test_dir/task.json"
	set_repository
	case $recovery in
	unlinked-check) run_unlinked monitor >/dev/null || true ;;
	ci-check) printf ci-thread >"$test_dir/allowed-parent"; (cd "$test_dir" && bash "$script" ci-check test-issue orchestrator monitor) >/dev/null || true ;;
	link-check) (cd "$test_dir" && bash "$script" link-check test-issue) >/dev/null ;;
	esac
	assert_jq --arg key "$no_repository_mark" '.metadata | has($key) | not' "$test_dir/task.json"
	jq 'del(.metadata.repository)' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
	run_unlinked monitor >/dev/null
	assert_jq -s 'map(select(.body | startswith("PR の作業先（repository）がありません。\n"))) | length == 2' "$test_dir/posted.jsonl"
done
echo 'PASS unlinked-check: 回復で印を消し、再び作業先がなくなると新しい知らせを書く'

# 印を書いたあとに知らせを書けなかった回は、次の回に新しい知らせを書く。
prepare_no_repository
echo 'issue comment add' >"$test_dir/fail"
status=0
run_unlinked monitor >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 1 && $(posted_count) == 0 ]]
assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "origin-0 2026-11-10T12:00:00Z"' "$test_dir/task.json"
rm "$test_dir/fail"
run_unlinked monitor >/dev/null
[[ $(posted_count) == 1 ]]
assert_mine_deleted
echo 'PASS unlinked-check: 印だけが残った回の次は、新しい知らせを書く'

# 印を書けなくても知らせは書き、標準エラーに 1 行を出す。
prepare_no_repository
echo "set $no_repository_mark" >"$test_dir/fail-metadata"
status=0
run_unlinked monitor >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 0 && $(posted_count) == 1 && $(wc -l <"$test_dir/error") -eq 1 && $(<"$test_dir/error") == *"$no_repository_mark を書けませんでした"* ]]
assert_jq --arg key "$no_repository_mark" '.metadata | has($key) | not' "$test_dir/task.json"
echo 'PASS unlinked-check: 印を書けなくても知らせを書き、標準エラーに 1 行を出す'

# 有効になったときに印を消せなくても続け、標準エラーに 1 行を出して、次の有効な回に消し直す。
prepare_no_repository
run_unlinked monitor >/dev/null
set_repository
echo "delete $no_repository_mark" >"$test_dir/fail-metadata"
status=0
(cd "$test_dir" && bash "$script" link-check test-issue) >"$test_dir/output" 2>"$test_dir/error" || status=$?
[[ $status == 0 && -s $test_dir/output && $(wc -l <"$test_dir/error") -eq 1 && $(<"$test_dir/error") == *"$no_repository_mark を消せませんでした"* ]]
assert_jq --arg key "$no_repository_mark" '.metadata | has($key)' "$test_dir/task.json"
rm "$test_dir/fail-metadata"
(cd "$test_dir" && bash "$script" link-check test-issue) >/dev/null 2>"$test_dir/error"
[[ ! -s $test_dir/error ]]
assert_jq --arg key "$no_repository_mark" '.metadata | has($key) | not' "$test_dir/task.json"
echo 'PASS unlinked-check: 印を消せなくても続け、次の有効な回に消し直す'
