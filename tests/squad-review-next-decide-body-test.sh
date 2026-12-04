#!/usr/bin/env bash
# ZIP のルートから bash tests/squad-review-next-decide-body-test.sh で実行する。準備は tests/review-next-decide-common.sh にある。
# squad-review-next decide が、設計（docs/comment-line-reading.md）の「読み方の表」のうち、代表の 10 行（tests/review-body-table.tsv の 4 列目が `代表` の行）を、共通の部品と同じ結果で読むかを確認する。全 88 行の読み方は tests/squad-cli-lib-body-table-test.sh が守る（docs/test-trim.md）。
# 入力は、回 round-1 のあとにリーダーが書いたコメント 1 件。数える制御記録（control、外の B を数える mixed）なら書き済み、数えない（uncounted）なら制御記録でないので次の依頼を 1 回書く。止まらない。
set -euo pipefail
source "$(dirname "$0")/review-next-decide-common.sh"
source "$root/tests/review-body-table.sh"

check() { # 期待 説明 本文の JSON 文字列 行番号
	local expect=$1 label=$2 json=$3 number=$4
	reset
	ok_round
	add_json next orchestrator "$json"
	run round-1
	case $expect in
	control | mixed:*)
		expect_status 0
		[[ $(<"$test_dir/out") == '次の依頼: 書き済み' ]] || fail "（${label}）書き済みにしていない: $(<"$test_dir/out")"
		expect_nothing_written ;;
	uncounted:*)
		expect_status 0
		[[ $(<"$test_dir/out") != '次の依頼: 書き済み' ]] || fail "（${label}）書き済みにしている"
		[[ $(jq -s length "$test_dir/posted.jsonl") == 1 ]] || fail "（${label}）次の依頼が 1 件でない: $(<"$test_dir/posted.jsonl")" ;;
	esac
}
body_table '修正の依頼: 1 回目' round-1 check representative
[[ $body_table_count -eq 10 ]] || fail "代表の行が 10 でない: ${body_table_count}"
echo "PASS review-next-decide: 本文の読み方の表の代表の ${body_table_count} 行で、数える制御記録は書き済み、数えない制御記録は次の依頼を 1 回書き、どれも止まらない"
