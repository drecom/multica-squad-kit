#!/usr/bin/env bash
source "$(dirname "$0")/review-next-test-lib.sh"
reset

reset
set_files src/run.sh:docs/run.md
run
expect_request code-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
reset
set_files src/run.sh:web/run.tsx
run
expect_request 'code-reviewer、ux-reviewer、qa' '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
reset
set_files src/run.sh:data/old.bin
run
expect_request "$all" '対応に当たらないファイルが 1 件あるため、有効な観点をすべて頼む'
reset
set_files data/new.bin:src/old.sh
run
expect_request "$all" '対応に当たらないファイルが 1 件あるため、有効な観点をすべて頼む'
reset
fixture gh-pr-files | jq '[. + {filename: "web/Old.tsx", status: "removed"}]' >"$test_dir/files.json"
run
expect_request 'code-reviewer、ux-reviewer、qa' '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
echo 'PASS review-next: 名前を変えたファイルは前後の名前の両方を当て、消したファイルも当てる'

reset
touch "$test_dir/files-fail"
run
expect_request "$all" "$(all_reason '変えたファイルの一覧を読めない')"
reset
fixture gh-pr-files | jq '[range(3000) as $n | . + {filename: "src/file\($n).sh"}]' >"$test_dir/files.json"
run
expect_request "$all" "$(all_reason '変えたファイルの一覧が GitHub の上限で切れている')"
echo 'PASS review-next: ファイルの一覧を読めない、または上限で切れているときは、有効な観点をすべて頼む'

reset
set_roster orchestrator code-reviewer qa
set_issue_labels label-imp
run
expect_request 'code-reviewer、qa' 'マーク「重要」があるため、有効な観点をすべて頼む'
reset
set_roster orchestrator code-reviewer qa
set_files web/App.tsx src/auth/login.py
run
expect_request 'code-reviewer、qa' '変えたファイル 2 件が対応に当たった（プロジェクト 0 件・既定 2 件）'
reset
set_roster orchestrator qa
set_files README.md
run
expect_request qa '対応で選んだ観点が有効な観点にないため、有効な観点をすべて頼む'
echo 'PASS review-next: ロールの一覧にあるロールだけを有効な観点とし、重なりが空なら有効な観点をすべて頼む'

for side in claude- codex-; do
	export EXPECT_KEY_PREFIX=$side
	reset
	set_roster orchestrator "${side}code-reviewer" "${side}ux-reviewer" "${side}security-reviewer" "${side}performance-reviewer" qa
	set_files src/run.sh:web/run.tsx
	run
	expect_request 'code-reviewer、ux-reviewer、qa' '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
	[[ $(<"$test_dir/review-pick-calls") == "pick test-issue review code-reviewer ux-reviewer qa --via request --commit $sha" ]] || fail "使用率の確認の引数: $(<"$test_dir/review-pick-calls")"
	reset
	set_roster orchestrator "${side}code-reviewer" "${side}ux-reviewer" "${side}security-reviewer" "${side}performance-reviewer" qa
	set_files src/run.sh:data/old.bin
	run
	expect_request "$all" '対応に当たらないファイルが 1 件あるため、有効な観点をすべて頼む'
	reset
	set_roster orchestrator "${side}code-reviewer" "${side}security-reviewer" qa
	set_issue_labels label-imp
	run
	expect_request 'code-reviewer、security-reviewer、qa' 'マーク「重要」があるため、有効な観点をすべて頼む'
	reset
	set_roster orchestrator "${side}code-reviewer" "${side}ux-reviewer"
	set_paths <<'DATA'
*.sh ux-reviewer
DATA
	set_files src/run.sh
	run
	expect_request ux-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 1 件・既定 0 件）'
done
unset EXPECT_KEY_PREFIX
reset
set_roster orchestrator codex-code-reviewer claude-implementer
set_files src/run.sh
run
EXPECT_KEY_PREFIX=codex- expect_request code-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
echo 'PASS review-next: 新しいキーのロールの一覧でも、対応を書き換えずに、観点が旧キーと同じに選ばれ、有効な観点を決める'

