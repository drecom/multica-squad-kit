#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"

fail() {
	printf 'FAIL %s\n' "$1" >&2
	exit 1
}

header='| 番号 | 受け入れ条件 | 成功の条件 | 確認の方法 | 確認する人 | フェーズ |'
rule='| --- | --- | --- | --- | --- | --- |'
table=$'| 1-1 | 条件 A | a が起きる | `bash a.sh` | 実装 | 1 |\n| 2-1 | 条件 B | b が起きる | `bash b.sh` | 実装 | 2 |'
body_text=$'## 概要\n\n前置き。\n\n## 受け入れ条件\n\n1. 条件 A\n2. 条件 B\n\n## 注意\n\n別のセクション。\n'
approval_role='example-requirements-owner'
design_sha=0123456789ab

sequence=0
put() {
	local author=$1 type=$2 content=$3
	sequence=$((sequence + 1))
	jq --slurpfile base "$test_dir/comment-prototype.json" --arg author "$author" --arg type "$type" --arg content "$content" \
		--arg id "comment-$sequence" --arg at "$(printf '2026-12-01T00:00:%02dZ' "$sequence")" \
		'. + [$base[0] + {author_type: $type, author_id: $author, id: $id, created_at: $at, content: $content}]' \
		"$test_dir/comments.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/comments.json"
}
design_comment() { put designer agent "設計を返します。"$'\n\n'"${header}"$'\n'"${rule}"$'\n'"${1:-$table}"$'\n\n'"${2:-}"; }
approve() { put orchestrator agent "$1"; }

fresh() {
	reset_fixture
	sequence=0
	jq --slurpfile base <(fixture agent-get) '. + [$base[0] + {id: "designer", name: "demo-designer-test"}]' "$test_dir/agents.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/agents.json"
	fixture squad-member-list | jq '[. + {member_type: "agent", member_id: "designer"}]' >"$test_dir/members.json"
	jq --arg body "$body_text" '.description = $body' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
}

run() { env -u BASH_ENV bash "$script" "$@" test-issue; }
version_of() {
	local out
	out=$(run condition-version)
	[[ $out =~ ^条件の版:\ ([0-9a-f]{12})$ ]] || fail "条件の版の形: $out"
	printf '%s' "${BASH_REMATCH[1]}"
}
expect() {
	local name=$1 want_status=$2 want=$3 command=$4 out status=0
	out=$(run "$command") || status=$?
	if [[ $status != "$want_status" || $out != "$want"* ]] || (($(wc -l <<<"$out") != 1)); then
		printf 'FAIL %s: 終了コード %s（期待 %s）、出力 %s\n' "$name" "$status" "$want_status" "$out" >&2
		exit 1
	fi
}
expect_asked() { expect "$1" 2 '条件の照合: 頼み直す（' condition-check; }

fresh
design_comment
v=$(version_of)
[[ $(version_of) == "$v" ]] || fail '同じ入力から違う条件の版が出た'
echo 'PASS condition-version: 条件の版は 12 桁で、同じ入力からは同じ値が出る'

design_comment "$table"$'\n| 3-1 | 条件 C | c | `bash c.sh` | 実装 | 3 |'
[[ $(version_of) != "$v" ]] || fail '表に行を足しても条件の版が同じ'
fresh
design_comment "${table/a が起きる/a が起きない}"
[[ $(version_of) != "$v" ]] || fail '表を 1 文字変えても条件の版が同じ'
fresh
design_comment "${table/| 1 |/| 3 |}"
[[ $(version_of) != "$v" ]] || fail 'フェーズの欄だけを変えても条件の版が同じ（安全側のはず）'
fresh
jq --arg body "${body_text/条件 B/条件 B を変えた}" '.description = $body' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
design_comment
[[ $(version_of) != "$v" ]] || fail 'タスクの受け入れ条件を変えても条件の版が同じ'
echo 'PASS condition-version: 表の行・1 文字・フェーズの欄・タスクの受け入れ条件のどれを変えても違う条件の版が出る'

