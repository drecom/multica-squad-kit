#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/pr-watch-link-retry-fixture.sh"

for status in 200 404 500 transport; do
	reset_retry
	printf '%s' "$status" >"$test_dir/api-status"
	after_urls "$other" 'http://GITHUB.COM/Example/Repo/pull/00067/files?split=1'
	check_retry "紐付け: 紐付いている pr: $pr"
	pending_deleted
	api_once
	check_record '紐付いた'
	assert_jq -s '[.[] | select(.[0:2] == ["issue","pull-requests"])] | length == 2' "$test_dir/calls.jsonl"
done
echo 'PASS link-retry: API の結果より読み直した一覧を優先し、紐付いたマークを消す'

for status in 200 404 403 500 transport; do
	reset_retry
	printf '%s' "$status" >"$test_dir/api-status"
	check_retry "紐付け: 紐付いていない pr: $pr"
	pending_remains
	api_once
	case $status in
	200) check_record '一覧にない（200）' ;;
	404) check_record '見つからない（404）' ;;
	transport) check_record '失敗（通信に失敗した）' ;;
	*) check_record "失敗（応答の状態コード ${status}）" ;;
	esac
done
echo 'PASS link-retry: 一覧が空なら 200・404・ほかの状態コード・通信の失敗でもマークを残し、待たずに 1 回だけ呼ぶ'

reset_retry
after_urls "$other"
check_retry "紐付け: 食い違い pr: $pr 紐付いた PR: $other"
pending_remains
api_once
check_record '食い違い'
echo 'PASS link-retry: API のあとにほかの PR だけがあると食い違いを出し、マークを残す'

for failure in cli missing-field missing-url invalid-url; do
	reset_retry
	case $failure in
	cli) touch "$test_dir/fail-after" ;;
	missing-field) printf '{}' >"$test_dir/pulls-after.json" ;;
	missing-url) printf '{"pull_requests":[{}]}' >"$test_dir/pulls-after.json" ;;
	invalid-url) after_urls https://example.invalid/pull/67 ;;
	esac
	line=$(cd "$test_dir" && bash "$script" link-check test-issue trigger-1)
	[[ $line == "紐付け: 未確認 pr: $pr 理由: "* && $line != *$'\n'* ]]
	pending_remains
	api_once
	check_record '未確認（一覧を読めない）'
done
echo 'PASS link-retry: API のあとに一覧を読めなければ未確認を 1 行で出し、マークを残す'

for missing in token server; do
	reset_retry
	if [[ $missing == token ]]; then
		(cd "$test_dir" && unset MULTICA_TOKEN && bash "$script" link-check test-issue trigger-1) >"$test_dir/output"
	else
		(cd "$test_dir" && unset MULTICA_SERVER_URL && bash "$script" link-check test-issue trigger-1) >"$test_dir/output"
	fi
	[[ $(<"$test_dir/output") == "紐付け: 紐付いていない pr: $pr" ]]
	pending_remains
	no_api
	if [[ $missing == token ]]; then check_record '失敗（トークンがない）'; else check_record '失敗（サーバーの URL がない）'; fi
	assert_jq -s '[.[] | select(.[0:2] == ["issue","pull-requests"])] | length == 2' "$test_dir/calls.jsonl"
done
echo 'PASS link-retry: トークンかサーバーの URL がなくても一覧を読み直し、マークを残す'

printf '%s\n' '{"active":true,"env":{"MULTICA_TASK_ID":"run-id","MULTICA_TOKEN":"mat_file_fixture"}}' >"$test_dir/task-env.json"
for status in 200 404 403; do
	reset_retry
	printf '%s' "$status" >"$test_dir/api-status"
	line="紐付け: 紐付いていない pr: $pr"
	if [[ $status == 200 ]]; then
		after_urls "$pr"
		line="紐付け: 紐付いている pr: $pr"
	fi
	MULTICA_TOKEN='' MULTICA_TASK_ENV_FILE="$test_dir/task-env.json" MULTICA_AGENT_ID=leader-id check_retry "$line"
	no_api
	assert_jq -s --arg pr "$pr" '[.[] | select(.[0:3] == ["issue","pull-requests","link"])]
		== [["issue","pull-requests","link","test-issue",$pr,"--output","json"]]' "$test_dir/calls.jsonl"
	case $status in
	200) pending_deleted; check_record '紐付いた' ;;
	404) pending_remains; check_record '見つからない（404）' ;;
	403) pending_remains; check_record '失敗（紐付けの CLI が失敗した（終了コード 3））' ;;
	esac