reset
echo 1 >"$test_dir/watch-status"
run
expect_status 1
expect_no_comment
grep -q '依頼を書けません' "$test_dir/err"
[[ ! -s $test_dir/out ]]
reset
touch "$test_dir/post-fail"
run
expect_status 1
grep -q 'コメントの投稿に失敗した' "$test_dir/err"
[[ ! -s $test_dir/out ]]
[[ $(<"$test_dir/watch-calls") == "watch test-issue trigger-1 "*$'\nunwatch test-issue' ]] || fail "投稿の失敗で監視を消していない: $(<"$test_dir/watch-calls")"
reset
set_roster orchestrator claude-implementer
run
expect_status 1
expect_no_comment
[[ ! -s $test_dir/watch-calls ]]
grep -q 'レビューと E2E のロールがない' "$test_dir/err"
reset
touch "$test_dir/labels-fail"
run
expect_status 1
expect_no_comment
[[ ! -s $test_dir/watch-calls ]]
reset
jq '.metadata.pr_url = ""' "$test_dir/issue.base.json" >"$test_dir/issue.json"
run
expect_status 1
expect_no_comment
grep -q 'PR を決められない' "$test_dir/err"
reset
jq '.metadata.repository = "demo/other"' "$test_dir/issue.base.json" >"$test_dir/issue.json"
run
expect_status 1
expect_no_comment
reset
status=0
(cd "$test_dir" && bash monitor/squad-review-next request test-issue trigger-1 abc123) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 1
expect_no_comment
grep -q '完全な SHA' "$test_dir/err"
status=0
(cd "$test_dir" && bash monitor/squad-review-next request test-issue) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 2
status=0
(cd "$test_dir" && bash monitor/squad-review-next decide test-issue) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 2
grep -q '使い方' "$test_dir/err"
echo 'PASS review-next: 監視が入らない、投稿に失敗する、ロールがない、タスクを読めない、PR を決められない、SHA が不正なときは、依頼を書かず標準エラーに理由を出して終わる'

reset
run
expect_request code-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
plain_body=$(jq -rs '.[0].body' "$test_dir/posted.jsonl")
plain_out=$(<"$test_dir/out")
plain_watch=$(<"$test_dir/watch-calls")
[[ $plain_body != *'組み直し'* ]] || fail "付けないのに組み直しの行がある: $plain_body"
reset
run --rework-none
expect_status 0
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "コメントが 1 件でない: $(<"$test_dir/posted.jsonl")"
rework_body=$(jq -rs '.[0].body' "$test_dir/posted.jsonl")
expected_body=$(printf '%s\n組み直し: なし\n%s' "$(sed -n 1p <<<"$plain_body")" "$(sed -n '2,$p' <<<"$plain_body")")
[[ $rework_body == "$expected_body" ]] || { printf '期待した本文:\n%s\n実際の本文:\n%s\n' "$expected_body" "$rework_body" >&2; exit 1; }
[[ $(sed -n 1p <<<"$rework_body") == "確認するコミット: $sha" && $(sed -n 2p <<<"$rework_body") == '組み直し: なし' ]] || fail "組み直しの行が確認するコミットの次にない: $rework_body"
[[ $(grep -c '^組み直し:' <<<"$rework_body") == 1 && $(grep -c '組み直し' <<<"$rework_body") == 1 ]] || fail "組み直しの行が 1 つでない: $rework_body"
[[ $(<"$test_dir/out") == "$plain_out" && $(<"$test_dir/watch-calls") == "$plain_watch" ]] || fail "--rework-none で出力か監視が変わった: $(<"$test_dir/out") $(<"$test_dir/watch-calls")"
for extra in --rework --rework-none= rework-none ''; do
	reset
	status=0
	(cd "$test_dir" && bash monitor/squad-review-next request test-issue trigger-1 "$sha" "$extra") >"$test_dir/out" 2>"$test_dir/err" || status=$?
	expect_status 2
	expect_no_comment
	[[ ! -s $test_dir/watch-calls ]] || fail "使い方の誤りで監視を入れた: $(<"$test_dir/watch-calls")"
	grep -q '使い方' "$test_dir/err" && grep -qF -- '[--rework-none]' "$test_dir/err" || fail "使い方の文が出ない: $(<"$test_dir/err")"
