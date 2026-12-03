#!/usr/bin/env bash
# 同じタスクの作業先なしの確認・復旧・再登録が重なる順を固定して確認する。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
export HOME="$test_dir/home"
mkdir -p "$HOME"

run_unlinked() { (cd "$test_dir" && bash "$script" unlinked-check test-issue orchestrator monitor); }
assert_replacement_remains() {
	assert_jq --slurpfile created "$test_dir/wakeup-prototype.json" \
		'map(.id) == ["other", $created[0].id]' "$test_dir/rules.json"
	assert_jq --arg key "$no_repository_mark" '.metadata | has($key) | not' "$test_dir/task.json"
	[[ $(posted_count) == "$1" && ! -s $test_dir/gh-calls.jsonl ]]
}

cat >"$test_dir/recover" <<'SH'
set -euo pipefail
watch="$PR_WATCH_TEST_ROOT/common/monitor/squad-pr-watch"
bash "$watch" ci-check test-issue orchestrator monitor >/dev/null
multica issue metadata set test-issue --key repository --value example/repo >/dev/null
line=$(bash "$watch" link-check test-issue)
[[ $line == '紐付け: 紐付いていない '* ]]
bash "$watch" unlinked test-issue ci-thread monitor --leader orchestrator >/dev/null
SH

# A の作業先の読み取り後、規則一覧の取得前・取得後のそれぞれで B の CI 通知から復旧する。
for phase in before after; do
	no_repository_unlinked_fixture
	printf '{"pull_requests":[]}\n' >"$test_dir/pulls.json"
	touch "$test_dir/strict-wakeup-delete"
	cp "$test_dir/recover" "$test_dir/$phase-wakeup-list"
	[[ $(run_unlinked) == $'/note\n'"$no_repository_line" ]]
	assert_replacement_remains 1
done
echo 'PASS 作業先なしの競合: 規則一覧を読む前後のどちらで CI から復旧しても、入れ直した規則が残る'

# A の投稿のあとで作業先と規則が入れ直されても、A は一覧にあった規則だけを後始末する。
no_repository_unlinked_fixture
printf '{"pull_requests":[]}\n' >"$test_dir/pulls.json"
cat >"$test_dir/after-comment-add" <<'SH'
set -euo pipefail
multica issue metadata set test-issue --key repository --value example/repo >/dev/null
bash "$PR_WATCH_TEST_ROOT/common/monitor/squad-pr-watch" unlinked test-issue ci-thread monitor --leader orchestrator >/dev/null
SH
[[ $(run_unlinked) == $'/note\n'"$no_repository_line" ]]
(cd "$test_dir" && bash "$script" link-check test-issue >/dev/null)
assert_replacement_remains 1
echo 'PASS 作業先なしの競合: 通知直後の再登録を保持し、link-check で印を消す'

# A がコメントを読んでから、印を書く直前までのどちらで復旧しても古い印を残さない。
for phase in after-comment-list before-notice-mark; do
	no_repository_unlinked_fixture
	printf '{"pull_requests":[]}\n' >"$test_dir/pulls.json"
	cp "$test_dir/after-comment-add.used" "$test_dir/$phase"
	[[ $(run_unlinked) == $'/note\n'"$no_repository_line" ]]
	assert_replacement_remains 0
done
echo 'PASS 作業先なしの競合: コメント取得後と印の書き込み直前の復旧を検知し、古い印を残さず、新しい規則も消さない'

# A の印の書き込みを止め、別の作業場所の B に同じ欠落を読ませる。
no_repository_unlinked_fixture
mkdir -p "$test_dir/first" "$test_dir/second"
mkfifo "$test_dir/first-at-mark" "$test_dir/resume-first" "$test_dir/second-read"
cat >"$test_dir/before-notice-mark" <<'SH'
set -euo pipefail
printf 'ready\n' >"$PR_WATCH_TEST_DIR/first-at-mark"
read -r resume <"$PR_WATCH_TEST_DIR/resume-first"
SH
cat >"$test_dir/after-issue-get-second" <<'SH'
set -euo pipefail
printf 'read\n' >"$PR_WATCH_TEST_DIR/second-read"
SH
(cd "$test_dir/first" && bash "$script" ci-check test-issue orchestrator monitor) >"$test_dir/first-output" &
first_pid=$!
read -r ready <"$test_dir/first-at-mark"
(cd "$test_dir/second" && PR_WATCH_CALLER=second bash "$script" unlinked-check test-issue orchestrator monitor) >"$test_dir/second-output" &
second_pid=$!
read -r read_second <"$test_dir/second-read"

# ロックがない実装では B を先に完了させ、A が同じ印を書いて知らせる順を再現する。
if ! python3 - "$HOME/.multica-agent/template/pr-watch-notice-locks/test-issue" <<'PY'
import fcntl
import sys
from pathlib import Path

