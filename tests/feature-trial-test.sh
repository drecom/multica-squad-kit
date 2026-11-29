#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
trial=$(mktemp -d "$root/tmp/feature-trial-test.XXXXXX")
trap 'rm -rf -- "$trial"' EXIT
mkdir -p "$trial/bin" "$trial/config"
cat > "$trial/bin/claude" <<'PY'
#!/usr/bin/env python3
import json
import os
from pathlib import Path
import subprocess
import sys

args = sys.argv[1:]
assert args[:3] == ["-p", "--output-format", "json"]
assert args[-2] == "--"
assert "MULTICA_TASK_ID" not in os.environ and "MULTICA_TOKEN" not in os.environ
cwd = Path.cwd()
review = "--allowedTools" in args
assert review != ("--restricted" in args)
if review:
    # The review reads the pinned base and the one embedded commit.
    def git(*command):
        return subprocess.check_output(["git", *command], text=True).strip()
    assert git("rev-parse", "--abbrev-ref", "@{upstream}") == "origin/trial-base"
    assert git("symbolic-ref", "refs/remotes/origin/HEAD") == "refs/remotes/origin/trial-base"
    assert git("rev-parse", "origin/trial-base") == os.environ["TRIAL_REVISION"]
    assert git("diff", "--name-only", "origin/HEAD...HEAD").startswith("scripts/trial-")
    assert len(git("diff", "--name-only", "origin/HEAD...HEAD").splitlines()) == 1
    assert git("status", "--porcelain") == ""
assert not Path("previous-run-marker").exists()
Path("previous-run-marker").touch()
commit = subprocess.check_output(["git", "rev-parse", "HEAD~1" if review else "HEAD"], text=True).strip()
assert commit == os.environ["TRIAL_REVISION"]
assert Path(os.environ["CLAUDE_CONFIG_DIR"]) == Path(os.environ["TRIAL_CONFIG"])
files = Path(os.environ["TRIAL_CALLS"])
with files.open("a") as log:
    log.write(json.dumps({
        "args": args, "cwd": str(cwd), "todo": os.getenv("CLAUDE_CODE_ENABLE_TODO_TOOLS"),
        "advisor": os.getenv("CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL"),
    }) + "\n")
if os.environ.get("TRIAL_BAD_RESULT"):
    print(json.dumps({"is_error": False, "modelUsage": {"claude-sonnet-5-5": {"inputTokens": 123}}}))
    sys.exit(0)
n = len(files.read_text().splitlines())
print(json.dumps({
    "is_error": False,
    "session_id": "private-session",
    "result": f"private agent run in {cwd}" + (
        " eval len(counts) - 1" if review and args[-1].startswith("/") else ""),
    "modelUsage": {
        "claude-sonnet-5-5": {
            "inputTokens": n, "outputTokens": 2, "cacheCreationInputTokens": 3,
            "cacheReadInputTokens": 4, "costUSD": 0.1},
        "claude-haiku-5-5": {
            "inputTokens": 5, "outputTokens": 6, "cacheCreationInputTokens": 7,
            "cacheReadInputTokens": 8},
    },
}))
PY
chmod +x "$trial/bin/claude"
export PATH="$trial/bin:$PATH" TRIAL_CALLS="$trial/calls" TRIAL_CONFIG="$trial/config"
# CI uses a shallow checkout. Build a disposable source revision with the
# candidate flags and the installed kit's subagent instruction.
repo=$trial/repo
mkdir -p "$repo/lib" "$repo/scripts"
cp "$root/scripts/feature-trial.py" "$repo/scripts/"
(
  source "$root/lib/project.sh"
  agent_home=/trial/agent
  project_desired_args claude-sonnet-5-5 <<< '[]'
) | jq -c '["--agents", ({"squad-test":{"description":"test"}} | tojson)] + . + ["--advisor","claude-opus-5-5"]' >"$repo/lib/trial-args.json"
cat >"$repo/lib/project.sh" <<'BASH'
project_desired_args() {
  [[ $1 == claude-implementer && $2 == claude-sonnet-5-5 ]]
  cat lib/trial-args.json
}
project_desired_env() {
  [[ $1 == claude-implementer && $2 == claude-sonnet-5-5 ]]
  printf '%s\n' '{"CLAUDE_CODE_ENABLE_TODO_TOOLS":"1","CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL":"1"}'
}
BASH
git -C "$repo" init -q
git -C "$repo" add lib
git_cmd=(git -C "$repo" -c user.name=Test -c user.email=test@example.invalid -c core.hooksPath=/dev/null)
"${git_cmd[@]}" commit -qm 'Candidate settings'
TRIAL_REVISION=$(git -C "$repo" rev-parse HEAD)
export TRIAL_REVISION
"${git_cmd[@]}" commit -qm 'Later revision' --allow-empty
jq --arg revision "$TRIAL_REVISION" '.revision=$revision' "$root/scripts/feature-trial.json" >"$repo/scripts/feature-trial.json"
cp "$repo/lib/trial-args.json" "$trial/expected-args"
cd "$repo"

MULTICA_TASK_ID=private-task MULTICA_TOKEN=private-token CLAUDE_CODE_SUBAGENT_MODEL=wrong-model \
  python3 -I scripts/feature-trial.py --config-dir "$trial/config" \
  --job find-location --job edit-steps --job ambiguous-design \
  --job code-review-defect --job security-review-defect >"$trial/result" 2>"$trial/progress" || { cat "$trial/progress" >&2; exit 1; }

python3 -I - "$trial" <<'PY'
import json
from pathlib import Path
import sys