done
reset
status=0
(cd "$test_dir" && bash monitor/squad-review-next request test-issue trigger-1 "$sha" --rework-none --rework-none) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 2
expect_no_comment
reset
status=0
(cd "$test_dir" && bash monitor/squad-review-next request test-issue trigger-1 --rework-none) >"$test_dir/out" 2>"$test_dir/err" || status=$?
expect_status 1
expect_no_comment
grep -q '完全な SHA' "$test_dir/err"
echo 'PASS review-next: request の末尾に --rework-none を付けると、確認するコミット: の次の列 0 に 組み直し: なし を 1 行だけ書き、ほかの本文・出力・監視は変えない。付けなければ行はなく、ほかの引数は終了 2、確認するコミットの位置に置いたときは SHA の誤りで終了 1'

add_comment() {
	local base
	base=$(fixture issue-comments agent)
	jq --argjson base "$base" --arg id "$1" --arg at "$2" --arg text "$3" --arg author "${4:-orchestrator}" \
		'. + [$base + {id: $id, author_id: $author, created_at: $at, content: $text}]' \
		"$test_dir/comments.json" >"$test_dir/comments.new"
	mv "$test_dir/comments.new" "$test_dir/comments.json"
}
reason='変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
reason_redo='2 回目から選び直した。前の回が ❌・読めない・返事なし: code-reviewer'
reason_diff='2 回目から選び直した。直しの差分が対応に当たるか、差分を読めない: code-reviewer'
expect_state_calls() {
	[[ $(<"$test_dir/state-calls") == "$1" ]] || fail "state-calls が違う。期待: $1 実際: $(<"$test_dir/state-calls")"
}
reset
add_comment fix-latest 2026-11-10T12:02:00Z $'/note 修正の依頼: 2 回目\r\n頼む範囲: 種類単位（src/cart/Badge.tsx:formatCount）\r\n頼む範囲: 種類単位（src/別の箇所.ts:規則 A）'
add_comment fix-old 2026-11-10T12:01:00Z $'修正の依頼: 1 回目\n頼む範囲: 種類単位（古い箇所）'
run
expect_request code-reviewer "$reason" $'列挙を頼む箇所: src/cart/Badge.tsx:formatCount\n列挙を頼む箇所: src/別の箇所.ts:規則 A' 再確認
add_comment fix-next 2026-11-10T12:03:00Z '修正の依頼: 3 回目'
: >"$test_dir/posted.jsonl"; : >"$test_dir/watch-calls"
run
expect_request code-reviewer "$reason" '' 再確認
reset
add_comment note 2026-11-10T12:01:00Z $'頼む範囲: 種類単位（箇所）\n```text\n修正の依頼: 1 回目\n```'
add_comment other-role 2026-11-10T12:02:00Z '修正の依頼: 1 回目' qa
run
expect_request code-reviewer "$reason"
reset
add_comment leader-fix 2026-11-10T12:01:00Z $'修正の依頼: 1 回目\n頼む範囲: 種類単位（リーダーの箇所）'
add_comment qa-note 2026-11-10T12:02:00Z $'修正の依頼: 2 回目\n頼む範囲: 種類単位（QA の箇所）' qa
run
expect_request code-reviewer "$reason" '列挙を頼む箇所: リーダーの箇所' 再確認
reset
add_comment qa-note 2026-11-10T12:02:00Z $'修正の依頼: 1 回目\n頼む範囲: 種類単位（QA の箇所）' qa
run
expect_request code-reviewer "$reason"
reset
add_comment fix 2026-11-10T12:02:00Z $'修正の依頼: 2 回目\n頼む範囲: 種類単位（箇所）'
add_comment review-old 2026-11-10T12:01:00Z '返事を待つロール: reviewer'
run
expect_request code-reviewer "$reason" '列挙を頼む箇所: 箇所' 再確認
add_comment review-new 2026-11-10T12:03:00Z '返事を待つロール: reviewer'
: >"$test_dir/posted.jsonl"; : >"$test_dir/watch-calls"
run
expect_request code-reviewer "$reason" '' 再確認
echo 'PASS review-next: 最新の修正の依頼の範囲を同じ順で写し、範囲なし・依頼なし・再確認済みでは足さない'

reset
add_comment fix 2026-11-10T12:02:00Z $'修正の依頼: 2 回目\n頼む範囲: 種類単位（箇所）'
add_comment review-former 2026-11-10T12:03:00Z "$(jq -nr '"\u8fd4\u4e8b\u3092\u5f85\u3064\u5f79: reviewer"')"
run
expect_request code-reviewer "$reason" '列挙を頼む箇所: 箇所' 再確認
echo 'PASS review-next: 前の名前の回の行は、行がないコメントと同じに扱う'

