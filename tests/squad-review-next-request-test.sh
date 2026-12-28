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
set_roster claude-implementer orchestrator code-reviewer qa
set_issue_labels label-imp
run
expect_request 'code-reviewer、qa' 'マーク「重要」があるため、有効な観点をすべて頼む'
reset
set_roster claude-implementer orchestrator code-reviewer qa
set_files web/App.tsx src/auth/login.py
run
expect_request 'code-reviewer、qa' '変えたファイル 2 件が対応に当たった（プロジェクト 0 件・既定 2 件）'
reset
set_roster claude-implementer orchestrator qa
set_files README.md
run
expect_request qa '対応で選んだ観点が有効な観点にないため、有効な観点をすべて頼む'
echo 'PASS review-next: ロールの一覧にあるロールだけを有効な観点とし、重なりが空なら有効な観点をすべて頼む'

for side in claude- codex-; do
	export EXPECT_KEY_PREFIX=$side
	reset
	set_roster claude-implementer orchestrator "${side}code-reviewer" "${side}ux-reviewer" "${side}security-reviewer" "${side}performance-reviewer" qa
	set_files src/run.sh:web/run.tsx
	run
	expect_request 'code-reviewer、ux-reviewer、qa' '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'
	[[ $(<"$test_dir/review-pick-calls") == "pick test-issue review code-reviewer ux-reviewer qa --via request --commit $sha" ]] || fail "使用率の確認の引数: $(<"$test_dir/review-pick-calls")"
	reset
	set_roster claude-implementer orchestrator "${side}code-reviewer" "${side}ux-reviewer" "${side}security-reviewer" "${side}performance-reviewer" qa
	set_files src/run.sh:data/old.bin
	run
	expect_request "$all" '対応に当たらないファイルが 1 件あるため、有効な観点をすべて頼む'
	reset
	set_roster claude-implementer orchestrator "${side}code-reviewer" "${side}security-reviewer" qa
	set_issue_labels label-imp
	run
	expect_request 'code-reviewer、security-reviewer、qa' 'マーク「重要」があるため、有効な観点をすべて頼む'
	reset
	set_roster claude-implementer orchestrator "${side}code-reviewer" "${side}ux-reviewer"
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

