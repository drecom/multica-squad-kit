#!/usr/bin/env bash
# 見張りの登録時に、期限を今の時刻から決めることを確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
export MULTICA_AGENT_ID=orchestrator
mark='紐付いていない PR のマージ待ちの見張りで起きました。'
rule() {
	fixture issue-wakeups | jq --arg id "$1" --arg instruction "$2" '.id=$id | .instruction=$instruction'
}
deleted_ids() { jq -sr '[.[] | select(.[0:3] == ["issue","wakeup","delete"]) | .[4]] | sort | join(",")' "$test_dir/calls.jsonl"; }

reset_fixture
printf '%s\n' "$(rule old "$mark"$'\n古い指示')" "$(rule disabled "$mark")" \
	"$(rule ci 'PR の CI が終わりました。')" "$(rule other "${mark}別の文")" | jq -s . >"$test_dir/rules.json"
(cd "$test_dir" && bash "$script" unlinked test-issue trigger-comment monitor) >"$test_dir/output"
[[ $(deleted_ids) == disabled,old ]]
assert_jq --arg created "$(jq -r .id "$test_dir/wakeup-prototype.json")" '[.[].id] | sort == (["ci","other",$created] | sort)' "$test_dir/rules.json"
assert_jq -s 'length == 1 and (.[] | .args as $args |
	all([["--kind","every"],["--every","1h"],["--expires-in","72h"],["--on-timeout","end"],
		["--max-fires","100"],["--agent-id","monitor"],["--parent","ci-thread"]][];
		. as $pair | ($args | index($pair[0])) as $i | $i != null and $args[$i+1] == $pair[1]))
	and (.[0].body | startswith("紐付いていない PR のマージ待ちの見張りで起きました。\n"))
	and (.[0].body | contains("squad-pr-watch unlinked-check test-issue orchestrator monitor"))' "$test_dir/wakeups.jsonl"
python3 - "$test_dir/output" <<'PY'
import json, re, sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
lines = Path(sys.argv[1]).read_text().splitlines()
assert json.loads('\n'.join(lines[:-1]))['id']
match = re.fullmatch(r'見張り: 1 時間おき、(\d{4}-\d\d-\d\dT\d\d:\d\dZ) まで', lines[-1])
assert match, lines
expiry = datetime.strptime(match[1], '%Y-%m-%dT%H:%MZ').replace(tzinfo=timezone.utc)
remaining = expiry - datetime.now(timezone.utc)
assert timedelta(hours=72, minutes=-2) < remaining <= timedelta(hours=72)
PY
echo 'PASS unlinked: 自分の古い規則だけを削除し、1時間おき・72時間・上限100回・見張り役・記録先を登録する'