fresh
jq '.description |= sub("別のセクション。"; "書き換えた別のセクション。")' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
put designer agent $'前置きを変えた。\n\n'"${header}"$'\n'"${rule}"$'\n'"${table}"$'\n\n後ろの文。\n'
[[ $(version_of) == "$v" ]] || fail '受け入れ条件の外・設計のロールの前置きと後ろの文で条件の版が変わった'
fresh
put designer agent "$(printf '%s\n%s\n%s\n' "$header" "$rule" "$table" | sed 's/$/\r/')"
[[ $(version_of) == "$v" ]] || fail 'CRLF で条件の版が変わった'
fresh
put designer agent "${header}"$'  \n'"${rule}"$'\n'"${table//$'\n'/  $'\n'}"$'\n\n\n'
[[ $(version_of) == "$v" ]] || fail '行末の空白と末尾の空行で条件の版が変わった'
echo 'PASS condition-version: 受け入れ条件の外・前置き・改行コード・行末の空白・末尾の空行は条件の版に入らない'

fresh
design_comment
put other agent $'別のロールの表。\n\n'"${header}"$'\n'"${rule}"$'\n| 9-9 | x | x | x | x | 9 |\n'
[[ $(version_of) == "$v" ]] || fail '設計のロール以外のコメントの表を読んだ'
design_comment "${table/a が起きる/a が最新}"
[[ $(version_of) != "$v" ]] || fail '設計のロールの最新のコメントを読んでいない'
echo 'PASS condition-version: 設計のロールの最新のコメントの表だけを読む'

expect_unreadable() {
	expect "条件の版を読めない（$1）" 1 "条件の版: 読めない（$1" condition-version
}

fresh
expect_unreadable '設計のロールのコメントがない'
put orchestrator agent "${header}"$'\n'"${rule}"$'\n'"${table}"
expect_unreadable '設計のロールのコメントがない'
fresh
put designer agent '表のない設計。'
expect_unreadable '設計のロールの最新のコメントの成功の条件の表の見出しがない'
fresh
put designer agent "${header}"$'\n'"${rule}"$'\n'"${table}"$'\n\n'"${header}"$'\n'"${rule}"$'\n'"${table}"
expect_unreadable '設計のロールの最新のコメントの成功の条件の表の見出しが 2 つ以上ある'
fresh
put designer agent "${header}"$'\n'"${rule}"
expect_unreadable '成功の条件の表に行がない'
fresh
put designer agent "${header/成功の条件/成功条件}"$'\n'"${rule}"$'\n'"${table}"
expect_unreadable '設計のロールの最新のコメントの成功の条件の表の見出しがない'
fresh
fence='```'
put designer agent "${fence}"$'\n'"${header}"$'\n'"${rule}"$'\n'"${table}"$'\n'"${fence}"
expect_unreadable '設計のロールの最新のコメントの成功の条件の表の見出しがない'

fresh
design_comment
jq '.description = "受け入れ条件のない本文。"' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
expect_unreadable 'タスクの本文の ## 受け入れ条件 の行がない'
jq --arg body "${body_text}"$'\n## 受け入れ条件\n\nもう 1 つ。\n' '.description = $body' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
expect_unreadable 'タスクの本文の ## 受け入れ条件 の行が 2 つ以上ある'
jq --arg body "${fence}"$'\n## 受け入れ条件\n'"${fence}"$'\n' '.description = $body' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
expect_unreadable 'タスクの本文の ## 受け入れ条件 の行がない'

fresh
design_comment
failing_message() {
	case $1 in
		'issue get'*) echo 'タスクを読めない' ;;
		'issue comment'*) echo 'コメントを読めない' ;;
		*) echo 'ロールの一覧を読めない' ;;
	esac
}
for failing in 'issue get test-issue' 'issue comment list' 'squad list --output' 'squad member list'; do
	printf '%s' "$failing" >"$test_dir/fail"
	expect_unreadable "$(failing_message "$failing")"
done
rm -f "$test_dir/fail"
status=0
env -u BASH_ENV bash "$script" condition-version >/dev/null 2>&1 || status=$?
[[ $status == 2 ]] || fail "引数なしの終了コードは 2 のはず: $status"
status=0
env -u BASH_ENV bash "$script" condition-check a b >/dev/null 2>&1 || status=$?
[[ $status == 2 ]] || fail "引数が多い condition-check の終了コードは 2 のはず: $status"
echo 'PASS condition-version: 見出し・表・受け入れ条件・ロール・CLI のどれかが読めなければ、終了 1 で理由を 1 行出す'

same_setup() {
	fresh
	design_comment
	v=$(version_of)
	approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: ${v}"
}

