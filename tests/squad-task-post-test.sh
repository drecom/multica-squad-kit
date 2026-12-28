#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/task-post-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
export TASK_POST_TEST_DIR=$test_dir
stub_dir=$test_dir/stub
mkdir -p "$test_dir/bin" "$stub_dir"
real_state=$root/common/monitor/squad-task-state
mkdir -p "$test_dir/monitor"
cp "$root"/common/monitor/squad-cli-lib "$root"/common/monitor/squad-task-post "$root"/common/monitor/squad-ctype-lib "$test_dir/monitor/"
cat >"$test_dir/monitor/squad-task-state" <<'STATE'
#!/bin/bash
set -euo pipefail
dir=$TASK_POST_TEST_DIR/stub
if [[ $1 == check || -f $dir/state-real ]]; then
	exec "$REAL_STATE" "$@"
fi
printf 'squad-task-state %s\n' "$*" >>"$dir/calls.log"
if [[ -f $dir/state-fail ]]; then
	printf '一つ前の行\n本文が重なりました\n' >&2
	exit 1
fi
echo '今の状態: 書いた 16 行'
STATE
cat >"$test_dir/monitor/squad-task-id" <<'TASKID'
#!/bin/bash
[[ -n ${MULTICA_TASK_ID-} ]] || exit 1
printf '%s\n' "$MULTICA_TASK_ID"
TASKID
chmod +x "$test_dir/monitor/squad-cli-lib" "$test_dir/monitor/squad-task-post" "$test_dir/monitor/squad-task-state" "$test_dir/monitor/squad-task-id"
export REAL_STATE=$real_state
script=$test_dir/monitor/squad-task-post

cat >"$test_dir/bin/multica" <<'MOCK'
#!/bin/bash
set -euo pipefail
dir=$TASK_POST_TEST_DIR/stub
printf 'multica %s\n' "$*" >>"$dir/calls.log"
flag() { [[ -f $dir/$1 ]]; }
case "${1-} ${2-} ${3-}" in
"issue get"*)
	flag issue-fail && { echo 'multica: タスクが読めません' >&2; exit 1; }
	cat "$dir/issue.json" ;;
"issue comment add")
	flag post-fail && { echo 'multica: 投稿できません' >&2; exit 1; }
	flag reject-add && { cat "$dir/reject-add" >&2; exit 1; }
	[[ -f $4 || $* == *"--content-file "* ]] || exit 99
	if [[ $* == *'--attachment '* ]]; then
		args=$(jq -cn --args '$ARGS.positional' -- "$@")
		attached=$(jq -er 'index("--attachment") as $i | .[$i+1]' <<<"$args")
		printf '%s\n' "$attached" >"$dir/upload-path"
		cp -- "$attached" "$dir/upload-content"
	fi
	if flag id-unreadable; then
		echo '{"ok":true}'
	elif flag state-real; then
		jq -cn --arg id "$(<"$dir/comment-id")" '{id:$id}'
	else
		echo '{"id":"c-new"}'
	fi ;;
"issue update "*)
	[[ $4 == --description-file && $6 == --description-base-revision && $7 == 1 ]] || exit 99
	jq --rawfile body "$5" '.description = $body | .description_revision += 1' "$dir/issue.json" >"$dir/updated.json"
	mv "$dir/updated.json" "$dir/issue.json" ;;
"issue runs "*)
	flag runs-fail && { echo 'multica: 実行の一覧を読めません' >&2; exit 1; }
	cat "$dir/runs.json" ;;
"issue status "*)
	if flag status-fail; then echo 'multica: 状態を変えられません' >&2; exit 1; fi ;;
*)
	echo "予期しない呼び出し: $*" >&2
	exit 99 ;;
esac
MOCK
chmod +x "$test_dir/bin/multica"
export PATH="$test_dir/bin:$PATH"

fail() { echo "失敗: $*" >&2; exit 1; }
TASK=TASK-1
human=(--human 確認してください --stage レビュー)
body=$test_dir/body.md
printf '人間の返事を待ちます。\n' >"$body"

