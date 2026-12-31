#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/task-state-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
export TASK_STATE_TEST_DIR=$test_dir
export TZ=UTC
stub_dir=$test_dir/stub
mkdir -p "$test_dir/bin" "$stub_dir"
script=$root/common/monitor/squad-task-state
printf '%s\n' 'drecom/multica-squad-kit' >"$test_dir/allowed-repos"
export SQUAD_KIT_ALLOWED_REPOS=$test_dir/allowed-repos

cat >"$test_dir/bin/multica" <<'MOCK'
#!/bin/bash
set -euo pipefail
dir=$TASK_STATE_TEST_DIR/stub
printf 'multica %s\n' "$*" >>"$dir/calls.log"
flag() { [[ -f $dir/$1 ]]; }
opt() {
	local want=$1
	shift
	while (($# > 1)); do
		if [[ $1 == "$want" ]]; then
			printf '%s' "$2"
			return
		fi
		shift
	done
}
revision() { cat "$dir/revision"; }
bump() { echo $(($(revision) + 1)) >"$dir/revision"; }
case "${1-} ${2-} ${3-}" in
"issue get "*)
	flag get-fail && { echo 'multica: 読めません' >&2; exit 1; }
	jq -n --rawfile body "$dir/body.md" --arg rev "$(revision)" --arg type "$(flag no-squad && echo agent || echo squad)" '{
		id: "i-1", identifier: "TASK-1", title: "件名", status: "in_progress", status_category: "started",
		labels: [], metadata: {}, assignee_type: $type, assignee_id: "squad-1",
		description: $body, description_revision: ($rev | tonumber)}' ;;
"issue comment list")
	flag comments-fail && { echo 'multica: 読めません' >&2; exit 1; }
	cat "$dir/comments.json" ;;
"squad member list")
	flag members-fail && { echo 'multica: 読めません' >&2; exit 1; }
	cat "$dir/members.json" ;;
"issue status "*) ;;
"issue comment add")
	flag note-fail && { echo 'multica: 投稿できません' >&2; exit 1; }
	n=$(($(cat "$dir/notes") + 1))
	echo "$n" >"$dir/notes"
	cp "$(opt --content-file "$@")" "$dir/note-$n.md"
	attachment=$(opt --attachment "$@")
	[[ -z $attachment ]] || cp "$attachment" "$dir/attachment-$n"
	printf '{"id":"aaaaaaaa-0000-4000-8000-%012d"}\n' "$n" ;;
"issue edit-description "*)
	flag conflict-always && { echo 'multica: 重なりました' >&2; exit 1; }
	if flag conflict-once && ! flag conflicted; then
		touch "$dir/conflicted"
		printf '\n人間が同時に足した行。\n' >>"$dir/body.md"
		bump
		echo 'multica: 重なりました' >&2
		exit 1
	fi
	python3 -I - "$dir/body.md" "$(opt --old-file "$@")" "$(opt --new-file "$@")" <<'PY' || { echo 'multica: 置き換える文が 1 つに決まりません' >&2; exit 1; }
import sys

body = open(sys.argv[1], encoding="utf-8", newline="").read()
old = open(sys.argv[2], encoding="utf-8", newline="").read()
new = open(sys.argv[3], encoding="utf-8", newline="").read()
if body.count(old) != 1:
    sys.exit(1)
open(sys.argv[1], "w", encoding="utf-8", newline="").write(body.replace(old, new))
PY
	bump ;;
"issue update "*)
	flag conflict-always && { echo 'multica: 重なりました' >&2; exit 1; }
	if flag conflict-once && ! flag conflicted; then
		touch "$dir/conflicted"
		printf '\n人間が同時に足した行。\n' >>"$dir/body.md"
		bump
		echo 'multica: バージョンが合いません' >&2
		exit 1
	fi
	[[ $(opt --description-base-revision "$@") == "$(revision)" ]] || { echo 'multica: バージョンが合いません' >&2; exit 1; }
	cp "$(opt --description-file "$@")" "$dir/body.md"
	bump ;;
*)
	echo "予期しない呼び出し: $*" >&2
	exit 99 ;;
esac
MOCK
chmod +x "$test_dir/bin/multica"
export PATH="$test_dir/bin:$PATH"

fail() { echo "失敗: $*" >&2; exit 1; }
uuid() { printf '%s-%s-%s-%s-%s' "$1" "$2" "$3" "$4" "$5"; }
C1=$(uuid 11111111 1111 4111 8111 111111111111)
C2=$(uuid 22222222 2222 4222 8222 222222222222)
C3=$(uuid 33333333 3333 4333 8333 333333333333)
C4=$(uuid 44444444 4444 4444 8444 444444444444)
NOTE1=$(uuid aaaaaaaa 0000 4000 8000 000000000001)
TASK=TASK-1
PR=https://github.com/drecom/multica-squad-kit/pull/90

comments_json() {
	jq -n --argjson count "$1" --arg c1 "$C1" --arg c2 "$C2" --arg c3 "$C3" '[range(0; $count) | {
		id: (if . == 0 then $c1
			elif . == 1 then $c2
			elif . == 2 then $c3
			else "bbbbbbbb-0000-4000-8000-\(. | tostring | ("000000000000" + .) | .[-12:])" end),
		author_type: "member", author_id: "m-1", content: "返事", parent_id: null,
		created_at: (if . == 1 then "2026-07-14T23:30:00Z" else "2026-07-09T10:00:00Z" end)}]'
}

reset() {
	rm -rf "$stub_dir"
	mkdir -p "$stub_dir"
	: >"$stub_dir/calls.log"
	echo 1 >"$stub_dir/revision"
	echo 0 >"$stub_dir/notes"
	comments_json 4 >"$stub_dir/comments.json"
	jq -n '[{member_type: "member", member_id: "m-1", squad_id: "squad-1"},
		{member_type: "member", member_id: "m-2", squad_id: "squad-1"},
		{member_type: "agent", member_id: "a-1", squad_id: "squad-1"}]' >"$stub_dir/members.json"
	printf '%s' "${1-}" >"$stub_dir/body.md"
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
body() { cat "$stub_dir/body.md"; }
expect_body() {
	printf '%s' "$1" >"$test_dir/expected.md"
	cmp -s "$test_dir/expected.md" "$stub_dir/body.md" || {
		diff "$test_dir/expected.md" "$stub_dir/body.md" >&2 || true
		fail "$2: 本文が期待と違います"
	}
}
expect_row() {
	body | grep -qxF -- "$1" || fail "$2: 行がありません: $1。本文: $(body)"
}
expect_no_row() {
	! body | grep -qxF -- "$1" || fail "$2: あってはならない行があります: $1"
}
stage_rows() { body | grep -cE '^\| (要件|設計|実装|レビュー|E2E|マージの判断) \|'; }
decision_rows() { body | grep -cE '^\| [0-9]+/[0-9]+ \|'; }
outside_section() {
	python3 -I - "$stub_dir/body.md" <<'PY'
import sys

lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
if lines and lines[0] == "## 今の状態":
    end = lines.index("| 日付 | 決めたこと | 決めた人 | 根拠 |") + 1
    while end < len(lines) and lines[end].startswith("|"):
        end += 1
    rest = lines[end:]
    if rest[:1] == [""] and rest[1:2] == ["| 回 | 日時 | 戻す前 | 戻した先 | 理由 | きっかけ |"]:
        end += 1
        while end < len(lines) and lines[end].startswith("|"):
            end += 1
    lines = lines[end:]
print("\n".join(x for x in lines if x.strip()))
PY
}
edit_body() {
	python3 -I - "$stub_dir/body.md" "$1" "$2" <<'PY'
import sys

path, old, new = sys.argv[1:]
text = open(path, encoding="utf-8").read()
assert text.count(old) == 1, old
open(path, "w", encoding="utf-8").write(text.replace(old, new))
PY
}
expect_ends_with() {
	[[ $(body) == *"$1" ]] || fail "$2: セクションの下の本文が変わっています。本文: $(body)"
}

BODY=$'説明の文。\n\n## 手順\n\n1. 作る\n2. 確認する\n'
EMPTY_TABLE=$'\n| 日付 | 決めたこと | 決めた人 | 根拠 |\n| --- | --- | --- | --- |'

reset "$BODY"
run stage "$TASK" 実装 ▶ 実装を始めた "$C1"
expect_status 0 'セクションがないとき起点から作る'
[[ $out == '今の状態: 書いた 16 行' ]] || fail "セクションを作る: 出力が違います: $out"
expect_body $'## 今の状態\n\n今の状態: 実装（エージェントの番）。人間がすること: なし\n\n| 工程 | 状態 | 結論 | 根拠 |\n| --- | --- | --- | --- |\n| 要件 | ⏭ | セクションを作る前（記録なし） |  |\n| 設計 | ⏭ | セクションを作る前（記録なし） |  |\n| 実装 | ▶ | 実装を始めた | [コメント](mention://comment/'"$C1"$') |\n| レビュー | — |  |  |\n| E2E | — |  |  |\n| マージの判断 | — |  |  |\n'"$EMPTY_TABLE"$'\n\n説明の文。\n\n## 手順\n\n1. 作る\n2. 確認する\n' 'セクションを作る'
expect_calls "multica issue update $TASK --description-file" 'セクションを作る: 本文を書く'
expect_calls '--description-base-revision 1' 'セクションを作る: 読んだバージョンを渡す'
expect_calls 'issue comment' 'セクションを作る: コメントの呼び出しはない' not

run stage "$TASK" 実装 ▶ 実装を始めた "$C1"
expect_status 0 '同じ書き込みの繰り返し'
[[ $out == '今の状態: 変わらない' ]] || fail "同じ書き込みの繰り返し: 出力が違います: $out"
[[ $(calls | grep -c 'issue update\|issue edit-description') == 1 ]] || fail "同じ書き込みの繰り返し: 2 回書いています: $(calls)"

