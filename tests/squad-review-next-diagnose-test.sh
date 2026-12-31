#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-test-lib.sh"
fail() { printf '%s\n' "$*" >&2; exit 1; }
cp "$root/common/monitor/squad-review-next" "$root/common/monitor/squad-repeat-lib" "$test_dir/monitor/"
chmod +x "$test_dir/monitor/squad-review-next" "$test_dir/monitor/squad-review-wait"
next="$test_dir/monitor/squad-review-next"
cp_id=claude-principal
xp_id=codex-principal
jq '.[0].name = "DEMO-TEST"' "$test_dir/squads.base.json" >"$test_dir/squads.base.tmp" && mv "$test_dir/squads.base.tmp" "$test_dir/squads.base.json"
jq --arg cp "$cp_id" --arg xp "$xp_id" '. as $all | $all + [
	$all[0] + {id: $cp, name: "demo-claude-principal-test", archived_at: null},
	$all[0] + {id: $xp, name: "demo-codex-principal-test", archived_at: null}
] | map(if .id == "orchestrator" then .name = "demo-orchestrator-test" else . end)' "$test_dir/agents.json" >"$test_dir/agents.tmp" && mv "$test_dir/agents.tmp" "$test_dir/agents.json"
set_members() {
	fixture squad-member-list | jq --args '. as $base | [$ARGS.positional[] | $base + {member_id: ., member_type: "agent"}]' -- "$@" >"$test_dir/members.json"
}
export MULTICA_AGENT_ID=orchestrator
pick_file="$test_dir/pick.txt"
evidence_file="$test_dir/evidence.txt"
set_pick() { printf '%s' "$1" >"$pick_file"; }
pick_both=$'ロール: claude-principal\n振り分け: Claude 週 26%（使ってよい量 10%）。工程: diagnose\n'
split_line='振り分け: Claude 週 26%（使ってよい量 10%）。工程: diagnose'
read_range_diag='読む範囲: 続いた失敗の根拠と、根拠が挙げる箇所・ログ・差分を読む。タスクと PR のコメントは、根拠が挙げたものと、この依頼のほかは読まない'
read_range_diag_design='読む範囲: 続いた失敗の根拠と、根拠が挙げる箇所・ログ・差分と、PR の本文の `## 設計` の差分を読む。タスクと PR のコメントは、根拠が挙げたものと、この依頼のほかは読まない'
role_line="返事を待つロール: [@demo-claude-principal-test](mention://agent/$cp_id)"
prepare() {
	reset_calls
	set_members orchestrator "$cp_id" "$xp_id"
	set_pick "$pick_both"
	printf 'CI の行\n' >"$evidence_file"
	rm -f "$test_dir/fail"
	echo '[]' >"$test_dir/comments.json"
	echo '[]' >"$test_dir/runs.json"
}
run_diag() {
	code=0
	(cd "$test_dir" && bash "$next" diagnose test-issue trigger-1 "$sha" "$pick_file" "$evidence_file" "$@") >"$test_dir/out" 2>"$test_dir/err" || code=$?
	out=$(<"$test_dir/out")
	err=$(<"$test_dir/err")
}
sha=0123456789abcdef0123456789abcdef01234567
expect_code() {
	[[ $code == "$1" ]] || fail "（$2）終了 $1 を期待したが ${code}。出力: ${out}。標準エラー: ${err}"
}
posted_count() { jq -s length "$test_dir/posted.jsonl"; }
expect_nothing() {
	[[ $(posted_count) == 0 ]] || fail "（$1）コメントを書いてはいけない: $(<"$test_dir/posted.jsonl")"
	[[ ! -s $test_dir/calls.jsonl ]] || fail "（$1）multica を呼んではいけない: $(<"$test_dir/calls.jsonl")"
	[[ -z $out ]] || fail "（$1）標準出力に何も出してはいけない: ${out}"
	[[ -n $err ]] || fail "（$1）標準エラーに理由を出す"
}
reject() {
	local label=$1
	shift
	prepare
	run_diag "$@"
	expect_code 2 "$label"
	expect_nothing "$label"
}
posted_body() { jq -rs '.[0].body' "$test_dir/posted.jsonl"; }
expect_body() {
	[[ $(posted_count) == 1 ]] || fail "（$1）コメントが 1 件でない: $(<"$test_dir/posted.jsonl")"
	local actual
	actual=$(posted_body)
	[[ $actual == "$2" ]] || { printf '（%s）期待した本文:\n%s\n実際の本文:\n%s\n' "$1" "$2" "$actual" >&2; exit 1; }
	jq -e '.args[0:3] == ["issue", "comment", "add"] and .args[3] == "test-issue" and (.args | index("--parent") as $i | .[$i + 1]) == "trigger-1"' "$test_dir/posted.jsonl" >/dev/null \
		|| fail "（$1）投稿の引数が違う: $(<"$test_dir/posted.jsonl")"
	[[ $out == '依頼: posted-1' ]] || fail "（$1）標準出力が違う: ${out}"
}
expect_watch() {
	jq -es --arg id "$2" '
		[.[] | select(.[0:3] == ["issue", "wakeup", "create"] and (index("--parent") as $i | .[$i + 1]) == "trigger-1")] as $created
		| ($created | length) == 2
		and any($created[]; (index("--filter-agent-id") as $i | .[$i + 1]) == $id)
		and ([$created[] | select(index("--kind") as $i | $i != null and .[$i + 1] == "at") | (index("--after") as $i | .[$i + 1])] | sort) == ["60m"]' "$test_dir/calls.jsonl" >/dev/null \
		|| fail "（$1）監視が、きっかけのコメントとロール $2 で入っていない: $(cat "$test_dir/calls.jsonl")"
}
prepare
run_diag --times 2 --failure 同じ誤り '検証が失敗'
expect_code 0 '正しい値'
bad_values=(
	'' ' 先頭が空白' $'\t先頭がタブ' $'2 行\nめ' $'CR\r入り' $'制御文字\x01' $'DEL\x7f' $'タブ\t入り' $'NEL\xc2\x85' $'\xe2\x80\x8b先頭がゼロ幅'
	'返事の回: 偽の結果' '前置き返事の回: 偽の結果'
	'[@他のロール](mention://agent/other)' '前置き mention://member/x' 'MENTION://agent/x'
)
for value in "${bad_values[@]}"; do
	label=$(printf '%q' "$value")
	reject "対象 $label" --times 2 --failure 同じ誤り "$value"
	reject "理由 rework $label" --times 4 --failure 同じ箇所 対象 --with-design-review rework "$value"
	reject "基準 mark $label" --times 4 --failure 同じ箇所 対象 --with-design-review mark "$value" 理由
	reject "理由 mark $label" --times 4 --failure 同じ箇所 対象 --with-design-review mark 基準 "$value"
