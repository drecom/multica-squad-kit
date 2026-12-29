#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

v1=0123456789ab
v2=ba9876543210
sha2=89abcdef0123456789abcdef0123456789abcdef
roles_both='code-reviewer、security-reviewer'
no_principal() { set_roster orchestrator designer code-reviewer security-reviewer claude-fixer qa; }
design_round() {
	local id=$1 version=$2
	shift 2
	add "$id" orchestrator "見直しの種類: 設計の見直し${nl}確認するコミット: ${sha}${nl}返事を待つロール: $(mentions "$@")${version:+${nl}設計の版: ${version}}"
}
design_results() {
	local id=$1 code=$2 security=$3
	result "$id" code-reviewer "$code" "$sha" あり 設計
	result "$id" security-reviewer "$security" "$sha" あり 設計
}
approve() {
	add dv-approved orchestrator "設計を確認しました。${nl}設計の確認: 通った $1${2:+ $2}" ""
	printf '設計の版: %s\n' "${2:-$v1}" >"$test_dir/dv-out"
}
reviewed() {
	reset
	no_principal
	base_round
	design_round design-1 "$1" code-reviewer security-reviewer
}
code_review_passed() {
	all_ok round-1 "$sha" code-reviewer qa
	run round-1
}
expect_merged() {
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "マージの依頼でない: $(<"$test_dir/out")"
}
expect_design_row() {
	local body
	body=$(posted_body)
	[[ $body == *'設計の確認'* ]] || fail "設計の確認の行がない: $body"
	[[ $body != *'設計・'* && $body != *'data-squad-card="list"'* ]] || fail "設計の指摘の行が出た: $body"
}

for marks in '⚠️ ✅ code-reviewer' '❌ ✅ code-reviewer' '✅ ⚠️ security-reviewer' '⚠️ ⚠️ code-reviewer、security-reviewer'; do
	read -r code security named <<<"$marks"
	reviewed "$v1"
	design_results design-1 "$code" "$security"
	approve "$roles_both" "$v1"
	code_review_passed
	expect_leader "設計への指摘: あり（設計の確認の ${named}）"
done
echo 'PASS review-next-decide-design: 通した設計の版の回に ❌ か ⚠️ があると、指摘のロールを挙げて止まる'

reviewed "$v1"
set_merge_roster
design_results design-1 ⚠️ ✅
approve "$roles_both" "$v1"
all_ok round-1 "$sha" code-reviewer qa
set_principal_pick claude-principal
run round-1
expect_leader '設計への指摘: あり（設計の確認の code-reviewer）'
echo 'PASS review-next-decide-design: 最終レビューを頼む前にも止まる'

for version in '' "$v1"; do
	reviewed "$version"
	design_results design-1 ⚠️ ✅
	approve "$roles_both"
	code_review_passed
	expect_leader '設計への指摘: あり（設計の確認の code-reviewer）'
done
echo 'PASS review-next-decide-design: 通った行に設計の版がない前の形は、同じ設計の版と読む'

for approved in "$roles_both" 条件の照合; do
	reviewed "$v1"
	design_results design-1 ⚠️ ✅
	approve "$approved" "$v2"
	code_review_passed
	expect_merged
	expect_design_row
done
echo 'PASS review-next-decide-design: 設計の版が進んだあとに通していれば止まらず、設計の指摘の行を出さない'

reviewed "$v1"
design_results design-1 ✅ ✅
approve "$roles_both" "$v1"
code_review_passed
expect_merged
expect_design_row
echo 'PASS review-next-decide-design: 指摘のない設計の確認は、✅ の行を出す'

for carried in "$v2 merge" "$v1 stop"; do
	read -r version outcome <<<"$carried"
	reviewed "$v1"
	design_results design-1 ⚠️ ✅
	design_round design-2 "$version" security-reviewer
	jq 'map(if .id == "design-2" then .content += "\n前の回: design-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
	result design-2 security-reviewer ✅ "$sha" なし 設計
	approve security-reviewer "$version"
	code_review_passed
	if [[ $outcome == merge ]]; then
		expect_merged
		expect_design_row
	else
		expect_leader '設計への指摘: あり（設計の確認の code-reviewer）'
	fi
done
echo 'PASS review-next-decide-design: 前の回から引き継いだ指摘は、返した回の設計の版が、通した設計の版と同じときだけ止める'

for version in '' 0123 "${v1}${nl}設計の版: ${v1}"; do
	reviewed "$version"
	design_results design-1 ✅ ✅
	approve "$roles_both" "$v1"
	code_review_passed
	expect_leader '設計の確認の指摘を読めない（設計の版: の行が読めない'
done
echo 'PASS review-next-decide-design: 設計の回の設計の版が読めないときは止まる'

reviewed "$v1"
result design-1 code-reviewer ✅ "$sha" あり 設計
approve "$roles_both" "$v1"
code_review_passed
expect_leader '設計の確認の指摘を読めない（返事の結果がない'
echo 'PASS review-next-decide-design: 設計の回の結果がそろわないときは止まる'

reviewed "$v1"
design_results design-1 ⚠️ ✅
approve "$roles_both" "$v1"
result round-1 code-reviewer ⚠️ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_status 0
[[ $(head -n 1 "$test_dir/out") == '次の依頼: 修正' ]] || fail "修正の依頼でない: $(<"$test_dir/out")"
echo 'PASS review-next-decide-design: 直していない指摘があるときは、設計の確認より先に修正を頼む'

reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator '設計への指摘のまとめ: 依頼 1 件'
review_round round-2 "$sha2" code-reviewer qa
jq 'map(if .id == "round-2" then .content += "\n前の回: round-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
printf 'コンフリクト: MERGEABLE head: %s\n' "$sha2" >"$test_dir/conf-out"
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
[[ $(posted_body) != *'data-squad-card="list"'* ]] || fail "前の結果の指摘が載った: $(posted_body)"
echo 'PASS review-next-decide-design: 前のバージョンのまとめの行は読まず、前の結果の指摘を載せない'

rework_round() {
	local id=$1 version=$2
	shift 2
	add "$id" orchestrator "見直しの種類: 設計と PR の見直し${nl}確認するコミット: ${sha}${nl}返事を待つロール: $(mentions "$@")${version:+${nl}設計の版: ${version}}"
}

reviewed "$v1"
design_results design-1 ✅ ✅
rework_round rework-1 '' code-reviewer security-reviewer
result rework-1 code-reviewer ❌ "$sha" あり 設計
approve "$roles_both" "$v1"
code_review_passed
expect_merged
expect_design_row
reset
no_principal
base_round
rework_round rework-1 '' code-reviewer
approve "$roles_both" "$v1"
code_review_passed
expect_merged
expect_design_row
echo 'PASS review-next-decide-design: 設計のバージョンのない設計と PR の見直しは、設計の確認の回と数えない'

reviewed "$v1"
design_results design-1 ⚠️ ✅
rework_round rework-1 '' code-reviewer
result rework-1 code-reviewer ✅ "$sha" なし コード
approve "$roles_both" "$v1"
code_review_passed
expect_leader '設計への指摘: あり（設計の確認の code-reviewer）'
echo 'PASS review-next-decide-design: バージョンのない手戻りの見直しの前の設計の確認に、同じバージョンの指摘があれば止まる'

for flag in 'なし merge' 'あり stop'; do
	read -r design outcome <<<"$flag"
	reviewed "$v1"
	rework_round rework-1 "$v1" code-reviewer security-reviewer
	result rework-1 code-reviewer ⚠️ "$sha" "$design" 指摘
	result rework-1 security-reviewer ✅ "$sha" なし 指摘
	approve "$roles_both" "$v1"
	code_review_passed
	if [[ $outcome == merge ]]; then
		expect_merged
		expect_design_row
	else
		expect_leader '設計への指摘: あり（設計の確認の code-reviewer）'
	fi
done
echo 'PASS review-next-decide-design: バージョンのある設計と PR の見直しでは、設計への指摘がある結果だけで止まる'

scale_comments=${REVIEW_NEXT_TEST_SCALE_COMMENTS:-60}
scale_bytes=${REVIEW_NEXT_TEST_SCALE_BYTES:-60000}
scale_rounds=${REVIEW_NEXT_TEST_SCALE_ROUNDS:-20}
reset
no_principal
base_round
all_ok round-1 "$sha" code-reviewer qa
python3 -I - "$test_dir" "$scale_comments" "$scale_bytes" "$scale_rounds" "$sha" <<'PY'
import json, sys
base, count, size, rounds, sha = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]
comments = json.load(open(f"{base}/comments.json"))
template = comments[0]
extra = []
for index in range(2, rounds + 1):
    rid = f"scale-round-{index}"
    extra.append((rid, "orchestrator", f"確認するコミット: {sha}\n返事を待つロール: [@demo-code-reviewer-test](mention://agent/code-reviewer) [@demo-qa-test](mention://agent/qa)\n観点: code-reviewer qa（テスト）\n対象の PR: https://github.com/demo/project/pull/7"))
    for role in ("code-reviewer", "qa"):
        extra.append((f"{rid}-{role}", role, f"/note\n返事の回: {rid}\n確認したコミット: {sha}\n✅ demo-{role}-test: 結果\n設計への指摘: なし"))
fill = size - sum(len(c.get("content") or "") for c in comments) - sum(len(e[2]) for e in extra)
each = max(0, fill // max(1, count - len(comments) - len(extra)))
while len(comments) + len(extra) < count:
    extra.append((f"scale-log-{len(extra)}", "qa", "\n".join(f"QA のログ {line}: " + "x" * 60 for line in range(max(1, -(-each // 80))))))
for index, (cid, author, content) in enumerate(extra):
    comments.append({**template, "id": cid, "author_id": author, "author_type": "agent", "content": content,
                     "created_at": f"2026-11-11T{index // 3600:02d}:{index % 3600 // 60:02d}:{index % 60:02d}Z", "parent_id": "round-0"})
json.dump(comments, open(f"{base}/comments.json", "w"), ensure_ascii=False)
PY
printf 'コンフリクト: MERGEABLE head: %s\n' "$sha" >"$test_dir/conf-out"
last=scale-round-$scale_rounds
jq --arg id "$last" 'map(select(.id == $id) |= (.content |= sub("確認するコミット: [0-9a-f]+"; "確認するコミット: '"$sha"'")))' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
started=$SECONDS
run "$last"
elapsed=$((SECONDS - started))
expect_merged
[[ $(jq length "$test_dir/comments.json") -ge $scale_comments ]] || fail "コメントの数が足りない"
echo "PASS review-next-decide-design: コメント $scale_comments 件、回 $scale_rounds 回でもマージの依頼へ進む（${elapsed} 秒）"