run now "$TASK" --turn human --human 'マージの判断を頼む' --comment "$C2"
expect_status 0 '人間の番'
expect_row "今の状態: 実装（人間の番）。人間がすること: マージの判断を頼む（[依頼](mention://comment/$C2)）" '人間の番'
expect_calls 'issue update' 'セクションがあれば本文を書き換えない: 1 回目だけ'
[[ $(calls | grep -c 'issue update') == 1 && $(calls | grep -c 'issue edit-description') == 1 ]] || fail "セクションがあるとき edit-description でセクションだけを置き換えるはずです: $(calls)"
[[ $(outside_section) == $(printf '%s' "$BODY" | grep -v '^$') ]] || fail '人間の番: セクションの外が変わっています'

run now "$TASK" --turn agent
expect_status 0 'エージェントの番'
expect_row '今の状態: 実装（エージェントの番）。人間がすること: なし' 'エージェントの番'

run stage "$TASK" 実装 ✅ '実装を積んだ' "$PR"
expect_status 0 '実装が済み'
expect_row '今の状態: なし（エージェントの番）。人間がすること: なし' '実装が済み'
expect_row "| 実装 | ✅ | 実装を積んだ | [PR #90]($PR) |" '実装が済み'
run stage "$TASK" レビュー ▶ '1 回目を頼んだ' "$C2" --turn agent
expect_status 0 'レビューが始まる'
expect_row '今の状態: レビュー（エージェントの番）。人間がすること: なし' 'レビューが始まる'
run stage "$TASK" E2E ▶ 'QA を頼んだ' "$C2"
expect_row '今の状態: レビュー・E2E（エージェントの番）。人間がすること: なし' 'レビューと E2E が並ぶ'
run stage "$TASK" レビュー ✅ '1 回目で通った' "$C3"
run stage "$TASK" E2E ✅ '通った' "$C3"
run stage "$TASK" マージの判断 ▶ 'マージを頼む' "$PR"
expect_row '今の状態: マージの判断（エージェントの番）。人間がすること: なし' '進む'
run now "$TASK" --turn human --human 'マージの判断' --comment "$C3" --stage マージの判断
expect_status 0 'マージの依頼'
[[ -z $out || $out == *'今の状態: 書いた'* ]] || fail "マージの依頼: 出力が違います: $out"
[[ $out != *'今の状態の工程が合わない'* ]] || fail "マージの依頼: マージの判断が ▶ のとき知らせてはいけません: $out"
expect_row "今の状態: マージの判断（人間の番）。人間がすること: マージの判断（[依頼](mention://comment/$C3)）" 'マージの依頼'

run stage "$TASK" 実装 ▶ 'コンフリクトを直す' "$C3" --turn agent --reason コンフリクト
expect_status 0 'マージ待ちからの直し'
expect_row '今の状態: 実装（エージェントの番）。人間がすること: なし' 'マージ待ちからの直し'
expect_row '| 実装 | ▶ | コンフリクトを直す | [コメント](mention://comment/'"$C3"') |' 'マージ待ちからの直し'
expect_row '| レビュー | — |  |  |' '戻ると後の工程が — に戻る'
expect_row '| E2E | — |  |  |' '戻ると後の工程が — に戻る'
expect_row '| マージの判断 | — |  |  |' '戻ると後の工程が — に戻る'
expect_row '| 要件 | ⏭ | セクションを作る前（記録なし） |  |' '戻っても前の工程は変えない'
[[ $(stage_rows) == 6 ]] || fail "工程の表が 6 行ではありません: $(stage_rows)"

run stage "$TASK" 設計 ▶ '設計を変える' "$C1" --turn agent --reason 設計を変える
expect_status 0 '設計へ戻る'
expect_row '今の状態: 設計（エージェントの番）。人間がすること: なし' '設計へ戻る'
for row in 実装 レビュー E2E マージの判断; do
	expect_row "| $row | — |  |  |" "設計へ戻ると ${row} が — に戻る"
done
run stage "$TASK" 要件 ▶ '設計から戻った' "$C1" --turn agent --reason 要件が足りない
for row in 設計 実装 レビュー E2E マージの判断; do
	expect_row "| $row | — |  |  |" "要件へ戻ると ${row} が — に戻る"
done
expect_row '今の状態: 要件（エージェントの番）。人間がすること: なし' '要件へ戻る'
[[ $(outside_section) == $(printf '%s' "$BODY" | grep -v '^$') ]] || fail '工程の移り: セクションの外が変わっています'

reset "$BODY"
run stage "$TASK" 設計 ▶
expect_status 0 '設計を起点に作る'
expect_row '| 要件 | ⏭ | セクションを作る前（記録なし） |  |' '設計を起点に作る: 要件は ▶ にならない'
expect_row '| 設計 | ▶ |  |  |' '設計を起点に作る'
run stage "$TASK" 設計 ⏭ '短縮フローの設計は飛ばす'
expect_status 0 '短縮フロー: 設計を飛ばす'
run stage "$TASK" 実装 ▶ 実装を始めた "$C1"
expect_status 0 '短縮フロー: 実装へ移る'
expect_row '| 設計 | ⏭ | 短縮フローの設計は飛ばす |  |' '短縮フロー: 設計は ⏭ のまま'
expect_row '| 実装 | ▶ | 実装を始めた | [コメント](mention://comment/'"$C1"') |' '短縮フロー: 実装が ▶'
expect_row '今の状態: 実装（エージェントの番）。人間がすること: なし' '短縮フロー: 行は実装'
reset "$BODY"
run now "$TASK" --turn human --human '合意の確認' --comment "$C1" --stage 要件
expect_status 0 '要件を起点に人間の番で作る'
expect_row '| 要件 | ▶ |  |  |' '要件を起点に作る'
expect_row "今の状態: 要件（人間の番）。人間がすること: 合意の確認（[依頼](mention://comment/$C1)）" '要件を起点に人間の番で作る'
reset "$BODY"
run now "$TASK" --turn human --human 'マージの判断' --comment "$C1" --stage マージの判断
expect_status 0 'マージの判断を起点に作る'
[[ $out != *'今の状態の工程が合わない'* ]] || fail "マージの判断を起点に作る: 知らせてはいけません: $out"
expect_row '| 実装 | ⏭ | セクションを作る前（記録なし） |  |' 'マージの判断を起点に作る'
reset "$BODY"
run decision "$TASK" '合意した要件' 安藤 "$C2" --stage 設計
expect_status 0 '決めたことでセクションを作る'
expect_row '| 設計 | ▶ |  |  |' '決めたことでセクションを作る'
expect_row "| 7/14 | 合意した要件 | 安藤 | [返事](mention://comment/$C2) |" '決めたことでセクションを作る: 日付は根拠のコメントの日'
reset "$BODY"
run now "$TASK" --turn agent
expect_status 1 '--stage がない'
[[ $err == *'今の状態のセクションがない（--stage が要る）'* ]] || fail "--stage がない: 理由がありません: $err"
expect_calls 'issue update' '--stage がない: 何も書かない' not
expect_calls 'issue edit-description' '--stage がない: 何も書かない' not
expect_body "$BODY" '--stage がない'
reset "$BODY"
run decision "$TASK" '決めた' 安藤 "$C1"
expect_status 1 'decision に --stage がない'
expect_body "$BODY" 'decision に --stage がない'

reset "$BODY"
run stage "$TASK" 実装 ▶
TZ=Asia/Tokyo run decision "$TASK" '日本時間の日付' 安藤 "$C2"
TZ=Asia/Tokyo "$script" decision "$TASK" '日本時間の日付' 安藤 "$C2" >/dev/null
expect_row "| 7/15 | 日本時間の日付 | 安藤 | [返事](mention://comment/$C2) |" '日付はホストの時刻帯'
run decision "$TASK" '日付の置き換え' 安藤 "$C2"
[[ $(decision_rows) == 1 ]] || fail "同じ根拠の決めたことは置き換わるはずです: $(decision_rows) 行"
expect_row "| 7/14 | 日付の置き換え | 安藤 | [返事](mention://comment/$C2) |" '同じ根拠の置き換え'
run decision "$TASK" '別の決めたこと' 安藤 "$C1"
[[ $(decision_rows) == 2 ]] || fail "別の根拠は 1 行足すはずです: $(decision_rows) 行"
run decision "$TASK" '根拠がない' 安藤 "$C4"
expect_status 1 '根拠のコメントがない'
[[ $(decision_rows) == 2 ]] || fail '根拠のコメントがないとき行を足してはいけません'

reset "$BODY"
comments_json 40 >"$stub_dir/comments.json"
run stage "$TASK" 実装 ▶
for n in $(seq 0 29); do
	id=$(printf 'bbbbbbbb-0000-4000-8000-%012d' "$((n + 4))")
	run decision "$TASK" "決めたこと ${n}" 安藤 "$id"
	expect_status 0 "決めたこと ${n}"
	case $n in
	23) [[ $out != *目安* ]] || fail "決めたことが 24 件のとき、まだ知らせてはいけません: $out" ;;
	24) [[ $out == *$'今の状態の行数: 41（目安 40 を超えた）'* ]] || fail "決めたことが 25 件で知らせます: $out" ;;
	esac
done
[[ $(decision_rows) == 30 ]] || fail "決めたことが 30 件で行が消えています: $(decision_rows)"
[[ $out == *'今の状態: 書いた 46 行'* && $out == *'今の状態の行数: 46（目安 40 を超えた）'* ]] || fail "30 件の出力: $out"
[[ $(stage_rows) == 6 ]] || fail '30 件でも工程の表は 6 行です'
[[ $(outside_section) == $(printf '%s' "$BODY" | grep -v '^$') ]] || fail '30 件: セクションの外が変わっています'