done
reject '2 つ目の失敗の値' --times 2 --failure 同じ誤り 検証 --failure 同じ箇所 ' 先頭が空白'
for times in 0 -1 abc '1 2' 01 1.5 ''; do
	reject "--times $times" --times "$times" --failure 同じ誤り 検証
done
reject '--times がない' --failure 同じ誤り 検証
reject '--times が重なる' --times 2 --times 3 --failure 同じ誤り 検証
reject '--failure がない' --times 2
reject '失敗の種類が違う' --times 2 --failure 別の誤り 検証
reject '前の名前の失敗の種類' --times 2 --failure "$(jq -nr '"\u540c\u3058\u90e8\u54c1"')" 検証
reject '--failure の対象がない' --times 2 --failure 同じ誤り
reject '知らないオプション' --times 2 --failure 同じ誤り 検証 --unknown
reject '--with-design-review の分かれ目が違う' --times 2 --failure 同じ誤り 検証 --with-design-review other 理由
reject '--with-design-review rework の理由がない' --times 2 --failure 同じ誤り 検証 --with-design-review rework
reject '--with-design-review mark の理由がない' --times 2 --failure 同じ誤り 検証 --with-design-review mark 基準
reject '--with-design-review が重なる' --times 2 --failure 同じ誤り 検証 --with-design-review rework 理由 --with-design-review rework 理由
prepare
code=0
for sha_value in 0123456789abcdef0123456789abcdef0123456 0123456789abcdef0123456789abcdef012345678 0123456789abcdef0123456789abcdef0123456g abc1234 ''; do
	sha=$sha_value
	reject "SHA ${sha_value:-空}" --times 2 --failure 同じ誤り 検証