reset
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@qa](mention://agent/qa)\n観点: qa（テスト）'
add_comment decide 2026-11-10T12:02:00Z '返事の待ち: 次の依頼を決めます' qa
add_comment fix 2026-11-10T12:03:00Z $'修正の依頼: 1 回目\n前の回: review' qa
run
expect_request 'code-reviewer、qa' '2 回目から選び直した。前の回が ❌・読めない・返事なし: qa。前の回で選ばなかった観点が PR 全体の対応に当たる: code-reviewer' '' 再確認
echo 'PASS review-next: 頼まれた回の決める実行が書いた修正の依頼も再確認にする'
prev_sha=fedcba9876543210fedcba9876543210fedcba98
add_review_round() { add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: '"$prev_sha"$'\n観点: code-reviewer（テスト）\nレビューの回: 初回'; }
review_result=$'/note\n✅ code-reviewer: 指摘なし\n設計への指摘: なし\n返事の回: review\n確認したコミット: '
add_review_result() { add_comment review-result "${1:-2026-11-10T12:02:00Z}" "$review_result$prev_sha" code-reviewer; }
add_fix_round() { add_comment fix 2026-11-10T12:03:00Z $'修正の依頼: 1 回目\n前の回: '"${1:-review}"; }
for state in ahead identical; do
	reset
	add_review_round
	add_review_result
	add_fix_round
	fixture gh-compare | jq --arg state "$state" '.status = $state' >"$test_dir/compare.json"
	run
	expect_request code-reviewer "$reason_diff" '' 再確認 "見る範囲: ${prev_sha}..${sha}"
	[[ $(<"$test_dir/compare-calls") == "${prev_sha}...${sha}"$'\n'"${prev_sha}...${sha}" ]] || fail "比べる範囲が違う: $(<"$test_dir/compare-calls")"
done
reset
add_review_round
add_review_result
add_comment fix 2026-11-10T12:03:00Z $'修正の依頼: 1 回目\n前の回: review\n頼む範囲: 種類単位（箇所）'
run
expect_request code-reviewer "$reason_diff" '列挙を頼む箇所: 箇所' 再確認 "見る範囲: ${prev_sha}..${sha}"
reset
add_review_round
add_review_result
add_fix_round
set_files web/run.tsx
run
expect_status 0
[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -c '^見る範囲: ') == 0 ]] || fail '前の回にいない qa を含む再確認に見る範囲がある'
[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -c '^読む範囲:') == 0 ]] || fail 'qa を含む依頼に読む範囲の行がある'
reset
add_review_round
add_fix_round
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_review_round
add_review_result 2026-11-10T12:00:00Z
add_fix_round
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: '"$prev_sha"$'\n観点: code-reviewer（テスト）' code-reviewer
add_review_result
add_fix_round
run
expect_request code-reviewer "$reason" '' 再確認
for correction in "$review_result$sha" "$review_result$prev_sha"$'\n未実行: 検証スキルが未記入' \
	"${review_result/✅/結果}$prev_sha"; do
	reset
	add_review_round
	add_review_result
	add_comment correction 2026-11-10T12:02:30Z "$correction" code-reviewer
	add_fix_round
	run
	expect_request code-reviewer "$reason_redo" '' 再確認
done
reset
add_review_round
add_comment old-result 2026-11-10T12:01:30Z "$review_result$sha" code-reviewer
add_comment review-result 2026-11-10T12:02:00Z "$review_result$prev_sha"$'\n> 修正の依頼: 前に頼まれた箇所' code-reviewer
add_fix_round
run
expect_request code-reviewer "$reason_diff" '' 再確認 "見る範囲: ${prev_sha}..${sha}"
for state in diverged behind; do
	reset
	add_review_round
	add_review_result
	add_fix_round
	fixture gh-compare | jq --arg state "$state" '.status = $state' >"$test_dir/compare.json"
	run
	expect_request code-reviewer "$reason_diff" '' 再確認