same_setup
design_comment "$table" '条件の変更: なし'
expect '条件の変更: なし と同じ条件の版は同じ' 0 "条件の照合: 同じ ${v}" condition-check
echo 'PASS condition-check: 条件の変更: なし があり、条件の版が同じなら、条件の照合: 同じ を出して終了 0'

same_setup
design_comment "$table"
expect_asked '条件の変更: なし の行がない'
same_setup
design_comment "${table/a が起きる/a が起きない}" '条件の変更: なし'
expect_asked '表が 1 文字違う'
same_setup
design_comment "${table/| 1 |/| 3 |}" '条件の変更: なし'
expect_asked 'フェーズの欄だけが違う'
same_setup
jq --arg body "${body_text/条件 B/条件 B を変えた}" '.description = $body' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
design_comment "$table" '条件の変更: なし'
expect_asked '受け入れ条件が違う'
echo 'PASS condition-check: 行がない・表が 1 文字違う・フェーズの欄だけが違う・受け入れ条件が違うときは、終了 2 で頼み直す'

same_setup
design_comment "$table" '条件の変更: なし'
fixture label-list | jq '[. + {id: "label-important", name: "重要", resource_type: "issue"}]' >"$test_dir/labels.json"
fixture issue-labels | jq '[. + {id: "label-important"}]' >"$test_dir/issue-labels.json"
expect_asked 'ラベル 重要 がある'
fixture issue-labels | jq '[. + {id: "label-other"}]' >"$test_dir/issue-labels.json"
expect 'ラベル 重要 が別のタスクのラベルなら読まない' 0 "条件の照合: 同じ ${v}" condition-check
printf 'label list --output' >"$test_dir/fail"
expect_asked 'ラベルの一覧を読めない'
rm -f "$test_dir/fail"
echo 'PASS condition-check: ラベル 重要 があれば終了 2、ない・別のラベルなら読む'

same_setup
put other agent '条件の変更: なし'
expect_asked '設計のロールでない作者の 条件の変更: なし'
same_setup
design_comment "$table"
put other agent '条件の変更: なし'
expect_asked '設計のロールのコメントに行がなく、別の作者に行がある'
same_setup
design_comment "$table"
put orchestrator agent '条件の変更: なし'
expect_asked 'リーダーが書いた 条件の変更: なし'
same_setup
put designer member $'設計を返します。\n\n'"${header}"$'\n'"${rule}"$'\n'"${table}"$'\n条件の変更: なし'
expect_asked '設計のロールの ID を名乗る人間のコメント'
echo 'PASS condition-check: 設計のロール以外の作者の 条件の変更: なし は読まず、終了 2'

fresh
design_comment "$table" '条件の変更: なし'
v=$(version_of)
approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: ${v}"
expect_asked '条件の変更: なし が設計の確認より前のコメントにしかない'
echo 'PASS condition-check: 設計の確認: 通った より前の 条件の変更: なし は読まず、終了 2'

same_setup
design_comment "$table" $'    条件の変更: なし'
expect_asked '字下げした 条件の変更: なし'
same_setup
design_comment "$table" $'> 条件の変更: なし'
expect_asked '引用の 条件の変更: なし'
same_setup
design_comment "$table" $'```\n条件の変更: なし\n```'
expect_asked 'コードの囲みの中の 条件の変更: なし'
same_setup
design_comment "$table" $'- 条件の変更: なし'
expect_asked '項目の中の 条件の変更: なし'
same_setup
design_comment "$table" $'条件の変更: なし\n条件の変更: なし'
expect_asked '条件の変更: なし が 2 つ'
same_setup
design_comment "$table" $'条件の変更: なし\n条件の変更: あり'
expect_asked '条件の変更: あり も並ぶ'
same_setup
design_comment "$table" $'条件の変更: あり'
expect_asked '条件の変更: あり'
same_setup
design_comment "$table" '条件の変更: なし。'
expect_asked '条件の変更: なし の後ろに字がある'
echo 'PASS condition-check: 字下げ・引用・囲み・項目の中・重複・別の値・後ろに字がある 条件の変更: なし は、終了 2'

