#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

sha2=89abcdef0123456789abcdef0123456789abcdef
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
request_body() {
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
list_one=$'指摘の一覧: 1 件\n- 1. 中: a.js:3。影響: 値がずれる'
list_two=$'指摘の一覧: 2 件\n- 1. 中: a.js:3。影響: 値がずれる\n- 2. 中: b.js:9。影響: 順がずれる'
list_b=$'指摘の一覧: 1 件\n- 1. 中: b.js:9。影響: 順がずれる'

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
expect_merge_detail '中: a.js:3。影響: 値がずれる'
[[ $(posted_body) == *'コード</th><td>指摘 1 件（下の 1）'* ]] || fail '前の結果の群と番号がない'
echo 'PASS review-next-decide-retained: 変えないと決めた設計への指摘は、再確認が ✅ でも前の結果の一覧に残る'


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
[[ $body == *'指摘 1 件（下の '* ]] || fail "同じ指摘を重ねて数えた: $body"
[[ $(grep -c '中: a.js:3' <<<"$body") == 1 ]] || fail "同じ指摘の行が重なった: $body"
echo 'PASS review-next-decide-retained: 最新の結果にもある同じ指摘は重ねて数えない'

reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_merged
echo 'PASS review-next-decide-retained: まとめを回していない指摘だけなら止まらない'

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
	expect_merged
	echo "PASS review-next-decide-retained: 設計への指摘のまとめの行が $scene の中にあるときは読まない"
done
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり 結果 "$list_one"
result round-1 qa ✅ "$sha" なし
add bundle-real orchestrator $'設計への指摘のまとめ: 依頼 1 件\n```\nコード\n```\n設計への指摘のまとめ: 済み 1 件'
run round-1
expect_leader '設計への指摘のまとめの扱いを待つ'
echo 'PASS review-next-decide-retained: 囲みの外の行は読む。同じコメントの依頼と済みは、扱いを待つ'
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
[[ $body == *'コード（前の結果）</th><td>指摘 1 件'* ]] || fail "番号の繰り上がりで件数がずれた: $body"
[[ $(grep -c 'b.js:9' <<<"$body") == 1 ]] || fail "繰り上がった同じ指摘が重なった: $body"
[[ $(grep -c 'a.js:3' <<<"$body") == 1 ]] || fail "初回だけの指摘が載らない: $body"
echo 'PASS review-next-decide-retained: 番号が繰り上がっても、同じ指摘はロールと本文で 1 件に数える'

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
[[ $body == *'<th scope="row">コード</th><td>指摘 1 件（下の 1） 前からある不具合 1 件</td>'* &&
	$(grep -c '前からある不具合' <<<"$body") == 1 ]] || fail "前からある不具合を重ねて数えた: $body"
echo 'PASS review-next-decide-retained: 前からある不具合は、過去の結果から重ねて数えない'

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
[[ $body == *'指摘 1 件（下の '* ]] || fail "設計を変えた指摘が残った、または変えない指摘が消えた: $body"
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
[[ $body != *'data-squad-card="list"'* ]] || fail "設計を変えて直した指摘が残った: $body"
echo 'PASS review-next-decide-retained: すべて設計を変えて直したときは、残した指摘が 0 件になる'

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
[[ $body == *'指摘 1 件（下の '* ]] || fail "設計のロールでない扱いの行を読んだ: $body"
echo 'PASS review-next-decide-retained: 設計のロールでない作者の扱いの行は読まない'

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
[[ $body == *'指摘 1 件（下の '* ]] || fail "回していない指摘を数えた: $body"
[[ $body == *'a.js:3'* && $body != *'b.js:9'* ]] || fail "回していない指摘が載った: $body"
echo 'PASS review-next-decide-retained: 回していない指摘は、マージの依頼に載せない'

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
[[ $body == *'指摘 1 件（下の '* ]] || fail "変えない 1 件が数えられない: $body"
[[ $body == *'a.js:3'* && $body != *'b.js:9'* ]] || fail "変えない の指摘が載らないか、設計を変えた指摘が載った: $body"
echo 'PASS review-next-decide-retained: 要約にない番号の指摘があっても、変えない の 1 件が載る'

record_list=$'指摘の一覧: 1 件\n- 1. 記録のみ: a.js:3。影響: 値がずれる'
for latest in ✅ ⚠️; do
	reset
	no_principal
	base_round
	result round-1 code-reviewer ⚠️ "$sha" あり "結果。前からある不具合 1 件" "$record_list"
	result round-1 qa ✅ "$sha" なし
	add bundle-request orchestrator "$(request_body 1 "$(reply_id code-reviewer round-1)")"
	add bundle-handled designer '設計への指摘の扱い: 1 変えない'
	add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
	second_round
	if [[ $latest == ✅ ]]; then
		result round-2 code-reviewer ✅ "$sha2" なし "結果。前からある不具合 1 件"
	else
		result round-2 code-reviewer ⚠️ "$sha2" なし "結果。前からある不具合 1 件" $'指摘の一覧: 1 件\n- 1. 記録のみ: b.js:9。影響: 順がずれる'
	fi
	result round-2 qa ✅ "$sha2" なし
	run round-2
	expect_merged
	body=$(posted_body)
	[[ $body == *'コード（前からある不具合 1 件）'* && $body != *'data-squad-card="list"'* && $body != *'a.js:3'* && $body != *'b.js:9'* ]] ||
		fail "記録のみを外した行の前からある不具合が合わない: $body"
	if [[ $latest == ✅ ]]; then
		expect_recorded 1 'コード 1'
	else
		expect_recorded 2 'コード 1、コード（前の結果） 1'
		[[ $body != *'>コード（前の結果）</th>'* ]] || fail "項目のない前の結果の行が残った: $body"
	fi
done
echo 'PASS review-next-decide-retained: 前の結果の記録のみは件数にし、行に残る前からある不具合の件数は変えない'

reset
no_principal
set_roster orchestrator designer code-reviewer qa security-reviewer
base_round
add design-round orchestrator $'見直しの種類: 設計の見直し\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions code-reviewer security-reviewer)"
result design-round code-reviewer ⚠️ "$sha" あり 設計 $'指摘の一覧: 2 件\n- 1. 記録のみ: 設計の表。影響: 表がずれる\n- 2. 推奨: 設計の語。影響: 語が違う'
result design-round security-reviewer ✅ "$sha" なし 設計
add dv-approved orchestrator $'設計を確認しました。\n設計の確認: 通った code-reviewer、security-reviewer 0123456789ab' ""
printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_merged
body=$(posted_body)
expect_recorded 2 '設計・コード 2'
[[ $body == *'設計の確認（コード・セキュリティ）'* && $body != *'>設計・コード</th>'* && $body != *'設計の表'* ]] ||
	fail "記録のみだけの設計の確認の行がまとまらない: $body"
echo 'PASS review-next-decide-retained: 設計の確認の記録のみは並べず、設計・<名前> の件数にして 1 行にまとめる'

for later in reshow with-pr with-pr-fixed; do
	reset
	no_principal
	set_roster orchestrator designer code-reviewer qa security-reviewer
	base_round
	security_mark=✅
	[[ $later != reshow ]] || security_mark=❌
	add design-round orchestrator $'見直しの種類: 設計の見直し\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions code-reviewer security-reviewer)"
	if [[ $later == with-pr* ]]; then
		result design-round code-reviewer ✅ "$sha" なし 設計
	else
		result design-round code-reviewer ⚠️ "$sha" あり 設計 $'指摘の一覧: 1 件\n- 1. 記録のみ: 設計の表。影響: 表がずれる'
	fi
	result design-round security-reviewer "$security_mark" "$sha" なし 設計 $'指摘の一覧: 1 件\n- 1. 必須: 設計の入力。影響: 通る'
	if [[ $later == reshow ]]; then
		add design-reshow orchestrator $'見直しの種類: 設計の見直し\n見せ直し: 1 回目\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions security-reviewer)"
		result design-reshow security-reviewer ✅ "$sha" なし 設計
	fi
	add dv-approved orchestrator $'設計を確認しました。\n設計の確認: 通った code-reviewer、security-reviewer 0123456789ab' ""
	if [[ $later == with-pr* ]]; then
		add design-pr orchestrator $'見直しの種類: 設計と PR の見直し\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions code-reviewer)"
		if [[ $later == with-pr ]]; then
			result design-pr code-reviewer ⚠️ "$sha" あり 設計 $'指摘の一覧: 1 件\n- 1. 記録のみ: 設計の表。影響: 表がずれる'
		else
			result design-pr code-reviewer ❌ "$sha" あり 設計 $'指摘の一覧: 2 件\n- 1. 必須: 設計の入力。影響: 通る\n- 2. 記録のみ: 設計の表。影響: 表がずれる'
		fi
	fi
	printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
	result round-1 code-reviewer ✅ "$sha" なし
	result round-1 qa ✅ "$sha" なし
	run round-1
	expect_merged
	body=$(posted_body)
	expect_recorded 1 '設計・コード 1'
	names='コード・セキュリティ'
	[[ $later != reshow ]] || names='セキュリティ・コード'
	[[ $body == *"設計の確認（${names}）"* && $body != *'>設計・コード</th>'* && $body != *'設計の入力'* ]] ||
		fail "$later: 前の回の記録のみが件数に入らない: $body"
done
echo 'PASS review-next-decide-retained: 見せ直しの前の回と、設計と PR の見直しの記録のみも件数にする'

reset
no_principal
set_roster orchestrator designer code-reviewer qa security-reviewer
base_round
add design-round orchestrator $'見直しの種類: 設計の見直し\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions code-reviewer)"
result design-round code-reviewer ⚠️ "$sha" あり 設計 $'指摘の一覧: 1 件\n- 1. 記録のみ: 設計の表。影響: 表がずれる'
add dv-approved orchestrator $'設計を確認しました。\n設計の確認: 通った code-reviewer 0123456789ab' ""
add design-pr orchestrator $'見直しの種類: 設計と PR の見直し\n確認するコミット: '"$sha"$'\n返事を待つロール: '"$(mentions code-reviewer)"
result design-pr code-reviewer ⚠️ "$sha" あり 設計 $'指摘の一覧: 2 件\n- 1. 記録のみ: 設計の図。影響: 図がずれる\n- 2. 記録のみ: 設計の表。影響: 表がずれる'
printf '設計の版: 0123456789ab\n' >"$test_dir/dv-out"
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ✅ "$sha" なし
run round-1
expect_merged
expect_recorded 2 '設計・コード 2'
echo 'PASS review-next-decide-retained: 設計の見直しと、設計と PR の見直しの同じ指摘は 1 件に数える'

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
echo "PASS review-next-decide-retained: コメント $scale_comments 件、回 $scale_rounds 回でもマージの依頼へ進む（${elapsed} 秒）"