done
reset
add_review_round
add_review_result
add_fix_round
touch "$test_dir/compare-fail"
run
expect_request code-reviewer "$reason_diff" '' 再確認
reset
add_review_round
add_fix_round gone
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n観点: code-reviewer（テスト）'
add_fix_round
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: 不明\n観点: code-reviewer（テスト）'
add_fix_round
run
expect_request code-reviewer "$reason_redo" '' 再確認
reset
add_comment review 2026-11-10T12:01:00Z $'見直しの種類: 最終レビュー\n返事を待つロール: [@code-reviewer](mention://agent/code-reviewer)\n確認するコミット: '"$prev_sha"
add_fix_round
run
expect_request code-reviewer "$reason" '' 再確認
add_comment fix-noprev 2026-11-10T12:04:00Z '修正の依頼: 2 回目'
: >"$test_dir/posted.jsonl"; : >"$test_dir/watch-calls"
run
expect_request code-reviewer "$reason" '' 再確認
[[ ! -s $test_dir/compare-calls ]] || fail "前の回を決められないのに比べた: $(<"$test_dir/compare-calls")"
reset
add_review_round
run
expect_request code-reviewer "$reason_redo"
[[ ! -s $test_dir/compare-calls ]] || fail '初回で比べた'
echo 'PASS review-next: 再確認は前の回のコミットが祖先のときだけ見る範囲と再確認の読む範囲を置き、祖先でない・見つからない・読めないときは置かない'
origin_sha=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
code_mention='[@demo-code-reviewer-test](mention://agent/code-reviewer)'
principal_mention='[@demo-claude-principal-test](mention://agent/claude-principal)'
minor_pattern='^軽微の判定の範囲:'
minor_line() { printf '軽微の判定の範囲: 起点: %s head: %s' "${1:-$origin_sha}" "${2:-$sha}"; }
add_origin_rounds() {
	local mark=${1:-✅} flow=${2:-通常}
	add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: '"$code_mention"$'\n確認するコミット: '"$origin_sha"$'\n観点: code-reviewer（テスト）\nレビューの回: 初回'
	add_comment review-result 2026-11-10T12:02:00Z $'/note\n✅ code-reviewer: 指摘なし\n設計への指摘: なし\n返事の回: review\n確認したコミット: '"$origin_sha" code-reviewer
	add_comment final 2026-11-10T12:03:00Z $'見直しの種類: 最終レビュー\n確認するコミット: '"$origin_sha"$'\n見る範囲: PR の差分全体\n返事を待つロール: '"$principal_mention"$'\n振り分け: Claude で足りる。工程: principal\n前の回: review\n対象の PR: https://github.com/demo/project/pull/7'
	add_comment final-result 2026-11-10T12:04:00Z $'/note\n'"$mark"$' claude-principal: 結果\n設計への指摘: なし\n返事の回: final\n確認したコミット: '"$origin_sha" claude-principal
	[[ $flow == 通常 ]] || add_comment flow 2026-11-10T11:00:00Z "フロー: ${flow}"
}
set_principal_roster() { set_roster claude-implementer orchestrator claude-principal "$@"; }
posted_minor() { jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep "$minor_pattern" || true; }
expect_minor() {
	expect_status 0
	[[ $(posted_minor) == "$1" ]] || fail "軽微の判定の範囲の行が違う。期待: $1 実際: $(posted_minor)"
}
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
run
expect_minor "$(minor_line)"
[[ $(<"$test_dir/compare-calls") == "${origin_sha}...${sha}"$'\n'"${origin_sha}...${sha}" ]] || fail "比べる範囲が違う: $(<"$test_dir/compare-calls")"
jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -q '^観点: code-reviewer（' || fail 'code-reviewer だけを頼んでいない'
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
add_comment fix 2026-11-10T12:05:00Z $'修正の依頼: 1 回目\n前の回: review'
run
expect_minor "$(minor_line)"
[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -n -e '^見る範囲:' -e "$minor_pattern" | cut -d: -f2 | tr '\n' ' ') == '見る範囲 軽微の判定の範囲 ' ]] \
	|| fail "見る範囲の行の次に軽微の判定の範囲を置いていない: $(jq -rs '.[0].body' "$test_dir/posted.jsonl")"
echo 'PASS review-next: request は、通常フローの最終レビューが通った起点があり、起点が head の祖先なら、見る範囲の次に軽微の判定の範囲を置く'

reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
set_issue_labels label-imp
run
expect_minor ''
echo 'PASS review-next: request は、重要のタスクに軽微の判定の範囲を置かない'

for mark in ❌ ⚠️; do
	reset
	set_principal_roster "${all_roles[@]}"
	add_origin_rounds "$mark"
	run
	if [[ $mark == ❌ ]]; then expect_minor ''; else expect_minor "$(minor_line)"; fi
