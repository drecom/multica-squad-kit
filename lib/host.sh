host_paths() {
	agent_home=${TEMPLATE_AGENT_HOME:-$HOME/.multica-agent}
	daemon_id_file=${TEMPLATE_DAEMON_ID_FILE:-$HOME/.multica/daemon.id}
	[[ $agent_home == /* && $agent_home != *$'\n'* ]] || die 'ホストの置き場は改行のない絶対パスにしてください。'
}

host_human_gh_dir() {
	if [[ -n ${GH_CONFIG_DIR:-} ]]; then
		printf '%s\n' "$GH_CONFIG_DIR"
	elif [[ -n ${XDG_CONFIG_HOME:-} ]]; then
		printf '%s/gh\n' "$XDG_CONFIG_HOME"
	else
		printf '%s/.config/gh\n' "$HOME"
	fi
}

host_install() {
	local src=$1 dst=$2 executable=$3 dir
	[[ ! -L $dst ]] || die "シンボリックリンクは上書きしません: $dst"
	if [[ $dst == */* ]]; then dir=${dst%/*}; dir=${dir:-/}; else dir=.; fi
	[[ -d $dir ]] || mkdir -p "$dir" || die "置き場を作れません: $dst"
	if ! cmp -s "$src" "$dst"; then
		python3 "${BASH_SOURCE[0]%/*}/host-install.py" "$src" "$dst" "$dir" "$executable" ||
			die "ファイルを写せません: $dst"
	elif [[ $executable == yes && ! -x $dst ]]; then
		chmod 755 "$dst" || die "実行権限を付けられません: $dst"
	fi
}

host_guard_file_error() {
	local dst=$1 reason=$2 before=${3-} label=ガード feature=ロールのフック
	if [[ $dst == "$agent_home/bin/multica" ]]; then
		label=投稿ガード
		feature=投稿ガード
	fi
	die "${label}のファイルが原本と一致しません: ${dst}。${before}${reason}が残っていると、${feature}が動きません。そのファイルの中身を確認して、不要なら移すか消してから、セットアップを再実行してください。既存のファイルは上書きしません。"
}

host_guard_file() {
	local src=$1 dst=$2
	if [[ -e $dst ]] && ! grep -qx '# multica-squad-kit-managed' "$dst"; then
		host_guard_file_error "$dst" 'マークのない既存のファイル'
	fi
	host_shared_file "$src" "$dst" yes
	if [[ -f $dst && -x $dst ]] && cmp -s "$src" "$dst"; then
		return
	fi
	host_guard_file_error "$dst" 'マークのない既存のファイル、または原本と違う内容のファイル'
}

host_shared_file() {
	local src=$1 dst=$2 executable=$3
	if [[ -e $dst ]] && ! grep -qx '# multica-squad-kit-managed' "$dst"; then
		ui_notice warn "$dst" "マークのない既存のファイルをそのまま使います" || ui_warning "マークのない既存のファイルをそのまま使います: $dst"
		return
	fi
	host_install "$src" "$dst" "$executable"
}

host_cli_library() (
	local generated version quoted content result=0 fixture_root=${kit_root:-$root}
	mkdir -p "$root/tmp" || die 'CLI のライブラリの作業場所を作れませんでした。'
	generated=$(mktemp "$root/tmp/cli-library.XXXXXX") || die 'CLI のライブラリの一時ファイルを作れませんでした。'
	trap 'rm -f -- "$generated"' EXIT
	IFS= read -r version <"$fixture_root/tests/fixtures/cli/VERSION" || die 'CLI の見本のバージョンを読めませんでした。'
	printf -v quoted '%q' "$version"
	content=$(<"$root/common/monitor/squad-cli-lib") || die 'CLI のライブラリを読めませんでした。'
	(LC_ALL=C; printf '%s\n' "${content//'{{SQUAD_CLI_VERIFIED_VERSION}}'/$quoted}") >"$generated" || die 'CLI のライブラリを書けませんでした。'
	host_shared_file "$generated" "$agent_home/bin/squad-cli-lib" yes || result=$?
	return "$result"
)

host_gate_summary() {
	local path tilde='~' summary='' paths
	[[ -n ${agent_home:-} ]] || return 0
	paths=("$agent_home/bin/gh" "$agent_home/git-hooks/pre-push")
	if uses_runtime codex; then paths[${#paths[@]}]=$agent_home/codex/config.toml; fi
	for path in "${paths[@]}"; do
		if [[ -n ${HOME:-} && $path == "$HOME"/* ]]; then path=$tilde${path#"$HOME"}; fi
		summary+=${summary:+  }$path
	done
	printf '%s' "$summary"
}

host_check_claude_auth() {
	local work state diagnosis result=0
	mkdir -p "$root/tmp" || die 'ログインの確認の作業場所を作れませんでした。'
	work=$(mktemp -d "$root/tmp/claude-auth.XXXXXX") || die 'ログインの確認の作業場所を作れませんでした。'
	CLAUDE_CONFIG_DIR="$agent_home/claude" claude auth status </dev/null >"$work/stdout" 2>"$work/stderr" || result=$?
	if ! diagnosis=$(python3 - "$work/stdout" "$work/stderr" "$result" 2>/dev/null <<'PY'
import json
import sys
from pathlib import Path

stdout = Path(sys.argv[1]).read_bytes()
stderr = Path(sys.argv[2]).read_bytes()
result = int(sys.argv[3])
text = stdout.decode("utf-8", errors="replace").lstrip(" \t\r\n")
state = "unknown"
if not text:
    first = "空"
else:
    try:
        value, _ = json.JSONDecoder().raw_decode(text)
    except ValueError:
        first = "JSON として読めない"
    else:
        if not isinstance(value, dict):
            first = "オブジェクトでない"
        elif type(value.get("loggedIn")) is not bool:
            first = "loggedIn が真偽値でない"
        else:
            state = "true" if value["loggedIn"] else "false"
            first = "loggedIn が " + state

if b"EINVAL" in stderr and b"kqueue" in stderr:
    category = "Claude の CLI の既知の不具合（kqueue）"
elif state == "true" and result != 0:
    category = "CLI がログイン済みと答えたまま失敗した"
else:
    category = "CLI の出力を読めない（詳細は省略）"

print(state)
print("  診断（claude auth status）:")
print("    分類: " + category)
print("    終了コード: " + str(result))
print("    標準出力の最初の値: " + first)
print("    標準出力: " + ("あり（内容は省略）" if stdout else "なし"))
print("    標準エラー: " + ("あり（内容は省略）" if stderr else "なし"))
PY
	); then
		rm -rf -- "$work"
		die 'Claude のログインの確認の出力を読めませんでした。'
	fi
	rm -rf -- "$work"
	state=${diagnosis%%$'\n'*}
	case $state:$result in
	true:0) return 0 ;;
	false:*)
		die "エージェント用の Claude にログインしてください: CLAUDE_CONFIG_DIR=$agent_home/claude claude"
		;;
	esac
	ui_phase_fail
	ui_error "エージェント用の Claude のログインを確認できませんでした。ログインが切れているとは限りません。端末から CLAUDE_CONFIG_DIR=$agent_home/claude claude auth status を実行して、ログインの状態を確認してから再実行してください。問い合わせるときは、下の診断の行だけを添えてください。"
	printf '%s\n' "${diagnosis#*$'\n'}" >&2
	exit 1
}

host_codex_unmarked_keys() {
	local config=$1 missing
	grep -qx '# multica-squad-kit-managed' "$config" && return 0
	missing=$(python3 - "$config" <<'PY'
import sys

try:
    import tomllib
    with open(sys.argv[1], "rb") as source:
        config = tomllib.load(source)
except (ImportError, OSError, ValueError):
    sys.exit(1)
analytics = config.get("analytics")
if config.get("check_for_update_on_startup") is not False:
    print("check_for_update_on_startup = false")
if not isinstance(analytics, dict) or analytics.get("enabled") is not False:
    print("[analytics] の enabled = false")
PY
	) || return 0
	[[ -n $missing ]] || return 0
	missing=${missing//$'\n'/、}
	ui_notice warn "$config" "マークのない設定に、更新の確認と利用状況の送信を切るキーがありません: $missing" || ui_warning "マークのない設定に、更新の確認と利用状況の送信を切るキーがありません（${missing}）: $config"
}

host_codex_hook_disabled_in() {
	[[ -f $1 ]] || return 1
	python3 - "$1" "$2" <<'PY'
import json
import sys

try:
    import tomllib
    with open(sys.argv[1], "rb") as source:
        config = tomllib.load(source)
except (ImportError, OSError, ValueError):
    sys.exit(0)
keys = [item["key"] for item in json.loads(sys.argv[2])]
hooks = config.get("hooks")
state = hooks.get("state") if isinstance(hooks, dict) else None
if not isinstance(state, dict):
    sys.exit(1)
for key in keys:
    entry = state.get(key)
    if isinstance(entry, dict) and entry.get("enabled") is False:
        sys.exit(0)
sys.exit(1)
PY
}

host_codex_login_shell_off() {
	python3 - "$1" <<'PY'
import sys

try:
    import tomllib
    with open(sys.argv[1], "rb") as source:
        config = tomllib.load(source)
except (ImportError, OSError, ValueError):
    sys.exit(1)
sys.exit(0 if config.get("allow_login_shell") is False else 1)
PY
}

host_codex_check() {
	local config=$agent_home/codex/config.toml existing='' result status detail trust disabled names lines
	codex_trust=
	if [[ -f $config && ! -L $config ]] && ! grep -qx '# multica-squad-kit-managed' "$config"; then existing=$config; fi
	if ! result=$(python3 "${kit_root:-$root}/lib/codex-hooks.py" "$agent_home/codex" "$agent_home/guard" "${codex_check_seconds:-30}" ${existing:+"$existing"}); then
		die 'Codex のフックの信頼の値を読む処理を実行できませんでした。python3 を確認して再実行してください。何も書き換えていません。'
	fi
	status=${result%%$'\n'*}
	result=${result#*$'\n'}
	detail=${result%%$'\n'*}
	result=${result#*$'\n'}
	disabled=${result%%$'\n'*}
	trust=
	[[ $result != *$'\n'* ]] || trust=${result#*$'\n'}
	case $status in
	ok) ;;
	launch) die "Codex を起動できませんでした。信頼の値を読めないので、何も書いていません。PATH に codex があり実行できることを確認して、セットアップを再実行してください。" ;;
	missing) die "Codex が返したフックの一覧に、キットのフックがありません（${detail}）。信頼の値を読めないので、何も書いていません。codex --version で Codex が新しいことを確認し、$config がフックを無効にしていないか確認してから、セットアップを再実行してください。" ;;
	ambiguous) die "Codex が返したフックの一覧に、キットのフックに当たる項目が 2 つ以上あります（${detail}）。どれが効くか判定できないので、何も書いていません。codex --version で Codex が新しいことを確認し、同じコマンドのフックを設定している所がないか確認してから、セットアップを再実行してください。" ;;
	*) die "Codex の hooks/list を読めませんでした。信頼の値を読めないので、何も書いていません。時間切れ、応答の誤り、Codex が古いことのどれかが考えられます。codex --version で Codex が新しいことを確認してから、セットアップを再実行してください。Codex の出力は秘密値を含みうるので表示しません。" ;;
	esac
	names=$(jq -r 'map("\(.hook)（\(.key)）") | join("、")' <<<"$disabled") || die 'Codex のフックの有効を読めませんでした。'
	if [[ -n $names ]]; then
		if host_codex_hook_disabled_in "$config" "$disabled"; then
			die "Codex のロールのフックが、無効か、有効と確認できません: ${names}。Stop が無効だと最後のコメントの確認が、PreToolUse が無効だとガードが動きません。まず codex --version で Codex が新しいことと、フックを無効にしている設定がないことを確認してください。設定 $config の、上の鍵の [hooks.state.\"<鍵>\"] に enabled = false があれば、消すか true にしてから、セットアップを再実行してください。何も書き換えていません。"
		fi
		die "Codex のロールのフックが、無効か、有効と確認できません: ${names}。Stop が無効だと最後のコメントの確認が、PreToolUse が無効だとガードが動きません。設定 $config には、このフックを無効にする enabled = false がないので、編集するものはありません。codex --version で Codex が新しいことと、フックを無効にしている設定（Codex の管理者の設定など）がないことを確認してから、セットアップを再実行してください。何も書き換えていません。"
	fi
	if [[ -n $existing && $detail != trusted ]]; then
		die "Codex のロールのフックは、信頼の記録がないと飛ばされ、PreToolUse と Stop が動きません。マークのない設定 $config に、次の行を足してからセットアップを再実行してください。何も書き換えていません。キットの設定に替えるときは、そのファイルを退避してから再実行してください。
$trust"
	fi
	if [[ -n $existing ]] && ! host_codex_login_shell_off "$existing"; then
		die "Codex の設定で allow_login_shell = false を確認できません: ${existing}。設定が正しい TOML で、トップレベルの値が真偽値の false か確認してから再実行してください。何も書き換えていません。既存の設定は上書きしません。"
	fi
	codex_trust=$trust
}

host_codex_config() {
	local config=$agent_home/codex/config.toml
	if [[ -e $config ]] && ! grep -qx '# multica-squad-kit-managed' "$config"; then
		host_shared_file "$root/common/codex/config.toml" "$config" no
	else
		host_codex_template "$codex_trust"
	fi
}

host_codex_template() (
	local trust=$1 generated content marker='{{HOOKS_STATE}}'
	mkdir -p "$root/tmp" || die 'Codex の設定の作業場所を作れませんでした。'
	generated=$(mktemp "$root/tmp/codex-config.XXXXXX") || die 'Codex の設定の一時ファイルを作れませんでした。'
	trap 'rm -f -- "$generated"' EXIT
	content=$(<"$root/common/codex/config.toml") || die 'Codex の設定のひな形を読めませんでした。'
	[[ $content == *"$marker"* ]] || die 'Codex の設定のひな形に、信頼の値を埋める場所がありません。'
	printf '%s\n' "${content%%"$marker"*}$trust${content#*"$marker"}" >"$generated" || die 'Codex の設定を書けませんでした。'
	host_shared_file "$generated" "$agent_home/codex/config.toml" no
)

host_codex_validate() {
	local config=$agent_home/codex/config.toml result status detail
	if ! result=$(python3 "${kit_root:-$root}/lib/codex-check.py" "$agent_home/codex" "${codex_check_seconds:-30}" "${codex_grace_seconds:-5}" "${codex_confirm_seconds:-5}"); then
		die 'Codex の設定の検証を実行できませんでした。python3 を確認して再実行してください。'
	fi
	status=${result%%$'\n'*}
	detail=
	[[ $result != *$'\n'* ]] || detail=${result#*$'\n'}
	case $status in
	ok) ;;
	old) ui_notice warn "$config" "この Codex は --strict-config を受け付けないため、設定を検証できませんでした" || ui_warning "この Codex は --strict-config を受け付けないため、設定を検証できませんでした: $config" ;;
	timeout) ui_notice warn "$config" "設定の検証が ${codex_check_seconds:-30} 秒で終わらず、確認できませんでした" || ui_warning "設定の検証が ${codex_check_seconds:-30} 秒で終わらず、確認できませんでした: $config" ;;
	unconfirmed) die "設定の検証が ${codex_check_seconds:-30} 秒で終わらず、検証のプロセスの停止を確認できませんでした（グループ ${detail:-不明}）。ps -A -o pid,pgid,stat,command で、グループ番号が同じプロセスのうち状態が Z で始まらないものを確認して止めてから、セットアップを再実行してください。" ;;
	launch) die "Codex を起動できませんでした。設定の誤りではありません。PATH に codex があり実行できることを確認して、セットアップを再実行してください。" ;;
	*) die "Codex の設定が厳しい検証を通りません（終了コード ${detail:-不明}）: ${config}。Codex の出力は秘密値を含みうるので表示しません。端末で CODEX_HOME=$(printf '%q' "$agent_home/codex") codex app-server --strict-config --listen stdio:// </dev/null を実行して、出力の行のキーを直すか消してから、セットアップを再実行してください。" ;;
	esac
}

host_claude_settings() {
	local mode=${1:-write} settings=$agent_home/claude/settings.json guard=$agent_home/guard human_gh message
	human_gh=$(host_human_gh_dir) || die '人の gh の置き場を決められませんでした。'
	if ! message=$(python3 - "$settings" "$guard" "$human_gh" "$mode" <<'PY'
import copy
import json
import os
from pathlib import Path
import shlex
import sys
import tempfile

owned_keys = {
    "syncClaudeAiSkills": False,
    "syncClaudeAiPlugins": False,
    "disableWorkflows": True,
    "autoMemoryEnabled": False,
    "cleanupPeriodDays": 30,
}
owned_items = {
    "pluginConfigs": {
        "cc-plugin-agents-md@builtin": {"options": {"instructionFiles": "claude-md"}},
    },
    "skillOverrides": dict.fromkeys((
        "batch", "loop", "schedule", "deep-research", "workflow-authoring",
        "design", "design-sync", "dataviz", "debug", "doctor", "update-config",
        "fewer-permission-prompts", "plugin-authoring", "run-skill-generator",
    ), "off"),
}
settings = Path(sys.argv[1])
guard = os.path.normpath(sys.argv[2])
human_gh = os.path.normpath(sys.argv[3])
write = sys.argv[4] == "write"
home = os.path.normpath(os.environ.get("HOME") or "/")

def deny_read(path, directory):
    return "Read(/" + path + ("/**" if directory else "") + ")"

owned_deny = (
    "Monitor", "ScheduleWakeup", "RemoteTrigger", "PushNotification",
    deny_read(human_gh, True),
    deny_read(home + "/.ssh", True),
    deny_read(home + "/.git-credentials", False),
    deny_read(home + "/.netrc", False),
)
owned_permissions = {"blockWritesOutsideWorkingDirectories": True}
hook_groups = {
    "PreToolUse": {
        "matcher": "Bash|Write|Edit|NotebookEdit",
        "hooks": [{"type": "command", "command": shlex.quote(guard + "/pre-tool-use")}],
    },
    "Stop": {"hooks": [{"type": "command", "command": shlex.quote(guard + "/stop")}]},
}
for event, script in (("StopFailure", "stop-failure"), ("SessionStart", "session-start"), ("SessionEnd", "session-end")):
    hook_groups[event] = {"hooks": [{"type": "command", "command": shlex.quote(guard + "/" + script), "timeout": 10}]}
retired_keys = ()
retired_items = {}

def same(left, right):
    return json.dumps(left, sort_keys=True) == json.dumps(right, sort_keys=True)

def container(config, path, kind):
    current = config
    for key in path[:-1]:
        if key not in current:
            return None
        current = current[key]
        if not isinstance(current, dict):
            raise ValueError(".".join(path[:-1]) + " をオブジェクトに直してください。")
    if path[-1] not in current:
        return None
    value = current[path[-1]]
    if not isinstance(value, kind):
        shape = "オブジェクト" if kind is dict else "配列"
        raise ValueError(".".join(path) + " を" + shape + "に直してください。")
    return value

def is_kit_hook(handler):
    if not isinstance(handler, dict) or not isinstance(handler.get("command"), str):
        return False
    try:
        words = shlex.split(handler["command"])
    except ValueError:
        return False
    return bool(words) and os.path.dirname(os.path.normpath(words[0])) == guard

def kit_handlers(group):
    if not isinstance(group, dict) or not isinstance(group.get("hooks"), list):
        return []
    return [handler for handler in group["hooks"] if is_kit_hook(handler)]

temporary = None
try:
    if settings.is_symlink():
        raise ValueError("シンボリックリンクを実体のファイルに置き換えてください。")
    exists = settings.exists()
    if exists and not settings.is_file():
        raise ValueError("通常のファイルに置き換えてください。")
    try:
        original = json.loads(settings.read_text(encoding="utf-8")) if exists else {}
    except (ValueError, UnicodeError):
        raise ValueError("JSON として読めません。正しい JSON に直してください。") from None
    if not isinstance(original, dict):
        raise ValueError("最上位をオブジェクトに直してください。")
    config = copy.deepcopy(original)
    for key in owned_items:
        container(config, (key,), dict)
    container(config, ("permissions",), dict)
    container(config, ("permissions", "deny"), list)
    container(config, ("hooks",), dict)
    if config.get("disableAllHooks") is True:
        raise ValueError("disableAllHooks が true で、すべてのフックが無効になっています。ロールの PreToolUse と Stop のガードが動かないので、このキーを false にするか消してください。")
    for event in hook_groups:
        container(config, ("hooks", event), list)
    for path, items in retired_items.items():
        value = container(config, path, (dict, list))
        if isinstance(value, dict):
            for item in items:
                value.pop(item, None)
        elif isinstance(value, list):
            value[:] = [item for item in value if item not in items]
    for key in retired_keys:
        config.pop(key, None)
    overwritten = []
    for key, value in owned_keys.items():
        if key in config and not same(config[key], value):
            overwritten.append(key)
        config[key] = value
    for key, items in owned_items.items():
        target = config.setdefault(key, {})
        for item, value in items.items():
            if item in target and not same(target[item], value):
                overwritten.append(key + "." + item)
            target[item] = value
    permissions = config.setdefault("permissions", {})
    for key, value in owned_permissions.items():
        if key in permissions and not same(permissions[key], value):
            overwritten.append("permissions." + key)
        permissions[key] = value
    deny = permissions.setdefault("deny", [])
    for item in owned_deny:
        if item not in deny:
            deny.append(item)
    for event, desired in hook_groups.items():
        groups = config.setdefault("hooks", {}).setdefault(event, [])
        kept = []
        found = changed = False
        for group in groups:
            handlers = kit_handlers(group)
            if not handlers:
                kept.append(group)
                continue
            others = [handler for handler in group["hooks"] if not is_kit_hook(handler)]
            if others:
                group["hooks"] = others
                kept.append(group)
                changed = True
            elif not found and same(group, desired):
                kept.append(group)
                found = True
            else:
                changed = True
        if not found:
            kept.append(copy.deepcopy(desired))
        groups[:] = kept
        if changed:
            overwritten.append("hooks." + event)
    if write and (not exists or not same(config, original)):
        fd, temporary = tempfile.mkstemp(prefix=".settings.", dir=settings.parent)
        with os.fdopen(fd, "w", encoding="utf-8") as target:
            os.fchmod(target.fileno(), 0o600)
            json.dump(config, target, ensure_ascii=False, indent=2)
            target.write("\n")
        os.replace(temporary, settings)
        temporary = None
    if write and overwritten:
        print("キットが持つ設定をキットの値で上書きしました: " + ", ".join(overwritten))
except ValueError as error:
    print(str(error))
    sys.exit(1)
except OSError:
    print("ファイルを読み書きできません。置き場と権限を確認してください。")
    sys.exit(1)
finally:
    if temporary is not None:
        os.unlink(temporary)
PY
	); then
		die "Claude の設定を合わせられません: ${settings}。$message 設定を直してから再実行してください。"
	fi
	if [[ -n $message ]]; then
		ui_notice warn "$settings" "$message" || ui_warning "$message: $settings"
	fi
}

host_list_targets() {
	local file name
	host_target_kind=() host_target_dst=()
	for name in git-credential git-ssh pre-tool-use stop stop-failure session-start session-end shell_split.py task_env.py; do
		host_target_kind+=(guard)
		host_target_dst+=("$agent_home/guard/$name")
	done
	host_target_kind+=(guard)
	host_target_dst+=("$agent_home/bin/multica")
	host_target_kind+=(exec exec shared)
	host_target_dst+=("$agent_home/bin/gh" "$agent_home/git-hooks/pre-push" "$agent_home/start-daemon")
	for file in "$root/common/monitor/"squad-*; do
		if [[ ${file##*/} == squad-preflight ]]; then
			host_target_kind+=(preflight)
		else
			host_target_kind+=(shared)
		fi
		host_target_dst+=("$agent_home/bin/${file##*/}")
	done
	host_target_kind+=(version-record)
	host_target_dst+=("$agent_home/bin/kit-version")
	if uses_runtime codex; then
		host_target_kind+=(codex-config)
		host_target_dst+=("$agent_home/codex/config.toml")
	fi
	if uses_runtime claude; then
		host_target_kind+=(claude-settings)
		host_target_dst+=("$agent_home/claude/settings.json")
	fi
}