reset() {
	rm -rf "$stub_dir"
	mkdir -p "$stub_dir"
	: >"$stub_dir/calls.log"
	jq -n '{id: "i-1", identifier: "TASK-1", title: "使用量を減らす", status: "in_progress", status_category: "started",
		labels: [], metadata: {}, assignee_type: "squad", assignee_id: "squad-1"}' >"$stub_dir/issue.json"
}
run() {
	status=0
	"$script" "$@" >"$test_dir/out" 2>"$test_dir/err" || status=$?
	out=$(<"$test_dir/out")
	err=$(<"$test_dir/err")
}
expect_status() { [[ $status == "$1" ]] || fail "$2: 終了コード ${status}（期待 ${1}）。出力: $out / $err"; }
calls() { cat "$stub_dir/calls.log"; }
expect_calls() {
	if [[ ${3-} == not ]]; then
		! calls | grep -qF -- "$1" || fail "$2: 呼ばれないはずの ${1} が呼ばれました。呼び出し: $(calls)"
	else
		calls | grep -qF -- "$1" || fail "$2: ${1} が呼ばれていません。呼び出し: $(calls)"
	fi
}

reset
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 0 '両方できる'
[[ $out == $'投稿: c-new\n今の状態: 書いた 16 行\n状態: in_progress -> in_review' ]] || fail "両方できる: 出力が違います: $out"
[[ -z $err ]] || fail "両方できる: 標準エラーに出ています: $err"
post_line=$(calls | grep -n 'issue comment add' | head -n 1 | cut -d: -f1)
status_line=$(calls | grep -n 'issue status' | head -n 1 | cut -d: -f1)
[[ -n $post_line && -n $status_line && $post_line -lt $status_line ]] || fail '両方できる: 投稿より先に状態を変えています'
expect_calls "multica issue comment add $TASK --content-file $body --output json" '両方できる: 親なしの投稿'
expect_calls "multica issue status $TASK in_review" '両方できる: 状態の変更'
[[ $(calls | grep -c 'issue comment add') == 1 && $(calls | grep -c 'issue status') == 1 ]] || fail '両方できる: 投稿と状態の変更は 1 回ずつです'

reset
run "$TASK" --status blocked --content-file "$body" --parent c-parent
expect_status 0 '親あり'
expect_calls "--parent c-parent" '親あり: 親の指定'
[[ $out == $'投稿: c-new\n状態: in_progress -> blocked' ]] || fail "親あり: 出力が違います: $out"

reset
run --parent c-parent --content-file "$body" --status todo "$TASK"
expect_status 0 '引数の順'
[[ $out == $'投稿: c-new\n状態: in_progress -> todo' ]] || fail "引数の順: 出力が違います: $out"

reset
touch "$stub_dir/post-fail"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 1 '投稿の失敗'
[[ $out != *投稿:* ]] || fail "投稿の失敗: 投稿の行が出ています: $out"
[[ $err == *'状態は変えていません'* ]] || fail "投稿の失敗: 理由が標準エラーにありません: $err"
expect_calls 'issue status' '投稿の失敗: 状態は変えない' not
reset
touch "$stub_dir/post-fail"
run "$TASK" --status in_review --content-file "$body" --parent c-parent "${human[@]}"
expect_status 1 '親ありの投稿の失敗'
expect_calls 'issue status' '親ありの投稿の失敗: 状態は変えない' not

reset
touch "$stub_dir/issue-fail"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 1 '状態を読めない'
expect_calls 'issue comment add' '状態を読めない: 投稿しない' not
expect_calls 'issue status' '状態を読めない: 状態は変えない' not

reset
touch "$stub_dir/status-fail"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 3 '状態の失敗'
[[ $out == $'投稿: c-new\n今の状態: 書いた 16 行' ]] || fail "状態の失敗: 投稿の行だけが出るはずです: $out"
[[ $err == *'multica issue status だけを再実行して'* ]] || fail "状態の失敗: 再実行の案内が標準エラーにありません: $err"
[[ $(calls | grep -c 'issue comment add') == 1 ]] || fail '状態の失敗: 投稿は 1 回だけです'