fresh
design_comment
v=$(version_of)
design_comment "$table" '条件の変更: なし'
expect_asked '設計の確認: 通った がない'
approve "設計の確認: 通った ${approval_role} ${design_sha}"
design_comment "$table" '条件の変更: なし'
expect_asked '条件の版: の行がない'
fresh
design_comment
approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: ${v}"$'\n'"条件の版: ${v}"
design_comment "$table" '条件の変更: なし'
expect_asked '条件の版: の行が 2 つ'
fresh
design_comment
approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: ${v:0:11}"
design_comment "$table" '条件の変更: なし'
expect_asked '条件の版: の桁が足りない'
fresh
design_comment
approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: 000000000000"
design_comment "$table" '条件の変更: なし'
expect_asked '条件の版: が今の条件の版と違う'
fresh
design_comment
approve "設計の確認: 通った ${approval_role} ${design_sha}"
approve "条件の版: ${v}"
design_comment "$table" '条件の変更: なし'
expect_asked '条件の版: が設計の確認: 通った と別のコメントにある'
fresh
design_comment
approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n    条件の版: '"${v}"
design_comment "$table" '条件の変更: なし'
expect_asked '字下げした 条件の版:'
fresh
design_comment
put other agent "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: ${v}"
design_comment "$table" '条件の変更: なし'
expect_asked 'リーダーでない作者の 設計の確認: 通った と 条件の版:'
fresh
design_comment
approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: ${v}"
put other agent "条件の版: 000000000000"
design_comment "$table" '条件の変更: なし'
expect 'ほかの作者が別の 条件の版: を置いても読まない' 0 "条件の照合: 同じ ${v}" condition-check
echo 'PASS condition-check: 設計の確認: 通った と同じコメントのリーダーの 条件の版: だけを読み、足りない・重複・桁違い・別の条件の版・別のコメント・字下げ・別の作者は終了 2'

same_setup
design_comment "$table" '条件の変更: なし'
expect '1 回目の照合' 0 "条件の照合: 同じ ${v}" condition-check
approve "設計の確認: 通った 条件の照合 0123456789ab"$'\n'"条件の版: ${v}"
design_comment "$table" '条件の変更: なし'
expect '照合で置いた行からの続きの照合' 0 "条件の照合: 同じ ${v}" condition-check
design_comment "$table"
expect_asked '続きの照合で 条件の変更: なし がない'
approve "設計の確認: 通った ${approval_role} ${design_sha}"
design_comment "$table" '条件の変更: なし'
expect_asked '照合のあと、条件の版: のない承認で止まる'
echo 'PASS condition-check: 照合で置いた 設計の確認: 通った 条件の照合 <設計の版> と 条件の版: の行からも、同じ規則で続けて照合する'

fresh
jq --slurpfile base <(fixture agent-get) '. + [$base[0] + {id: "codex-designer", name: "demo-codex-designer-test"}]' "$test_dir/agents.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/agents.json"
jq '. + [.[0] + {member_id: "codex-designer"}]' "$test_dir/members.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/members.json"
codex_comment() { put codex-designer agent "$(printf '設計を返します。\n\n%s\n%s\n%s\n\n%s' "$header" "$rule" "${1:-$table}" "${2:-}")"; }
codex_comment
v=$(version_of)
approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: ${v}"
codex_comment "$table" '条件の変更: なし'
expect 'Codex の設計のロールの照合' 0 "条件の照合: 同じ ${v}" condition-check
design_comment "${table/a が起きる/a が起きない}" '条件の変更: なし'
expect_asked 'あとから書いた Claude の設計のロールの表を読む'
codex_comment "$table" '条件の変更: なし'
expect 'あとから書いた Codex の設計のロールの表を読む' 0 "条件の照合: 同じ ${v}" condition-check
echo 'PASS condition-check: Codex の設計のロールのコメントも読み、2 体のうち新しいコメントの表と 条件の変更: を使う'