done
echo 'PASS task-env link-retry: CLI で 1 回だけ紐付けを試み、一覧と結果を確認する'

for marker in absent other invalid number canonical; do
	reset_retry
	case $marker in
	absent) update_task 'del(.metadata.pr_link_pending)' ;;
	other) update_task ".metadata.pr_link_pending = \"$other\"" ;;
	invalid) update_task '.metadata.pr_link_pending = "https://example.invalid/pull/67"' ;;
	number) update_task '.metadata.pr_link_pending = 42' ;;
	canonical) update_task '.metadata.pr_link_pending = "http://GITHUB.COM/Example/Repo/pull/00067/files?diff=1"' ;;
	esac
	check_retry "紐付け: 紐付いていない pr: $pr"
	if [[ $marker == canonical ]]; then api_once; else no_api; fi
	assert_jq -s 'all(.[]; .[0:3] != ["issue","metadata","delete"])' "$test_dir/calls.jsonl"
done
echo 'PASS link-retry: マークの正規形を大文字と小文字を区別せず比べ、ない・不正・別の PR なら試み直さない'

for state in foreign invalid absent mismatch unreadable; do
	reset_retry
	case $state in
	foreign) update_task '.metadata.repository = "example/other"' ;;
	invalid) update_task '.metadata.pr_url = "invalid"' ;;
	absent) update_task 'del(.metadata.pr_url)' ;;
	mismatch) after_urls "$other"; cp "$test_dir/pulls-after.json" "$test_dir/pulls.json" ;;
	unreadable) echo 'issue pull-requests test-issue' >"$test_dir/fail" ;;
	esac
	(cd "$test_dir" && bash "$script" link-check test-issue trigger-1) >"$test_dir/output"
	no_api
	[[ ! -s $test_dir/posted.jsonl ]]
	pending_remains
	assert_jq -s 'all(.[]; .[0:2] != ["issue","metadata"])' "$test_dir/calls.jsonl"
done
echo 'PASS link-retry: 作業先の不一致・不正・pr_url なし・食い違い・未確認ではマークを変えず試み直さない'

for deletion in success failure; do
	reset_retry
	after_urls "$pr"
	cp "$test_dir/pulls-after.json" "$test_dir/pulls.json"
	if [[ $deletion == failure ]]; then echo 'issue metadata delete' >"$test_dir/fail"; fi
	check_retry "紐付け: 紐付いている pr: $pr"
	no_api
	check_record '紐付いていた'
	if [[ $deletion == success ]]; then pending_deleted; else pending_remains; fi
done
reset_retry
after_urls "$pr"
echo 'issue metadata delete' >"$test_dir/fail"
check_retry "紐付け: 紐付いている pr: $pr"
pending_remains
api_once
echo 'PASS link-retry: すでに紐付いたマークも消し、削除の失敗では出力と終了コードを変えない'

for kind in record-deletion-failed retry-deletion-failed; do
	reset_retry
	if [[ $kind == record-deletion-failed ]]; then
		after_urls "$pr"
		cp "$test_dir/pulls-after.json" "$test_dir/pulls.json"
	else
		after_urls "$pr"
	fi
	echo 'issue metadata delete' >"$test_dir/fail"
	check_retry "紐付け: 紐付いている pr: $pr"
	pending_remains
	rm -f "$test_dir/fail"
	calls_before=$(jq -s 'length' "$test_dir/curl-calls.jsonl")
	printf '{"pull_requests":[]}' >"$test_dir/pulls.json"
	check_retry "紐付け: 紐付いていない pr: $pr"
	[[ $(jq -s 'length' "$test_dir/curl-calls.jsonl") == "$calls_before" ]]
	[[ $(jq -s 'length' "$test_dir/posted.jsonl") == 1 ]]
	pending_deleted
done
echo 'PASS link-retry: 一度紐付いた記録があれば、マークが残り紐付けが外されても API を呼ばず記録を書かず、マークを消し直す'