path = Path(sys.argv[1])
if not path.exists():
    sys.exit(1)
with path.open("rb") as lock:
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(0)
sys.exit(1)
PY
then
	wait "$second_pid"
fi
printf 'resume\n' >"$test_dir/resume-first"
wait "$first_pid"
wait "$second_pid"
[[ $(<"$test_dir/first-output") == $'/note\n'"$no_repository_line" ]]
[[ $(<"$test_dir/second-output") == $'/note\n'"$no_repository_line" ]]
[[ $(posted_count) == 1 && ! -s $test_dir/gh-calls.jsonl ]]
assert_jq 'map(.id) == ["other"]' "$test_dir/rules.json"
assert_jq -s --arg key "$no_repository_mark" '[.[] | select(.[0:3] == ["issue","metadata","set"] and .[5] == $key)] | length == 1' "$test_dir/calls.jsonl"

set_repository
printf '{"pull_requests":[]}\n' >"$test_dir/pulls.json"
(cd "$test_dir" && bash "$script" link-check test-issue >/dev/null)
assert_jq --arg key "$no_repository_mark" '.metadata | has($key) | not' "$test_dir/task.json"
jq 'del(.metadata.repository)' "$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
run_unlinked >/dev/null
[[ $(posted_count) == 2 ]]
echo 'PASS 作業先なしの競合: 同じ欠落は 1 件だけ知らせ、link-check で復旧したあとの欠落は再通知する'

# 別の確認がロックを持ったまま、待つ側だけを実行する。
with_notice_lock_held() {
	(cd "$test_dir" && python3 - "$HOME/.multica-agent/template/pr-watch-notice-locks/test-issue" bash "$script" "$@" <<'PY'
import fcntl
import os
from pathlib import Path
import signal
import subprocess
import sys

path = Path(sys.argv[1])
path.parent.mkdir(parents=True, exist_ok=True)
with path.open("ab") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    env = dict(os.environ, PR_WATCH_NOTICE_LOCK_WAIT_SECONDS="1")
    process = subprocess.Popen(sys.argv[2:], env=env, start_new_session=True)
    try:
        sys.exit(process.wait(timeout=45))
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        process.wait()
        sys.exit("短くした待ち時間で確認が終わりませんでした")
PY
	)
}

no_repository_unlinked_fixture
cp "$test_dir/rules.json" "$test_dir/rules-before-lock.json"
for command in ci-check unlinked-check; do
	status=0
	with_notice_lock_held "$command" test-issue orchestrator monitor >"$test_dir/output" 2>"$test_dir/error" || status=$?
	[[ $status == 1 && ! -s $test_dir/output ]]
	printf '%s\n' '作業先なしの知らせを書く別の確認が 60 秒で終わりませんでした。知らせを書かずに終えます。' | cmp - "$test_dir/error"
done
[[ $(posted_count) == 0 && ! -s $test_dir/gh-calls.jsonl ]]
assert_jq --arg key "$no_repository_mark" '.metadata | has($key) | not' "$test_dir/task.json"
assert_jq -s 'all(.[]; .[0:3] != ["issue","metadata","set"] and .[0:3] != ["issue","comment","add"]
	and .[0:3] != ["issue","wakeup","delete"])' "$test_dir/calls.jsonl"
cmp "$test_dir/rules-before-lock.json" "$test_dir/rules.json"
echo 'PASS 作業先なしの競合: 待つ上限で CI とマージ待ちの確認が 1 行を出し、印・知らせ・規則に触れずに終える'

set_repository
jq --arg key "$no_repository_mark" '.metadata[$key] = "origin-0 2026-11-10T12:00:00Z"' \
	"$test_dir/task.json" >"$test_dir/updated.json"
mv "$test_dir/updated.json" "$test_dir/task.json"
printf '{"pull_requests":[]}\n' >"$test_dir/pulls.json"
with_notice_lock_held link-check test-issue >"$test_dir/output" 2>"$test_dir/error"
printf '紐付け: 紐付いていない pr: %s\n' "$no_repository_pr" | cmp - "$test_dir/output"
printf 'metadata の %s を消せませんでした。次の確認で消し直します。\n' "$no_repository_mark" | cmp - "$test_dir/error"
assert_jq --arg key "$no_repository_mark" '.metadata[$key] == "origin-0 2026-11-10T12:00:00Z"' "$test_dir/task.json"
assert_jq -s 'all(.[]; .[0:3] != ["issue","metadata","delete"])' "$test_dir/calls.jsonl"
echo 'PASS 作業先なしの競合: 印を消すロックを待つ上限で、link-check は警告の 1 行を出して判定を返す'