done
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
add_comment later-final 2026-11-10T12:06:00Z $'見直しの種類: 最終レビュー\n確認するコミット: '"$origin_sha"$'\n見る範囲: PR の差分全体\n返事を待つロール: '"$principal_mention"$'\n振り分け: Claude で足りる。工程: principal\n前の回: review\n対象の PR: https://github.com/demo/project/pull/7'
run
expect_minor ''
reset
set_principal_roster "${all_roles[@]}"
add_comment review 2026-11-10T12:01:00Z $'返事を待つロール: '"$code_mention"$'\n確認するコミット: '"$origin_sha"$'\n観点: code-reviewer（テスト）\nレビューの回: 初回'
run
expect_minor ''
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
add_comment final-result-other 2026-11-10T12:04:30Z $'/note\n✅ claude-principal: 結果\n設計への指摘: なし\n返事の回: final\n確認したコミット: bbbbbbbbbbbbbbbb' claude-principal
run
expect_minor ''
echo 'PASS review-next: request は、最終レビューに ❌ か、返事がないか、確認したコミットが合わない結果があれば起点を決めず、軽微の判定の範囲を置かない'

second_sha=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
add_comment review-2 2026-11-10T12:05:00Z $'返事を待つロール: '"$code_mention"$'\n確認するコミット: '"$second_sha"$'\n観点: code-reviewer（テスト）\nレビューの回: 再確認'
add_comment review-2-result 2026-11-10T12:06:00Z $'/note\n✅ code-reviewer: 指摘なし\n設計への指摘: なし\n返事の回: review-2\n確認したコミット: '"$second_sha" code-reviewer
add_comment final-2 2026-11-10T12:07:00Z $'見直しの種類: 最終レビュー\n確認するコミット: '"$second_sha"$'\n見る範囲: PR の差分全体\n返事を待つロール: '"$principal_mention"$'\n振り分け: Claude で足りる。工程: principal\n前の回: review-2\n対象の PR: https://github.com/demo/project/pull/7'
add_comment final-2-result 2026-11-10T12:08:00Z $'/note\n✅ claude-principal: 結果\n設計への指摘: なし\n返事の回: final-2\n確認したコミット: '"$second_sha" claude-principal
run
expect_minor "$(minor_line "$second_sha")"
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
add_comment skipped-merge 2026-11-10T12:06:00Z $'マージの依頼: 人間へ\n確認するコミット: '"$sha"
run
expect_minor "$(minor_line)"
echo 'PASS review-next: request は、起点を最後の最終レビューの回から決め、最終レビューの回を足さない後の動きでは動かさない'

for state in diverged behind identical; do
	reset
	set_principal_roster "${all_roles[@]}"
	add_origin_rounds
	fixture gh-compare | jq --arg state "$state" '.status = $state' >"$test_dir/compare.json"
	run
	expect_minor ''
done
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
touch "$test_dir/compare-fail"
run
expect_minor ''
echo 'PASS review-next: request は、起点と head の比べが ahead でないか読めないとき、軽微の判定の範囲を置かない'

reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
set_files web/run.tsx
run
expect_minor "$(minor_line)"
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds
set_files src/run.sh:web/run.tsx
run
expect_minor "$(minor_line)"
reset
set_principal_roster qa
add_origin_rounds
set_files src/run.sh
run
expect_minor ''
reset
set_roster claude-implementer orchestrator "${all_roles[@]}"
add_origin_rounds
run
expect_minor ''
reset
set_principal_roster "${all_roles[@]}"
add_origin_rounds ✅ 短縮
run
expect_minor ''
echo 'PASS review-next: request は、code-reviewer を頼まないか、最上位のロールがないか、短縮フローなら、軽微の判定の範囲を置かない'

for scope in '頼む範囲: 種類単位' '頼む範囲: 個別（箇所）' '頼む範囲: 種類単位（）'; do
	reset
	add_comment fix 2026-11-10T12:01:00Z $'修正の依頼: 2 回目\n'"$scope"
	run
	expect_status 1
	expect_no_comment
	[[ ! -s $test_dir/watch-calls ]] || fail '不正な範囲で監視を入れた'
	grep -qF '頼む範囲: の行の形が違う' "$test_dir/err"