reset_retry
after_urls "$pr"
cp "$test_dir/pulls-after.json" "$test_dir/pulls.json"
echo 'issue comment list' >"$test_dir/fail"
check_retry "紐付け: 紐付いている pr: $pr"
no_api
[[ ! -s $test_dir/posted.jsonl ]]
pending_deleted
assert_jq -s 'all(.[]; .[0:3] != ["issue","metadata","set"])' "$test_dir/calls.jsonl"
echo 'PASS link-retry: 紐付いていてもコメントを読めなければ、記録を書かず、マークだけを消す'

for failure in comments post; do
	reset_retry
	if [[ $failure == comments ]]; then
		echo 'issue comment list' >"$test_dir/fail"
	else
		touch "$test_dir/fail-post"
	fi
	check_retry "紐付け: 紐付いていない pr: $pr"
	if [[ $failure == comments ]]; then
		no_api
		[[ ! -s $test_dir/posted.jsonl ]]
		pending_remains
		assert_jq -s 'all(.[]; .[0:3] != ["issue","metadata","delete"] and .[0:3] != ["issue","metadata","set"])' "$test_dir/calls.jsonl"
	else
		api_once
		[[ $(jq length "$test_dir/comments.json") == 0 ]]
		rm -f "$test_dir/fail-post"
		check_retry "紐付け: 紐付いていない pr: $pr"
		[[ $(jq -s 'length' "$test_dir/curl-calls.jsonl") == 2 ]]
		[[ $(jq -s 'length' "$test_dir/posted.jsonl") == 1 ]]
	fi
done
echo 'PASS link-retry: コメントを読めなければ API を呼ばず、投稿が失敗しても出力を変えず、次の呼び出しで試み直す'

reset_retry
check_output "紐付け: 紐付いていない pr: $pr" link-check test-issue
[[ $(jq -s 'length' "$test_dir/curl-calls.jsonl") == 1 && ! -s $test_dir/posted.jsonl ]]
grep -q '"--parent", ""' "$test_dir/calls.jsonl"
check_output "紐付け: 紐付いていない pr: $pr" link-check test-issue
[[ $(jq -s 'length' "$test_dir/curl-calls.jsonl") == 2 && ! -s $test_dir/posted.jsonl ]]
echo 'PASS link-retry: 根のコメントを断る実行でも出力を変えず、5 分の中でも次の呼び出しが API を呼ぶ'

reset_retry
rm -f "$test_dir/trigger-comment"
update_task '.status = "in_review"'
line=$(cd "$test_dir" && bash "$script" unlinked-check test-issue orchestrator monitor)
[[ $line == /note$'\nCI abcdef0: 失敗をリーダーに知らせた\nコンフリクト: MERGEABLE head: abcdef0123456789 知らせ: なし' ]]
api_once
assert_jq -s '[.[] | select(.body | startswith("/note\n紐付けの試み直し: 一覧にない（200） pr: '"$pr"' 時刻: "))] | length == 1 and (.[0].args | (index("--parent") as $i | .[$i+1] == "ci-thread"))' "$test_dir/posted.jsonl"
pending_remains
echo 'PASS link-retry: マージ待ちの見張りは、記録がなければ API を 1 回呼び、今の出力を保つ'

reset_retry
fixture issue-wakeups >"$test_dir/rule-base.json"
python3 - "$test_dir" "$script" <<'RECORDPY'
import copy
import datetime
import json
import subprocess
import sys
from pathlib import Path

work, script = Path(sys.argv[1]), sys.argv[2]
pr = "https://github.com/example/repo/pull/67"
other = "https://github.com/example/repo/pull/68"
original = json.loads((work / "task.json").read_text())
prototype = json.loads((work / "comment-prototype.json").read_text())

def read(name):
    return json.loads((work / name).read_text())

def write(name, value):
    (work / name).write_text(json.dumps(value))

def rows(name):
    return [json.loads(line) for line in (work / name).read_text().splitlines()]

