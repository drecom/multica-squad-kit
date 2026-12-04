#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-decide-design-retained-test.sh で実行する。
# squad-review-next decide の、設計の役が `変えない` と決めた ⚠️ の設計への指摘が再確認のあとも残ること、
# 設計への指摘のまとめの行を囲み・引用の外だけで読むこと、返事の索引が回の数に比例して伸びることを確認する。準備は tests/review-next-decide-common.sh にある。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

sha2=89abcdef0123456789abcdef0123456789abcdef
pending_reason() { printf '設計への指摘: あり（⚠️ だけ。まとめて設計の役へ回す: %s）' "$1"; }
no_principal() { set_roster orchestrator code-reviewer qa; }
second_round() {
	review_round round-2 "$sha2" code-reviewer qa
	jq 'map(if .id == "round-2" then .content += "\n前の回: round-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
	printf 'コンフリクト: MERGEABLE head: %s\n' "$sha2" >"$test_dir/conf-out"
}
reply_id() { jq -r --arg role "$1" --arg round "$2" '[.[] | select(.author_id == $role and (.content | contains("返事の回: " + $round + "\n")))][0].id' "$test_dir/comments.json"; }
expect_merged() {
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "マージの依頼でない: $(<"$test_dir/out")"
}
list_one=$'指摘の一覧: 1 件\n- 1. 推奨: a.js:3。影響: 値がずれる'

# ---- 変えない と決めた指摘は、同じ役が後の回で ✅ を返しても、マージの依頼に載る（件数・行・読む深さ・元の結果）。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator '設計への指摘のまとめ: 依頼 1 件'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
original=$(reply_id code-reviewer round-1)
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 1 件\n- demo-code-reviewer-test 1. 推奨: a.js:3。影響: 値がずれる（元の結果: '"$original"$'）\n'* ]] || fail "残した指摘が載らない: $body"
[[ $body == *'残した指摘 1 件'* ]] || fail "読む深さに残した指摘が入らない: $body"
echo 'PASS review-next-decide-retained: 変えない と決めた設計への指摘は、再確認で ✅ になってもマージの依頼に件数・行・読む深さ・元の結果で載る'

# ---- 最新の結果にも同じ指摘があるときは、重ねて数えない。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator '設計への指摘のまとめ: 依頼 1 件'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
second_round
result round-2 code-reviewer ⚠️ "$sha2" なし 結果 "$list_one"
result round-2 qa ✅ "$sha2" なし
run round-2
expect_merged
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 1 件\n'* ]] || fail "同じ指摘を重ねて数えた: $body"
[[ $(grep -c '1. 推奨: a.js:3' <<<"$body") == 1 ]] || fail "同じ指摘の行が重なった: $body"
echo 'PASS review-next-decide-retained: 最新の結果にもある同じ指摘は重ねて数えない'

# ---- 済みの行がなければ、残した指摘に載せず、まとめの扱いで止まる（今のとおり）。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_leader "$(pending_reason code-reviewer)"
echo 'PASS review-next-decide-retained: まとめを回していない指摘は、マージの依頼に進まず止まる'

# ---- 設計への指摘のまとめの行は、囲み・引用・字下げの中のものを読まない。
for scene in fence quote indent; do
	reset
	no_principal
	base_round
	result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
	result round-1 qa ✅ "$sha" なし
	case $scene in
	fence) record=$'```\n設計への指摘のまとめ: 依頼 1 件\n設計への指摘のまとめ: 済み 1 件\n```' ;;
	quote) record=$'> 設計への指摘のまとめ: 依頼 1 件\n> 設計への指摘のまとめ: 済み 1 件' ;;
	indent) record=$'  設計への指摘のまとめ: 依頼 1 件\n  設計への指摘のまとめ: 済み 1 件' ;;
	esac
	add bundle-fake orchestrator "$record"
	run round-1
	expect_leader "$(pending_reason code-reviewer)"
	echo "PASS review-next-decide-retained: 設計への指摘のまとめの行が $scene の中にあるときは読まない"
done
# 囲みの外の本物の行は読む。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-real orchestrator $'設計への指摘のまとめ: 依頼 1 件\n```\nコード\n```\n設計への指摘のまとめ: 済み 1 件'
run round-1
expect_merged
echo 'PASS review-next-decide-retained: 囲みの外の設計への指摘のまとめの行は読む'

# ---- 規模。返事の数だけ全コメントを読み直さず、コメントと回の数に比例して伸びる。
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
    extra.append((rid, "orchestrator", f"確認するコミット: {sha}\n返事を待つ役: [@demo-code-reviewer-test](mention://agent/code-reviewer) [@demo-qa-test](mention://agent/qa)\n観点: code-reviewer qa（テスト）\n対象の PR: https://github.com/demo/project/pull/7"))
    for role in ("code-reviewer", "qa"):
        extra.append((f"{rid}-{role}", role, f"/note\n返事の回: {rid}\n確認したコミット: {sha}\n✅ demo-{role}-test: 結果\n設計への指摘: なし"))
fill = size - sum(len(c.get("content") or "") for c in comments) - sum(len(e[2]) for e in extra)
each = max(0, fill // max(1, count - len(comments) - len(extra)))
while len(comments) + len(extra) < count:
    # QA のログの行（1 行 80 文字）で、残りのバイト数を埋める。行の数が多いほど、返事ごとの読み直しが重い。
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
echo "PASS review-next-decide-retained: コメント $scale_comments 件、回 $scale_rounds 回でもマージの依頼へ進む（${elapsed} 秒）"