done
sha=0123456789abcdef0123456789abcdef01234567
code=0
(cd "$test_dir" && bash "$next" diagnose test-issue trigger-1 "$sha" "$pick_file") >"$test_dir/out" 2>"$test_dir/err" || code=$?
[[ $code == 2 && $(<"$test_dir/err") == *'使い方'* ]] || fail "引数不足は使い方を出して終了 2: ${code} $(<"$test_dir/err")"
prepare
printf '行 1\n\x1b[31m赤\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 2 '根拠の ESC'
expect_nothing '根拠の ESC'
prepare
printf '行 1\0行 2\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 2 '根拠の NUL'
expect_nothing '根拠の NUL'
prepare
printf '行 1\x7f\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 2 '根拠の DEL'
prepare
printf '行 1\xc2\x9b\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 2 '根拠の C1'
prepare
printf '行 1\xff\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 2 '根拠が UTF-8 でない'
expect_nothing '根拠が UTF-8 でない'
for pick_value in '' $'ロール: claude-principal\n' $'振り分け: x。工程: diagnose\n' \
	$'ロール: claude-principal\nロール: codex-principal\n振り分け: x\n' $'ロール: claude-principal\n振り分け: x\n振り分け: y\n' \
	$'ロール:\n振り分け: x\n' $'ロール: claude-principal\n振り分け:\n' $'ロール: qa\n振り分け: x。工程: diagnose\n' \
	"$(jq -nr '"\u5f79: claude-principal"')"$'\n振り分け: x。工程: diagnose\n'; do
	prepare
	set_pick "$pick_value"
	run_diag --times 2 --failure 同じ誤り 検証
	expect_code 2 "pick の出力 $(printf '%q' "$pick_value")"
	expect_nothing "pick の出力 $(printf '%q' "$pick_value")"
done
echo 'PASS diagnose: 値が複数行・空・行頭の空白・制御文字・返事の回:、--times・--failure・SHA・根拠・pick の出力の誤りは、何も書かずに終了 2 になる'
prepare
set_members orchestrator "$xp_id"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 1 'ロールの一覧にない最上位のロール'
[[ $(posted_count) == 0 && $err == *claude-principal* ]] || fail "ロールの一覧にないロールは、書かずに終了 1: ${err}"
prepare
rm -f "$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 1 '根拠を読めない'
[[ $(posted_count) == 0 ]] || fail '根拠を読めないとき書いてはいけない'
printf 'CI の行\n' >"$evidence_file"
prepare
rm -f "$pick_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 1 'pick の出力を読めない'
[[ $(posted_count) == 0 ]] || fail 'pick の出力を読めないとき書いてはいけない'
prepare
echo 'issue wakeup create' >"$test_dir/fail"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 1 '監視の失敗'
[[ $(posted_count) == 0 && $err == *'監視'* ]] || fail "監視が入らなければ書かない: ${err}"
prepare
echo 1 >"$test_dir/fail-add-at"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 1 '投稿の失敗'
expect_watch '投稿の失敗' "$cp_id"
[[ $(posted_count) == 0 && $err == *'投稿'* ]] || fail "投稿に失敗した: ${err}"
[[ $(deleted_rules) -ge 1 ]] || fail '投稿に失敗したら、入れた監視を外す'
echo 'PASS diagnose: ロールの一覧にないロール・読めないファイル・監視の失敗は終了 1、投稿の失敗は監視を外して終了 1 になる'
prepare
printf 'CI の行 1\n  字下げした行\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り '検証が失敗'
expect_code 0 '単独の診断'
expect_body '単独の診断' "見直しの種類: 診断
診断の依頼: 2 回目。失敗: 同じ誤り 検証が失敗
$role_line
確認するコミット: $sha
CI の結果: 求める。確認するコミットの CI が実行待ちか実行中なら、終わるのを待って読む
$split_line
$read_range_diag

成果物: 添付 orchestrator-diagnosis.txt"
cmp "$evidence_file" "$test_dir/posted-attachment-1.txt"
expect_watch '単独の診断' "$cp_id"
prepare
zip_hex=$(printf 'ab%.0s' {1..32})
pr_sha=$sha
sha="app v1.zip $zip_hex"
run_diag --times 2 --failure 同じ誤り '検証が失敗'
expect_code 0 'ZIP の名前と SHA-256'
expect_body 'ZIP の名前と SHA-256' "見直しの種類: 診断
診断の依頼: 2 回目。失敗: 同じ誤り 検証が失敗
$role_line
確認するコミット: app v1.zip $zip_hex
$split_line
$read_range_diag

成果物: 添付 orchestrator-diagnosis.txt"
for sha_value in "dir/app.zip $zip_hex" "dir\\app.zip $zip_hex" "C:app.zip $zip_hex" ".. $zip_hex" " app.zip $zip_hex" "app.zip  $zip_hex" \
	"app.zip"$'\n'"前の回: x $zip_hex" "app"$'\x01'".zip $zip_hex" "app"$'\xe2\x80\xa8'".zip $zip_hex" "[@x](mention://agent/other) $zip_hex" \
	"app.zip ${zip_hex:0:63}" "app.zip ${zip_hex}a" "app.zip ${zip_hex:0:63}g" "$zip_hex"; do
	sha=$sha_value
	reject "ZIP $(printf '%q' "$sha_value")" --times 2 --failure 同じ誤り 検証
