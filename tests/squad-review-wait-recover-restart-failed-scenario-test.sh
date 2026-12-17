#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/review-wait-recover-common.sh"

orders=(
	'a b c r p'
	'b c a r v w p'
	'a r s b c p'
)
for kinds in FR FU FN FF; do
	for order in "${orders[@]}"; do
		run_order "${kinds:0:1}" "${kinds:1:1}" "$order r v w c x y"
		label="組 $kinds 順番 [$order] の終わり"
		state=$(model)
		jq -e '.missing == [] and .next' <<<"$state" >/dev/null || fail "そろわないか次の依頼がない: $state"
		[[ $(comment_count '前の回: round') == 1 ]] || fail '次の依頼が 1 つではない'
	done
done

check_end() {
	local outcome_a=$1 outcome_b=$2 state epoch role outcome name
	state=$(model)
	epoch=$(jq -r .epoch <<<"$state")
	if [[ $outcome_a == R && $outcome_b == R ]]; then
		jq -e '.missing == [] and .next' <<<"$state" >/dev/null || fail "そろわないか次の依頼がない: $state"
		return 0
	fi
	[[ $(comment_count '前の回: round') == 0 ]] || fail '読める再報告がそろわないのに次の依頼がある'
	if [[ $outcome_a == [RU] && $outcome_b == [RU] ]]; then
		jq -e '.missing == [] and .notice' <<<"$state" >/dev/null || fail "読めない再報告がそろった回の知らせがない: $state"
		[[ $(decides_of "$epoch") == 1 ]] || fail "世代 $epoch の decide が $(decides_of "$epoch") 回"
		recover_now
		[[ $recover_output == *'再報告を頼まない: '*'は依頼済み'* ]] || fail "読めない再報告をまた頼んだ: $recover_output"
		return 0
	fi
	[[ $(decides_of "$epoch") == 0 ]] || fail '返らない再報告があるのに decide が流れた'
	proceed_now
	[[ $proceed_output == *'返っていないロールがいるので何もしない'* ]] || fail "proceed が止まらない: $proceed_output"
	[[ $(comment_count "世代: $epoch") == 0 ]] || fail '返っていないロールがいるのに記録がある'
	for role in "$a" "$b"; do
		outcome=$outcome_a
		[[ $role == "$a" ]] || outcome=$outcome_b
		name=$(name_of "$role")
		[[ $outcome != [F-] ]] && continue
		has_watch "--recovery-timeout round $role" || fail "$name の再報告の期限の監視がない"
		status_now --recovery-timeout round "$role"
		[[ $status_output == *'再報告でも正式な結果が届いていません'*"- ${name}（"* ]] || fail "届いていない再報告が出ない: $status_output"
	done
}

outcomes() {
	local kind_a=$1 kind_b=$2 outcome_a=$3 outcome_b=$4 order=${5:-a b c} token_a='' token_b=''
	[[ $outcome_a == - ]] || token_a="x$outcome_a"
	[[ $outcome_b == - ]] || token_b="y$outcome_b"
	run_order "$kind_a" "$kind_b" "$order $token_a p $token_b s p"
	label="組 ${kind_a}${kind_b} 再報告の結果 ${outcome_a}${outcome_b} 順番 [$order] の終わり"
	check_end "$outcome_a" "$outcome_b"
}

for pair in RU R- UU UF U- FR FF F- -R --; do
	outcomes U U "${pair:0:1}" "${pair:1:1}"
done
outcomes U N F R 'b c a p c'
outcomes N U R - 'a c b c p'
outcomes N N U U 'a s b p c'