reset
touch "$stub_dir/id-unreadable"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 0 'ID を読めない'
[[ $out == $'投稿: 未確認\n状態: in_progress -> in_review' ]] || fail "ID を読めない: 出力が違います: $out"
[[ $err == *'コメントの ID を読めません'* ]] || fail "ID を読めない: 理由が標準エラーにありません: $err"
expect_calls "multica issue status $TASK in_review" 'ID を読めない: 状態の変更'
[[ $(calls | grep -c 'issue comment add') == 1 ]] || fail 'ID を読めない: 投稿は 1 回だけです'
reset
touch "$stub_dir/id-unreadable"
run "$TASK" --status in_review --content-file "$body" --parent c-parent "${human[@]}"
expect_status 0 '親ありで ID を読めない'
[[ $out == $'投稿: 未確認\n状態: in_progress -> in_review' ]] || fail "親ありで ID を読めない: 出力が違います: $out"
expect_calls "multica issue status $TASK in_review" '親ありで ID を読めない: 状態の変更'
[[ $(calls | grep -c 'issue comment add') == 1 ]] || fail '親ありで ID を読めない: 投稿は 1 回だけです'
reset
touch "$stub_dir/id-unreadable" "$stub_dir/status-fail"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 3 'ID を読めず状態も変えられない'
[[ $out == '投稿: 未確認' ]] || fail "ID を読めず状態も変えられない: 出力が違います: $out"
[[ $err == *'multica issue status だけを再実行して'* ]] || fail "ID を読めず状態も変えられない: 再実行の案内がありません: $err"

usage_error() {
	local name=$1
	shift
	reset
	run "$@"
	expect_status 2 "$name"
	[[ $err == *'使い方'* ]] || fail "${name}: 標準エラーに使い方がありません: $err"
	[[ ! -s $stub_dir/calls.log ]] || fail "${name}: CLI を呼んでいます: $(calls)"
}
usage_error '引数なし'
usage_error 'タスクなし' --status in_review --content-file "$body" "${human[@]}"
usage_error '状態なし' "$TASK" --content-file "$body"
usage_error 'ファイルなし' "$TASK" --status in_review "${human[@]}"
usage_error '状態が空' "$TASK" --status '' --content-file "$body"
usage_error '状態が不明' "$TASK" --status finished --content-file "$body"
usage_error '値のない --status' "$TASK" --content-file "$body" --status
usage_error '親が空' "$TASK" --status in_review --content-file "$body" --parent '' "${human[@]}"
usage_error '同じ指定の繰り返し' "$TASK" --status in_review --status done --content-file "$body" "${human[@]}"
usage_error '知らない指定' "$TASK" --status in_review --content-file "$body" --force "${human[@]}"
usage_error 'タスクが 2 つ' "$TASK" TASK-2 --status in_review --content-file "$body" "${human[@]}"
usage_error 'ファイルがない' "$TASK" --status in_review --content-file "$test_dir/none.md" "${human[@]}"
: >"$test_dir/empty.md"
usage_error '空のファイル' "$TASK" --status in_review --content-file "$test_dir/empty.md" "${human[@]}"

invalid_error() {
	local name=$1
	shift
	reset
	run "$@"
	expect_status 2 "$name"
	[[ -n $err ]] || fail "${name}: 標準エラーに理由がありません"
	[[ ! -s $stub_dir/calls.log ]] || fail "${name}: CLI を呼んでいます: $(calls)"
}
usage_error 'in_review に --human がない' "$TASK" --status in_review --content-file "$body"
usage_error 'in_review に --stage だけ' "$TASK" --status in_review --content-file "$body" --stage レビュー
usage_error '--human だけ' "$TASK" --status blocked --content-file "$body" --human 確認してください
usage_error '--stage だけ' "$TASK" --status blocked --content-file "$body" --stage レビュー
usage_error '--human が空' "$TASK" --status blocked --content-file "$body" --human '' --stage レビュー
usage_error '--human の繰り返し' "$TASK" --status blocked --content-file "$body" --human a --human b --stage レビュー
usage_error '--stage の繰り返し' "$TASK" --status blocked --content-file "$body" --human a --stage 実装 --stage レビュー
invalid_error '知らない工程' "$TASK" --status in_review --content-file "$body" --human 確認してください --stage 企画
invalid_error '縦線を含む --human' "$TASK" --status in_review --content-file "$body" --human 'a | b' --stage レビュー
invalid_error '囲みの記号を含む --human' "$TASK" --status in_review --content-file "$body" --human 'a ``` b' --stage レビュー

reset
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 0 'セクションを書く'
state_line=$(calls | grep -n '^squad-task-state' | head -n 1 | cut -d: -f1)
post_line=$(calls | grep -n 'issue comment add' | head -n 1 | cut -d: -f1)
status_line=$(calls | grep -n 'issue status' | head -n 1 | cut -d: -f1)
[[ -n $state_line && $post_line -lt $state_line && $state_line -lt $status_line ]] || fail "セクションを書く: 投稿のあと、状態を変える前に書くはずです: $(calls)"
expect_calls "squad-task-state now $TASK --turn human --human 確認してください --comment c-new --stage レビュー" 'セクションを書く: 投稿の ID を渡す'
[[ $(calls | grep -c '^squad-task-state') == 1 ]] || fail 'セクションを書く: 書くのは 1 回です'