done
sha=$pr_sha
echo 'PASS diagnose: ZIP は名前と SHA-256 の 1 引数で受け、CI を求めず、書けない名前は終了 2 になる'
prepare
set_pick $'ロール: codex-principal\n振り分け: Codex 週 28%。工程: diagnose\n'
run_diag --times 2 --failure 同じ誤り 検証
expect_code 0 'codex-principal'
[[ $(posted_body) == *$'返事を待つロール: [@demo-codex-principal-test](mention://agent/codex-principal)\n'* ]] || fail "codex-principal をメンションする: $(posted_body)"
[[ $(posted_body) == *$'\n振り分け: Codex 週 28%。工程: diagnose\n'* ]] || fail "pick の振り分けをそのまま写す: $(posted_body)"
prepare
run_diag --times 3 --failure 同じ誤り 検証 --failure 同じ箇所 'src/a.ts'
expect_code 0 '複数の失敗'
expect_body '複数の失敗' "見直しの種類: 診断
診断の依頼: 3 回目。失敗: 同じ誤り 検証
診断の依頼: 3 回目。失敗: 同じ箇所 src/a.ts
$role_line
確認するコミット: $sha
CI の結果: 求める。確認するコミットの CI が実行待ちか実行中なら、終わるのを待って読む
$split_line
$read_range_diag

成果物: 添付 orchestrator-diagnosis.txt"
prepare
: >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 0 '空の根拠'
grep -qxF '続いた失敗の根拠: なし' <<<"$(posted_body)"
[[ ! -e $test_dir/posted-attachment-1.txt ]] || fail '空の根拠は添付しない'
prepare
printf 'a\r\nb\rc\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 0 'CRLF の根拠'
printf 'a\nb\nc\n' >"$test_dir/evidence-lf.txt"
cmp "$test_dir/evidence-lf.txt" "$test_dir/posted-attachment-1.txt"
prepare
printf '`1つ\n``2つ\n`````5つ\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 0 '逆引用符を含む根拠'
cmp "$evidence_file" "$test_dir/posted-attachment-1.txt"
echo 'PASS diagnose: 単独の依頼と複数の失敗の行を保ち、CRLF や逆引用符を含む根拠は添付で渡す'
prepare
python3 -I -c 'print("診断の根拠" * 100)' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 0 '長い診断の根拠'
"$root/common/monitor/squad-card" count "$(posted_body)"
grep -qxF '成果物: 添付 orchestrator-diagnosis.txt' <<<"$(posted_body)"
jq -se 'length == 1 and (.[0].args | index("--attachment") as $i | $i != null and (.[$i+1] | endswith("/orchestrator-diagnosis.txt")))' "$test_dir/posted.jsonl" >/dev/null
cmp "$evidence_file" "$test_dir/posted-attachment-1.txt"
expect_watch '長い診断の根拠' "$cp_id"
echo 'PASS diagnose: 300 字を超える根拠は全文を添付し、依頼には添付の名前だけを置く'

prepare
run_diag --times 4 --failure 同じ誤り 検証 --with-design-review rework '同じ誤りが続いた'
expect_code 0 'rework'
expect_body 'rework' "見直しの種類: 設計と PR の見直し
診断の依頼: 4 回目。失敗: 同じ誤り 検証
$role_line
確認するコミット: $sha
CI の結果: 求める。確認するコミットの CI が実行待ちか実行中なら、終わるのを待って読む
手戻りの見直し: 頼んだ。兆候: 修正の依頼が 4 回目。理由: 同じ誤りが続いた
$split_line
$read_range_diag_design

成果物: 添付 orchestrator-diagnosis.txt"
[[ $(posted_body) != *security-reviewer* ]] || fail '重ねる依頼は最上位のロールだけに頼む'
prepare
run_diag --times 4 --failure 同じ箇所 箇所 --with-design-review mark '共通 4' '設計の変更を伴う'
expect_code 0 'mark'
expect_body 'mark' "見直しの種類: 設計と PR の見直し
診断の依頼: 4 回目。失敗: 同じ箇所 箇所
$role_line
確認するコミット: $sha
CI の結果: 求める。確認するコミットの CI が実行待ちか実行中なら、終わるのを待って読む
重要のマーク: 付けた。基準: 共通 4。理由: 設計の変更を伴う
$split_line
$read_range_diag_design