def reset():
    write("task.json", copy.deepcopy(original))
    write("comments.json", [])
    write("pulls.json", {"pull_requests": []})
    write("pulls-after.json", {"pull_requests": []})
    for name in ("calls.jsonl", "curl-calls.jsonl", "posted.jsonl"):
        (work / name).write_text("")
    for name in ("fail", "api-called", "fail-after", "fail-post", "trigger-comment"):
        (work / name).unlink(missing_ok=True)
    (work / "api-status").write_text("404")

def run(linked=False, trigger="trigger-1", started=True):
    if started:
        (work / "trigger-comment").write_text("trigger-1" if trigger is None else trigger)
    else:
        (work / "trigger-comment").unlink(missing_ok=True)
    args = ["bash", script, "link-check", "test-issue"] + ([trigger] if trigger else [])
    result = subprocess.run(args, cwd=work, text=True, capture_output=True)
    expected = "紐付いている" if linked else "紐付いていない"
    assert result.returncode == 0 and result.stdout == f"紐付け: {expected} pr: {pr}\n", result

def comment(author="agent", content=None, created=None, parent=None, cid="previous"):
    value = copy.deepcopy(prototype)
    value.update(id=cid, author_type=author, parent_id=parent,
                 content=content or f"/note\n紐付けの試み直し: 見つからない（404） pr: {pr} 時刻: 2099-01-01T00:00:00Z\n",
                 created_at=created or "2000-01-01T00:00:00Z")
    return value

def aged(value):
    value["created_at"] = "2000-01-01T00:00:00Z"
    return value

reset()
run()
posted = rows("posted.jsonl")
assert len(posted) == 1 and posted[0]["args"][posted[0]["args"].index("--parent") + 1] == "trigger-1"
assert read("comments.json")[0]["parent_id"] == "trigger-1"
body_path = work / posted[0]["args"][posted[0]["args"].index("--content-file") + 1]
assert body_path.parent == work / "tmp" and not body_path.exists()
assert "pr_link_record" not in read("task.json")["metadata"]
run()
run(trigger="trigger-2")
assert len(rows("curl-calls.jsonl")) == len(rows("posted.jsonl")) == 1
comments = read("comments.json")
comments[0]["content"] = comments[0]["content"].split(" 時刻:")[0] + " 時刻: 2099-01-01T00:00:00Z\n"
write("comments.json", [aged(comments[0])])
run(trigger="trigger-2")
assert len(rows("curl-calls.jsonl")) == len(rows("posted.jsonl")) == 2
assert read("comments.json")[-1]["parent_id"] == "trigger-2"
write("comments.json", list(reversed(read("comments.json"))))
run(trigger="trigger-3")
assert len(rows("curl-calls.jsonl")) == len(rows("posted.jsonl")) == 2
print("PASS link-record: 記録は起動したコメントへの返信にし、5 分の中は別のスレッドの記録も数えて試みず、本文の時刻と一覧の順序を判定に使わない")

reset()
run(trigger=None, started=False)
assert read("comments.json")[0]["parent_id"] is None and len(rows("posted.jsonl")) == 1
print("PASS link-record: 起動したコメントがなく、コメントから起動した実行でもなければ、ルートのコメントに置く")

recent = datetime.datetime.now(datetime.timezone.utc).isoformat()
for kind in ("member", "system", "first-line", "second-line", "other-pr", "other-thread-trusted"):
    reset()
    value = comment(created=recent, parent="elsewhere")
    if kind in ("member", "system"):
        value["author_type"] = kind
    elif kind == "first-line":
        value["content"] = value["content"].replace("/note", "別の行", 1)
    elif kind == "second-line":
        value["content"] = "/note\n別の記録\n" + value["content"].split("\n")[1]
    elif kind == "other-pr":
        value["content"] = value["content"].replace(pr, other)
    write("comments.json", [value])
    run()
    expected = 0 if kind == "other-thread-trusted" else 1
    assert len(rows("curl-calls.jsonl")) == expected, kind
    assert len(rows("posted.jsonl")) == expected, kind
    if expected:
        assert read("comments.json")[-1]["parent_id"] == "trigger-1", kind
print("PASS link-record: 人間・system・形が違う・別の PR の行は間隔に数えず、検証できた行は別のスレッドのものも数える")