for count in 20 120; do
	reset "$BODY"
	comments_json "$count" >"$stub_dir/comments.json"
	run stage "$TASK" 要件 ▶
	for n in $(seq 0 4); do
		run stage "$TASK" レビュー ▶ "${n} 回目" "$C1"
		run decision "$TASK" "決めたこと ${n}" 安藤 "$(jq -r ".[$((n + 3))].id" "$stub_dir/comments.json")"
		expect_status 0 "コメント ${count} 件の決めたこと ${n}"
	done
	[[ $(stage_rows) == 6 ]] || fail "コメント ${count} 件で工程の表が 6 行ではありません: $(stage_rows)"
	[[ $(decision_rows) == 5 ]] || fail "コメント ${count} 件で決めたことが 5 行ではありません: $(decision_rows)"
done

reset "$BODY"
touch "$stub_dir/conflict-once"
run stage "$TASK" 実装 ▶
expect_status 0 '作るときの重なり'
[[ $(calls | grep -c 'issue update') == 2 ]] || fail "作るときの重なり: 読み直して書き直すはずです: $(calls)"
body | grep -qF '人間が同時に足した行。' || fail '作るときの重なり: 人間が足した行が消えています'
expect_row '| 実装 | ▶ |  |  |' '作るときの重なり'
rm -f "$stub_dir/conflict-once" "$stub_dir/conflicted"
touch "$stub_dir/conflict-once"
run now "$TASK" --turn human --human '確認' --comment "$C1"
expect_status 0 '置き換えるときの重なり'
[[ $(calls | grep -c 'issue edit-description') == 2 ]] || fail "置き換えるときの重なり: 読み直して書き直すはずです: $(calls)"
body | grep -qF '人間が同時に足した行。' || fail '置き換えるときの重なり: 人間が足した行が消えています'
touch "$stub_dir/conflict-always"
run now "$TASK" --turn agent
expect_status 1 '重なりが続く'
[[ $(calls | grep -c 'issue edit-description') == 5 ]] || fail "重なりは 3 回までです: $(calls)"
[[ $err == *'3 回'* ]] || fail "重なりが続く: 理由がありません: $err"
reset "$BODY"
touch "$stub_dir/conflict-always"
run stage "$TASK" 実装 ▶
expect_status 1 '作るときの重なりが続く'
[[ $(calls | grep -c 'issue update') == 3 ]] || fail "作るときの重なりは 3 回までです: $(calls)"

reset "$BODY"
touch "$stub_dir/get-fail"
run stage "$TASK" 実装 ▶
expect_status 1 '読めない'
expect_calls 'issue update' '読めない: 書かない' not

bad() {
	local name=$1
	shift
	reset "$BODY"
	run "$@"
	expect_status 2 "$name"
	[[ -n $err ]] || fail "${name}: 標準エラーに理由がありません"
	expect_calls 'issue update' "${name}: 何も書かない" not
	expect_calls 'issue edit-description' "${name}: 何も書かない" not
	expect_calls 'issue comment add' "${name}: 何も投稿しない" not
	expect_body "$BODY" "$name"
}
bad '引数なし'
bad '知らない副命令' frob "$TASK"
bad 'show の余分な指定' show "$TASK" --turn agent
bad 'now に --turn がない' now "$TASK"
bad 'now の --turn が不明' now "$TASK" --turn robot
bad 'now human に --human がない' now "$TASK" --turn human --comment "$C1"
bad 'now human に --comment がない' now "$TASK" --turn human --human 確認
bad 'now agent に --human' now "$TASK" --turn agent --human 確認
bad 'now の --stage が不明' now "$TASK" --turn agent --stage 企画
bad 'now のコメントの ID の形' now "$TASK" --turn human --human 確認 --comment c-1
bad '縦線' now "$TASK" --turn human --human 'a | b' --comment "$C1" --stage 実装
bad '改行' now "$TASK" --turn human --human $'a\nb' --comment "$C1" --stage 実装
bad '囲みの記号 ``` ' now "$TASK" --turn human --human 'a ``` b' --comment "$C1" --stage 実装
bad '囲みの記号 ~~~' now "$TASK" --turn human --human 'a ~~~ b' --comment "$C1" --stage 実装
bad '見出しで始まる文' stage "$TASK" 実装 ▶ '## 見出し'
bad 'メンションのリンク' stage "$TASK" 実装 ▶ '[@x](mention://agent/1)'
bad '結論が 101 字' stage "$TASK" 実装 ▶ "$(printf 'あ%.0s' $(seq 1 101))"
bad '決めたことが 101 字' decision "$TASK" "$(printf 'あ%.0s' $(seq 1 101))" 安藤 "$C1" --stage 実装
bad '前後の空白' stage "$TASK" 実装 ▶ ' 結論'
bad 'stage の工程が不明' stage "$TASK" 企画 ▶
bad 'stage の記号が不明' stage "$TASK" 実装 ○
bad 'stage の根拠が許可されないリポジトリ' stage "$TASK" 実装 ▶ 結論 https://github.com/other/repo/pull/1
bad 'stage の根拠が PR でない' stage "$TASK" 実装 ▶ 結論 https://example.com/x
bad 'stage の根拠の形' stage "$TASK" 実装 ▶ 結論 c-1
bad 'stage に --stage' stage "$TASK" 実装 ▶ --stage 実装
bad 'stage の --turn が human' stage "$TASK" 実装 ▶ --turn human
bad 'stage の引数が多い' stage "$TASK" 実装 ▶ 結論 "$C1" 余分
bad '理由が 201 字' stage "$TASK" 実装 ▶ 結論 "$C1" --reason "$(printf 'あ%.0s' $(seq 1 201))"
bad '理由が空' stage "$TASK" 実装 ▶ 結論 "$C1" --reason ''
bad '理由が縦棒' stage "$TASK" 実装 ▶ 結論 "$C1" --reason 'a|b'
bad '理由が改行' stage "$TASK" 実装 ▶ 結論 "$C1" --reason $'a\nb'
bad '理由のメンション' stage "$TASK" 実装 ▶ 結論 "$C1" --reason '[@x](mention://agent/1)'
bad '▶ でない工程に理由' stage "$TASK" 実装 ✅ 結論 "$C1" --reason 理由
bad '理由が 2 つ' stage "$TASK" 実装 ▶ 結論 "$C1" --reason 理由 --reason 理由
bad 'decision に理由' decision "$TASK" 決めた 安藤 "$C1" --reason 理由
bad 'returns のタスクがない' returns
bad 'returns に --turn' returns "$TASK" --turn agent
bad 'returns の --output が不明' returns "$TASK" --output yaml
bad 'show に --output' show "$TASK" --output json
bad 'decision の根拠の形' decision "$TASK" 決めた 安藤 c-1 --stage 実装
bad 'decision の決めた人が空' decision "$TASK" 決めた '' "$C1" --stage 実装
bad 'decision の --stage が不明' decision "$TASK" 決めた 安藤 "$C1" --stage 企画
bad '指定の繰り返し' now "$TASK" --turn agent --turn agent
bad '値のない指定' now "$TASK" --turn

run check 実装 '確認してください'
expect_status 0 'check'
[[ -z $out && -z $err ]] || fail "check: 何も出さないはずです: $out / $err"
[[ ! -s $stub_dir/calls.log ]] || fail "check: CLI を呼んでいます: $(calls)"
run check 企画 '確認してください'
expect_status 2 'check の工程'
run check 実装 'a | b'
expect_status 2 'check の文'
run check 実装 ''
expect_status 2 'check の文が空'

reset "$BODY"
run show "$TASK"
expect_status 1 'セクションがない show'
[[ $out == '' && $err == *'今の状態のセクションがない'* ]] || fail "セクションがない show: 出力が違います: $out / $err"
run stage "$TASK" 実装 ▶
run show "$TASK"
expect_status 0 'show'
[[ $out == *'## 今の状態'* && $out == *'今の状態: 16 行'* ]] || fail "show: セクションと行数が出るはずです: $out"
[[ $out != *'説明の文。'* ]] || fail 'show: セクションの外を出してはいけません'

reset $'## 今の状態\n\nここは人間が書いたセクションで、目印がない。\n\n## 手順\n\n本文\n'
run stage "$TASK" 実装 ▶
expect_status 0 '目印のないセクション（先頭）'
[[ $out == '今の状態: 書いた 16 行' && $out != *作り直した* ]] || fail "目印のないセクション（先頭）: 作り直してはいけません: $out"
[[ $(body | grep -c '^## 今の状態$') == 2 ]] || fail '目印のないセクション（先頭）: セクションが本文に残るはずです'
[[ $(body | head -n 1) == '## 今の状態' && $(body | sed -n 3p) == '今の状態: 実装（エージェントの番）。人間がすること: なし' ]] || fail '目印のないセクション（先頭）: セクションが先頭に新しく作られるはずです'
body | grep -qxF 'ここは人間が書いたセクションで、目印がない。' || fail '目印のないセクション（先頭）: 本文が消えています'
expect_calls 'issue comment add' '目印のないセクション（先頭）: 添付しない' not
run now "$TASK" --turn agent
[[ $(body | grep -c '^## 今の状態$') == 2 ]] || fail '目印のないセクション（先頭）: 2 回目もセクションが残るはずです'
body | grep -qxF 'ここは人間が書いたセクションで、目印がない。' || fail '目印のないセクション（先頭）: 2 回目で本文が消えています'