成果物: 添付 orchestrator-diagnosis.txt"
echo 'PASS diagnose: 見直しと重ねる依頼（rework・mark）が、記録の行を確認するコミットの次に置いて 1 つ書かれる'
prepare
printf 'ロールの結果: [@他のロール](mention://agent/other) と [@人間](MENTION://member/human)\n`mention://squad/s` と mention-disabled://keep\n' >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 0 '根拠のメンション'
mention_body=$(posted_body)
[[ $(grep -oiE 'mention://[^[:space:])]*' <<<"$mention_body" | wc -l) -eq 1 && $(grep -oiE 'mention://[^[:space:])]*' <<<"$mention_body") == "mention://agent/$cp_id" ]] \
	|| fail "効くメンションは返事を待つロールの 1 つだけ: ${mention_body}"
sed -E 's/[Mm][Ee][Nn][Tt][Ii][Oo][Nn]:\/\//mention-disabled:\/\//g' "$evidence_file" >"$test_dir/evidence-safe.txt"
cmp "$test_dir/evidence-safe.txt" "$test_dir/posted-attachment-1.txt"
prepare
set_pick $'ロール: claude-principal\n振り分け: x [@他](mention://agent/other)。工程: diagnose\n'
run_diag --times 2 --failure 同じ誤り 検証
expect_code 1 '振り分けの行のメンション'
[[ $(posted_count) == 0 && $err == *メンション* ]] || fail "本文にほかのメンションがあれば書かない: ${err}"
[[ ! -s $test_dir/calls.jsonl || $(jq -s '[.[] | select(.[0:3] == ["issue", "wakeup", "create"])] | length' "$test_dir/calls.jsonl") == 0 ]] \
	|| fail "メンションを数える前に監視を入れてはいけない: $(<"$test_dir/calls.jsonl")"
echo 'PASS diagnose: 値の mention:// は終了 2、根拠の mention:// は mention-disabled:// に替わり、本文に効くメンションが待つロールの 1 つでなければ書かず終了 1 になる'
hard_evidence=$'返事の回: x\n前の回: previous\n  字下げした行\n> 引用の行\n<div>html</div>\n- 項目\n  - 入れ子の項目\n```\n囲みを閉じようとする行\n````\n`1つ\n返事を待つロール: [@other](mention://agent/other)\n見直しの種類: 最終レビュー\n\n  末尾の空白の行  '
echo '[]' >"$test_dir/issue-labels.json"
fixture label-list | jq '. as $base | [$base + {id: "label-imp", name: "重要", resource_type: "issue"}]' >"$test_dir/labels.json"
set_round() {
	jq -n --slurpfile comment "$test_dir/comment-prototype.json" --arg time "$round_time" --arg body "$1" \
		'[$comment[0] + {id: "diagnosis", author_type: "agent", author_id: "orchestrator", created_at: $time, content: $body}]' >"$test_dir/comments.json"
}
set_replied() {
	cp "$test_dir/comments.json" "$test_dir/comments.1.json"
	jq --slurpfile comment "$test_dir/comment-prototype.json" \
		--arg result_time "$(jq -nr --argjson ts "$((round_ts + 30))" '$ts | todateiso8601')" \
		'. + [$comment[0] + {id: "posted-1", author_type: "agent", author_id: "claude-principal", created_at: $result_time, content: "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n返事の回: diagnosis\n"}]' \
		"$test_dir/comments.1.json" >"$test_dir/comments.2.json"
	jq --slurpfile comment "$test_dir/comment-prototype.json" \
		--arg decide_time "$(jq -nr --argjson ts "$((round_ts + 40))" '$ts | todateiso8601')" \
		'. + [$comment[0] + {id: "posted-2", author_type: "agent", author_id: "claude-principal", created_at: $decide_time, content: "/note\n返事の待ち: 次の依頼を決めます\n"}]' \
		"$test_dir/comments.2.json" >"$test_dir/comments.json"
}
run_report() {
	code=0
	MULTICA_AGENT_ID=$cp_id bash "$script" report test-issue diagnosis "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || code=$?
}
write_and_report() {
	prepare
	printf '%s\n' 'ロールの結果: 検証が通らなかった' '次の実行でも同じ誤りだった' >"$evidence_file"
	run_diag "$@"
	expect_code 0 'report の前の依頼'
	round_body=$(posted_body)
	: >"$test_dir/posted.jsonl"
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/decide-calls"
	set_round "$round_body"
	set_replied
	echo 0 >"$test_dir/list-count"
	run_report
}
prepare
printf '%s\n' "$hard_evidence" >"$evidence_file"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 0 '難しい根拠'
body_text=$(posted_body)
sed 's/mention:\/\//mention-disabled:\/\//g' "$evidence_file" >"$test_dir/evidence-safe.txt"
cmp "$test_dir/evidence-safe.txt" "$test_dir/posted-attachment-1.txt"
printf '%s\n' "$body_text" >"$test_dir/hard-body.md"
check_out=$(bash -c 'source "$1"; squad_cli_control check <"$2"' -- "$root/common/monitor/squad-cli-lib" "$test_dir/hard-body.md") || fail "check が読めない: ${check_out}"
[[ $check_out == '本文: 読める' ]] || fail "check の出力が違う: ${check_out}"
reset_calls
set_round "$body_text"
check_status $'/note\n返事の待ち: 返っていないロールは待ちか実行中なので何もしない'
[[ ! -s $test_dir/posted.jsonl ]] || fail 'status は何も書かない'
echo 'PASS diagnose: 根拠に結果の行・字下げ・引用・HTML・入れ子の項目・逆引用符・種類の行を写しても、check と status が依頼を 1 つの回と読む'
write_and_report --times 2 --failure 同じ誤り 検証
report_code=$code
[[ $report_code == 0 ]] || fail "report が終了 ${report_code}: $(<"$test_dir/error")"
assert_jq -s 'length == 3
	and .[0].body == "/note\n確認したコミット: abc\n✅ demo-qa-test: qa result\n設計への指摘: なし\n\n返事の回: diagnosis\n"
	and (.[0].args | index("--parent") as $i | .[$i + 1]) == "diagnosis"
	and (.[1].body | startswith("/note\n返事の待ち: 次の依頼を決めます"))
	and (.[2].body | startswith("[@") and contains("mention://squad/squad-test) 返事がそろいました。\n次の依頼を決められません: 診断の回はリーダーが扱う"))
	and all(.[]; .body | contains("読めない制御記録") | not)' "$test_dir/posted.jsonl" \
	|| fail "診断の回で、結果・決める記録・リーダーへの知らせの 3 件を書く: $(<"$test_dir/posted.jsonl") 標準エラー: $(<"$test_dir/error")"