round_setup() {
	local id
	fresh
	for id in code-reviewer security-reviewer; do
		jq --slurpfile base <(fixture agent-get) --arg id "$id" '. + [$base[0] + {id: $id, name: ("demo-" + $id + "-test")}]' "$test_dir/agents.json" >"$test_dir/updated.json"
		mv "$test_dir/updated.json" "$test_dir/agents.json"
		jq --arg id "$id" '. + [.[0] + {member_id: $id}]' "$test_dir/members.json" >"$test_dir/updated.json"
		mv "$test_dir/updated.json" "$test_dir/members.json"
	done
	design_comment
	v=$(version_of)
}
design_round() {
	put orchestrator agent "見直しの種類: $1"$'\n'"確認するコミット: ${design_sha}"$'\n'"返事を待つロール: [@a](mention://agent/code-reviewer) [@b](mention://agent/security-reviewer)${2:+$'\n'設計の版: $2}"
	round_id=comment-$sequence
}
reply() {
	put "$1" agent "返事の回: ${round_id}"$'\n'"確認したコミット: ${design_sha}"$'\n'"$2 demo-$1-test: 結果"$'\n'"設計への指摘: $3"
}
passed() {
	approve "設計の確認: 通った ${approval_role} ${design_sha}"$'\n'"条件の版: ${v}"
	design_comment "$table" '条件の変更: なし'
}
expect_same() { expect "$1" 0 "条件の照合: 同じ ${v}" condition-check; }
expect_finding() { expect "$1" 2 "条件の照合: 頼み直す（直近の設計の確認$2" condition-check; }

round_setup
design_round 設計の見直し "$design_sha"
reply code-reviewer ✅ なし
reply security-reviewer ✅ なし
passed
expect_same '直近の設計の確認がすべて通る'
echo 'PASS condition-check: 直近の設計の回がすべて ✅ なら、条件の照合を続ける'

for mark in ⚠️ ❌; do
	for flag in あり なし; do
		round_setup
		design_round 設計の見直し "$design_sha"
		reply code-reviewer "$mark" "$flag"
		reply security-reviewer ✅ なし
		passed
		expect_finding "設計の見直しの ${mark}（設計への指摘: ${flag}）" 'に指摘がある: code-reviewer'
	done
done
round_setup
passed
design_round 設計の見直し "$design_sha"
reply code-reviewer ✅ なし
reply security-reviewer ⚠️ あり
expect_finding '承認より後の回の指摘' 'に指摘がある: '
round_setup
design_round 設計の見直し "$design_sha"
reply code-reviewer ❌ あり
reply security-reviewer ✅ なし
design_round 設計の見直し "$design_sha"
reply code-reviewer ✅ なし
reply security-reviewer ✅ なし
passed
expect_same '指摘のある回より後の回がすべて通る'
echo 'PASS condition-check: 直近の設計の回に指摘があれば、承認の前後によらず終了 2 で頼み直す'

for version in "$design_sha" ''; do
	round_setup
	design_round '設計と PR の見直し' "$version"
	reply code-reviewer ❌ なし
	reply security-reviewer ✅ なし
	passed
	expect_same "設計と PR の見直し（バージョン: ${version:-なし}）のコードだけの指摘"
	round_setup
	design_round '設計と PR の見直し' "$version"
	reply code-reviewer ❌ あり
	reply security-reviewer ✅ なし
	passed
	expect_finding "設計と PR の見直し（バージョン: ${version:-なし}）の設計への指摘" 'に指摘がある: '
done
echo 'PASS condition-check: 設計と PR の見直しは、バージョンの有無によらず、設計への指摘がある結果だけで頼み直す'

round_setup
design_round 設計の見直し "$design_sha"
reply code-reviewer ✅ なし
passed
expect_finding '返事がない' 'の返事がない: '
round_setup
design_round 設計の見直し "$design_sha"
reply code-reviewer ✅ なし
put security-reviewer agent "返事の回: ${round_id}"$'\n'"確認したコミット: ${design_sha}"
passed
expect_finding '結果が読めない' 'の返事の結果が読めない: '
round_setup
design_round 設計の見直し "$design_sha"
reply code-reviewer ✅ なし
put other agent "返事の回: ${round_id}"$'\n'"確認したコミット: ${design_sha}"$'\n''✅ demo-security-test: 結果'$'\n''設計への指摘: なし'
passed
expect_finding '別の作者の結果は数えない' 'の返事がない: '
round_setup
put orchestrator agent "見直しの種類: 設計の見直し"$'\n'"確認するコミット: ${design_sha}"
passed
expect_finding '返事を待つロールのない設計の回' 'の回を認められない: '
round_setup
passed
put other agent "見直しの種類: 設計の見直し"$'\n''返事を待つロール: [@a](mention://agent/code-reviewer)'
expect_same 'リーダーでない作者の設計の回は読まない'
echo 'PASS condition-check: 直近の設計の回の結果を読めなければ終了 2、リーダーでない作者の回は読まない'
