# PR の紐付けの試み直しと印のケースで CLI と API のスタブを共有する。
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
source "$root/tests/pr-watch-test-lib.sh"
pr=https://github.com/example/repo/pull/67
other=https://github.com/example/repo/pull/68
export MULTICA_TOKEN=fixture-token MULTICA_SERVER_URL=https://multica.invalid
export PR_LINK_STATE_ROOT=$test_dir/pr-link-state

# API のあとに一覧を更新し、読み直しの失敗も再現する。このテストだけの包みにする。
mv "$test_dir/bin/multica" "$test_dir/bin/multica-base"
cat >"$test_dir/bin/multica" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
if [[ "${1-} ${2-} ${3-}" == 'issue get test-issue' ]]; then
	# この機能が保存する metadata の鍵を除き、実物の見本で検証する。
	jq 'del(.metadata.pr_link_pending,.metadata.pr_link_no_integration,.metadata.pr_link_tried_at)' "$dir/task.json" >"$dir/task-base.json"
	python3 "$PR_WATCH_TEST_ROOT/tests/cli-stub.py" pr-watch "$dir" multica calls.jsonl \
		emit issue-get "$dir/task-base.json" -- "$@" >/dev/null
	cat "$dir/task.json"
	exit 0
fi
if [[ "${1-} ${2-} ${3-}" == 'issue metadata set' && $6 == pr_link_tried_at && -f $dir/fail-tried ]]; then
	exit 1
fi
if [[ "${1-} ${2-} ${3-}" == 'issue comment add' ]]; then
	python3 - "$@" <<'POSTPY'
import datetime
import json
import os
import sys
from pathlib import Path

work = Path(os.environ["PR_WATCH_TEST_DIR"])
args = sys.argv[1:]
with (work / "calls.jsonl").open("a") as out:
    out.write(json.dumps(args) + "\n")
if (work / "fail-post").exists():
    sys.exit(1)
parent = args[args.index("--parent") + 1]
# 起動したコメントのある実行は、そのコメントへの返信だけを受け付け、根のコメントや別の親を断る。
if (work / "trigger-comment").exists() and parent != (work / "trigger-comment").read_text():
    sys.exit(1)
body = Path(args[args.index("--content-file") + 1]).read_text()
comments = json.loads((work / "comments.json").read_text())
response = json.loads((Path(os.environ["PR_WATCH_TEST_ROOT"]) / "tests/fixtures/cli/issue-comment-add.json").read_text())[0]
posted = work / "posted.jsonl"
response.update(id="link-record-" + str(len(posted.read_text().splitlines()) + 1), content=body,
                parent_id=parent or None, created_at=datetime.datetime.now(datetime.timezone.utc).isoformat())
comment = json.loads((work / "comment-prototype.json").read_text())
comment.update({key: response[key] for key in ("id", "content", "parent_id", "created_at")})
comment["author_id"] = os.environ.get("MULTICA_AGENT_ID", comment["author_id"])
# hide-post: 投稿は成り立つが、次の読みにはまだ見えない。
if not (work / "hide-post").exists():
    comments.append(comment)
(work / "comments.json").write_text(json.dumps(comments))
with posted.open("a") as out:
    out.write(json.dumps(dict(args=args, body=body)) + "\n")
# fail-post-created: コメントはできたが、応答は失敗として返る。
if (work / "fail-post-created").exists():
    sys.exit(1)
print(json.dumps(response))
POSTPY
	exit $?
fi
if [[ "${1-} ${2-} ${3-}" == 'issue comment delete' ]]; then
	# 消したコメントは、本文を空にして残す。fail-delete のあいだは消せない。
	jq -cn --args '$ARGS.positional' -- "$@" >>"$dir/calls.jsonl"
	[[ ! -f $dir/fail-delete ]] || exit 1
	jq --arg id "$4" 'map(if .id == $id then .content = "" else . end)' "$dir/comments.json" >"$dir/comments-deleted.json"
	mv "$dir/comments-deleted.json" "$dir/comments.json"
	echo '{}'
	exit 0
fi
if [[ "${1-} ${2-} ${3-}" == 'issue pull-requests test-issue' && -f $dir/api-called && -f $dir/fail-after ]]; then
	exit 1
fi
exec "$dir/bin/multica-base" "$@"
EOF
cat >"$test_dir/bin/curl" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$PR_WATCH_TEST_DIR
jq -cn --args '$ARGS.positional' -- "$@" >>"$dir/curl-calls.jsonl"
cat >"$dir/curl-config"
touch "$dir/api-called"
cp "$dir/pulls-after.json" "$dir/pulls.json"
[[ $(<"$dir/api-status") != transport ]] || exit 7
cat "$dir/api-status"
EOF
chmod +x "$test_dir/bin/multica" "$test_dir/bin/curl"

update_task() {
	jq "$1" "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
}
reset_retry() {
	reset_fixture
	update_task ".metadata.pr_link_pending = \"$pr\""
	: >"$test_dir/curl-calls.jsonl"
	rm -f "$test_dir/api-called" "$test_dir/fail-after" "$test_dir/curl-config" "$test_dir/fail-post" "$test_dir/epoch" "$test_dir/fail-tried" \
		"$test_dir/fail-delete" "$test_dir/hide-post" "$test_dir/fail-post-created"
	printf 'trigger-1' >"$test_dir/trigger-comment"
	printf '200' >"$test_dir/api-status"
	printf '{"pull_requests":[]}' >"$test_dir/pulls-after.json"
}
after_urls() {
	jq -n --args '{pull_requests: [$ARGS.positional[] | {html_url:.}]}' -- "$@" >"$test_dir/pulls-after.json"
}
pending_remains() { assert_jq --arg pr "$pr" '.metadata.pr_link_pending == $pr' "$test_dir/task.json"; }
pending_deleted() { assert_jq '.metadata | has("pr_link_pending") | not' "$test_dir/task.json"; }
api_once() {
	# 呼ぶ側の squad-pr-link-lib と API が読む引数、正規形の URL、30 秒の時間切れを確認する。
	assert_jq -s --arg pr "$pr" 'length == 1 and (.[0] |
		(index("--max-time") as $i | .[$i+1] == "30") and
		(index("--config") as $i | .[$i+1] == "-") and
		(index("-X") as $i | .[$i+1] == "POST") and
		(index("--data") as $i | .[$i+1] | fromjson | .url == $pr) and
		(.[-1] == "https://multica.invalid/api/issues/test-issue/pull-requests") and
		(all(.[]; contains("fixture-token") | not)))' "$test_dir/curl-calls.jsonl"
	[[ $(<"$test_dir/curl-config") == 'header = "Authorization: Bearer fixture-token"' ]]
}
no_api() { [[ ! -s $test_dir/curl-calls.jsonl ]]; }
check_retry() { check_output "$1" link-check test-issue trigger-1; }
check_record() {
	# 読む側: squad-pr-watch の link_record_data が /note と固定の行を読む。
	assert_jq -s --arg result "$1" --arg pr "$pr" 'length == 1 and
		(.[0].args | (index("--parent") as $i | .[$i+1] == "trigger-1")) and
		(.[0].body | startswith("/note\n紐付けの試み直し: " + $result + " pr: " + $pr + " 時刻: ")) and
		(.[0].body | test("時刻: [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z\\n$"))' "$test_dir/posted.jsonl"
}