reset $'説明の文。\n\n## 今の状態\n\n途中にある、目印のないセクション。\n\n## 手順\n\n本文\n'
run stage "$TASK" 実装 ▶
expect_status 0 '目印のないセクション（途中）'
[[ $out != *作り直した* ]] || fail "目印のないセクション（途中）: 作り直してはいけません: $out"
[[ $(body | head -n 1) == '## 今の状態' ]] || fail '目印のないセクション（途中）: セクションが先頭に作られるはずです'
body | grep -qxF '途中にある、目印のないセクション。' || fail '目印のないセクション（途中）: 本文が消えています'
[[ $(outside_section) == $(printf '説明の文。\n## 今の状態\n途中にある、目印のないセクション。\n## 手順\n本文') ]] || fail '目印のないセクション（途中）: ほかの本文が変わっています'
expect_calls 'issue comment add' '目印のないセクション（途中）: 添付しない' not

reset "$BODY"
run stage "$TASK" 実装 ▶ 結論 "$C1"
python3 -I - "$stub_dir/body.md" "$C2" <<'PY'
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()
text = text.replace("| 設計 | ⏭ | セクションを作る前（記録なし） |  |", "| 設計 | ✅ | 確認が通った | 壊れた根拠 |")
text = text.replace("| E2E | — |  |  |", "| E2E | 謎 |  |  |")
text = text.replace("| 日付 | 決めたこと | 決めた人 | 根拠 |\n| --- | --- | --- | --- |", "| 日付 | 決めたこと | 決めた人 | 根拠 |\n| --- | --- | --- | --- |\n| 7/9 | 読める決めたこと | 安藤 | [返事](mention://comment/" + sys.argv[2] + ") |\n| いつか | 読めない行 | 安藤 | x |")
text = text.replace("説明の文。", "説明の文。\n\n人間がセクションに書いた文。".replace("人間がセクションに書いた文。", "説明の続き。"))
open(path, "w", encoding="utf-8").write(text)
PY
cp "$stub_dir/body.md" "$test_dir/malformed.md"
before_outside=$(printf '説明の文。\n説明の続き。\n## 手順\n1. 作る\n2. 確認する')
run now "$TASK" --turn agent
expect_status 0 '形の合わないセクションの作り直し'
[[ $out == *"今の状態のセクションを作り直した（前のセクション: ${NOTE1}）"* ]] || fail "作り直し: 知らせがありません: $out"
[[ $out == *'今の状態: 書いた 17 行'* ]] || fail "作り直し: 行数が違います: $out"
[[ $(<"$stub_dir/note-1.md") == '作り直す前の今の状態のセクションを添付した' ]] || fail '作り直し: コメントの本文が違います'
grep -qF '読めない行' "$stub_dir/attachment-1" || fail '作り直し: 前のセクションが添付されていません'
grep -qF '壊れた根拠' "$stub_dir/attachment-1" || fail '作り直し: 前のセクションが添付されていません（根拠）'
! grep -qF '壊れた根拠' "$stub_dir/note-1.md" || fail '作り直し: 前のセクションを本文に写しています'
body | grep -qF '壊れた根拠' && fail '作り直し: 前のセクションが本文に残っています'
expect_row '| 設計 | — |  |  |' '作り直し: 根拠が読めない行は引き継がず — に戻す'
expect_row '| 実装 | ▶ | 結論 | [コメント](mention://comment/'"$C1"') |' '作り直し: 読めた行の引き継ぎ'
expect_row '| E2E | — |  |  |' '作り直し: 読めない行は — に戻す'
expect_row "| 7/9 | 読める決めたこと | 安藤 | [返事](mention://comment/$C2) |" '作り直し: 読めた決めたことの引き継ぎ'
[[ $(decision_rows) == 1 ]] || fail "作り直し: 読めない決めたことを引き継いでいます: $(decision_rows)"
[[ $(stage_rows) == 6 ]] || fail '作り直し: 工程の表が 6 行ではありません'
[[ $(outside_section) == "$before_outside" ]] || fail '作り直し: セクションの外が変わっています'
[[ $(calls | grep -c 'issue update') == 1 ]] || fail "作り直し（先頭）: edit-description でセクションだけを置き換えるはずです: $(calls)"
expect_calls 'issue edit-description' '作り直し（先頭）: edit-description を呼ぶ'
run now "$TASK" --turn agent
expect_status 0 '2 回目'
[[ $out == '今の状態: 変わらない' ]] || fail "作り直しのあと 2 回目は作り直さない: $out"
[[ $(<"$stub_dir/notes") == 1 ]] || fail '作り直しのあと 2 回目は投稿しない'

reset "$BODY"
run stage "$TASK" 実装 ▶ 結論 "$C1"
python3 -I - "$stub_dir/body.md" <<'PY'
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()
end = text.index("\n説明の文。")
section = text[:end].rstrip("\n")
rest = text[end:].lstrip("\n")
head, tail = rest.split("## 手順", 1)
open(path, "w", encoding="utf-8").write(head + "\n" + "## 手順" + tail.split("\n\n", 1)[0] + "\n\n" + section + "\n\n末尾の文。\n")
PY
[[ $(body | head -n 1) == '説明の文。' ]] || fail 'ずれたセクションの用意に失敗しました'
before_outside=$(printf '説明の文。\n## 手順\n末尾の文。')
run now "$TASK" --turn human --human '確認' --comment "$C3"
expect_status 0 'ずれたセクション'
[[ $out == *"今の状態のセクションを作り直した（前のセクション: ${NOTE1}）"* ]] || fail "ずれたセクション: 知らせがありません: $out"
[[ $(body | head -n 1) == '## 今の状態' ]] || fail 'ずれたセクション: 先頭に移るはずです'
[[ $(body | grep -c '^## 今の状態$') == 1 ]] || fail 'ずれたセクション: 元のセクションが残っています'
expect_row '| 実装 | ▶ | 結論 | [コメント](mention://comment/'"$C1"') |' 'ずれたセクション: 読めた行の引き継ぎ'
expect_row "今の状態: 実装（人間の番）。人間がすること: 確認（[依頼](mention://comment/$C3)）" 'ずれたセクション: 書き換えを当てる'
body | grep -qxF '末尾の文。' || fail 'ずれたセクション: 本文が消えています'
[[ $(outside_section) == "$before_outside" ]] || fail 'ずれたセクション: セクションの外が変わっています'
grep -qF '| 実装 | ▶ | 結論 |' "$stub_dir/attachment-1" || fail 'ずれたセクション: 前のセクションが添付されていません'
expect_calls 'issue update' 'ずれたセクション: 本文を書き直す'
run now "$TASK" --turn human --human '確認' --comment "$C3"
[[ $out == '今の状態: 変わらない' ]] || fail "ずれたセクション: 2 回目は作り直さない: $out"

reset "$BODY"
run stage "$TASK" 実装 ▶
python3 -I - "$stub_dir/body.md" <<'PY'
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read()
end = text.index("\n説明の文。")
section = text[:end].rstrip("\n")
open(path, "w", encoding="utf-8").write("説明の文。\n\n" + section + "\n\n## 手順\n\n本文\n\n" + section.replace("実装 | ▶", "実装 | ✅") + "\n")
PY
run now "$TASK" --turn agent
expect_status 0 'セクションが 2 つ'
[[ $(body | head -n 1) == '## 今の状態' ]] || fail 'セクションが 2 つ: 先頭に近いセクションを使うはずです'
[[ $(body | grep -c '^## 今の状態$') == 2 ]] || fail 'セクションが 2 つ: ほかのセクションは本文に残るはずです'
body | grep -qxF '| 実装 | ✅ |  |  |' || fail 'セクションが 2 つ: 2 つ目のセクションは本文に残るはずです'

reset "$BODY"
run stage "$TASK" 実装 ▶
sed -i.bak 's/^| 設計 | ⏭ | セクションを作る前（記録なし） |  |$/| 設計 | ⏭ | セクションを作る前（記録なし） | [PR #1](https:\/\/github.com\/other\/repo\/pull\/1) |/' "$stub_dir/body.md"
rm -f "$stub_dir/body.md.bak"
run now "$TASK" --turn agent
expect_status 0 '許可されないリポジトリの根拠'
[[ $out == *作り直した* ]] || fail "許可されないリポジトリの根拠の行は形が合わず作り直すはずです: $out"
expect_row '| 設計 | — |  |  |' '許可されないリポジトリの根拠の行は引き継がず — に戻す'

for malformed_line in '今の状態: 実装（人間の番）。人間がすること: 確認してください' '今の状態: 実装（エージェントの番）。人間がすること: 確認してください' "今の状態: 実装（人間の番）。人間がすること: なし（[依頼](mention://comment/$C1)）"; do
	reset "$BODY"
	run stage "$TASK" 実装 ▶
	python3 -I - "$stub_dir/body.md" "$malformed_line" <<'PY'
import sys

path = sys.argv[1]
lines = open(path, encoding="utf-8").read().split("\n")
lines = [sys.argv[2] if x.startswith("今の状態: ") else x for x in lines]
open(path, "w", encoding="utf-8").write("\n".join(lines))
PY
	run now "$TASK" --turn agent
	expect_status 0 "状態の行が形と合わない: $malformed_line"
	[[ $out == *作り直した* ]] || fail "状態の行が形と合わないセクションは作り直すはずです: $malformed_line: $out"
	grep -qF "$malformed_line" "$stub_dir/attachment-1" || fail "状態の行が形と合わない: 前のセクションが添付されていません: $malformed_line"
	expect_row '今の状態: 実装（エージェントの番）。人間がすること: なし' "状態の行が形と合わない: 作り直した行: $malformed_line"
done

