#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-decide-design-retained-test.sh で実行する。
# squad-review-next decide の、設計の役が `変えない` と決めた ⚠️ の設計への指摘が再確認のあとも残ること、
# 設計への指摘のまとめの行を囲み・引用の外だけで読むこと、返事の索引が回の数に比例して伸びることを確認する。準備は tests/review-next-decide-common.sh にある。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

sha2=89abcdef0123456789abcdef0123456789abcdef
pending_reason() { printf '設計への指摘: あり（⚠️ だけ。まとめて設計の役へ回す: %s）' "$1"; }
no_principal() { set_roster orchestrator designer code-reviewer qa; }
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
# 依頼のコメント。指摘ごとに、番号・役・結果のコメントへのリンク（ID）の行を置く。
request_body() { # 件数 ID[:結果での番号]...（まとめの番号は 1 から順に振る。結果での番号を省くと、まとめの番号と同じ）
	local count=$1 index=1 body id number
	shift
	body="設計への指摘のまとめ: 依頼 $count 件"
	for id; do
		number=$index
		[[ $id == *:* ]] && number=${id#*:} id=${id%%:*}
		body+=$'\n'"- 指摘 $index: code-reviewer https://example.test/issue#comment-${id}（結果の ${number} 番）"
		index=$((index + 1))
	done
	printf '%s' "$body"
}
list_one=$'指摘の一覧: 1 件\n- 1. 推奨: a.js:3。影響: 値がずれる'
list_two=$'指摘の一覧: 2 件\n- 1. 推奨: a.js:3。影響: 値がずれる\n- 2. 推奨: b.js:9。影響: 順がずれる'
list_b=$'指摘の一覧: 1 件\n- 1. 推奨: b.js:9。影響: 順がずれる'

# ---- 変えない と決めた指摘は、同じ役が後の回で ✅ を返しても、マージの依頼に載る（件数・行・読む深さ・元の結果）。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 1 "$(reply_id code-reviewer round-1)")"
add bundle-handled designer '設計への指摘の扱い: 1 変えない'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
original=$(reply_id code-reviewer round-1)
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 1 件\n- demo-code-reviewer-test 1. 推奨: a.js:3。影響: 値がずれる（元の結果: ['"$original"'](#comment-'"$original"$')）\n'* ]] || fail "残した指摘が載らない: $body"
[[ $body == *'残した指摘 1 件'* ]] || fail "読む深さに残した指摘が入らない: $body"
echo 'PASS review-next-decide-retained: 変えない と決めた設計への指摘は、再確認で ✅ になってもマージの依頼に件数・行・読む深さ・元の結果で載る'

# 実際に依頼した項目だけを設計の役の扱いと結び付ける。HTML と囲みの中にも同じ番号を置く。
reset
base_round
request=$'設計への指摘のまとめ: 依頼 1 件\n* 指摘 1: code-reviewer https://example.test/issue#comment-real（結果の 1 番）\n\n<!--\n- 指摘 1: code-reviewer https://example.test/issue#comment-html（結果の 1 番）\n-->\n\n```\n- 指摘 1: code-reviewer https://example.test/issue#comment-fence（結果の 1 番）\n```'
add bundle-request orchestrator "$request"
(
	source "$root/common/monitor/squad-cli-lib"
	squad_cli_control analyze "$(<"$test_dir/comments.json")" '["orchestrator"]' null
) | jq -e '[.bundles[] | select(.id == "bundle-request") | .placed[]] == [$line]' \
	--arg line "$(sed -n '2p' <<<"$request")" >/dev/null || fail 'HTML や囲みの中の指摘を数えている'
echo 'PASS review-next-decide-retained: 設計への指摘のまとめは HTML と囲みの中の項目を読まない'

# ---- 最新の結果にも同じ指摘があるときは、重ねて数えない。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 1 "$(reply_id code-reviewer round-1)")"
add bundle-handled designer '設計への指摘の扱い: 1 変えない'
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
expect_leader '設計への指摘のまとめの扱いを待つ'
echo 'PASS review-next-decide-retained: 囲みの外の行は読む。同じコメントの依頼と済みは、扱いを待つ'
# 別の後続コメントなら、完了できる。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator $'設計への指摘のまとめ: 依頼 1 件\n```\nコード\n```'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
run round-1
expect_merged
echo 'PASS review-next-decide-retained: 依頼より後の別のコメントの済みで完了する'


# ---- 番号が繰り上がっても同じ指摘は 1 件。初回の 2 番が再確認で 1 番になる。同じ本文で別の番号でも重ねない。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_two"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 2 "$(reply_id code-reviewer round-1)" "$(reply_id code-reviewer round-1)")"
add bundle-handled designer $'設計への指摘の扱い: 1 変えない\n設計への指摘の扱い: 2 変えない'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 2 件'
second_round
result round-2 code-reviewer ⚠️ "$sha2" なし 結果 "$list_b"
result round-2 qa ✅ "$sha2" なし
run round-2
expect_merged
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 2 件\n'* ]] || fail "番号の繰り上がりで件数がずれた: $body"
[[ $(grep -c 'b.js:9' <<<"$body") == 1 ]] || fail "繰り上がった同じ指摘が重なった: $body"
[[ $(grep -c 'a.js:3' <<<"$body") == 1 ]] || fail "初回だけの指摘が載らない: $body"
echo 'PASS review-next-decide-retained: 番号が繰り上がっても、同じ指摘は役と本文で 1 件に数える'

# ---- 前からある不具合は、最新の組と最終レビューだけから数える。初回と再確認で同じ報告をしても重ねない。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり "結果。前からある不具合 1 件" "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 1 "$(reply_id code-reviewer round-1)")"
add bundle-handled designer '設計への指摘の扱い: 1 変えない'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
second_round
result round-2 code-reviewer ✅ "$sha2" なし "結果。前からある不具合 1 件"
result round-2 qa ✅ "$sha2" なし
run round-2
expect_merged
body=$(posted_body)
[[ $body == *$'\n前からある不具合: 1 件（demo-code-reviewer-test 1 件）\n'* ]] || fail "前からある不具合を重ねて数えた: $body"
echo 'PASS review-next-decide-retained: 前からある不具合は、過去の結果から重ねて数えない'

# ---- 設計を変えて直した指摘は、承認と再確認で ✅ になったら残さない。変えない指摘だけを引き継ぐ。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_two"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 2 "$(reply_id code-reviewer round-1)" "$(reply_id code-reviewer round-1)")"
add bundle-handled designer $'設計への指摘の扱い: 1 設計を変える\n設計への指摘の扱い: 2 変えない'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 2 件'
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 1 件\n'* ]] || fail "設計を変えた指摘が残った、または変えない指摘が消えた: $body"
echo 'PASS review-next-decide-retained: 設計を変えて直した指摘は残さず、変えない指摘だけを引き継ぐ'
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 1 "$(reply_id code-reviewer round-1)")"
add bundle-handled designer '設計への指摘の扱い: 1 設計を変える'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 0 件\n'* ]] || fail "設計を変えて直した指摘が残った: $body"
echo 'PASS review-next-decide-retained: すべて設計を変えて直したときは、残した指摘が 0 件になる'

# ---- 設計の役でない作者の扱いの行は読まない（変えない と偽って残しても、設計を変えるを装って消せない）。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 1 "$(reply_id code-reviewer round-1)")"
add bundle-handled qa '設計への指摘の扱い: 1 設計を変える'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 1 件\n'* ]] || fail "設計の役でない扱いの行を読んだ: $body"
echo 'PASS review-next-decide-retained: 設計の役でない作者の扱いの行は読まない'

# ---- 回していない指摘は載せない。結果に設計の指摘とコードの指摘があり、設計の 1 件だけを回して `変えない` のとき、載るのは回した 1 件だけ。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_two"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 1 "$(reply_id code-reviewer round-1):1")"
add bundle-handled designer '設計への指摘の扱い: 1 変えない'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 1 件\n'* ]] || fail "回していない指摘を数えた: $body"
[[ $body == *'a.js:3'* && $body != *'b.js:9'* ]] || fail "回していない指摘が載った: $body"
echo 'PASS review-next-decide-retained: 回していない指摘は、マージの依頼に載せない'

# ---- 要約にない番号の指摘。一覧の件数を超える番号を `設計を変える`、1 番を `変えない` のとき、`変えない` の 1 件が載る。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_two"
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator "$(request_body 2 "$(reply_id code-reviewer round-1):1" "$(reply_id code-reviewer round-1):11")"
add bundle-handled designer $'設計への指摘の扱い: 1 変えない\n設計への指摘の扱い: 2 設計を変える'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 2 件'
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
body=$(posted_body)
[[ $body == *$'\n直さずに残した指摘: 1 件\n'* ]] || fail "変えない 1 件が数えられない: $body"
[[ $body == *'a.js:3'* && $body != *'b.js:9'* ]] || fail "変えない の指摘が載らないか、設計を変えた指摘が載った: $body"
echo 'PASS review-next-decide-retained: 要約にない番号の指摘があっても、変えない の 1 件が載る'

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