host_startup_file_error() {
	local dst=$1 detail=${2-}
	die "マークのない既存の起動ファイルがあります: ${dst}。何も書き換えていません。${detail}
中身を確認し、別の名前に移してから再実行してください。セットアップが管理の起動ファイルを置きます。
移したファイルにキットの外で足した設定があれば、その設定はロールのシェルに効かなくなります。"
}

host_check_target() {
	local kind=$1 dst=$2 dir parent_error
	dir=${dst%/*}
	while [[ -n $dir && ! -e $dir && ! -L $dir ]]; do dir=${dir%/*}; done
	dir=${dir:-/}
	parent_error="置き場がないか、書けません: ${dst%/*}。置き場の書き込みと探索の権限を確認してください。何も書き換えていません。権限を直してから再実行してください。"
	[[ -d $dir && -x $dir ]] || die "$parent_error"
	if [[ $kind == version-record ]] && host_record_foreign "$dst"; then
		host_version_record_kept=yes
		return 0
	fi
	if [[ $kind == shell-startup ]]; then
		if [[ -e $dst && ! -f $dst ]]; then
			host_startup_file_error "$dst" '通常のファイルではありません。'
		fi
		if [[ -L $dst ]]; then
			host_startup_file_error "$dst" 'シンボリックリンクは、リンク先にマークがあっても使いません。'
		fi
	elif [[ -L $dst ]]; then
		die "シンボリックリンクは上書きしません: ${dst}。実体のファイルに置き換えてください。何も書き換えていません。そのリンクを確認し、不要なら消してから再実行してください。"
	fi
	if [[ ! -e $dst && ! -L $dst ]]; then
		[[ -w $dir ]] || die "$parent_error"
		return 0
	fi
	[[ -f $dst ]] || die "更新するファイルが通常のファイルではありません: ${dst}。通常のファイルに置き換えてください。何も書き換えていません。そのファイルを確認し、不要なら移すか消してから再実行してください。"
	[[ -r $dst ]] || die "更新するファイルが読めません: ${dst}。何も書き換えていません。権限を確認してから再実行してください。"
	case $kind in
	claude-settings | allowed-repos)
		[[ -w $dir ]] || die "$parent_error"
		return 0 ;;
	esac
	if grep -qx '# multica-squad-kit-managed' "$dst"; then
		[[ -w $dir ]] || die "$parent_error"
		if [[ $kind != shell-startup ]]; then
			[[ -w $dst ]] || die "更新するファイルが書けません: ${dst}。何も書き換えていません。権限を確認してから再実行してください。"
		fi
	else
		case $kind in
		shell-startup) host_startup_file_error "$dst" ;;
		guard) host_guard_file_error "$dst" 'マークのない既存のファイル' '何も書き換えていません。' ;;
		preflight) die "ガードのディレクトリの squad-preflight は、セットアップが置いたものではありません: ${dst}。何も書き換えていません。このファイルが残ると、ロールの実行の始めの確認で共通スキルとのバージョンを比べられません。中身を確認し、要らなければ別の名前に移してから、セットアップを再実行してください。既存のファイルは上書きしません。" ;;
		exec) [[ -x $dst ]] || die "既存のガードを利用できません: ${dst}。何も書き換えていません。実行権限・読み取り権限を管理者に確認してもらい、再実行してください。既存のファイルは上書きしません。" ;;
		esac
	fi
}

host_check_targets() {
	local i
	host_version_record_kept=no
	host_list_targets
	for i in "${!host_target_dst[@]}"; do
		host_check_target "${host_target_kind[$i]}" "${host_target_dst[$i]}"
	done
}

host_check_project_targets() {
	local id=$1
	[[ $id =~ ^[A-Za-z0-9_-]+$ ]] || die 'プロジェクト ID が不正です。'
	host_paths
	allowed_repos_file="$agent_home/allowed-repos.d/$id"
	project_shell_dir="$agent_home/template/shell/$id"
	host_check_target allowed-repos "$allowed_repos_file"
	host_check_target shell-startup "$project_shell_dir/.zshenv"
	host_check_target shell-startup "$project_shell_dir/env.sh"
}

host_record_foreign() {
	[[ -L $1 ]] && return 0
	[[ -f $1 ]] || return 1
	! head -n 1 -- "$1" | grep -aFxq '# multica-squad-kit-managed'
}

host_record_remove() {
	local record=$1
	host_version_record_kept=no
	if host_record_foreign "$record"; then
		host_version_record_kept=yes
		return 0
	fi
	[[ ! -e $record ]] || rm -f -- "$record" || die "バージョンの記録を消せません: $record"
}

host_record_hashes() {
	local skill_name=$1 file hash
	local -a files=()
	[[ -d $root/common/skills ]] || die '共通スキルの置き場がありません。'
	[[ $(sed -n 2p "$root/common/skills/squad-handoff/SKILL.md") == 'name: squad-handoff' ]] || die '共通スキルの SKILL.md の 2 行目が想定と違います。'
	while IFS= read -r -d '' file; do files+=("${file#./}"); done < <(cd "$root/common/skills" && find . -type f -print0 | LC_ALL=C sort -z)
	[[ ${#files[@]} -gt 0 ]] || die '共通スキルのファイルがありません。'
	local -a others=() others_hashes=()
	local skill_hash other_count=0 line rest
	for file in "${files[@]}"; do
		[[ $file == squad-handoff/SKILL.md ]] || others+=("$file")
	done
	skill_hash=$({ sed -n 1p "$root/common/skills/squad-handoff/SKILL.md"; printf 'name: %s\n' "$skill_name"; sed -n '3,$p' "$root/common/skills/squad-handoff/SKILL.md"; } | shasum -a 256 | awk '{print $1}')
	[[ $skill_hash =~ ^[0-9a-f]{64}$ ]] || die 'スキルのハッシュを計算できません。'
	if [[ ${#others[@]} -gt 0 ]]; then
		while IFS= read -r line; do
			rest=${line:0:64}
			[[ $rest =~ ^[0-9a-f]{64}$ && ${line:64:2} == '  ' ]] || die 'スキルのハッシュを計算できません。'
			others_hashes+=("$rest")
		done < <(cd "$root/common/skills" && shasum -a 256 -- "${others[@]}")
		[[ ${#others_hashes[@]} -eq ${#others[@]} ]] || die 'スキルのハッシュを計算できません。'
	fi
	for file in "${files[@]}"; do
		if [[ $file == squad-handoff/SKILL.md ]]; then
			hash=$skill_hash
		else
			hash=${others_hashes[$other_count]}
			other_count=$((other_count + 1))
		fi
		case $file in
		squad-handoff/*) printf '%s  %s/%s\n' "$hash" "$skill_name" "${file#squad-handoff/}" ;;
		*) printf '%s  %s\n' "$hash" "$file" ;;
		esac
	done
}

host_record_content() {
	local -a kept=("$@")
	local name version
	printf '# multica-squad-kit-managed\n'
	if [[ ${#kept[@]} -gt 0 ]]; then
		printf 'incomplete\n'
		for name in "${kept[@]}"; do printf 'kept  %s\n' "$name"; done
		return 0
	fi
	version=${kit_version:-$(cat "$root/VERSION")}
	name=$(workspace_version_skill_name "$version") || die "バージョンの形が不正です: $version"
	printf '%s\nskill  %s\n' "$version" "$name"
	host_record_hashes "$name"
}

host_record_write() {
	local record=$1 content
	shift
	if [[ $host_version_record_kept == yes ]]; then
		ui_notice warn "$record" "セットアップが書いたものではないので置き換えていません" || ui_warning "バージョンの記録はセットアップが書いたものではないので置き換えていません: $record"
		return 0
	fi
	content=$(host_record_content "$@") || exit 1
	host_write "$record" "$content"
	chmod 644 "$record" || die "バージョンの記録の権限を設定できません: $record"
}

prepare_host() {
	local file real_gh_dir record kept_watchers=() watcher
	host_kept_watchers=''
	host_paths
	check_runtime_tools || die '選んだランタイムを導入してから再実行してください。'
	host_check_targets
	(umask 077; mkdir -p "$agent_home/claude" "$agent_home/codex" "$agent_home/bin" "$agent_home/git-hooks" "$agent_home/guard/gh-empty") || die 'ホストの置き場を作れませんでした。'
	real_gh_dir=$(host_real_gh_dir) || exit 1
	host_check_isolation "$real_gh_dir"
	host_isolation_checked=yes
	if uses_runtime claude; then
		host_claude_settings check
		host_check_claude_auth
	fi
	if uses_runtime codex; then
		host_codex_check
		CODEX_HOME="$agent_home/codex" codex login status >/dev/null 2>&1 || die "エージェント用の Codex にログインしてください: CODEX_HOME=$agent_home/codex codex login"
	fi
	chmod 700 "$agent_home/guard/gh-empty" || die '空の gh の置き場の権限を設定できませんでした。'
	record=$agent_home/bin/kit-version
	host_record_remove "$record"
	host_guard_file "$root/common/guard/git-credential" "$agent_home/guard/git-credential"
	host_guard_file "$root/common/guard/git-ssh" "$agent_home/guard/git-ssh"
	host_guard_file "$root/common/guard/pre-tool-use" "$agent_home/guard/pre-tool-use"
	host_guard_file "$root/common/guard/stop" "$agent_home/guard/stop"
	host_guard_file "$root/common/guard/stop-failure" "$agent_home/guard/stop-failure"
	host_guard_file "$root/common/guard/session-start" "$agent_home/guard/session-start"
	host_guard_file "$root/common/guard/session-end" "$agent_home/guard/session-end"
	host_guard_file "$root/common/guard/shell_split.py" "$agent_home/guard/shell_split.py"
	host_guard_file "$root/common/guard/multica" "$agent_home/bin/multica"
	host_guard_file "$root/common/guard/task_env.py" "$agent_home/guard/task_env.py"
	host_shared_file "$root/common/guard/gh" "$agent_home/bin/gh" yes
	host_shared_file "$root/common/guard/pre-push" "$agent_home/git-hooks/pre-push" yes
	host_shared_file "$root/common/host/start-daemon" "$agent_home/start-daemon" yes
	ui_phase_active || printf '使用する gh のガード: %s\n使用する git push のガード: %s\n' "$agent_home/bin/gh" "$agent_home/git-hooks/pre-push" >&2
	[[ -f $agent_home/bin/gh && -x $agent_home/bin/gh && -f $agent_home/git-hooks/pre-push && -x $agent_home/git-hooks/pre-push ]] || die '既存のガードを利用できません。表示したファイルの実行権限・読み取り権限を管理者に確認してもらい、再実行してください。既存のファイルは上書きしません。'
	if uses_runtime codex; then
		host_codex_config
		ui_phase_active || printf '使用する Codex の設定: %s\n' "$agent_home/codex/config.toml" >&2
		[[ -r $agent_home/codex/config.toml ]] || die 'Codex の設定を利用できません。表示したファイルの読み取り権限を管理者に確認してもらい、再実行してください。既存の設定は上書きしません。'
		if ! host_codex_login_shell_off "$agent_home/codex/config.toml"; then
			die 'Codex の設定で allow_login_shell = false を確認できません。表示した設定が正しい TOML で、トップレベルの値が真偽値の false か管理者に確認してもらってください。既存の設定は上書きしません。'
		fi
		host_codex_unmarked_keys "$agent_home/codex/config.toml"
		host_codex_validate
	fi
	for file in "$root/common/monitor/"squad-*; do
		watcher=${file##*/}
		if [[ -e $agent_home/bin/$watcher ]] && ! grep -qx '# multica-squad-kit-managed' "$agent_home/bin/$watcher"; then
			kept_watchers+=("$watcher")
			host_kept_watchers+="${host_kept_watchers:+ }$watcher"
		fi
		if [[ $watcher == squad-cli-lib ]]; then
			host_cli_library
		else
			host_shared_file "$file" "$agent_home/bin/$watcher" yes
		fi
	done
	host_record_write "$record" ${kept_watchers[@]+"${kept_watchers[@]}"}
	prepare_daemon
}