reset "$BODY"
run stage "$TASK" 実装 ▶
printf '%s' "$(body)" | sed 's/^## 今の状態$/## 今の状態\r/' >"$test_dir/crlf.md"
cp "$test_dir/crlf.md" "$stub_dir/body.md"
run now "$TASK" --turn human --human '確認' --comment "$C1"
expect_status 0 'CRLF の本文'
[[ $out != *作り直した* ]] || fail "CRLF の本文: 作り直してはいけません: $out"
expect_row "今の状態: 実装（人間の番）。人間がすること: 確認（[依頼](mention://comment/$C1)）" 'CRLF の本文'

reset "$BODY"
run stage "$TASK" 要件 ▶
touch "$stub_dir/note-fail"
python3 -I - "$stub_dir/body.md" <<'PY'
import sys

path = sys.argv[1]
text = open(path, encoding="utf-8").read().replace("| 実装 | — |  |  |", "| 実装 | 謎 |  |  |")
open(path, "w", encoding="utf-8").write(text)
PY
cp "$stub_dir/body.md" "$test_dir/before-note-fail.md"
run now "$TASK" --turn agent
expect_status 1 '添付のコメントを投稿できない'
cmp -s "$test_dir/before-note-fail.md" "$stub_dir/body.md" || fail '添付のコメントを投稿できないとき、本文を書いてはいけません'

reset $'## 今の状態\n\n今の状態: 要件\n\n## 手順\n'
run now "$TASK" --turn agent
expect_status 1 '読める行も起点もない'
[[ $err == *'何も書かない'* ]] || fail "読める行も起点もない: 理由がありません: $err"
[[ $(<"$stub_dir/notes") == 0 ]] || fail '読める行も起点もないとき、コメントを投稿してはいけません'
expect_calls 'issue edit-description' '読める行も起点もない: 何も書かない' not
run now "$TASK" --turn agent --stage レビュー
expect_status 0 '読める行がなければ起点を使う'
expect_row '| レビュー | ▶ |  |  |' '読める行がなければ起点を使う'
expect_row '| 設計 | ⏭ | セクションを作る前（記録なし） |  |' '読める行がなければ起点を使う'

reset "$BODY"
run stage "$TASK" 実装 ▶
run stage "$TASK" 実装 ✅ 積んだ "$PR"
run now "$TASK" --turn human --human 'マージの判断' --comment "$C1" --stage マージの判断
expect_status 0 'マージの依頼の手順を飛ばす'
[[ $out == *'今の状態の工程が合わない: マージの判断が ▶ でない（表は なし）'* ]] || fail "手順を飛ばしたとき知らせます: $out"
expect_row "今の状態: なし（人間の番）。人間がすること: マージの判断（[依頼](mention://comment/$C1)）" '手順を飛ばしても書く'
run now "$TASK" --turn human --human '確認' --comment "$C1" --stage レビュー
[[ $out != *'今の状態の工程が合わない'* ]] || fail "ほかの工程の --stage は照らしません: $out"
run stage "$TASK" レビュー ⏭ '回し直さない' "$C1"
run stage "$TASK" E2E ⏭ '回し直さない' "$C1"
run stage "$TASK" マージの判断 ▶ マージを頼む "$PR"
expect_row '今の状態: マージの判断（人間の番）。人間がすること: 確認（[依頼](mention://comment/'"$C1"')）' '手で書くマージの依頼の並び'
run now "$TASK" --turn human --human 'マージの判断' --comment "$C2" --stage マージの判断
[[ $out != *'今の状態の工程が合わない'* ]] || fail "並びを守ったとき知らせてはいけません: $out"
expect_row "今の状態: マージの判断（人間の番）。人間がすること: マージの判断（[依頼](mention://comment/$C2)）" '手で書くマージの依頼のあと'
[[ $(body | grep -cE '^\| (要件|設計|実装|レビュー|E2E|マージの判断) \| ▶ ') == 1 ]] || fail '手で書くマージの依頼のあと、▶ の工程はマージの判断だけのはずです'
run stage "$TASK" 実装 ▶ '人間の直しを受けた' "$C3" --turn agent --reason 人間の直し
expect_row '今の状態: 実装（エージェントの番）。人間がすること: なし' 'マージの依頼のあとの直し'
expect_row '| マージの判断 | — |  |  |' 'マージの依頼のあとの直し'

