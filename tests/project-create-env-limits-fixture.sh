# 流し直す前の手数と時間切れの値を入れ、更新の結果を確認する。
reset_db
run

check_env_limits() {
 local limits turns timeout want_turns want_timeout
 for limits in "$@"; do
  turns=${limits%%:*} timeout=${limits#*:}
  jq --arg turns "$turns" --arg timeout "$timeout" '.CLAUDE_CODE_MAX_TURNS=$turns | .BASH_DEFAULT_TIMEOUT_MS=$timeout | .EXTRA="keep"' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >"$TEST_DB/new"
  mv "$TEST_DB/new" "$TEST_DB/env/agent-demo-orchestrator-owner.json"
  run
  want_turns=2500 want_timeout=600000
  if [[ $turns =~ ^[0-9]+$ ]] && ((10#$turns > 2500)); then want_turns=$turns; fi
  if [[ $timeout =~ ^[0-9]+$ ]] && ((10#$timeout > 600000)); then want_timeout=$timeout; fi
  jq -e --arg turns "$want_turns" --arg timeout "$want_timeout" '.EXTRA=="keep" and .CLAUDE_CODE_MAX_TURNS==$turns and .BASH_DEFAULT_TIMEOUT_MS==$timeout' "$TEST_DB/env/agent-demo-orchestrator-owner.json" >/dev/null
 done
}