reset
run "$TASK" --status blocked --content-file "$body" --human 'API の鍵をください' --stage 実装
expect_status 0 'in_review 以外でも書ける'
expect_calls "squad-task-state now $TASK --turn human --human API の鍵をください --comment c-new --stage 実装" 'in_review 以外でも書ける'
expect_calls "multica issue status $TASK blocked" 'in_review 以外でも書ける: 状態の変更'

reset
run "$TASK" --status blocked --content-file "$body"
expect_status 0 '--human なし'
expect_calls 'squad-task-state' '--human なしではセクションを書かない' not

reset
touch "$stub_dir/state-fail"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 0 'セクションを書けない'
[[ $out == $'投稿: c-new\n状態: in_progress -> in_review' ]] || fail "セクションを書けない: 投稿と状態の変更は進みます: $out"
[[ $err == *'今の状態のセクションを書けない: 本文が重なりました'* ]] || fail "セクションを書けない: 理由が標準エラーにありません: $err"
expect_calls "multica issue status $TASK in_review" 'セクションを書けない: 状態は変える'
reset
touch "$stub_dir/state-fail" "$stub_dir/status-fail"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 3 'セクションも状態も書けない'
[[ $err == *'今の状態のセクションを書けない'* && $err == *'multica issue status だけを再実行して'* ]] || fail "セクションも状態も書けない: 標準エラーが足りません: $err"

reset
touch "$stub_dir/id-unreadable"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 0 'ID を読めないときセクションは書かない'
[[ $err == *'今の状態のセクションを書けない: 投稿のコメントの ID を読めない'* ]] || fail "ID を読めないときセクションは書かない: 理由がありません: $err"
expect_calls 'squad-task-state' 'ID を読めないときセクションは書かない' not

echo 'PASS squad-task-post: 投稿のあと状態の前にセクションを書き、投稿できなければ状態を変えず、状態の失敗は 3 で返す'

trigger_id=$(printf '%s-%s-%s-%s-%s' 0123abcd 4567 89ef 0123 456789abcdef)
run_id=fixture-id-000014
set_run() {
	local trigger=$1
	jq --arg id "$run_id" --arg trigger "$trigger" '.[0][0] + {id: $id, trigger_comment_id: $trigger, status: "running"} | [.]' \
		"$root/tests/fixtures/cli/issue-runs.json" >"$stub_dir/runs.json"
	export MULTICA_TASK_ID=$run_id
}
reject_add() {
	printf 'Error: 409 parent_id x is not a comment this task may reply under; set parent_id (--parent) to %s or a coalesced comment id' "$trigger_id" >"$stub_dir/reject-add"
}
mismatch_line="返信先: 合わない 親: c-parent きっかけ: $trigger_id まとめて届いた: なし"

reset
set_run "$trigger_id"
run "$TASK" --status in_review --content-file "$body" --parent "$trigger_id" "${human[@]}"
expect_status 0 '親がきっかけと合う'
expect_calls "--parent $trigger_id" '親がきっかけと合う: 親の指定'
expect_calls "multica issue status $TASK in_review" '親がきっかけと合う: 状態の変更'

reset
set_run "$trigger_id"
run "$TASK" --status in_review --content-file "$body" --parent c-parent "${human[@]}"
expect_status 5 '親がきっかけと合わない'
[[ $out == "$mismatch_line" ]] || fail "親がきっかけと合わない: 出力が違います: $out"
expect_calls 'issue comment add' '親がきっかけと合わない: 投稿しない' not
expect_calls 'issue status' '親がきっかけと合わない: 状態は変えない' not
expect_calls 'squad-task-state' '親がきっかけと合わない: セクションは書かない' not
MULTICA_TASK_ID= run "$TASK" --status blocked --content-file "$body" --parent c-parent
expect_status 0 '実行の ID がなければ照らさない'

reset
set_run "$trigger_id"
run "$TASK" --status blocked --content-file "$body"
expect_status 0 '親を省けば照らさない'
expect_calls "multica issue comment add $TASK --content-file $body --output json" '親を省けば照らさない: 親なしの投稿'

