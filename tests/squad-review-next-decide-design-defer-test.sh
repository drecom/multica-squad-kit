#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-decide-design-defer-test.sh で実行する。
# squad-review-next decide の ⚠️ の設計への指摘の読み分けと、マージの依頼の前のまとめ（依頼と済みの状態）を確認する。準備は tests/review-next-decide-common.sh にある。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"

sha2=89abcdef0123456789abcdef0123456789abcdef
pending_reason() { printf '設計への指摘: あり（⚠️ だけ。まとめて設計の役へ回す: %s）' "$1"; }
waiting_reason='設計への指摘のまとめの扱いを待つ'
fix_body() { # 役 回数 指摘
	printf '%s PR の ❌ の指摘を直してください。\n前の回: round-1\n修正の依頼: %s 回目\n振り分け: Claude で足りる。工程: fix\n直す指摘: %s（結果は、この回の返事のコメントと PR のコメントにある）\n対象の PR: %s' "$(mention "$1")" "$2" "$3" "$pr_url"
}
# 理由が、この文字列そのものであること（含むだけにしない）。
expect_reason_is() {
	expect_leader "$1"
	[[ $(<"$test_dir/out") == "次の依頼を決められません: $1" ]] || fail "理由が違う: $(<"$test_dir/out")"
}
expect_merge_requested() {
	expect_status 0
	[[ $(<"$test_dir/out") == $'次の依頼: マージの依頼\n依頼: posted-comment' ]] || fail "マージの依頼でない: $(<"$test_dir/out")"
	[[ $(posted_body) == *$'\nマージの依頼: '* ]] || fail "マージの依頼の本文でない: $(posted_body)"
}
# 最上位の役のない構成。組の結果の次が、マージの前のまとめになる。
no_principal() { set_roster orchestrator code-reviewer qa; }
# 回 round-2（確認するコミットは sha2）を、前の回 round-1 を指して足す。
second_round() {
	review_round round-2 "$sha2" code-reviewer qa
	jq 'map(if .id == "round-2" then .content += "\n前の回: round-1" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
	printf 'コンフリクト: MERGEABLE head: %s\n' "$sha2" >"$test_dir/conf-out"
}

# ---- ⚠️ の あり は止めない。同じ回に ❌ のコードの指摘があれば、修正の依頼へ進む。
reset
base_round
result round-1 code-reviewer ❌ "$sha" なし
result round-1 qa ⚠️ "$sha" あり
run round-1
expect_posted 修正 "$(fix_body claude-fixer 1 'code-reviewer')"
expect_calls pick-calls 'pick test-issue fix --round round-1'
echo 'PASS review-next-decide: ⚠️ の設計への指摘は、同じ回の ❌ のコードの指摘の修正の依頼を止めない'

# ---- ⚠️ の あり だけの回は、最終レビューの依頼へ進む。最上位の役がなければ、マージの前のまとめで止まる。
reset
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ⚠️ "$sha" あり
set_principal_pick claude-principal
run round-1
expect_posted 最終レビュー "$(final_request_body 'PR の差分全体' claude-principal)"
reset
no_principal
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ⚠️ "$sha" あり
run round-1
expect_reason_is "$(pending_reason qa)"
echo 'PASS review-next-decide: ⚠️ の設計への指摘だけの回は、最終レビューの依頼へ進み、最上位の役がなければマージの前のまとめで止まる'

# ---- 最終レビューが ⚠️ で あり のときは止まらず、マージの前のまとめで止まる。理由に役の名前が出る。
reset
set_merge_roster
ok_round
final_round final-1 "$sha" older
result final-1 claude-principal ⚠️ "$sha" あり
run round-1
expect_reason_is "$(pending_reason claude-principal)"
expect_no_calls pick-calls
echo 'PASS review-next-decide: 最終レビューの ⚠️ の設計への指摘は、マージの前のまとめで止まる'