echo 'PASS diagnose: 単独の診断の依頼に最上位のロールが report を実行すると、decide が診断の回はリーダーが扱うでリーダーを起こす'
for design_args in "rework 同じ誤りが続いた" "mark 共通4 設計の変更を伴う"; do
	# shellcheck disable=SC2086
	write_and_report --times 4 --failure 同じ誤り 検証 --with-design-review $design_args
	[[ $code == 0 ]] || fail "report（${design_args}）が終了 ${code}: $(<"$test_dir/error")"
	[[ $round_body == '見直しの種類: 設計と PR の見直し'* ]] || fail "重ねる依頼の種類: ${round_body}"
	[[ $round_body == *$'\n返事を待つロール: [@demo-claude-principal-test](mention://agent/claude-principal)\n'* && $round_body != *security-reviewer* ]] || fail "最上位のロールだけに頼む: ${round_body}"
	case $design_args in
	rework*) [[ $round_body == *$'\n手戻りの見直し: 頼んだ。'* ]] || fail "手戻りの見直しの行がない: ${round_body}" ;;
	mark*) [[ $round_body == *$'\n重要のマーク: 付けた。'* ]] || fail "重要のマークの行がない: ${round_body}" ;;
	esac
	assert_jq -s 'length == 3
		and (.[2].body | contains("mention://squad/squad-test) 返事がそろいました。\n次の依頼を決められません: 設計の見直しの回はリーダーが扱う"))
		and all(.[]; .body | contains("読めない制御記録") | not)' "$test_dir/posted.jsonl" \
		|| fail "重ねる依頼の回で、設計の見直しの回はリーダーが扱うを知らせる: $(<"$test_dir/posted.jsonl") 標準エラー: $(<"$test_dir/error")"
done
echo 'PASS diagnose: 見直しと重ねる依頼（rework・mark）は、最上位のロールだけへの 1 つで、decide が設計の見直しの回はリーダーが扱うでリーダーを起こす'

prepare
set_reply_run other-trigger
run_diag --times 2 --failure 同じ誤り 検証
expect_code 5 '親が今の実行のきっかけと合わない'
[[ $out == '返信先: 合わない 親: trigger-1 きっかけ: other-trigger まとめて届いた: なし' ]] || fail "合わない行が違う: ${out}"
[[ $(posted_count) == 0 && ! -s $test_dir/instructions.jsonl && $(deleted_rules) == 0 ]] || fail "何も書いてはいけない: $(<"$test_dir/posted.jsonl")"
echo 'PASS diagnose: 親が今の実行のきっかけと合わなければ、監視も投稿もせず終了 5 で合わない行を出す'