done
reset
: >"$test_dir/comments-fail"
run
expect_status 1
expect_no_comment
[[ ! -s $test_dir/watch-calls ]] || fail 'コメントを読めず監視を入れた'
grep -qF 'コメントを読めない' "$test_dir/err"
echo 'PASS review-next: コメントを読めないときと範囲の行が不正なときは、監視を入れる前に失敗する'

reset
set_files src/run.sh
run
expect_request code-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -c '^読む範囲:') == 1 ]] || fail '読む範囲の行が 1 回でない'
[[ $(jq -rs '.[0].body | rtrimstr("\n") | split("\n") | last' "$test_dir/posted.jsonl") == "$read_range_review" ]] || fail '読む範囲の行が最後にない'
reset
set_roster orchestrator qa
set_files README.md
run
expect_request qa '対応で選んだ観点が有効な観点にないため、有効な観点をすべて頼む'
[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -c '^読む範囲:') == 0 ]] || fail 'E2E だけの依頼に読む範囲の行がある'
reset
set_files web/run.tsx
run
expect_request 'code-reviewer、ux-reviewer、qa' '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
[[ $(jq -rs '.[0].body' "$test_dir/posted.jsonl" | grep -c '^読む範囲:') == 0 ]] || fail '併頼に読む範囲の行がある'
echo 'PASS review-next: 読む範囲の行は、E2E を待つロールを含まない依頼にだけ、制御行の最後に 1 回置く'

reset
add_comment fenced 2026-11-10T12:01:00Z $'頼む範囲: 種類単位（箇所）\n```text\n修正の依頼: 1 回目\n```'
run
expect_request code-reviewer "$reason"
grep -qx '数えない行: fenced 3 行目: .*' "$test_dir/err" || fail "数えない行を標準エラーに出していない: $(<"$test_dir/err")"
[[ $(<"$test_dir/out") != *数えない行* ]] || fail "数えない行を標準出力に出している: $(<"$test_dir/out")"
echo 'PASS review-next: 数えない行を標準エラーへ出し、標準出力と依頼は変えない'

reset
run
expect_request code-reviewer "$reason"
expect_state_calls $'show test-issue\nstage test-issue レビュー ▶ 1 回目を頼んだ posted-comment\nstage test-issue E2E ⏭ QA を選ばない変更 --turn agent'
reset
set_files web/run.tsx
printf '| 工程 | 状態 | 結論 | 根拠 |\n| --- | --- | --- | --- |\n| 実装 | ▶ | コンフリクトを直す |  |\n' >"$test_dir/state-show"
add_review_round
add_comment qa-note 2026-11-10T12:01:30Z $'返事を待つロール: [@qa](mention://agent/qa)\n観点: qa（テスト）' qa
run
expect_status 0
expect_state_calls $'show test-issue\nstage test-issue 実装 ✅ 直しを積んだ https://github.com/demo/project/pull/7\nstage test-issue レビュー ▶ 2 回目を頼んだ posted-comment\nstage test-issue E2E ▶ --turn agent'
reset
printf '| 実装 | ✅ | 2 フェーズ |  |\n| レビュー | ▶ |  |  |\n' >"$test_dir/state-show"
run
expect_status 0
! grep -q '^stage test-issue 実装 ' "$test_dir/state-calls" || fail "実装が ▶ でないのに書いた: $(<"$test_dir/state-calls")"
echo 'PASS review-next: 依頼のあと、直しが積まれた実装を閉じ、レビューの回と E2E の行を書いてエージェントの番にする'