reset()
write("comments.json", [comment(created=recent, parent="elsewhere")])
run(trigger=None, started=True)
assert len(rows("curl-calls.jsonl")) == 0
reset()
run(trigger=None, started=True)
assert len(rows("curl-calls.jsonl")) == 1 and rows("posted.jsonl") == []
run(trigger=None, started=True)
assert len(rows("curl-calls.jsonl")) == 2 and rows("posted.jsonl") == []
print("PASS link-record: 根のコメントを断られても出力と終了コードを保ち、記録がないので次の呼び出しが API を呼ぶ")

reset()
write("pulls-after.json", {"pull_requests": [{"html_url": pr}]})
(work / "fail-post").touch()
run(linked=True)
assert "pr_link_pending" not in read("task.json")["metadata"]
calls = rows("calls.jsonl")
posting = next(i for i,c in enumerate(calls) if c[:3] == ["issue", "comment", "add"])
deletion = next(i for i,c in enumerate(calls) if c[:3] == ["issue", "metadata", "delete"])
assert posting < deletion
print("PASS link-record: 投稿が失敗しても、判定と終了コードを保ち、マークを消す")

for result in ("紐付いた", "紐付いていた"):
    reset()
    task = read("task.json")
    task["metadata"]["pr_link_pending"] = pr
    write("task.json", task)
    write("pulls.json", {"pull_requests": [{"html_url": pr}]})
    write("comments.json", [aged(comment(content=f"/note\n紐付けの試み直し: {result} pr: {pr} 時刻: 2099-01-01T00:00:00Z\n", parent="elsewhere"))])
    run(linked=True)
    assert rows("posted.jsonl") == [] and rows("curl-calls.jsonl") == []
    assert "pr_link_pending" not in read("task.json")["metadata"]
    assert any(c[:3] == ["issue", "metadata", "delete"] for c in rows("calls.jsonl"))
print("PASS link-record: 紐付いた記録があれば、記録を書かずマークだけを消す")

def run_unlinked(expect=None):
    result = subprocess.run(["bash", script, "unlinked-check", "test-issue", "orchestrator", "monitor"], cwd=work,
                            text=True, capture_output=True)
    assert result.returncode == 0, result
    if expect is not None:
        assert expect in result.stdout or expect in " ".join(rows("calls.jsonl")[-1]), result
    return result

def unlinked_task():
    task = read("task.json")
    task["status"] = "in_review"
    write("task.json", task)

now = datetime.datetime.now(datetime.timezone.utc)
for age, expected in ((datetime.timedelta(hours=6, minutes=1), 1), (datetime.timedelta(hours=5, minutes=59), 0)):
    reset()
    unlinked_task()
    value = comment(created=(now - age).isoformat())
    write("comments.json", [value])
    run_unlinked()
    assert len(rows("curl-calls.jsonl")) == expected, age
    assert len([r for r in rows("posted.jsonl") if r["body"].startswith("/note\n紐付けの試み直し:")]) == expected, age
print("PASS link-record: マージ待ちの見張りは 6 時間を過ぎたときだけ API を 1 回呼び、6 時間の中では呼ばない")

reset()
unlinked_task()
write("comments.json", [comment(author="member", created=now.isoformat())])
run_unlinked()
assert len(rows("curl-calls.jsonl")) == 1
print("PASS link-record: 人間が書いた試み直しの行は、マージ待ちの見張りの間隔に数えない")

reset()
unlinked_task()
write("comments.json", [comment(created=(now - datetime.timedelta(hours=7)).isoformat())])
write("pulls-after.json", {"pull_requests": [{"html_url": pr}]})
(work / "api-status").write_text("200")
rules = read("rule-base.json")
mark = "紐付いていない PR のマージ待ちの見張りで起きました。"
write("rules.json", [dict(rules, id="mine", instruction=mark + "\n確認"),
                     dict(rules, id="other", instruction="PR の CI が終わりました。")])
result = run_unlinked()
assert len(rows("curl-calls.jsonl")) == 1
assert "pr_link_pending" not in read("task.json")["metadata"]
assert result.stdout == "/note\n止めた: PR がタスクに紐付いた\n", result
assert [rule["id"] for rule in read("rules.json")] == ["other"], read("rules.json")
print("PASS link-record: マージ待ちで紐付くと、見張りの規則を消し、止めた記録を出す")
RECORDPY