calls | grep -qE 'delete|issue update .*--description (-|[^-])' && fail "削除や本文の全置き換えの呼び出しがあります: $(calls)" || true
chain=(要件 設計 実装 レビュー E2E マージの判断)
reset "$BODY"
for ((i = 0; i < ${#chain[@]}; i++)); do
	step=${chain[i]}
	run stage "$TASK" "$step" ▶ 始めた "$C1" --turn agent
	expect_status 0 "進む: $step"
	expect_row "今の状態: ${step}（エージェントの番）。人間がすること: なし" "進む: $step"
	for ((j = i + 1; j < ${#chain[@]}; j++)); do
		expect_row "| ${chain[j]} | — |  |  |" "進む: ${step} の後の ${chain[j]} は —"
	done
	run stage "$TASK" "$step" ✅ 済んだ "$C2"
	expect_status 0 "済む: $step"
done

post_merge_request() {
	printf '%s\n' 'マージの判断を頼みます。' >"$test_dir/post.md"
	status=0
	"$root/common/monitor/squad-task-post" "$TASK" --status in_review --content-file "$test_dir/post.md" \
		--human 'マージの判断' --stage マージの判断 >"$test_dir/out" 2>"$test_dir/err" || status=$?
	out=$(<"$test_dir/out")
	err=$(<"$test_dir/err")
}
merge_row="今の状態: マージの判断（人間の番）。人間がすること: マージの判断（[依頼](mention://comment/$NOTE1)）"

reset "$BODY"
run stage "$TASK" 実装 ▶
run stage "$TASK" 実装 ✅ 積んだ "$PR"
run stage "$TASK" レビュー ⏭ '回し直さない' "$C1"
run stage "$TASK" E2E ⏭ '回し直さない' "$C1"
run stage "$TASK" マージの判断 ▶ マージを頼む "$PR"
post_merge_request
expect_status 0 '投稿でマージを頼む'
[[ $out != *'今の状態の工程が合わない'* ]] || fail "投稿でマージを頼む: 知らせてはいけません: $out"
expect_row "$merge_row" '投稿でマージを頼む'
[[ $(body | grep -cE '^\| (要件|設計|実装|レビュー|E2E|マージの判断) \| ▶ ') == 1 ]] || fail '投稿でマージを頼む: ▶ の工程はマージの判断だけのはずです'
expect_row "| マージの判断 | ▶ | マージを頼む | [PR #90]($PR) |" '投稿でマージを頼む'
expect_calls "multica issue status $TASK in_review" '投稿でマージを頼む'

reset "$BODY"
run stage "$TASK" 実装 ▶
run stage "$TASK" 実装 ✅ 積んだ "$PR"
post_merge_request
expect_status 0 '並びを飛ばして投稿でマージを頼む'
[[ $out == *'今の状態の工程が合わない'* ]] || fail "並びを飛ばして投稿でマージを頼む: 知らせます: $out / $err"
[[ $(<"$stub_dir/notes") == 1 ]] || fail '並びを飛ばして投稿でマージを頼む: 投稿は通るはずです'
expect_calls "multica issue status $TASK in_review" '並びを飛ばして投稿でマージを頼む'

shapes=(
	$'文だけの本文。\n二行目。'
	$'文。\n\n| a | b |\n| --- | --- |\n| 1 | 2 |'
	$'前の文。\n\n| a | b |\n| --- | --- |\n\n## 手順\n\n本文'
	$'### 小見出し\n\n| a | b |\n| --- | --- |'
	$'```\n| 囲みの中 |\n```\n\n後の文。'
	$'| a | b |\n| --- | --- |\n| 1 | 2 |'
	$'今の状態: 手で書いた行\n\n後の文。'
	$'| 工程 | 状態 | 結論 | 根拠 |\n| --- | --- | --- | --- |\n| 要件 | 手で書いた |  |  |'
	$'| 日付 | 決めたこと | 決めた人 | 根拠 |\n| --- | --- | --- | --- |\n| いつか | 手で書いた | 誰か | x |'
)
for shape in "${shapes[@]}"; do
	reset "$shape"
	run stage "$TASK" 実装 ▶
	expect_status 0 "本文の形: セクションを作る: $shape"
	expect_ends_with $'\n\n'"$shape" "本文の形: セクションを作る: $shape"
	run now "$TASK" --turn human --human '確認' --comment "$C1"
	expect_status 0 "本文の形: もう一度書く: $shape"
	[[ $out != *作り直した* && $(<"$stub_dir/notes") == 0 ]] || fail "本文の形: 2 回目を作り直しています: $shape: $out"
	expect_ends_with $'\n\n'"$shape" "本文の形: もう一度書く: $shape"
done

BELOW=$'セクションのすぐ下の文。\n\n| a | b |\n| --- | --- |\n| 1 | 2 |'
reset "$BELOW"
run stage "$TASK" 実装 ▶
edit_body $'\n\nセクションのすぐ下の文。' $'\nセクションのすぐ下の文。'
run now "$TASK" --turn human --human '確認' --comment "$C1"
expect_status 0 'セクションのすぐ下: 上書き'
[[ $out != *作り直した* ]] || fail "セクションのすぐ下: 上書きで作り直しています: $out"
expect_ends_with $'\n'"$BELOW" 'セクションのすぐ下: 上書き'
edit_body '| 実装 | ▶ |  |  |' '| 実装 | 謎 |  |  |'
run now "$TASK" --turn agent --stage 実装
expect_status 0 'セクションのすぐ下: 作り直し'
[[ $out == *作り直した* ]] || fail "セクションのすぐ下: 作り直すはずです: $out"
expect_ends_with $'\n'"$BELOW" 'セクションのすぐ下: 作り直し'

reset ''
run stage "$TASK" 実装 ▶
section=$(body)
printf '前の文。\n\n%s\n\n%s' "$section" "$BELOW" >"$stub_dir/body.md"
run now "$TASK" --turn agent
expect_status 0 'セクションのすぐ下: ずれたセクションの移動'
[[ $(body | head -n 1) == '## 今の状態' ]] || fail 'セクションのすぐ下: ずれたセクションは先頭に移るはずです'
expect_ends_with $'\n\n前の文。\n\n'"$BELOW" 'セクションのすぐ下: ずれたセクションの移動'

insert_between() {
	reset "$BODY"
	run stage "$TASK" 実装 ▶
	edit_body "$1" "$2"
	tail_text=$(body)
	tail_text=${tail_text#*"${3}"}
	tail_text=$3$tail_text
	run now "$TASK" --turn agent --stage 実装
	expect_status 0 "$4"
	[[ $out == *作り直した* ]] || fail "$4: 作り直すはずです: $out"
	expect_ends_with $'\n'"$tail_text" "$4"
	run now "$TASK" --turn agent
	[[ $out == '今の状態: 変わらない' ]] || fail "$4: 2 回目は作り直さない: $out"
}
insert_between $'なし\n\n| 工程 |' $'なし\n\n足した文。\n\n| 工程 |' '足した文。' '状態の行と工程の表のあいだの文'
insert_between $'| 要件 | ⏭ | セクションを作る前（記録なし） |  |\n' $'| 要件 | ⏭ | セクションを作る前（記録なし） |  |\n足した文。\n' '足した文。' '工程の表の行のあいだの文'
insert_between $'\n\n| 日付 |' $'\n\n足した文。\n\n| 日付 |' '足した文。' '工程の表と決めたことの表のあいだの文'
insert_between '| 工程 | 状態 | 結論 | 根拠 |' '| 工程 | 状態 | 結論 | メモ |' '| 工程 | 状態 | 結論 | メモ |' '工程の表の見出しの行を変えたセクション'
insert_between '| 日付 | 決めたこと | 決めた人 | 根拠 |' '| 日付 | 決めたこと | 決めた人 | メモ |' '| 日付 | 決めたこと | 決めた人 | メモ |' '決めたことの表の見出しの行を変えたセクション'
insert_between $'なし\n\n| 工程 | 状態 | 結論 | 根拠 |' $'なし\n| 工程 | 状態 | 結論 | メモ |' '| 工程 | 状態 | 結論 | メモ |' '状態の行のすぐ下が縦棒で始まる行'
expect_calls 'issue edit-description' '状態の行のすぐ下が縦棒で始まる行: edit-description で置き換える'

NEW_MARK='セクションを作る前（記録なし）'
OLD_MARK="$(python3 -I -c 'print(chr(0x7bc0))')を作る前（記録なし）"
swap_mark() {
	python3 -I - "$stub_dir/body.md" "$1" "$2" <<'PY'
import sys

path, old, new = sys.argv[1:]
text = open(path, encoding="utf-8").read()
assert old in text
open(path, "w", encoding="utf-8").write(text.replace(old, new))
PY
}
legacy_case() {
	local kind=$1
	shift
	reset "$BODY"
	run stage "$TASK" 実装 ▶ 実装を始めた "$C1"
	if [[ $kind == old ]]; then swap_mark "$NEW_MARK" "$OLD_MARK"; fi
	: >"$stub_dir/calls.log"
	run "$@"
	[[ $status == 0 ]] || fail "古い文言の本文: 終了コード ${status}: $out / $err"
	[[ $out != *作り直した* ]] || fail "古い文言の本文: 作り直してはいけません: $out"
	expect_calls 'issue comment add' '古い文言の本文: コメントを添付しない' not
	printf '%s\n' "$out" >"$test_dir/legacy-out"
}
legacy_case new stage "$TASK" レビュー ▶ '1 回目を頼んだ' "$C2" --turn agent
cp "$test_dir/legacy-out" "$test_dir/new-out"
cp "$stub_dir/body.md" "$test_dir/new-body.md"
legacy_case old stage "$TASK" レビュー ▶ '1 回目を頼んだ' "$C2" --turn agent
cmp -s "$test_dir/legacy-out" "$test_dir/new-out" || fail "古い文言の本文: 出力が新しい文言の本文と違います: $(<"$test_dir/legacy-out") / $(<"$test_dir/new-out")"
expect_row "| 要件 | ⏭ | $OLD_MARK |  |" '古い文言の本文: 古い行がそのまま残る'
expect_row "| 設計 | ⏭ | $OLD_MARK |  |" '古い文言の本文: 古い行がそのまま残る'
expect_no_row "| 要件 | ⏭ | $NEW_MARK |  |" '古い文言の本文: 古い行を書き換えない'
expect_row '| レビュー | ▶ | 1 回目を頼んだ | [コメント](mention://comment/'"$C2"') |' '古い文言の本文: 更新した工程の行は書く'
swap_mark "$OLD_MARK" "$NEW_MARK"
cmp -s "$stub_dir/body.md" "$test_dir/new-body.md" || fail '古い文言の本文: 古い行のほかが新しい文言の本文と違います'
reset "$BODY"
run stage "$TASK" 実装 ▶ 実装を始めた "$C1"
swap_mark "$NEW_MARK" "$OLD_MARK"
run show "$TASK"
expect_status 0 '古い文言の本文: show'
[[ $out == *"$OLD_MARK"* ]] || fail "古い文言の本文: show が古い行を出しません: $out"

return_rows() { body | grep -E '^\| [0-9]+ \| ' || true; }
expect_return() {
	return_rows | grep -qE "^\| $1 \| [0-9]+/[0-9]+ [0-9]{2}:[0-9]{2} \| $2 \| $3 \| $4 \| \[コメント\]\(mention://comment/$5\) \|$" ||
		fail "$6: 戻りの ${1} 回目の行が違います: $(return_rows)"
}
expect_return_count() {
	[[ $(return_rows | grep -c .) == "$1" ]] || fail "$2: 戻りの行は ${1} 行のはずです: $(return_rows)"
}
expect_unwritten() {
	[[ $(body) == "$1" ]] || fail "$2: 本文が変わっています: $(body)"
	expect_calls 'issue update' "$2" not
	expect_calls 'issue edit-description' "$2" not
}
RETURNS_HEAD='| 回 | 日時 | 戻す前 | 戻した先 | 理由 | きっかけ |'
RETURNS_TEXT=$'戻り: 2 回\n1 回目: レビュー → 実装。指摘が 2 件\n2 回目: レビュー → 実装。テストが足りない'

reset "$BODY"
run returns "$TASK"
expect_status 0 'セクションがないときの returns'
[[ $out == '戻り: 0 回' ]] || fail "セクションがないときの returns: $out"
run stage "$TASK" 実装 ▶
run stage "$TASK" 実装 ✅ 積んだ "$PR"
run stage "$TASK" レビュー ▶ '1 回目' "$C1" --reason '1 回目のレビューを頼んだ'
expect_status 0 '後ろの工程に --reason 付きで進む'
expect_no_row "$RETURNS_HEAD"
run returns "$TASK" --output json
[[ $(jq -c . <<<"$out") == '{"count":0,"returns":[]}' ]] || fail "戻りがないときの returns: $out"

before=$(body)
: >"$stub_dir/calls.log"
run stage "$TASK" 実装 ▶ 直す "$C2"
expect_status 1 '理由のない戻し'
[[ $err == *'--reason が要る'* ]] || fail "理由のない戻し: $err"
expect_unwritten "$before" '理由のない戻し'
run stage "$TASK" 実装 ▶ 直す "$PR" --reason 指摘
expect_status 1 '根拠がコメントの ID でない戻し'
expect_unwritten "$before" '根拠がコメントの ID でない戻し'
run stage "$TASK" 実装 ▶ --reason 指摘
expect_status 1 '根拠のない戻し'
expect_unwritten "$before" '根拠のない戻し'

run stage "$TASK" 実装 ▶ 直す "$C2" --turn agent --reason '指摘が 2 件'
expect_status 0 '1 回目の戻し'
expect_row "$RETURNS_HEAD" '1 回目の戻し'
expect_return 1 レビュー 実装 '指摘が 2 件' "$C2" '1 回目の戻し'
expect_row '| レビュー | — |  |  |' '1 回目の戻し: 後の工程は — に戻る'
first=$(body)
: >"$stub_dir/calls.log"
run stage "$TASK" 実装 ▶ 直す "$C2" --turn agent --reason '指摘が 2 件'
expect_status 0 '同じ戻しの 2 回目の呼び出し'
expect_unwritten "$first" '同じ戻しの 2 回目の呼び出し'
run stage "$TASK" 実装 ✅ 積んだ "$PR"
run stage "$TASK" レビュー ▶ '2 回目' "$C1"
advanced=$(body)
: >"$stub_dir/calls.log"
run stage "$TASK" 実装 ▶ 直す "$C2" --turn agent --reason '指摘が 2 件'
expect_status 0 '進んだあとの同じきっかけの戻し'
expect_unwritten "$advanced" '進んだあとの同じきっかけの戻し'
expect_return_count 1 '進んだあとの同じきっかけの戻し'
run stage "$TASK" 実装 ✅ 積んだ "$PR"
run stage "$TASK" レビュー ▶ '3 回目' "$C1"
run stage "$TASK" 実装 ▶ 直す "$C3" --turn agent --reason 'テストが足りない'
expect_status 0 '2 回目の戻し'
expect_return 2 レビュー 実装 'テストが足りない' "$C3" '2 回目の戻し'
run decision "$TASK" 戻しのあとに決めた 安藤 "$C1"
expect_status 0 '戻りの表があるときの決めたこと'
[[ $(body | grep -A2 -xF '| 日付 | 決めたこと | 決めた人 | 根拠 |' | tail -n 1) == *'| 戻しのあとに決めた | 安藤 |'* ]] ||
	fail "戻りの表があるときの決めたこと: 決めたことの表に入っていません: $(body)"
run stage "$TASK" 実装 ✅ 積んだ "$PR"
run stage "$TASK" レビュー ✅ 通った "$C1"
run stage "$TASK" E2E ▶ 'QA を頼んだ' "$C1"
run stage "$TASK" E2E ✅ 通った "$C1"
run stage "$TASK" マージの判断 ▶ マージを頼む "$PR"
expect_return_count 2 '後ろの工程を進めたあと'
expect_return 1 レビュー 実装 '指摘が 2 件' "$C2" '後ろの工程を進めたあと'
expect_return 2 レビュー 実装 'テストが足りない' "$C3" '後ろの工程を進めたあと'
[[ $(outside_section) == $(printf '%s' "$BODY" | grep -v '^$') ]] ||
	fail "戻りの表: セクションの外が変わっています: $(body)"

touch "$stub_dir/comments-fail"
: >"$stub_dir/calls.log"
advanced=$(body)
run returns "$TASK"
expect_status 0 'コメントを読めないときの returns'
[[ $out == "$RETURNS_TEXT" ]] || fail "コメントを読めないときの returns: $out"
run returns "$TASK" --output json
expect_status 0 'コメントを読めないときの returns の JSON'
[[ $(jq -r '.count, (.returns[] | "\(.turn) \(.from | join("・")) \(.to) \(.reason) \(.comment)")' <<<"$out") == \
	"2
1 レビュー 実装 指摘が 2 件 $C2
2 レビュー 実装 テストが足りない $C3" ]] || fail "returns の JSON: $out"
expect_unwritten "$advanced" 'returns は書かない'
expect_calls 'issue comment' 'returns はコメントを読まない' not
rm "$stub_dir/comments-fail"

edit_body '| 2 | ' '| 3 | '
broken=$(body)
: >"$stub_dir/calls.log"
run returns "$TASK"
expect_status 1 '回が連番でない表の returns'
[[ -z $out && $err == *'戻りの表が読めない'* ]] || fail "回が連番でない表の returns: $out / $err"
run stage "$TASK" 実装 ▶ 直す "$C4" --reason もう一度
expect_status 1 '読めない表があるときの戻し'
expect_unwritten "$broken" '読めない表があるときの戻し'
broken_rows=$(return_rows)
run stage "$TASK" マージの判断 ✅ 済んだ "$PR"
expect_status 0 '読めない表があるときの前へ進む書き込み'
[[ $(return_rows) == "$broken_rows" ]] || fail "読めない表は書き換えないはずです: $(return_rows)"
edit_body '| 3 | ' '| 2 | '
edit_body '| 回 | 日時 |' '| 回 | 日付 |'
run returns "$TASK"
expect_status 1 '見出しを書き換えた表の returns'
[[ -z $out && $err == *'戻りの表が読めない'* ]] || fail "見出しを書き換えた表の returns: $out / $err"

reset "$BODY"
run stage "$TASK" 実装 ▶
run stage "$TASK" 実装 ✅ 積んだ "$PR"
run stage "$TASK" レビュー ▶ '1 回目' "$C1"
run stage "$TASK" E2E ▶ 'QA を頼んだ' "$C1"
run stage "$TASK" 実装 ▶ 直す "$C2" --reason 両方の指摘
expect_status 0 '並行のレビューと E2E からの戻し'
expect_return_count 1 '並行のレビューと E2E からの戻し'
expect_return 1 'レビュー・E2E' 実装 両方の指摘 "$C2" '並行のレビューと E2E からの戻し'
printf '前に足した文。\n\n%s' "$(body)" >"$stub_dir/body.md"
run returns "$TASK"
[[ $out == $'戻り: 1 回\n1 回目: レビュー・E2E → 実装。両方の指摘' ]] || fail "先頭でないセクションの returns: $out"
run stage "$TASK" 実装 ✅ 積んだ "$PR"
expect_status 0 '先頭へ移すときの戻りの表'
[[ $(body | head -n 1) == '## 今の状態' ]] || fail "先頭へ移すときの戻りの表: $(body)"
[[ $(body | grep -cxF "$RETURNS_HEAD") == 1 ]] || fail "先頭へ移すときの戻りの表が 1 つではありません: $(body)"
expect_return 1 'レビュー・E2E' 実装 両方の指摘 "$C2" '先頭へ移すときの戻りの表'

reset "$BODY"
run stage "$TASK" レビュー ▶ '1 回目' "$C1"
run stage "$TASK" E2E ▶ 'QA を頼んだ' "$C1"
run stage "$TASK" レビュー ▶ '2 回目' "$C2"
expect_status 0 '並行のレビューの頼み直し'
expect_no_row "$RETURNS_HEAD"
run stage "$TASK" 実装 ▶
run stage "$TASK" レビュー ▶ '1 回目' "$C1"
run stage "$TASK" 実装 ▶ 直す "$C3" --reason 指摘
expect_status 0 '実装が ▶ のまま進んだあとの戻し'
expect_return 1 レビュー 実装 指摘 "$C3" '実装が ▶ のまま進んだあとの戻し'
expect_row '| レビュー | — |  |  |' '実装が ▶ のまま進んだあとの戻し'

reset "$BODY"
run stage "$TASK" E2E ▶ 'QA を頼んだ' "$C1"
run stage "$TASK" E2E ✅ 通った "$C1"
run stage "$TASK" 実装 ▶ 直す "$C2" --reason 人間の指摘
expect_status 0 '▶ がないときの戻し'
expect_return 1 E2E 実装 人間の指摘 "$C2" '▶ がないときの戻し'

OLD_VERSION_BODY=$'## 今の状態\n\n今の状態: 実装（人間の番）。人間がすること: 確認（[依頼](mention://comment/'"$C3"$')）\n\n| 工程 | 状態 | 結論 | 根拠 |\n| --- | --- | --- | --- |\n| 要件 | ⏭ | セクションを作る前（記録なし） |  |\n| 設計 | ⏭ | セクションを作る前（記録なし） |  |\n| 実装 | ▶ | 古いバージョンの戻し | [コメント](mention://comment/'"$C4"$') |\n| レビュー | — |  |  |\n| E2E | — |  |  |\n| マージの判断 | — |  |  |\n\n| 日付 | 決めたこと | 決めた人 | 根拠 |\n| --- | --- | --- | --- |\n| 7/9 | 古いバージョンで決めた | 安藤 | [返事](mention://comment/'"$C1"$') |\n\n| 回 | 日時 | 戻す前 | 戻した先 | 理由 | きっかけ |\n| --- | --- | --- | --- | --- | --- |\n| 1 | 12/31 17:57 | レビュー | 実装 | 指摘が 2 件 | [コメント](mention://comment/'"$C2"$') |\n| 2 | 12/31 17:57 | レビュー | 実装 | テストが足りない | [コメント](mention://comment/'"$C3"$') |\n\n説明の文。\n'
reset "$OLD_VERSION_BODY"
run returns "$TASK"
expect_status 0 '古いバージョンが書いた本文の returns'
[[ $out == "$RETURNS_TEXT" ]] || fail "古いバージョンが書いた本文の returns: $out"
table=$(return_rows)
run stage "$TASK" レビュー ▶ '3 回目' "$C1"
expect_status 0 '古いバージョンが書いた本文の続き'
[[ $(return_rows) == "$table" && $(body | grep -cxF "$RETURNS_HEAD") == 1 ]] ||
	fail "古いバージョンが書いた本文の続き: 戻りの表が変わっています: $(body)"
run stage "$TASK" 実装 ▶ 直す "$C1" --reason 三度目
expect_status 0 '古いバージョンが書いた本文からの戻し'
[[ $(return_rows | head -n 2) == "$table" ]] || fail "古いバージョンが書いた本文からの戻し: 前の行が変わっています: $(body)"
expect_return 3 レビュー 実装 三度目 "$C1" '古いバージョンが書いた本文からの戻し'

long=$(printf 'あ%.0s' $(seq 1 200))
reset "$BODY"
run stage "$TASK" レビュー ▶
run stage "$TASK" 実装 ▶ 直す "$C1" --reason "$long"
expect_status 0 '理由が 200 字'
expect_return 1 レビュー 実装 "$long" "$C1" '理由が 200 字'

reset ''
run stage "$TASK" 実装 ▶
expect_status 0 '本文が空'
[[ $(body | head -n 1) == '## 今の状態' && $(body | tail -n 1) == '| --- | --- | --- | --- |' ]] || fail "本文が空: セクションだけになるはずです: $(body)"

fork_comment() {
	jq -n --arg id "$1" --arg type "$2" --arg author "$3" --arg content "$4" --arg parent "${5-}" '{
		id: $id, author_type: $type, author_id: $author, content: $content,
		parent_id: (if $parent == "" then null else $parent end), created_at: "2026-07-09T10:00:00Z"}'
}
fork_comments() { jq -s '.' "$@"; }
fork_case() {
	reset "$2"
	[[ -z ${3-} ]] || printf '%s' "$3" >"$stub_dir/comments.json"
	run forks "$TASK"
	expect_status "$1" "$4"
	[[ $out == "$5" ]] || fail "$4: 出力が違います: ${out}（期待 $5）"
	expect_calls 'issue update' "$4: 本文を書かない" not
	expect_calls 'issue edit-description' "$4: 本文を書かない" not
	expect_calls 'issue comment add' "$4: コメントを投稿しない" not
}
HUMAN_COMMENTS=$(fork_comments <(fork_comment "$C1" member m-1 '2 つ目は B で') <(fork_comment "$C2" member m-2 '推奨で') <(fork_comment "$C3" agent a-1 '合意しました'))
FORK_A=$'## 概要\n\n説明。\n\n## 要件\n\n- 通知する\n\n案の分かれ目: 失効日の扱い（合意: 翌日に失効）\n案の分かれ目: 通知の宛先（合意: 本人だけ）\n'
FORK_NONE=$'## 要件\n\n- 通知する\n\n案の分かれ目: ない\n'
NEW_A=$'## 要件\n\n- 通知する\n\n決めること: 失効日の扱い（合意: 翌日に失効）\n決めること: 通知の宛先（合意: 本人だけ）\n'
NEW_NONE=$'## 要件\n\n- 通知する\n\n決めること: ない\n'
MIXED=$'## 要件\n\n- 通知する\n\n案の分かれ目: 失効日の扱い（合意: 翌日に失効）\n決めること: 通知の宛先（合意: 本人だけ）\n'
GOOD=$'決めることの確認: 通る -'

fork_case 1 $'## 要件\n\n- 通知する\n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '分かれ目なし' '決めることの確認: 戻す 記載がない'
fork_case 1 $'## 要件\n\n- 通知する\n\n## 設計\n\n案の分かれ目: 外のセクション\n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '要件のセクションの外の行' '決めることの確認: 戻す 記載がない'
fork_case 1 $'## 要件\n\n  案の分かれ目: 字下げ\n- 案の分かれ目: 箇条書き\n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '字下げと箇条書きの行' '決めることの確認: 戻す 記載がない'
fork_case 1 $'## 要件\n\n案の分かれ目:\n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '値が空' '決めることの確認: 戻す 記載がない'
fork_case 1 $'## 要件\n\n案の分かれ目: 失効日の扱い\n案の分かれ目:  \n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '空の行が 1 つ混じる' '決めることの確認: 戻す 記載がない'
fork_case 1 $'## 要件\n\n```\n案の分かれ目: 引用の中\n```\n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" 'コードの囲みの中の行' '決めることの確認: 戻す 記載がない'
fork_case 1 '' "$HUMAN_COMMENTS" '本文が空' '決めることの確認: 戻す 記載がない'
fork_case 1 $'## 要件\n\n決めること:\n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '新しい語の値が空' '決めることの確認: 戻す 記載がない'
fork_case 1 "${MIXED}"$'決めること:  \n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '混ざった本文に新しい語の空の行' '決めることの確認: 戻す 記載がない'
fork_case 1 "${MIXED}"$'案の分かれ目:\n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '混ざった本文に前の語の空の行' '決めることの確認: 戻す 記載がない'
fork_case 1 $'## 要件\n\n- 通知する\n\n## 設計\n\n決めること: 外のセクション\n\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '要件のセクションの外の新しい語の行' '決めることの確認: 戻す 記載がない'

fork_case 0 "${FORK_NONE}"$'\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" 'ない と人間のコメント 1 つ' "$GOOD"
fork_case 0 "${NEW_NONE}"$'\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '新しい語の ない' "$GOOD"
fork_case 0 "${NEW_A}"$'\n合意の根拠: '"${C1}、${C2}"$'\n' "$HUMAN_COMMENTS" '新しい語の決めること 2 つ' "$GOOD"
fork_case 0 "${MIXED}"$'\n合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '前の語と新しい語が混ざった本文' "$GOOD"
fork_case 0 "${FORK_A}"$'\n合意の根拠: '"${C1}、${C2}"$'\n' "$HUMAN_COMMENTS" '分かれ目 2 つと人間のコメント 2 つ' "$GOOD"
fork_case 0 "${FORK_A}"$'\n合意の根拠: '"$C1, $C2"$'\n' "$HUMAN_COMMENTS" '根拠の区切りが , と空白' "$GOOD"
fork_case 0 $'## 要件\r\n\r\n案の分かれ目: ない\r\n\r\n合意の根拠: '"$C1"$'\r\n' "$HUMAN_COMMENTS" '行末が CRLF' "$GOOD"
fork_case 0 $'## 概要\n\n合意の根拠: '"$C1"$'\n\n## 要件\n\n案の分かれ目: ない\n\n## 設計\n' "$HUMAN_COMMENTS" '根拠の行が要件のセクションの外' "$GOOD"

fork_case 1 "$FORK_NONE" "$HUMAN_COMMENTS" '根拠の行がない' '決めることの確認: 戻す 根拠の行がない'
fork_case 1 "${FORK_NONE}"$'\n合意の根拠: '"$C1"$'\n合意の根拠: '"$C2"$'\n' "$HUMAN_COMMENTS" '根拠の行が 2 つ' '決めることの確認: 戻す 根拠の行がない'
fork_case 1 "${FORK_NONE}"$'\n合意の根拠:\n' "$HUMAN_COMMENTS" '根拠の ID が空' '決めることの確認: 戻す 根拠の行がない'
fork_case 1 "${FORK_NONE}"$'\n合意の根拠: 、 ,\n' "$HUMAN_COMMENTS" '根拠が区切りだけ' '決めることの確認: 戻す 根拠の行がない'
fork_case 1 "${FORK_NONE}"$'\n  合意の根拠: '"$C1"$'\n' "$HUMAN_COMMENTS" '字下げした根拠の行' '決めることの確認: 戻す 根拠の行がない'

fork_case 1 "${FORK_NONE}"$'\n合意の根拠: '"$C3"$'\n' "$HUMAN_COMMENTS" '根拠がエージェントのコメント' "決めることの確認: 戻す 根拠が人間のコメントでない $C3"
OUTSIDER=$(fork_comments <(fork_comment "$C1" member m-1 '返事') <(fork_comment "$C2" member m-9 '外の人の返事'))
fork_case 1 "${FORK_A}"$'\n合意の根拠: '"${C1}、${C2}"$'\n' "$OUTSIDER" '根拠の 2 つのうち 1 つがスクワッドの外の人' "決めることの確認: 戻す 根拠が人間のコメントでない $C2"
AGENT_MEMBER=$(fork_comments <(fork_comment "$C1" member a-1 'メンバーの種類だが作者がエージェント'))
fork_case 1 "${FORK_NONE}"$'\n合意の根拠: '"$C1"$'\n' "$AGENT_MEMBER" '作者の種類が member でも ID が人間のメンバーにない' "決めることの確認: 戻す 根拠が人間のコメントでない $C1"
fork_case 1 "${FORK_NONE}"$'\n合意の根拠: '"$C4"$'\n' "$HUMAN_COMMENTS" '根拠の ID がコメントにない' "決めることの確認: 戻す 根拠のコメントがない $C4"
fork_case 1 "${FORK_A}"$'\n合意の根拠: '"${C1}、${C4}"$'\n' "$HUMAN_COMMENTS" '根拠の 2 つのうち 1 つがコメントにない' "決めることの確認: 戻す 根拠のコメントがない $C4"
fork_case 1 "${FORK_NONE}"$'\n```\n合意の根拠: '"$C1"$'\n```\n' "$HUMAN_COMMENTS" 'コードの囲みの中の根拠の行' '決めることの確認: 戻す 根拠の行がない'

DISTRACT=$(fork_comments <(fork_comment "$C1" member m-1 '対象範囲をもう一度教えて' "$C4") <(fork_comment "$C2" member m-2 '別の話です' "$C3") <(fork_comment "$C3" agent a-1 '合意の問いです'))
fork_case 0 "${FORK_NONE}"$'\n合意の根拠: '"$C1"$'\n' "$DISTRACT" '文面・返信先・ほかのコメントを読まない' "$GOOD"

reset "$FORK_NONE"$'\n合意の根拠: '"$C1"$'\n'
jq '[.[] | .squad_id = "squad-2"]' "$stub_dir/members.json" >"$test_dir/members-other.json"
cp "$test_dir/members-other.json" "$stub_dir/members.json"
run forks "$TASK"
expect_status 1 '別のスクワッドの人間のメンバーは数えない'
[[ $out == "決めることの確認: 戻す 根拠が人間のコメントでない $C1" ]] || fail "別のスクワッドの人間のメンバーは数えない: 出力が違います: $out"
reset "$FORK_NONE"$'\n合意の根拠: '"$C1"$'\n'
touch "$stub_dir/no-squad"
run forks "$TASK"
expect_status 3 '担当がスクワッドでないタスク'
reset "$FORK_NONE"$'\n合意の根拠: '"$C1"$'\n'
touch "$stub_dir/get-fail"
run forks "$TASK"
expect_status 3 'タスクの読み取りの失敗'
rm "$stub_dir/get-fail"
touch "$stub_dir/comments-fail"
run forks "$TASK"
expect_status 3 'コメントの読み取りの失敗'
rm "$stub_dir/comments-fail"
touch "$stub_dir/members-fail"
run forks "$TASK"
expect_status 3 'メンバーの読み取りの失敗'
rm "$stub_dir/members-fail"
run forks "$TASK"
expect_status 0 '読み取りが戻ったあと'

run forks
expect_status 2 'forks のタスクがない'
run forks "$TASK" "$TASK"
expect_status 2 'forks の引数が多い'
run forks "$TASK" --stage 実装
expect_status 2 'forks に --stage'
run forks "$TASK" --turn agent
expect_status 2 'forks に --turn'

echo 'PASS squad-task-state: 前の工程へ戻す回と理由を残して returns が本文だけから読み、セクションを作り、上書きし、形の合わないセクションを作り直し、セクションの外の本文を変えず、古い文言の本文も同じように読み書きし、決めることの記載（前の語の行も）と根拠が人間のコメントかだけを読み、引数を境界で拒む'
