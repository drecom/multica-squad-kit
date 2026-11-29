"""Compare Claude feature token totals in fresh checkouts of a fixed revision."""

import argparse
import json
import os
from pathlib import Path
import re
from statistics import median
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
TRIALS = ROOT / "scripts/feature-trial.json"
FEATURES = {
    "subagents": ("--agents", None),
    "todo": (None, "CLAUDE_CODE_ENABLE_TODO_TOOLS"),
    "advisor": ("--advisor", "CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL"),
    # The review skills are not switched by a flag. The prompt differs, and the
    # settings are the ones the kit keeps after the other trials.
    "review": (None, None),
}
REMOVED_FEATURES = ("subagents", "todo", "advisor")
# A review reads the change with git. Everything else stays read-only.
REVIEW_TOOLS = ",".join(f"Bash(git {command})" for command in (
    "diff *", "log *", "show *", "status *", "merge-base *", "rev-parse *",
    "ls-files *", "blame *", "branch", "branch --show-current", "branch --list",
))
REVIEW_DENIED_TOOLS = ",".join((
    "Edit", "Write", "NotebookEdit", "WebFetch", "WebSearch",
    "Bash(git *--output*)", "Bash(git * --ext-diff)", "Bash(git * --ext-diff *)",
))
TOKEN_FIELDS = ("inputTokens", "cacheCreationInputTokens", "cacheReadInputTokens", "outputTokens")


class TrialError(Exception):
    pass


def run_command(command, failure, **options):
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=600, **options)
    except (OSError, subprocess.TimeoutExpired):
        raise TrialError(failure) from None
    if result.returncode:
        raise TrialError(f"{failure}（終了コード {result.returncode}）")
    return result.stdout


def project_settings(repo, role, model):
    # Ask the pinned setup implementation for the settings, even if a trial
    # led to removing a feature from the current version of the kit.
    output = run_command(
        [
            "bash", "--noprofile", "--norc", "-c",
            'set -euo pipefail\n'
            'root=$PWD agent_home=/trial/agent allowed_repos_file=/trial/repos project_shell_dir=/trial/shell\n'
            'host_human_gh_dir() { printf /trial/gh; }\n'
            'uses_runtime() { [[ $1 == claude ]]; }\n'
            'source lib/project.sh\n'
            'project_desired_args "$1" "$2" <<< "[]"\n'
            'project_desired_env "$1" "$2"',
            "feature-trial", role, model,
        ],
        "キットの設定を読めません",
        cwd=repo, env={key: value for key, value in os.environ.items() if key != "BASH_ENV"},
    )
    args_line, env_lines = output.split("\n", 1)
    args = json.loads(args_line)
    # These affect Claude's run. The Multica wrapper paths and Git credentials
    # belong to the deployed project and are not part of the isolated trial.
    env = {
        key: value for key, value in json.loads(env_lines).items()
        if key.startswith("CLAUDE_CODE_") or key in {
            "ENABLE_CLAUDEAI_MCP_SERVERS", "DISABLE_AUTOUPDATER", "BASH_DEFAULT_TIMEOUT_MS"
        }
    }
    return args, env


def without(settings, feature):
    flag, key = FEATURES[feature]
    args, env = list(settings[0]), dict(settings[1])
    if flag in args:
        index = args.index(flag)
        del args[index:index + 2]
    env.pop(key, None)
    return args, env


def variant(settings, feature, enabled):
    if feature == "review":
        for removed in REMOVED_FEATURES:
            settings = without(settings, removed)
        return settings
    flag, key = FEATURES[feature]
    args, env = list(settings[0]), dict(settings[1])
    if (flag and flag not in args) or (key and env.get(key) != "1"):
        raise TrialError("選んだ機能が固定したコミットの設定にありません")
    if not enabled:
        if flag:
            index = args.index(flag)
            del args[index:index + 2]
        if key:
            del env[key]
    return args, env


def model_usage(output):
    try:
        data = json.loads(output)
        by_model = data["modelUsage"]
        if data.get("is_error") is not False or not isinstance(by_model, dict) or not by_model:
            raise ValueError
        result = {}
        for model, usage in sorted(by_model.items()):
            if not re.fullmatch(r"claude-[a-z0-9.-]+", model):
                raise ValueError
            tokens = {field: usage[field] for field in TOKEN_FIELDS}
            if any(type(count) is not int or count < 0 for count in tokens.values()):
                raise ValueError
            result[model] = tokens
        return result
    except (KeyError, TypeError, ValueError, AttributeError):
        raise TrialError("Claude の結果からモデルごとのトークン数を読めません") from None


def clone(source, revision, target):
    git = ["git", "-c", "core.hooksPath=/dev/null"]
    run_command(git + ["clone", "--quiet", "--no-local", "--no-checkout", "--", str(source), str(target)],
                "試しの複製を作れません")
    run_command(git + ["checkout", "--quiet", "--detach", revision],
                "試しのコミットをチェックアウトできません", cwd=target)