for spec in 'trigger-1|' 'other-trigger|["trigger-1"]'; do
	prepare
	set_reply_run "${spec%%|*}" "${spec#*|}"
	run_diag --times 2 --failure 同じ誤り 検証
	expect_code 0 "照らしが通る（${spec}）"
	[[ $(posted_count) == 1 && $out == '依頼: posted-1' ]] || fail "依頼を 1 件書く: ${out}"
done
echo 'PASS diagnose: 親がきっかけかまとめて届いたコメントなら、今までどおり依頼を書く'

prepare
set_reply_run trigger-1
reject_reply
run_diag --times 2 --failure 同じ誤り 検証
expect_code 5 '監視のあとの拒否'
[[ $out == "返信先: 拒否 親: trigger-1 示された親: $reply_uuid" ]] || fail "拒否の行が違う: ${out}"
[[ $(posted_count) == 0 && $(jq -s length "$test_dir/rejected.jsonl") == 1 ]] || fail '拒否された投稿だけが記録に残る'
watched=$(jq -s length "$test_dir/instructions.jsonl")
[[ $watched -ge 1 && $(deleted_rules) -ge 1 ]] || fail "監視を入れたあとで外していない: 登録 ${watched}・削除 $(deleted_rules)"
rm -f "$test_dir/reject-add"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 0 '拒否のあとのやり直し'
[[ $(posted_count) == 1 && $(jq -s length "$test_dir/instructions.jsonl") == $((watched * 2)) ]] || fail 'やり直しで依頼を 1 件書き、監視をもう一度入れる'
echo 'PASS diagnose: 監視を入れたあとの拒否は監視を外して終了 5 で拒否の行を出し、やり直しで依頼を書く'

prepare
set_reply_run trigger-1
printf 'Error: 409 squad leader recorded no_action; comments are not allowed for this task' >"$test_dir/reject-add"
run_diag --times 2 --failure 同じ誤り 検証
expect_code 1 '返信先の拒否でない投稿の失敗'
[[ $out != *'返信先:'* && $err == *'コメントの投稿に失敗した'* ]] || fail "拒否の行を出さず、投稿の失敗にする: ${out} ${err}"
echo 'PASS diagnose: 返信先の拒否でない 409 は、今の投稿の失敗のとおり終了 1 にする'
clear_reply_run