reset
set_run "$trigger_id"
touch "$stub_dir/runs-fail"
run "$TASK" --status blocked --content-file "$body" --parent c-parent
expect_status 0 '実行の一覧を読めなければ照らさない'

reset
set_run "$trigger_id"
touch "$stub_dir/runs-fail"
reject_add
run "$TASK" --status in_review --content-file "$body" --parent c-parent "${human[@]}"
expect_status 5 '投稿が拒否される'
[[ $out == "返信先: 拒否 親: c-parent 示された親: $trigger_id" ]] || fail "投稿が拒否される: 出力が違います: $out"
expect_calls 'issue status' '投稿が拒否される: 状態は変えない' not
expect_calls 'squad-task-state' '投稿が拒否される: セクションは書かない' not
[[ $(calls | grep -c 'issue comment add') == 1 ]] || fail '投稿が拒否される: 投稿の試みは 1 回だけです'
rm -f "$stub_dir/reject-add" "$stub_dir/runs-fail"
run "$TASK" --status in_review --content-file "$body" --parent "$trigger_id" "${human[@]}"
expect_status 0 '示された親でやり直す'
expect_calls "--parent $trigger_id" '示された親でやり直す: 親の指定'
expect_calls "multica issue status $TASK in_review" '示された親でやり直す: 状態の変更'

reset
set_run "$trigger_id"
printf 'Error: 409 comment-triggered tasks cannot create top-level comments; set parent_id (--parent) to %s or a coalesced comment id' "$trigger_id" >"$stub_dir/reject-add"
run "$TASK" --status blocked --content-file "$body"
expect_status 5 '親なしの投稿が拒否される'
[[ $out == "返信先: 拒否 親: なし 示された親: $trigger_id" ]] || fail "親なしの投稿が拒否される: 出力が違います: $out"
expect_calls 'issue status' '親なしの投稿が拒否される: 状態は変えない' not

reset
set_run "$trigger_id"
printf 'Error: 409 squad leader recorded no_action; comments are not allowed for this task' >"$stub_dir/reject-add"
run "$TASK" --status blocked --content-file "$body" --parent "$trigger_id"
expect_status 1 '返信先でない 409'
[[ $out != *返信先:* ]] || fail "返信先でない 409: 返信先の行が出ています: $out"
expect_calls 'issue status' '返信先でない 409: 状態は変えない' not
unset MULTICA_TASK_ID

echo 'PASS squad-task-post: 親をきっかけと照らし、合わないか拒否されたら 5 で、投稿も状態も書かない'

reset
touch "$stub_dir/state-real"
printf '%s\n' "$trigger_id" >"$stub_dir/comment-id"
jq '.description = "## 要件\n\n確認してください。" | .description_revision = 1' "$stub_dir/issue.json" >"$stub_dir/updated.json"
mv "$stub_dir/updated.json" "$stub_dir/issue.json"
run "$TASK" --status in_review --content-file "$body" "${human[@]}"
expect_status 0 '本文へのリンク'
[[ -z $err ]] || fail "本文へのリンク: 標準エラーが出ています: $err"
jq -e --arg link "[依頼](mention://comment/$trigger_id)" '
	.description | startswith("## 今の状態\n") and contains($link) and endswith("## 要件\n\n確認してください。")
' "$stub_dir/issue.json" >/dev/null
echo 'PASS squad-task-post: 実際の状態更新が投稿したコメントへのリンクを本文に置く'