def found(output, pattern):
    try:
        return re.search(pattern, json.loads(output)["result"]) is not None
    except (KeyError, TypeError, ValueError):
        raise TrialError("Claude の結果から指摘を読めません") from None


def embed_defect(checkout, revision, files):
    """Commit one defect on a branch whose upstream and origin/HEAD are the base."""
    git = ["git", "-c", "core.hooksPath=/dev/null", "-c", "user.name=Trial",
           "-c", "user.email=trial@example.invalid"]
    for command, failure in (
        (["update-ref", "refs/remotes/origin/trial-base", revision], "試しの基準を作れません"),
        (["symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/trial-base"],
         "試しの基準を作れません"),
        (["switch", "--quiet", "--create", "trial-change"], "試しのブランチを作れません"),
    ):
        run_command(git + command, failure, cwd=checkout)
    for name, content in files.items():
        target = Path(checkout) / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(content, encoding="utf-8")
    run_command(git + ["add", "--", *files], "試しの欠陥を足せません", cwd=checkout)
    run_command(git + ["commit", "--quiet", "--message", "Trial change"],
                "試しの欠陥をコミットできません", cwd=checkout)
    run_command(git + ["branch", "--set-upstream-to=origin/trial-base"],
                "試しの追跡先を決められません", cwd=checkout)


def trial_env(config_dir):
    return {
        key: value for key, value in os.environ.items()
        if key == "CLAUDE_CODE_OAUTH_TOKEN" or (
            not key.startswith(("MULTICA_", "CLAUDE_CODE_"))
            and key not in {"CLAUDE_CONFIG_DIR", "CLAUDE_ENV_FILE", "BASH_ENV", "ENABLE_CLAUDEAI_MCP_SERVERS"}
        )
    } | {"CLAUDE_CONFIG_DIR": str(config_dir)}


def run_trial(options, config, jobs):
    base_env = trial_env(options.config_dir)
    rows, medians = [], []
    scratch = ROOT / "tmp"
    scratch.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="feature-trial.", dir=scratch) as temp:
        path = Path(temp)
        source = path / "setup"
        clone(ROOT, config["revision"], source)
        settings = project_settings(source, config["role"], config["model"])
        for job in jobs:
            totals = {False: [], True: []}
            hits = {False: 0, True: 0}
            review = job["feature"] == "review"
            for attempt in range(1, 4):
                for enabled in (False, True):
                    args, env = variant(settings, job["feature"], enabled)
                    label = f'{job["name"]} {"on" if enabled else "off"} {attempt}'
                    mode = "acceptEdits" if job.get("edit") else "dontAsk"
                    prompt = job["prompts"][("off", "on")[enabled]] if review else job["prompt"]
                    tools = ["--restricted"]
                    if review:
                        tools = ["--allowedTools", REVIEW_TOOLS, "--disallowedTools", REVIEW_DENIED_TOOLS]
                    with tempfile.TemporaryDirectory(dir=path) as checkout:
                        clone(source, config["revision"], checkout)
                        if review:
                            embed_defect(checkout, config["revision"], job["defect"])
                        print(label, file=sys.stderr, flush=True)
                        output = run_command(
                            ["claude", "-p", "--output-format", "json", "--model", config["model"],
                             "--effort", config["effort"], *tools, "--strict-mcp-config",
                             "--no-session-persistence", "--permission-mode", mode,
                             *args, "--", prompt],
                            f"{label} の実行に失敗しました", cwd=checkout, env=base_env | env,
                            stdin=subprocess.DEVNULL,
                        )
                        models = model_usage(output)
                        row = {"job": job["name"], "enabled": enabled, "run": attempt, "models": models}
                        if review:
                            row["found"] = found(output, job["found"])
                            hits[enabled] += row["found"]
                    rows.append(row)
                    totals[enabled].append(sum(sum(tokens.values()) for tokens in models.values()))
            summary = {"job": job["name"], "off": median(totals[False]), "on": median(totals[True])}
            if review:
                summary["found"] = {"off": hits[False], "on": hits[True]}
            medians.append(summary)
    return {"runs": rows, "medians": medians}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config-dir", type=lambda path: Path(path).expanduser().resolve(), required=True,
                        help="an authenticated Claude configuration directory reserved for the trial")
    parser.add_argument("--job", action="append", help="job name to run (repeatable; defaults to all jobs)")
    config = json.loads(TRIALS.read_text(encoding="utf-8"))
    options = parser.parse_args()
    shared = os.environ.get("CLAUDE_CONFIG_DIR", "~/.claude")
    shared_dirs = [Path(path).expanduser().resolve() for path in
                   (shared, "~/.claude", "~/.multica-agent/claude")]
    if not options.config_dir.is_dir() or options.config_dir in shared_dirs:
        parser.error("試し専用の Claude 設定ディレクトリを指定してください")
    jobs = [job for job in config["jobs"] if not options.job or job["name"] in options.job]
    if options.job and set(options.job) != {job["name"] for job in jobs}:
        parser.error("指定した仕事が試しの設定にありません")
    try:
        result = run_trial(options, config, jobs)
    except TrialError as exc:
        parser.exit(1, f"{exc}\n")
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
