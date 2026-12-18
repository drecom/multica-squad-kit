#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-recover-common.sh"

new_round
label='5-9 読めない A と実行中の B'
return_role "$a" U
recover_now
[[ $(comment_count 'レビュー結果の再報告: round agent-a') == 1 ]] || fail "A に再報告を頼まない: $recover_output"
return_role "$b" R
[[ $(decides) == 0 ]] || fail '再報告を頼んだ A が返る前に decide が流れた'
return_role "$a" R
[[ $(decides) == 1 ]] || fail "A が返ったあとの decide が $(decides) 回"
[[ $(comment_count '前の回: round') == 1 ]] || fail '次の依頼がない'

orders=(
	'a b c p x y'
	'a c b x p y'
	'b c a p c y x'
	'c a p c b s y x'
)
for kinds in RR RU RN UU UN NN; do
	for order in "${orders[@]}"; do
		run_order "${kinds:0:1}" "${kinds:1:1}" "$order c x y"
		label="組 $kinds 順番 [$order] の終わり"
		state=$(model)
		jq -e '.missing == [] and .next' <<<"$state" >/dev/null || fail "そろわないか次の依頼がない: $state"
		[[ $(comment_count '前の回: round') == 1 ]] || fail '次の依頼が 1 つではない'
	done
done