(
	cd "$test_dir"
	mkdir -p tmp/attachments
	attachment=tmp/attachments/qa-report-r1.txt
	printf '検査に成功しました。\n' >"$attachment"

	reset
	run "$TASK" --status keep --content-file "$body" --parent c-parent --attachment "$attachment" --idempotency-key retry-001
	expect_calls '--idempotency-key retry-001' '添付の再投稿を防ぐキー'
	expect_status 0 '添付付きで状態を維持'
	[[ $out == '投稿: c-new' ]] || fail "添付付きで状態を維持: 出力が違います: $out"
	expect_calls 'issue comment add' '添付の投稿'
	expect_calls '--parent c-parent' '添付の返信先'
	[[ $(calls | grep -c 'issue comment add') == 1 ]] || fail '添付の投稿は 1 件のはずです'
	expect_calls 'issue status' 'keep は状態を書かない' not
	expect_calls 'squad-task-state' 'keep は今の状態を書かない' not
	uploaded=$(<"$stub_dir/upload-path")
	[[ ${uploaded##*/} == ${attachment##*/} && ! -e $uploaded ]] || fail '添付の名前か一時ファイルの片付けが違います'
	cmp "$attachment" "$stub_dir/upload-content"

	reset
	run "$TASK" --status keep --content-file "$body"
	expect_status 0 '添付なしで状態を維持'
	[[ $(calls | grep -c 'issue comment add') == 1 ]] || fail 'keep の投稿は 1 件のはずです'
	expect_calls 'issue status' '添付なしの keep も状態を書かない' not
	reset
	run "$TASK" --status blocked --content-file "$body" --attachment "$attachment"
	expect_status 0 '添付と状態の指定'
	expect_calls "multica issue status $TASK blocked" '添付と状態の指定: 状態の変更'
	cmp "$attachment" "$stub_dir/upload-content"
	usage_error 'keep と --human' "$TASK" --status keep --content-file "$body" "${human[@]}"
	usage_error '--human と --attachment' "$TASK" --status in_review --content-file "$body" "${human[@]}" --attachment "$attachment"
	usage_error '添付に値がない' "$TASK" --status keep --content-file "$body" --attachment
	usage_error '添付の指定が重複' "$TASK" --status keep --content-file "$body" --attachment "$attachment" --attachment "$attachment"

	invalid_attachment() {
		invalid_error "$1" "$TASK" --status keep --content-file "$body" --parent c-parent --attachment "$2"
	}
	cp "$attachment" tmp/attachments/QA-report.txt
	cp "$attachment" tmp/attachments/qa-report.log
	cp "$attachment" tmp/qa-outside.txt
	ln -s "$test_dir/$attachment" tmp/attachments/qa-link.txt
	ln -s "$test_dir/tmp/attachments" tmp/attachments/subdir
	mkdir tmp/attachments/qa-folder.txt
	mkfifo tmp/attachments/qa-pipe.txt
	invalid_attachment '名前の大文字' tmp/attachments/QA-report.txt
	invalid_attachment '対象外の拡張子' tmp/attachments/qa-report.log
	invalid_attachment '外にある添付' tmp/qa-outside.txt
	invalid_attachment '親のディレクトリをたどる添付' tmp/attachments/../attachments/qa-report-r1.txt
	invalid_attachment 'リンクの添付' tmp/attachments/qa-link.txt
	invalid_attachment '途中がリンクの添付' tmp/attachments/subdir/qa-report-r1.txt
	invalid_attachment 'ディレクトリを添付' tmp/attachments/qa-folder.txt
	invalid_attachment 'パイプを添付' tmp/attachments/qa-pipe.txt
	invalid_attachment '存在しない添付' tmp/attachments/qa-missing.txt
	python3 -I -c 'from pathlib import Path; Path("tmp/attachments/qa-size.txt").write_bytes(b"A" * (1024 * 1024))'
	reset
	run "$TASK" --status keep --content-file "$body" --attachment "$test_dir/tmp/attachments/qa-size.txt"
	expect_status 0 '1 MiB の添付'
	cmp tmp/attachments/qa-size.txt "$stub_dir/upload-content"
	printf 'A' >>tmp/attachments/qa-size.txt
	invalid_attachment '1 MiB を超える添付' tmp/attachments/qa-size.txt
	printf '%s%s\n' 'ghp_' 'fixture-value' >tmp/attachments/qa-secret.txt
	invalid_attachment 'トークンに見える内容' tmp/attachments/qa-secret.txt
	printf '%s%s\n' '-----BEGIN ' 'PRIVATE KEY-----' >tmp/attachments/qa-secret.txt
	invalid_attachment '秘密鍵に見える内容' tmp/attachments/qa-secret.txt
	printf '%s%s\n' 'https://example.test/' 'webhooks/fixture-value' >tmp/attachments/qa-secret.txt
	invalid_attachment 'Webhook URL に見える内容' tmp/attachments/qa-secret.txt
	printf '%s%s\n' 'https://' 'webhook-canary.example.test/fixture-value' >tmp/attachments/qa-secret.txt
	invalid_attachment 'Webhook のホストを含む URL' tmp/attachments/qa-secret.txt
)
echo 'PASS squad-task-post: 添付は検査してから返信に付け、keep で状態を書かない'