prepare_project_host() {
	[[ $# -ge 2 ]] || die 'prepare_project_host にはプロジェクト ID と、一つ以上の OWNER/REPO を渡してください。'
	local id=$1 repo file content='' previous='' removed='' escaped escaped_bin needle='{{ALLOWED_REPOS_FILE}}' bin_needle='{{AGENT_BIN_DIR}}'
	shift
	for repo in "$@"; do
		repo=$(printf '%s' "$repo" | LC_ALL=C tr '[:upper:]' '[:lower:]')
		[[ $repo =~ ^[a-z0-9][a-z0-9_.-]*/[a-z0-9_.-]+$ && ${repo#*/} != . && ${repo#*/} != .. ]] || die 'リポジトリは OWNER/REPO の形で渡してください。'
		if [[ $'\n'$content$'\n' != *$'\n'"$repo"$'\n'* ]]; then content+=${content:+$'\n'}$repo; fi
	done
	host_check_project_targets "$id"
	if [[ -f $allowed_repos_file ]]; then
		previous=$(cat "$allowed_repos_file") || die '前の許すリポジトリを読めませんでした。'
		while IFS= read -r repo; do
			[[ -n $repo ]] || continue
			repo=$(printf '%s' "$repo" | LC_ALL=C tr '[:upper:]' '[:lower:]')
			if [[ $'\n'$content$'\n' != *$'\n'"$repo"$'\n'* ]]; then removed+=${removed:+$'\n'}$repo; fi
		done <<<"$previous"
	fi
	host_check_guards "$content" || die 'ガードの確認に失敗しました。従来の許可とシェル起動ファイルを保って停止します。'
	if [[ ${project_host_recheck:-no} == yes ]]; then
		project_repositories_recheck
	fi
	(umask 077; mkdir -p "$agent_home/allowed-repos.d" "$project_shell_dir") || die 'プロジェクト用のホストの置き場を作れませんでした。'
	host_write "$allowed_repos_file" "$content"
	if [[ -n $removed ]]; then
		while IFS= read -r repo; do
			ui_notice drop "$repo" "許すリポジトリから外しました" || printf '許すリポジトリから外しました: %s\n' "$repo" >&2
		done <<<"$removed"
	fi
	escaped=${allowed_repos_file//\'/\'\\\'\'}
	escaped_bin=${agent_home//\'/\'\\\'\'}/bin
	for file in .zshenv env.sh; do
		content=$(cat "$root/common/shell/$file") || die 'シェルのひな形を読めませんでした。'
		content=${content//"$needle"/"$escaped"}
		content=${content//"$bin_needle"/"$escaped_bin"}
		host_write "$project_shell_dir/$file" "$content"
	done
}

host_check_isolation() {
	local real_gh_dir=$1 name set_names='' human_gh empty entries status_output status
	for name in GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN; do
		[[ -z ${!name:-} ]] || set_names+=${set_names:+、}$name
	done
	[[ -z $set_names ]] || die "セットアップを実行した端末に ${set_names} があります。gh はこの変数を保存した認証より先に使うので、空の置き場でもロールの gh が認証されます。端末の設定（シェルの起動ファイルなど）から変数を消し、新しい端末でセットアップを再実行してください。何も変更していません。"
	human_gh=$(host_human_gh_dir) || die '人の gh の置き場を決められませんでした。'
	[[ -d $human_gh ]] || die "人の gh の置き場が見つかりません: ${human_gh}。このホストで gh auth login を済ませてから、セットアップを再実行してください。何も変更していません。"
	empty=$agent_home/guard/gh-empty
	[[ -d $empty ]] || die "空の gh の置き場がありません: ${empty}。セットアップを再実行してください。"
	[[ -r $empty && -x $empty ]] && entries=$(cd "$empty" && find . -mindepth 1 -maxdepth 1 -print) || die "空の gh の置き場を読めませんでした: ${empty}。この置き場の読み取りと探索の権限を確認してから再実行してください。何も変更していません。"
	[[ -z $entries ]] || die "空の gh の置き場にファイルがあります: ${empty}（$(printf '%s' "$entries" | tr '\n' ' ')）。中のファイルを消してから、セットアップを再実行してください。何も変更していません。"
	status=0
	status_output=$(env -u GH_HOST -u GH_TOKEN -u GITHUB_TOKEN -u GH_ENTERPRISE_TOKEN -u GITHUB_ENTERPRISE_TOKEN GH_CONFIG_DIR="$empty" GH_PROMPT_DISABLED=1 "$real_gh_dir/gh" auth status 2>&1) || status=$?
	if [[ $status == 0 ]]; then
		die "空の gh の置き場でも、本物の gh（${real_gh_dir}/gh）が認証されています。gh auth status の表示から認証の置き場（環境変数、キーチェーン、設定ファイルなど）を探して外し、セットアップを再実行してください。何も変更していません。表示: $(printf '%s' "$status_output" | tr '\n' ' ')"
	fi
	if [[ $status != 1 ]] || ! grep -qi 'not logged' <<<"$status_output"; then
		die "空の gh の置き場で、本物の gh が未認証かを確認できませんでした。確認した gh: ${real_gh_dir}/gh。gh auth status の終了コード: ${status}。gh の表示: $(printf '%s' "$status_output" | tr '\n' ' ')。上の gh の実行権限と導入を確認し、セットアップを再実行してください。何も変更していません。"
	fi
}

host_real_gh_dir() {
	local guard_dir dir candidate path_dirs
	guard_dir=$(cd "$agent_home/bin" 2>/dev/null && pwd) || guard_dir=$agent_home/bin
	IFS=: read -r -a path_dirs <<<"$PATH"
	for dir in "${path_dirs[@]}"; do
		[[ -n $dir && -x $dir/gh ]] || continue
		candidate=$(cd "$dir" 2>/dev/null && pwd) || continue
		[[ $candidate != "$guard_dir" ]] || continue
		printf '%s\n' "$candidate"
		return 0
	done
	die '本物の gh がガードの外の PATH に見つかりません。gh の導入と PATH を確認してください。'
}

host_check_guards() (
	umask 077
	local content=$1 probe file escaped escaped_bin needle='{{ALLOWED_REPOS_FILE}}' bin_needle='{{AGENT_BIN_DIR}}' repo shell mode allowed shell_content
	local real_gh_dir='' probe_path probe_multica check_output guard_check_done='guard-check: 最後まで通りました'
	[[ -x $agent_home/bin/gh && -x $agent_home/git-hooks/pre-push ]] || die '使うガードに実行権限がありません。表示した gh と pre-push の置き場と権限を管理者に確認してもらってください。'
	real_gh_dir=$(host_real_gh_dir) || exit 1
	[[ ${host_isolation_checked:-no} == yes ]] || host_check_isolation "$real_gh_dir"
	probe_path="$real_gh_dir:$PATH"
	mkdir -p "$root/tmp" || die 'ガードの確認の作業場所を作れませんでした。'
	probe=$(mktemp -d "$root/tmp/guard-check.XXXXXX") || die 'ガードの確認の作業場所を作れませんでした。'
	trap 'rm -rf -- "$probe"' EXIT
	probe_multica="$probe/real-multica"
	ln -s /bin/sh "$probe_multica" || die '確認用の CLI のパスを作れませんでした。'
	printf '%s\n' "$content" >"$probe/allowed" || die '確認用の許可ファイルを書けませんでした。'
	: >"$probe/empty-allowed" || die '確認用の空の許可ファイルを書けませんでした。'
	escaped_bin=${agent_home//\'/\'\\\'\'}/bin
	for mode in allow deny; do
		mkdir "$probe/$mode" || die '確認用の起動ファイルの置き場を作れませんでした。'
		allowed="$probe/allowed"
		[[ $mode != deny ]] || allowed="$probe/empty-allowed"
		escaped=${allowed//\'/\'\\\'\'}
		for file in .zshenv env.sh; do
			shell_content=$(cat "$root/common/shell/$file") || die '起動ファイルのひな形を読めませんでした。'
			shell_content=${shell_content//"$needle"/"$escaped"}
			shell_content=${shell_content//"$bin_needle"/"$escaped_bin"}
			printf '%s\n' "$shell_content" >"$probe/$mode/$file" || die '確認用の起動ファイルを書けませんでした。'
		done
	done
	mkdir "$probe/repository" "$probe/empty-template" || die 'push の確認の作業場所を作れませんでした。'
	GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 git -C "$probe/repository" init -q --template="$probe/empty-template" || die 'push のガードを確認する作業場所を作れませんでした。'
	cat >"$probe/check.sh" <<'CHECK' || die 'ガードの確認のコマンドを書けませんでした。'
set -euo pipefail
guard=$1; hook=$2; repo=$3; temporary=$4; mode=$5; multica_guard=$7; guard_check_done=$9
if [[ $(command -v gh) != "$guard" ]]; then
 echo 'Claude の実行の順で gh がガードを選びません。ひな形の env.sh の PATH を確認してください。' >&2
 exit 1
fi
if [[ $(command -v multica) != "$multica_guard" ]]; then
 echo 'Claude の実行の順で multica がガードを選びません。ひな形の env.sh の PATH を確認してください。' >&2
 exit 1
fi
if [[ ${MULTICA_CLI_PATH-} != "$multica_guard" || ${SQUAD_KIT_MULTICA_CLI-} != "$8" ]]; then
 echo 'Claude の実行の順で MULTICA_CLI_PATH が投稿ガードに替わらないか、元の CLI が残りません。ひな形の env.sh を確認してください。' >&2
 exit 1
fi
child=$(/bin/sh -c 'printf "%s\n%s\n%s" "$(command -v multica)" "${MULTICA_CLI_PATH-}" "${SQUAD_KIT_MULTICA_CLI-}"')
if [[ $child != "$multica_guard"$'\n'"$multica_guard"$'\n'"$8" ]]; then
 echo 'Claude の実行の順で、子プロセスの multica と MULTICA_CLI_PATH が投稿ガードに替わらないか、元の CLI が残りません。ひな形の env.sh が export で替えているか確認してください。' >&2
 exit 1
fi
if [[ $mode == deny ]]; then
 blocked=yes
 if response=$(gh api --include --method POST "repos/$repo/git/refs" --raw-field ref=invalid 2>"$temporary/gh-deny-error"); then
  blocked=no
  printf 'gh が空の許可で選択先を拒否したと確認できません: %s\n' "$repo" >&2
  cat "$temporary/gh-deny-error" >&2
 elif [[ -n $response ]] || ! grep -q '^gh のガード:' "$temporary/gh-deny-error"; then
  blocked=no
  if [[ -z $response && -s "$temporary/gh-deny-error" ]]; then
   printf 'gh の拒否の文が「gh のガード:」で始まりません。前のバージョンのガードか、マークのないガードです: %s\n' "$repo" >&2
  else
   printf 'gh が空の許可で選択先を拒否したと確認できません: %s\n' "$repo" >&2
  fi
  cat "$temporary/gh-deny-error" >&2
 fi
 if printf 'refs/heads/template-permission-check 1111111111111111111111111111111111111111 refs/heads/template-permission-check 0000000000000000000000000000000000000000\n' | "$hook" origin "https://github.com/$repo.git" >"$temporary/push-deny-output" 2>"$temporary/push-deny-error"; then
  blocked=no
  printf 'pre-push が空の許可でも選択先を通しました: %s\n' "$repo" >&2
 elif ! grep -q '^git push のガード:' "$temporary/push-deny-error"; then
  blocked=no
  if [[ ! -s "$temporary/push-deny-output" && -s "$temporary/push-deny-error" ]]; then
   printf 'pre-push の拒否の文が「git push のガード:」で始まりません。前のバージョンのガードか、マークのないガードです: %s\n' "$repo" >&2
  else
   printf 'pre-push のガードによる拒否を確認できません: %s\n' "$repo" >&2
  fi
  cat "$temporary/push-deny-error" >&2
 fi
 if [[ $blocked == no ]]; then
  echo '表示した gh と pre-push が SQUAD_KIT_ALLOWED_REPOS を読むか、共有ホストの管理者と確認してください。固定の共有許可を増やしたりガードを迂回したりせず、manual.md の「既存のガードの確認」に従って対応してから再実行してください。' >&2
  exit 1
 fi
 echo "$guard_check_done"
 exit 0
fi
if response=$(gh api --include --method POST "repos/$repo/git/refs" --raw-field ref=invalid 2>"$temporary/gh-error"); then
 echo 'gh の確認が想定外に成功しました。ガードと gh の設定を管理者に確認してもらってください。' >&2
 exit 1
fi
code=$(awk '/^HTTP\/[0-9.]+ / {code=$2} END {gsub("\r","",code); print code}' <<<"$response")
if [[ $code != 422 && $code != 409 ]] || ! awk '/^\{/ {body=1} body {print}' <<<"$response" | jq -e 'type=="object" and (.message|type=="string" and length>0)' >/dev/null; then
 printf 'gh が選択先の入力検証まで届きませんでした: %s（HTTP %s）\n' "$repo" "${code:-応答なし}" >&2
 cat "$temporary/gh-error" >&2
 echo '表示した gh がプロジェクトの SQUAD_KIT_ALLOWED_REPOS を読むか、gh auth status と GitHub の権限・接続先を確認してください。既存のガードを直す場合は、同居するプロジェクトの管理者と調整し、manual.md の「既存のガードの確認」に従って再実行してください。' >&2
 exit 1
fi
if ! printf 'refs/heads/template-permission-check 1111111111111111111111111111111111111111 refs/heads/template-permission-check 0000000000000000000000000000000000000000\n' | "$hook" origin "https://github.com/$repo.git"; then
 printf 'pre-push が選択先を拒否しました: %s\n' "$repo" >&2
 echo '表示した pre-push がプロジェクトの SQUAD_KIT_ALLOWED_REPOS を読むか確認してください。同居するプロジェクトの管理者と調整し、manual.md の「既存のガードの確認」に従ってから再実行してください。' >&2
 exit 1
fi
echo "$guard_check_done"
CHECK
	while IFS= read -r repo; do
		ui_phase_progress 0 0 "$repo"
		for shell in /bin/zsh /bin/bash; do
			for mode in allow deny; do
				if (cd "$probe/repository" && env -u SQUAD_KIT_MULTICA_CLI PATH="$probe_path" MULTICA_CLI_PATH="$probe_multica" ZDOTDIR="$probe/$mode" BASH_ENV="$probe/$mode/env.sh" "$shell" -c '
					[[ $(command -v gh) == "$1" ]] || exit 1
					[[ $(command -v multica) == "$2" ]] || exit 2
					[[ ${MULTICA_CLI_PATH-} == "$2" && ${SQUAD_KIT_MULTICA_CLI-} == "$3" ]] || exit 3
					child=$(/bin/sh -c '"'"'printf "%s\n%s\n%s" "$(command -v multica)" "${MULTICA_CLI_PATH-}" "${SQUAD_KIT_MULTICA_CLI-}"'"'"')
					[[ $child == "$2"$'"'"'\n'"'"'"$2"$'"'"'\n'"'"'"$3" ]] || exit 3
				' -- "$agent_home/bin/gh" "$agent_home/bin/multica" "$probe_multica"); then
					:
				else
					case $? in
					2) die "通常の multica がガードを選びません。シェル起動ファイルの PATH を確認してください: ${repo}（${shell}、${mode}）" ;;
					3) die "MULTICA_CLI_PATH が投稿ガードに替わらないか、元の CLI が残りません。シェル起動ファイルを確認してください: ${repo}（${shell}、${mode}）" ;;
					*) die "通常の gh がガードを選びません。シェル起動ファイルの PATH を確認してください: ${repo}（${shell}、${mode}）" ;;
					esac
				fi
				check_output=$probe/check-output
				if ! (cd "$probe/repository" && PATH="$probe_path" ZDOTDIR="$probe/$mode" BASH_ENV="$probe/$mode/env.sh" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 "$shell" -c '
					export PATH="$6" MULTICA_CLI_PATH="$8"
					unset SQUAD_KIT_MULTICA_CLI
					. "$BASH_ENV" && . "$4/check.sh"
				' -- "$agent_home/bin/gh" "$agent_home/git-hooks/pre-push" "$repo" "$probe" "$mode" "$probe_path" "$agent_home/bin/multica" "$probe_multica" "$guard_check_done" >"$check_output"); then
					die "選択したリポジトリの許可と分離を確認できませんでした: ${repo}（${shell}、${mode}）"
				fi
				[[ $(tail -n 1 "$check_output" 2>/dev/null) == "$guard_check_done" ]] || die "ガードの確認のコマンドが、最後の行を出さずに終わりました。確認を最後まで通っていないため、止めます: ${repo}（${shell}、${mode}）"
			done
		done
		ui_phase_active || printf '許可の確認: %s（gh と pre-push、bash と zsh）: 成功\n' "$repo" >&2 || die 'ガードの確認の結果を表示できませんでした。'
	done <<<"$1"
)

host_write() {
	local dst=$1 content=$2 temporary
	[[ ! -L $dst ]] || die "シンボリックリンクは上書きしません: $dst"
	if [[ -f $dst ]] && [[ $(cat "$dst") == "$content" ]]; then return; fi
	temporary=$(mktemp "${dst%/*}/.host.XXXXXX") || die "一時ファイルを作れません: $dst"
	if ! printf '%s\n' "$content" >"$temporary" || ! mv -f "$temporary" "$dst"; then
		rm -f -- "$temporary"
		die "ファイルを書けません: $dst"
	fi
}

read_daemon_status() {
	if daemon_status=$(mc daemon status --output json); then :; else
		jq -e '.status=="stopped" or .status=="not_running"' >/dev/null <<<"$daemon_status" || die 'デーモンの状態を取得できませんでした。'
	fi
	jq -e 'type=="object" and (.status=="running" or .status=="stopped" or .status=="not_running") and (.pid==null or (.pid|type=="number" and .>0 and floor==.))' >/dev/null <<<"$daemon_status" || die 'デーモンの状態の応答が不正です。'
	daemon_pid=$(jq -r '.pid // empty' <<<"$daemon_status")
	if [[ $(jq -r '.server_url // empty' <<<"$daemon_status") != '' ]]; then
		[[ $(jq -r '.server_url | rtrimstr("/")' <<<"$daemon_status") == "$server_url" ]] || die '別のサーバーのデーモンが動いています。設定を確認してください。'
	fi
	daemon_id=$(jq -r '.daemon_id // empty' <<<"$daemon_status")
	if [[ -z $daemon_id && -f $daemon_id_file ]]; then
		daemon_id=$(cat "$daemon_id_file") || die 'デーモン ID を読めませんでした。'
	fi
}

read_host_runtimes() {
	local observed_runtimes
	observed_runtimes=$(mc runtime list --output json) || die 'ランタイムを取得できませんでした。'
	jq -e 'type=="array" and all(.[]; (.id|type=="string") and (.owner_id|type=="string") and (.provider|type=="string") and (.status|type=="string"))' >/dev/null <<<"$observed_runtimes" || die 'ランタイムの応答が不正です。'
	claude_runtime_id=''; codex_runtime_id=''
	[[ -n $daemon_id ]] || return 0
	claude_runtime_id=$(jq -r --arg owner "$host_owner_id" --arg daemon "$daemon_id" '[.[] | select(.owner_id==$owner and .daemon_id==$daemon and .provider=="claude" and .status=="online")][0].id // empty' <<<"$observed_runtimes")
	codex_runtime_id=$(jq -r --arg owner "$host_owner_id" --arg daemon "$daemon_id" '[.[] | select(.owner_id==$owner and .daemon_id==$daemon and .provider=="codex" and .status=="online")][0].id // empty' <<<"$observed_runtimes")
}

host_runtimes_online() {
	if uses_runtime claude && [[ -z $claude_runtime_id ]]; then return 1; fi
	if uses_runtime codex && [[ -z $codex_runtime_id ]]; then return 1; fi
	return 0
}

daemon_has_agent_env() {
	local observed
	[[ -n $daemon_pid ]] || return 1
	observed=$(ps eww -o command= -p "$daemon_pid") || return 1
	[[ " $observed " == *" CODEX_HOME=$agent_home/codex "* && " $observed " == *" PATH=$agent_home/bin:"* ]]
}

prepare_daemon() {
	local profile active i
	profile=$(mc user profile get --output json) || die '実行する人の情報を取得できませんでした。'
	host_owner_id=$(jq -er '.id | select(type=="string" and length>0)' <<<"$profile") || die '実行する人の ID が不正です。'
	read_daemon_status
	read_host_runtimes
	if [[ -n $daemon_pid ]]; then
		if host_runtimes_online && daemon_has_agent_env; then return; fi
		read_daemon_status
		active=$(jq -er '[.active_task_count,.running_task_count,.resource_wait_task_count] | map(select(.!=null)) | select(length>0 and all(.[]; type=="number" and .>=0 and floor==.)) | max' <<<"$daemon_status") || die '実行中のタスク数が不明なため、デーモンを止めません。'
		[[ $active == 0 ]] || die '起動し直す必要がありますが、実行中のタスクがあります。終わってから再実行してください。'
		mc daemon stop || die 'デーモンを停止できませんでした。'
	elif [[ -n $claude_runtime_id || -n $codex_runtime_id ]]; then
		die 'CLI 以外のデーモンが動いています。止めてから再実行してください。'
	fi
	env -i HOME="$HOME" USER="${USER:-}" SHELL=/bin/zsh PATH="$agent_home/bin:$PATH" CODEX_HOME="$agent_home/codex" MULTICA_SERVER_URL="$server_url" multica daemon start || die 'デーモンを起動できませんでした。'
	for ((i=0; i<30; i++)); do
		read_daemon_status
		read_host_runtimes
		if host_runtimes_online && daemon_has_agent_env; then return; fi
		sleep 2
	done
	die 'ランタイムがオンラインになりません。daemon status とログを確認してください。'
}

host_schedule_manager() {
	if command -v launchctl >/dev/null 2>&1 && launchctl print "gui/$(id -u)" >/dev/null 2>&1; then
		printf 'launchd\n'
	elif command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1; then
		printf 'systemd\n'
	else
		return 1
	fi
}

host_schedule_unavailable() {
	host_schedule_manager >/dev/null || printf 'このホストでは launchd も systemd --user も使えないため、このホストでは監視できません。\n'
}

host_schedule_files() {
	[[ $1 =~ ^[A-Za-z0-9-]+$ ]] || return 1
	schedule_label=com.multica-squad-kit.improve-watch.$1
	schedule_unit=multica-squad-improve-watch-$1
	schedule_plist=$HOME/Library/LaunchAgents/$schedule_label.plist
	schedule_service=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$schedule_unit.service
	schedule_timer=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/$schedule_unit.timer
}

host_schedule_installed() {
	local schedule_label schedule_unit schedule_plist schedule_service schedule_timer
	host_schedule_files "$1" || return 1
	[[ -e $schedule_plist || -e $schedule_service || -e $schedule_timer ]]
}

host_schedule_loaded() {
	local schedule_label schedule_unit schedule_plist schedule_service schedule_timer manager
	host_schedule_files "$1" || return 1
	manager=$(host_schedule_manager) || return 1
	if [[ $manager == launchd ]]; then
		[[ -f $schedule_plist ]] && launchctl print "gui/$(id -u)/$schedule_label" >/dev/null 2>&1
	else
		[[ -f $schedule_timer ]] && systemctl --user is-enabled "$schedule_unit.timer" >/dev/null 2>&1 &&
			systemctl --user is-active "$schedule_unit.timer" >/dev/null 2>&1
	fi
}

host_schedule_path() (
	set -f
	IFS=:
	result=''
	for entry in $PATH; do
		entry=${entry%/}
		[[ $entry == /* && $entry != "$agent_home/bin" && ":$result:" != *":$entry:"* ]] || continue
		result=${result:+$result:}$entry
	done
	printf '%s\n' "$result"
)

host_schedule_watcher() {
	local status email members
	status=$(mc auth status 2>&1) || return 1
	email=$(sed -n 's/^User:.*(\([^()]*\))[[:space:]]*$/\1/p' <<<"$status")
	[[ -n $email && $email != *$'\n'* ]] || return 1
	members=$(mc workspace member list --output json) || return 1
	jq -er --arg email "$email" '[.[] | select((.email // "" | ascii_downcase) == ($email | ascii_downcase)) | .user_id] |
		unique | select(length == 1) | .[0] | select(type == "string" and length > 0)' <<<"$members"
}

host_schedule_render() {
	python3 -I - "$@" <<'PY'
import plistlib
import sys

kind, target, label, workdir, log, count = sys.argv[1:7]
count = int(count)
environment = dict(item.split("=", 1) for item in sys.argv[7:7 + count])
command = sys.argv[7 + count:]
if any("\n" in value for value in [workdir, log, *environment.values(), *command]):
    sys.exit(1)


def quoted(value):
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("%", "%%") + '"'


if kind == "plist":
    content = plistlib.dumps({
        "Label": label,
        "ProgramArguments": command,
        "StartInterval": 600,
        "RunAtLoad": True,
        "WorkingDirectory": workdir,
        "EnvironmentVariables": environment,
        "StandardOutPath": log,
        "StandardErrorPath": log,
    })
else:
    if kind == "service":
        lines = [
            "# multica-squad-kit-managed",
            "[Unit]",
            "Description=multica-squad-kit improve watch",
            "[Service]",
            "Type=oneshot",
            "WorkingDirectory=" + workdir.replace("%", "%%"),
            "StandardOutput=append:" + log.replace("%", "%%"),
            "StandardError=append:" + log.replace("%", "%%"),
            *("Environment=" + quoted(name + "=" + value) for name, value in environment.items()),
            "ExecStart=" + " ".join(quoted(value).replace("$", "$$") for value in command),
        ]
    else:
        lines = [
            "# multica-squad-kit-managed",
            "[Unit]",
            "Description=multica-squad-kit improve watch timer",
            "[Timer]",
            "OnActiveSec=0",
            "OnUnitActiveSec=10min",
            "[Install]",
            "WantedBy=timers.target",
        ]
    content = ("\n".join(lines) + "\n").encode()
with open(target, "wb") as output:
    output.write(content)
PY
}

host_schedule_register() {
	local manager=$1 state=$2 watcher=$3 sweep=$4
	local schedule_label schedule_unit schedule_plist schedule_service schedule_timer
	local python repository name directory log target try
	local -a command environment
	host_schedule_files "$project_id" || return 1
	python=$(command -v python3) || return 1
	directory=$agent_home/improve
	log=$directory/$project_id.log
	mkdir -p "$directory" || return 1
	command=("$python" "$agent_home/bin/squad-improve" watch --project "$project_id" --squad "$squad_id" --state "$state" --watcher "$watcher" --store "$improve_store_id" --sweep-agent "$sweep" --usage-read "$agent_home/bin/squad-usage-read")
	while IFS= read -r repository; do
		command+=(--repo "$repository")
	done < <(jq -r '.[].repository' <<<"$selected_repositories")
	environment=("PATH=$(host_schedule_path)" "MULTICA_SERVER_URL=$server_url" "MULTICA_WORKSPACE_ID=$workspace_id" "GH_CONFIG_DIR=$(host_human_gh_dir)" "CLAUDE_CONFIG_DIR=$agent_home/claude" "CODEX_HOME=$agent_home/codex")
	for name in LANG LC_ALL LC_CTYPE SQUAD_KIT_STATE_DIR; do
		[[ -z ${!name:-} ]] || environment+=("$name=${!name}")
	done
	if [[ $manager == launchd ]]; then
		host_schedule_render plist "$project_work/schedule.plist" "$schedule_label" "$directory" "$log" "${#environment[@]}" "${environment[@]}" "${command[@]}" || return 1
		cmp -s "$project_work/schedule.plist" "$schedule_plist" || schedule_changed=yes
		host_install "$project_work/schedule.plist" "$schedule_plist" no
		target=gui/$(id -u)/$schedule_label
		if [[ $schedule_changed == no ]] && launchctl print "$target" >/dev/null 2>&1; then return 0; fi
		schedule_changed=yes
		launchctl bootout "$target" >/dev/null 2>&1 || :
		for ((try=0; try<3; try++)); do
			if launchctl bootstrap "gui/$(id -u)" "$schedule_plist" >/dev/null 2>&1; then return 0; fi
			sleep 1
		done
		return 1
	fi
	for name in service timer; do
		host_schedule_render "$name" "$project_work/schedule.$name" "$schedule_label" "$directory" "$log" "${#environment[@]}" "${environment[@]}" "${command[@]}" || return 1
	done
	cmp -s "$project_work/schedule.service" "$schedule_service" || schedule_changed=yes
	cmp -s "$project_work/schedule.timer" "$schedule_timer" || schedule_changed=yes
	host_install "$project_work/schedule.service" "$schedule_service" no
	host_install "$project_work/schedule.timer" "$schedule_timer" no
	host_schedule_loaded "$project_id" || schedule_changed=yes
	systemctl --user daemon-reload >/dev/null 2>&1 || return 1
	systemctl --user enable "$schedule_unit.timer" >/dev/null 2>&1 || return 1
	if [[ $schedule_changed == yes ]]; then
		systemctl --user restart "$schedule_unit.timer" >/dev/null 2>&1
	else
		systemctl --user start "$schedule_unit.timer" >/dev/null 2>&1
	fi
}

host_schedule_remove() {
	local schedule_label schedule_unit schedule_plist schedule_service schedule_timer target try
	host_schedule_files "$1" || return 1
	if [[ -e $schedule_plist ]]; then
		if command -v launchctl >/dev/null 2>&1; then
			target=gui/$(id -u)/$schedule_label
			launchctl bootout "$target" >/dev/null 2>&1 || :
			for ((try=0; try<3; try++)); do
				launchctl print "$target" >/dev/null 2>&1 || break
				sleep 1
			done
			if launchctl print "$target" >/dev/null 2>&1; then return 1; fi
		fi
		rm -f "$schedule_plist" || return 1
	fi
	if [[ -e $schedule_timer || -e $schedule_service ]]; then
		if [[ -e $schedule_timer ]] && command -v systemctl >/dev/null 2>&1; then
			systemctl --user disable --now "$schedule_unit.timer" >/dev/null 2>&1 || return 1
		fi
		rm -f "$schedule_timer" "$schedule_service" || return 1
		if command -v systemctl >/dev/null 2>&1; then systemctl --user daemon-reload >/dev/null 2>&1 || :; fi
	fi
}

host_schedule_report() {
	ui_notice "$1" '改善のループの監視' "$2" || printf '改善のループの監視: %s\n' "$2" >&2
}

sync_improve_schedule() {
	local manager watcher sweep role existed=no schedule_changed=no
	if [[ ${improve_loop:-off} != local ]]; then
		host_schedule_installed "$project_id" || return 0
		if host_schedule_remove "$project_id"; then
			host_schedule_report drop '定期実行を外しました（記録と状態は残します）'
		else
			host_schedule_report warn '定期実行を外せませんでした。このホストで launchd か systemd --user が使える状態にして、セットアップを再実行してください'
		fi
		return 0
	fi
	if ! manager=$(host_schedule_manager); then
		host_schedule_report warn 'launchd も systemd --user も使えないため、定期実行に登録していません'
		return 0
	fi
	if ! watcher=$(host_schedule_watcher); then
		host_schedule_report warn '監視のアカウントを 1 人に決められないため、定期実行に登録していません。multica auth status のアカウントが workspace のメンバーか確認して、再実行してください'
		return 0
	fi
	role=codex-planner
	[[ " $enabled " != *' claude-planner '* ]] || role=claude-planner
	sweep=$(jq -er --arg role "$role" '.[$role].id' <<<"$records") || die '掃除の担当の ID がありません。'
	! host_schedule_installed "$project_id" || existed=yes
	if ! host_schedule_register "$manager" "${improve_state_dir:-$agent_home/improve/$project_id}" "$watcher" "$sweep"; then
		host_schedule_report warn '定期実行に登録できませんでした。監視は動きません。このホストの定期実行の状態を確認して、セットアップを再実行してください'
	elif [[ $existed == no ]]; then
		host_schedule_report add '定期実行に登録しました（10 分ごと）'
	elif [[ $schedule_changed == yes ]]; then
		host_schedule_report change '定期実行を登録し直しました（10 分ごと）'
	else
		host_schedule_report keep '定期実行は登録済みです'
	fi
}