trial = Path(sys.argv[1])
raw = (trial / "result").read_text()
assert all(secret not in raw for secret in (
    str(trial.parent), "private-session", "private agent", "costUSD",
    "session_id", "result", "cwd",
))
report = json.loads(raw)
calls = [json.loads(line) for line in (trial / "calls").read_text().splitlines()]
expected_args = json.loads((trial / "expected-args").read_text())
assert len(calls) == 30
assert len({call["cwd"] for call in calls}) == 30
job_names = ["find-location", "edit-steps", "ambiguous-design", "code-review-defect", "security-review-defect"]
assert report["medians"] == [
    {"job": job, "off": 38 + 6 * i, "on": 39 + 6 * i} | ({"found": {"off": 0, "on": 3}} if i > 2 else {})
    for i, job in enumerate(job_names)
]
for i, (row, call) in enumerate(zip(report["runs"], calls, strict=True)):
    job_index, step = divmod(i, 6)
    enabled = bool(step % 2)
    expected_row = {
        "job": job_names[job_index], "enabled": enabled, "run": step // 2 + 1,
        "models": {
            "claude-sonnet-5-5": {
                "inputTokens": i + 1, "outputTokens": 2, "cacheCreationInputTokens": 3,
                "cacheReadInputTokens": 4},
            "claude-haiku-5-5": {
                "inputTokens": 5, "outputTokens": 6, "cacheCreationInputTokens": 7,
                "cacheReadInputTokens": 8},
        },
    }
    if job_index > 2:
        expected_row["found"] = enabled
    assert row == expected_row
    args = call["args"]
    managed_args = args[args.index("--permission-mode") + 2:-2]
    wanted = expected_args[:]
    if job_index > 2:
        # Reviews use the settings that remain after the other trials.
        for flag in ("--agents", "--advisor"):
            start = wanted.index(flag)
            del wanted[start:start + 2]
        if enabled:
            assert args[-1] == ("/code-review medium", "/security-review")[job_index - 3]
        assert "--restricted" not in args
        allowed = args[args.index("--allowedTools") + 1].split(",")
        assert allowed == [
            f"Bash(git {command})" for command in (
                "diff *", "log *", "show *", "status *", "merge-base *", "rev-parse *",
                "ls-files *", "blame *", "branch", "branch --show-current", "branch --list",
            )
        ]
        denied = set(args[args.index("--disallowedTools") + 1].split(","))
        assert denied == {
            "Edit", "Write", "NotebookEdit", "WebFetch", "WebSearch",
            "Bash(git *--output*)", "Bash(git * --ext-diff)", "Bash(git * --ext-diff *)",
        }
        assert call["todo"] is None and call["advisor"] is None
    else:
        if not enabled and job_index != 1:
            start = wanted.index("--agents" if job_index == 0 else "--advisor")
            del wanted[start:start + 2]
        assert call["todo"] == (None if not enabled and job_index == 1 else "1")
        assert call["advisor"] == (None if not enabled and job_index == 2 else "1")
        assert "--restricted" in args and "--allowedTools" not in args
    assert managed_args == wanted
PY
printf '%s\n' 'PASS feature-trial: 新しい複製を回ごとに使い、キットの引数と変数を機能ごとに切り替える'
printf '%s\n' 'PASS feature-trial: レビューの仕事は欠陥を埋めた 1 コミットを追跡先と既定のブランチから読ませ、指摘の有無を数える'
printf '%s\n' 'PASS feature-trial: モデルごとに4種類を記録し、合計の中央値を出す。パスとセッション ID は結果に書かない'

if TRIAL_BAD_RESULT=1 python3 -I scripts/feature-trial.py --config-dir "$trial/config" \
  --job find-location >"$trial/bad-result" 2>"$trial/bad-error"; then
  printf '%s\n' 'FAIL feature-trial: トークン数の足りない結果を受け付けた'
  exit 1
fi
test ! -s "$trial/bad-result"
grep -q 'モデルごとのトークン数を読めません' "$trial/bad-error"
printf '%s\n' 'PASS feature-trial: 欠けたトークン数を0として扱わない'

# The pinned candidate is available in a full checkout. Keep this comparison
# independent of the synthetic source used above for shallow CI checkouts.
pinned=$(jq -er .revision "$root/scripts/feature-trial.json")
if [[ $(git -C "$root" rev-parse --show-toplevel 2>/dev/null || :) == "$root" ]] &&
   git -C "$root" cat-file -e "$pinned^{commit}" 2>/dev/null; then
  mkdir "$trial/pinned"
  git -C "$root" archive "$pinned" lib/project.sh common/subagents.json | tar -xf - -C "$trial/pinned"
  (
    cd "$trial/pinned"
    root=$PWD agent_home=/trial/agent
    source lib/project.sh
    project_desired_args claude-implementer claude-sonnet-5-5 <<< '[]'
  ) >"$trial/pinned-args"
  python3 -I - "$root/scripts/feature-trial.py" "$trial" <<'PY'
import json
from pathlib import Path
import runpy
import sys

trial = Path(sys.argv[2])
code = runpy.run_path(sys.argv[1])
expected = json.loads((trial / "pinned-args").read_text())
settings = code["project_settings"](trial / "pinned", "claude-implementer", "claude-sonnet-5-5")
for feature in ("subagents", "todo", "advisor"):
    args, env = code["variant"](settings, feature, True)
    assert args == expected, feature
    assert env["CLAUDE_CODE_ENABLE_TODO_TOOLS"] == "1"
    assert env["CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL"] == "1"
PY
  printf '%s\n' 'PASS feature-trial: 機能ありの引数は固定コミットの lib/project.sh が作る引数と一致する'
fi