cat >"$test_dir/monitor/squad-usage-wait" <<'EOF2'
#!/usr/bin/env bash
dir=$REVIEW_WAIT_TEST_DIR
[[ "$*" == 'pick test-issue principal 診断' ]] || { echo "想定外の呼び出し: $*" >&2; exit 1; }
cat "$dir/auto-pick"
exit "$(cat "$dir/auto-pick-status")"
EOF2
prepare_auto() {
	prepare
	rm -f "$test_dir"/comments.[0-9]*.json
	printf '%s' "$pick_both" >"$test_dir/auto-pick"
	echo 0 >"$test_dir/auto-pick-status"
	jq -n --slurpfile comment "$test_dir/comment-prototype.json" '
		[["round-0", "確認するコミット: abc"],
		["res-0", "指摘の箇所: 1 a.js:total 新しい\n返事の回: round-0"],
		["round-1", "修正の依頼: 1 回目\n同じ箇所: a.js:total 2 回目\n前の回: round-0"],
		["res-1", "確認の行\n返事の回: round-1"],
		["other", "無関係の行"]]
		| map($comment[0] + {id: .[0], content: .[1]})' >"$test_dir/comments.json"
}
run_auto() {
	code=0
	(cd "$test_dir" && bash "$next" diagnose test-issue auto "$sha" auto auto "$@") >"$test_dir/out" 2>"$test_dir/err" || code=$?
	out=$(<"$test_dir/out")
	err=$(<"$test_dir/err")
}
expect_unwritten() {
	[[ $(posted_count) == 0 && ! -s $test_dir/instructions.jsonl && -z $out && -n $err ]] || fail "（$1）何も書かずに理由だけを出す: ${out} ${err}"
}
expect_parent() {
	jq -e --arg parent "$1" '.args | index("--parent") as $i | .[$i + 1] == $parent' "$test_dir/posted.jsonl" >/dev/null \
		|| fail "返信先が $1 でない: $(<"$test_dir/posted.jsonl")"
}
auto_head="診断の依頼: 1 回目。失敗: 同じ箇所 a.js:total
$role_line
確認するコミット: $sha
前の回: round-1
CI の結果: 求める。確認するコミットの CI が実行待ちか実行中なら、終わるのを待って読む"
prepare_auto
run_auto --round round-1 --times 1 --failure 同じ箇所 a.js:total
expect_code 0 'auto の依頼'
[[ $(posted_count) == 1 ]] || fail "依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
[[ $(posted_body) == "見直しの種類: 診断
$auto_head
$split_line
$read_range_diag

成果物: 添付 orchestrator-diagnosis.txt" ]] || fail "auto の依頼の本文が違う: $(posted_body)"
expect_parent round-1
for line in '回: round-1' '- 同じ箇所 a.js:total' '- round-1: 同じ箇所: a.js:total 2 回目' '## コメント round-0' '## コメント res-0' '## コメント round-1' '## コメント res-1' '指摘の箇所: 1 a.js:total 新しい'; do
	grep -qxF -- "$line" "$test_dir/posted-attachment-1.txt" || fail "根拠に「$line」がない: $(<"$test_dir/posted-attachment-1.txt")"
done
! grep -qF '無関係の行' "$test_dir/posted-attachment-1.txt" || fail "回と関係のないコメントを根拠に入れた"
[[ -z $(find "$test_dir/tmp" -name 'squad-review-diagnose*' 2>/dev/null) ]] || fail '作業のファイルが残った'
prepare_auto
set_reply_run trigger-9
run_auto --round round-1 --times 1 --failure 同じ箇所 a.js:total
expect_code 0 'きっかけへの返信'
expect_parent trigger-9
clear_reply_run
echo 'PASS diagnose: きっかけ・pick・根拠が auto の依頼は、回のコメントから根拠を作り、1 件の依頼を書く'
prepare_auto
run_auto --round round-1 --times 1 --failure 同じ箇所 a.js:total --with-design-review plain
expect_code 0 'plain'
[[ $(posted_body) == "見直しの種類: 設計と PR の見直し
$auto_head
$split_line
$read_range_diag_design

成果物: 添付 orchestrator-diagnosis.txt" ]] || fail "plain の依頼の本文が違う: $(posted_body)"
for sign in '修正の依頼が 4 回目' '修正の依頼が 7 回目' '実装を始めたあとの設計の変更'; do
	prepare_auto
	run_auto --round round-1 --times 1 --failure 同じ箇所 a.js:total --with-design-review sign "$sign" '兆候の理由'
	expect_code 0 "sign $sign"
	[[ $(posted_body) == "見直しの種類: 設計と PR の見直し
$auto_head
手戻りの見直し: 頼んだ。兆候: ${sign}。理由: 兆候の理由
$split_line
$read_range_diag_design

成果物: 添付 orchestrator-diagnosis.txt" ]] || fail "sign の依頼の本文が違う: $(posted_body)"
done
echo 'PASS diagnose: 見直しと重ねる依頼（sign・plain）は、設計と PR の見直しの 1 件になる'
for args in 'sign 別の兆候 理由' 'sign 修正の依頼が4回目 理由'; do
	prepare_auto
	run_auto --round round-1 --times 1 --failure 同じ箇所 a.js:total --with-design-review sign "${args#sign }" 理由
	expect_code 2 "$args"
	expect_unwritten "$args"
done
prepare_auto
run_auto --round round-1 --times 1 --failure 同じ箇所 a.js:total --with-design-review sign '修正の依頼が 4 回目'
expect_code 2 'sign の理由がない'
expect_unwritten 'sign の理由がない'
prepare_auto
run_auto --times 1 --failure 同じ箇所 a.js:total
expect_code 2 '--round がない auto'
expect_unwritten '--round がない auto'
prepare_auto
run_auto --round ' round-1' --times 1 --failure 同じ箇所 a.js:total
expect_code 2 '--round の先頭が空白'
prepare_auto
run_auto --round round-1 --round round-1 --times 1 --failure 同じ箇所 a.js:total
expect_code 2 '--round が重なる'
expect_unwritten '--round が重なる'
prepare_auto
printf '全部のロールが上限\n' >"$test_dir/auto-pick"
echo 3 >"$test_dir/auto-pick-status"
run_auto --round round-1 --times 1 --failure 同じ箇所 a.js:total
expect_code 3 'pick の待ち'
[[ $out == '全部のロールが上限' && $(posted_count) == 0 ]] || fail "pick の出力と終了コードをそのまま返す: $out"
echo 'PASS diagnose: 形の違う sign と --round、pick の待ちは、何も書かずに終わる'