# ---- 初回に ⚠️ の あり、別の役が ❌。修正のあとの再確認で同じ役が ✅ を返しても、初回の指摘は 1 回だけまとめに入って止まる。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり
result round-1 qa ❌ "$sha" なし
second_round
all_ok round-2 "$sha2" code-reviewer qa
run round-2
expect_reason_is "$(pending_reason code-reviewer)"
echo 'PASS review-next-decide: 再確認で ✅ になっても、初回の ⚠️ の設計への指摘はまとめに 1 回だけ入る'

# ---- 依頼の行だけなら扱いを待つ。済みの行を足せばマージの依頼へ進む。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator '設計への指摘のまとめ: 依頼 1 件'
run round-1
expect_reason_is "$waiting_reason"
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
run round-1
expect_merge_requested
echo 'PASS review-next-decide: 依頼の行だけなら扱いを待ち、済みの行があればマージの依頼へ進む'

# ---- 済みの行より後の新しい ⚠️ の あり は、まとめて回す理由で止まる。済みより前の指摘は数えない。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator '設計への指摘のまとめ: 依頼 1 件'
add bundle-done orchestrator '設計への指摘のまとめ: 済み 1 件'
second_round
result round-2 code-reviewer ✅ "$sha2" なし
result round-2 qa ⚠️ "$sha2" あり
run round-2
expect_reason_is "$(pending_reason qa)"
# 依頼の行のあとに済みの行がなければ、その依頼より前の指摘は扱いを待つ。回していない指摘もあれば、まとめて回す理由が先になる。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり
result round-1 qa ✅ "$sha" なし
add bundle-request orchestrator '設計への指摘のまとめ: 依頼 1 件'
second_round
result round-2 code-reviewer ✅ "$sha2" なし
result round-2 qa ⚠️ "$sha2" あり
run round-2
expect_reason_is "$(pending_reason qa)"
echo 'PASS review-next-decide: 済みの行より後の新しい ⚠️ の設計への指摘は、まとめて回す理由で止まる'

# ---- リーダー以外が書いた行と、作者の種類がエージェントでない行は読まない。
reset
no_principal
base_round
result round-1 code-reviewer ⚠️ "$sha" あり
result round-1 qa ✅ "$sha" なし
add bundle-request claude-implementer '設計への指摘のまとめ: 依頼 1 件'
add bundle-done claude-implementer '設計への指摘のまとめ: 済み 1 件'
run round-1
expect_reason_is "$(pending_reason code-reviewer)"
add bundle-request-2 orchestrator '設計への指摘のまとめ: 依頼 1 件'
add bundle-done-2 orchestrator '設計への指摘のまとめ: 済み 1 件'
jq 'map(if .id == "bundle-request-2" or .id == "bundle-done-2" then .author_type = "member" else . end)' "$test_dir/comments.json" >"$test_dir/comments.new" && mv "$test_dir/comments.new" "$test_dir/comments.json"
run round-1
expect_reason_is "$(pending_reason code-reviewer)"
echo 'PASS review-next-decide: リーダー以外と、エージェントでない作者の依頼と済みの行は読まない'

# ---- ❌ で あり は、今のとおり修正の依頼より先に止まる。同じ回の ⚠️ の あり は理由に出さない。
reset
base_round
result round-1 code-reviewer ❌ "$sha" あり
result round-1 qa ⚠️ "$sha" あり
run round-1
expect_reason_is '設計への指摘: あり（code-reviewer）'
expect_no_calls pick-calls
# 短い道では、⚠️ の あり でも止まる。
reset
no_principal
base_round
result round-1 code-reviewer ✅ "$sha" なし
result round-1 qa ⚠️ "$sha" あり
add path orchestrator '道: 短い'
run round-1
expect_reason_is '設計への指摘: あり（qa）'
echo 'PASS review-next-decide: ❌ の設計への指摘と、短い道の設計への指摘は止まる'