reset
printf '今の状態の行数: 41（目安 40 を超えた）\n今の状態: 書いた 41 行\n' >"$test_dir/state-out"
run
expect_status 0
[[ $(<"$test_dir/out") == *$'\n依頼: posted-comment\n今の状態の行数: 41（目安 40 を超えた）\n今の状態の行数: 41（目安 40 を超えた）' ]] || fail "知らせの行だけを出していない: $(<"$test_dir/out")"
reset
echo '本文を読めない' >"$test_dir/state-fail"
run
expect_status 0
[[ $(<"$test_dir/out") == "観点: code-reviewer（${reason}）"$'\n依頼: posted-comment\n今の状態のセクションを書けない: 本文を読めない\n今の状態のセクションを書けない: 本文を読めない\n今の状態のセクションを書けない: 本文を読めない' ]] || fail "書けないときの出力が違う: $(<"$test_dir/out")"
[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "依頼が 1 件でない: $(<"$test_dir/posted.jsonl")"
echo 'PASS review-next: セクションの知らせの行を出し、セクションを書けなくても依頼の結果と終了コードは変えない'

for section_word in セクション $'\xe7\xaf\x80'; do
	reset
	rebuild="今の状態の${section_word}を作り直した（前の${section_word}: note-1）"
	printf '%s\n' "$rebuild" >"$test_dir/state-out"
	REVIEW_NEXT_TEST_STATE_MISSING="今の状態の${section_word}がない" run
	expect_status 0
	[[ $(<"$test_dir/out") == "観点: code-reviewer（${reason}）"$'\n依頼: posted-comment\n'"$rebuild"$'\n'"$rebuild" ]] || fail "未作成と作り直しの出力が違う: $(<"$test_dir/out")"
done
echo 'PASS review-next: 新旧どちらの表示でも、未作成をエラーにせず、作り直しの控えのコメント ID を出す'

reset
set_reply_run other-trigger
run
expect_status 5
[[ $(<"$test_dir/out") == '返信先: 合わない 親: trigger-1 きっかけ: other-trigger まとめて届いた: なし' ]] || fail "合わない行が違う: $(<"$test_dir/out")"
[[ ! -s $test_dir/posted.jsonl && ! -s $test_dir/watch-calls ]] || fail "合わないのに書くか監視した"
echo 'PASS review-next: request は、親がきっかけに合わなければ、何も書かず監視せずに 5 で止まる'

reset
set_reply_run trigger-1
run
expect_request code-reviewer '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
reset
set_reply_run other-trigger '["trigger-1"]'
run
[[ $status == 0 && $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "まとめて届いた親で止まった: $(<"$test_dir/out")"
echo 'PASS review-next: request は、親がきっかけか、まとめて届いたコメントなら、そのまま書く'

reset
set_reply_run trigger-1
reject_reply
run
expect_status 5
[[ $(<"$test_dir/out") == "返信先: 拒否 親: trigger-1 示された親: $reply_uuid" ]] || fail "拒否の行が違う: $(<"$test_dir/out")"
[[ ! -s $test_dir/posted.jsonl ]] || fail "拒否されたのに書けている"
[[ $(jq -s length "$test_dir/rejected.jsonl") == 1 ]] || fail "投稿の試みが 1 回でない: $(<"$test_dir/rejected.jsonl")"
grep -q '^watch ' "$test_dir/watch-calls" && grep -q '^unwatch ' "$test_dir/watch-calls" || fail "監視を外していない: $(<"$test_dir/watch-calls")"
rm "$test_dir/reject-add"
: >"$test_dir/watch-calls"
run
[[ $status == 0 && $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "拒否のあとにやり直せない: $(<"$test_dir/out")"
echo 'PASS review-next: request は、投稿が返信先で拒まれたら、監視を外して 5 で止まり、やり直せる'

reset
set_reply_run trigger-1
printf 'Error: 409 squad leader recorded no_action; comments are not allowed for this task' >"$test_dir/reject-add"
run
expect_status 1
[[ $(<"$test_dir/out") != *返信先* ]] || fail "返信先の問題でないのに返信先の行が出た: $(<"$test_dir/out")"
echo 'PASS review-next: request は、返信先と関係のない拒否では 5 にしない'

source "$root/tests/task-state-real-lib.sh"
reset
use_real_task_state
"$test_dir/monitor/squad-task-state" stage test-issue マージの判断 ▶ マージを頼む "$posted_id" >/dev/null
"$test_dir/monitor/squad-task-state" now test-issue --turn human --human マージの判断 --comment "$posted_id" --stage マージの判断 >/dev/null
grep -qxF "今の状態: マージの判断（人間の番）。人間がすること: マージの判断（[依頼](mention://comment/${posted_id})）" "$task_body" || fail "依頼の前が人間の番でない: $(<"$task_body")"
run
expect_status 0
grep -qxF '今の状態: レビュー（エージェントの番）。人間がすること: なし' "$task_body" || fail "依頼のあとがエージェントの番でない: $(<"$task_body")"
grep -q '^| マージの判断 | — |' "$task_body" || fail "後の工程が戻っていない: $(<"$task_body")"
echo 'PASS review-next: マージの依頼で人間の番になったあとにレビューを頼むと、行がエージェントの番になる'

assert_no_rejected_calls
