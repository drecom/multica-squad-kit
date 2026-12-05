# 共有ホストの準備。テストでは置き場と CLI・ps を差し替える。
host_paths() {
	agent_home=${TEMPLATE_AGENT_HOME:-$HOME/.multica-agent}
	daemon_id_file=${TEMPLATE_DAEMON_ID_FILE:-$HOME/.multica/daemon.id}
	[[ $agent_home == /* && $agent_home != *$'\n'* ]] || die 'ホストの置き場は改行のない絶対パスにしてください。'
}

# 人の gh の置き場。gh 自身が使う順（GH_CONFIG_DIR、XDG_CONFIG_HOME の下、ホームの .config）と同じにする。
host_human_gh_dir() {
	if [[ -n ${GH_CONFIG_DIR:-} ]]; then
		printf '%s\n' "$GH_CONFIG_DIR"
	elif [[ -n ${XDG_CONFIG_HOME:-} ]]; then
		printf '%s/gh\n' "$XDG_CONFIG_HOME"
	else
		printf '%s/.config/gh\n' "$HOME"
	fi
}

# 動いている役が、置き換え中のスクリプトを実行したまま読み進めても壊れないよう、同じ置き場の一時ファイルへ書いてから
# mv -f で置き換える。開いている古いファイルは中身が変わらず、次に起動するものから新しいバージョンを使う。
host_install() {
	local src=$1 dst=$2 executable=$3 dir
	[[ ! -L $dst ]] || die "シンボリックリンクは上書きしません: $dst"
	# 置き場がすでにあれば、dirname と mkdir を起こさない（macOS の CI は 1 回の起動が遅い）。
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
	local dst=$1 reason=$2 before=${3-} label=ガード feature=役のフック
	if [[ $dst == "$agent_home/bin/multica" ]]; then
		label=投稿ガード
		feature=投稿ガード
	fi
	die "${label}のファイルが原本と一致しません: ${dst}。${before}${reason}が残っていると、${feature}が動きません。そのファイルの中身を確認して、不要なら移すか消してから、セットアップを流し直してください。既存のファイルは上書きしません。"
}

# 役のフックと投稿ガードが動くために原本と同じでなければならないファイルを置く。マークのない既存のファイルや、
# 原本と内容が違うファイルが残るときは、人のファイルを上書きせず、役の登録の前に止めて対処を案内する。
host_guard_file() {
	local src=$1 dst=$2
	# マークのない既存のファイルは、「そのまま使います」の警告を出さず、ここで止める。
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

# 見本を採取したバージョンを、配布するライブラリ自身に持たせる。
host_cli_library() (
	local generated version quoted content result=0 fixture_root=${kit_root:-$root}
	mkdir -p "$root/tmp" || die 'CLI のライブラリの作業場所を作れませんでした。'
	generated=$(mktemp "$root/tmp/cli-library.XXXXXX") || die 'CLI のライブラリの一時ファイルを作れませんでした。'
	trap 'rm -f -- "$generated"' EXIT
	IFS= read -r version <"$fixture_root/tests/fixtures/cli/VERSION" || die 'CLI の見本のバージョンを読めませんでした。'
	printf -v quoted '%q' "$version"
	content=$(<"$root/common/monitor/squad-cli-lib") || die 'CLI のライブラリを読めませんでした。'
	printf '%s\n' "${content//'{{SQUAD_CLI_VERIFIED_VERSION}}'/$quoted}" >"$generated"
	host_shared_file "$generated" "$agent_home/bin/squad-cli-lib" yes || result=$?
	return "$result"
)

# 手順「ホストを準備」の値。ガードのパスを、ホームの下なら ~ で縮めて 2 つの空白で並べる。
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

# 最初の JSON の値と終了コードで、ログイン切れと確認そのものの失敗を分ける。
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
	# CLI の文字列は表示せず、固定の診断だけをエラーに続ける。
	ui_phase_fail
	ui_error "エージェント用の Claude のログインを確認できませんでした。ログインが切れているとは限りません。端末から CLAUDE_CONFIG_DIR=$agent_home/claude claude auth status を流して、ログインの状態を確認してから流し直してください。問い合わせるときは、下の診断の行だけを添えてください。"
	printf '%s\n' "${diagnosis#*$'\n'}" >&2
	exit 1
}

# マークのない人の Codex の設定に、キットが足す 2 つのキーがないときは、警告して先へ進む。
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

# 設定を TOML として読み、止めた役のフックの鍵に enabled = false があるかを返す（0 はある）。見出しの書き方（空白・字下げ・ドット付きのキー）に依存しない。設定がない、読めて鍵がない、のときだけ 1。読めない設定は編集の案内を出す側（0）に倒す。何も書かない。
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

# Codex の設定のトップレベルの allow_login_shell が真偽値の false かを読む。ログインシェルでは別の起動ファイルが効くため、確認した環境とそろえる。何も書かない。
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

# 役に渡すフックの信頼と有効を、書き換える前に確認する。何も書かない。値は、役と同じ引数で起こした app-server の hooks/list から読む。
# 読めない・フックが足りない・一意に決まらない・無効か有効と判定できない・マークのない人の設定に信頼がない、のどれでも止まる。
# 止まらないときは、設定に書く信頼の行を codex_trust に残す（host_codex_write が書く）。
host_codex_check() {
	local config=$agent_home/codex/config.toml existing='' result status detail trust disabled names lines
	codex_trust=
	# 置き先は事前確認済み。通常の実体ファイルだけを読み、人の設定ならそのまま照合する。
	if [[ -f $config && ! -L $config ]] && ! grep -qx '# multica-squad-kit-managed' "$config"; then existing=$config; fi
	if ! result=$(python3 "${kit_root:-$root}/lib/codex-hooks.py" "$agent_home/codex" "$agent_home/guard" "${codex_check_seconds:-30}" ${existing:+"$existing"}); then
		die 'Codex のフックの信頼の値を読む処理を実行できませんでした。python3 を確認して流し直してください。何も書き換えていません。'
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
	launch) die "Codex を起動できませんでした。信頼の値を読めないので、何も書いていません。PATH に codex があり実行できることを確認して、セットアップを流し直してください。" ;;
	missing) die "Codex が返したフックの一覧に、キットのフックがありません（${detail}）。信頼の値を読めないので、何も書いていません。codex --version で Codex が新しいことを確認し、$config がフックを無効にしていないか確認してから、セットアップを流し直してください。" ;;
	ambiguous) die "Codex が返したフックの一覧に、キットのフックに当たる項目が 2 つ以上あります（${detail}）。どれが効くか判定できないので、何も書いていません。codex --version で Codex が新しいことを確認し、同じコマンドのフックを設定している所がないか確認してから、セットアップを流し直してください。" ;;
	*) die "Codex の hooks/list を読めませんでした。信頼の値を読めないので、何も書いていません。時間切れ、応答の誤り、Codex が古いことのどれかが考えられます。codex --version で Codex が新しいことを確認してから、セットアップを流し直してください。Codex の出力は秘密値を含みうるので表示しません。" ;;
	esac
	# 信頼の値はフックを無効にしても変わらない。有効は、役のフックの項目の enabled で見る。
	names=$(jq -r 'map("\(.hook)（\(.key)）") | join("、")' <<<"$disabled") || die 'Codex のフックの有効を読めませんでした。'
	if [[ -n $names ]]; then
		if host_codex_hook_disabled_in "$config" "$disabled"; then
			die "Codex の役のフックが、無効か、有効と確認できません: ${names}。Stop が無効だと最後のコメントの確認が、PreToolUse が無効だとガードが動きません。まず codex --version で Codex が新しいことと、フックを無効にしている設定がないことを確認してください。設定 $config の、上の鍵の [hooks.state.\"<鍵>\"] に enabled = false があれば、消すか true にしてから、セットアップを流し直してください。何も書き換えていません。"
		fi
		die "Codex の役のフックが、無効か、有効と確認できません: ${names}。Stop が無効だと最後のコメントの確認が、PreToolUse が無効だとガードが動きません。設定 $config には、このフックを無効にする enabled = false がないので、編集するものはありません。codex --version で Codex が新しいことと、フックを無効にしている設定（Codex の管理者の設定など）がないことを確認してから、セットアップを流し直してください。何も書き換えていません。"
	fi
	if [[ -n $existing && $detail != trusted ]]; then
		die "Codex の役のフックは、信頼の記録がないと飛ばされ、PreToolUse と Stop が動きません。マークのない設定 $config に、次の行を足してからセットアップを流し直してください。何も書き換えていません。キットの設定に替えるときは、そのファイルを退避してから流し直してください。
$trust"
	fi
	# 保つ人の設定は、書いたあとには直せない。ログインシェルの値も、ガードを書く前にここで読む。
	if [[ -n $existing ]] && ! host_codex_login_shell_off "$existing"; then
		die "Codex の設定で allow_login_shell = false を確認できません: ${existing}。設定が正しい TOML で、トップレベルの値が真偽値の false か確認してから流し直してください。何も書き換えていません。既存の設定は上書きしません。"
	fi
	codex_trust=$trust
}

# 確認したあとに、Codex の設定を書く。マークのある設定と、まだない設定は、ひな形に信頼を埋めて書く。マークのない人の設定は上書きしない。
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

# 設定を Codex の厳しい検証にかける。知らないキーなどで 0 以外なら止まる。
# 古い Codex（引数を知らない）と時間切れは、確認できなかったと警告して先へ進む。
# 時間切れの停止の手順は lib/codex-check.py が持つ。拡張を使うと root が lib を持たない作業場所へ付け替わるので、原本の kit_root から呼ぶ。停止を確認できなければ、固定の診断で止まる。
host_codex_validate() {
	local config=$agent_home/codex/config.toml result status detail
	if ! result=$(python3 "${kit_root:-$root}/lib/codex-check.py" "$agent_home/codex" "${codex_check_seconds:-30}" "${codex_grace_seconds:-5}" "${codex_confirm_seconds:-5}"); then
		die 'Codex の設定の検証を実行できませんでした。python3 を確認して流し直してください。'
	fi
	status=${result%%$'\n'*}
	detail=
	[[ $result != *$'\n'* ]] || detail=${result#*$'\n'}
	case $status in
	ok) ;;
	old) ui_notice warn "$config" "この Codex は --strict-config を受け付けないため、設定を検証できませんでした" || ui_warning "この Codex は --strict-config を受け付けないため、設定を検証できませんでした: $config" ;;
	timeout) ui_notice warn "$config" "設定の検証が ${codex_check_seconds:-30} 秒で終わらず、確認できませんでした" || ui_warning "設定の検証が ${codex_check_seconds:-30} 秒で終わらず、確認できませんでした: $config" ;;
	unconfirmed) die "設定の検証が ${codex_check_seconds:-30} 秒で終わらず、検証のプロセスの停止を確認できませんでした（グループ ${detail:-不明}）。ps -A -o pid,pgid,stat,command で、グループ番号が同じプロセスのうち状態が Z で始まらないものを確認して止めてから、セットアップを流し直してください。" ;;
	launch) die "Codex を起動できませんでした。設定の誤りではありません。PATH に codex があり実行できることを確認して、セットアップを流し直してください。" ;;
	*) die "Codex の設定が厳しい検証を通りません（終了コード ${detail:-不明}）: ${config}。Codex の出力は秘密値を含みうるので表示しません。端末で CODEX_HOME=$(printf '%q' "$agent_home/codex") codex app-server --strict-config --listen stdio:// </dev/null を流して、出力の行のキーを直すか消してから、セットアップを流し直してください。" ;;
	esac
}

# JSON には管理マークを付けず、キットが持つキーと項目だけを合わせる。
# フックは、コマンドのパスがキットの置き場（guard）の中にある項目だけをキットの項目として合わせる。
# 引数が check のときは、書き換える前の確認だけを流し、何も書かない。write のときは、確認をして書く。
# 共有の settings.json のフックは、役の custom_env より先に入ると既存の役を止めるので、write は役の設定のあとに呼ぶ。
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
    # 絶対パスは // で始める。ディレクトリは中のファイルまで含める。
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
# 止まった理由を記録する 3 つのフック。SessionEnd の時間切れの既定は 1.5 秒と短く、遅いディスクで記録が切れうるので、10 秒を書く。
for event, script in (("StopFailure", "stop-failure"), ("SessionStart", "session-start"), ("SessionEnd", "session-end")):
    hook_groups[event] = {"hooks": [{"type": "command", "command": shlex.quote(guard + "/" + script), "timeout": 10}]}
# キーをやめるときはここへ移す。項目を足すキーは、キットの項目だけを消す。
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
    # 書き換える前に、合わせる入れ物の形をすべて確認する。
    for key in owned_items:
        container(config, (key,), dict)
    container(config, ("permissions",), dict)
    container(config, ("permissions", "deny"), list)
    container(config, ("hooks",), dict)
    if config.get("disableAllHooks") is True:
        raise ValueError("disableAllHooks が true で、すべてのフックが無効になっています。役の PreToolUse と Stop のガードが動かないので、このキーを false にするか消してください。")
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
    # 人のフックは残し、キットの置き場のスクリプトを指す項目だけを、キットの値の 1 つに合わせる。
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
		die "Claude の設定を合わせられません: ${settings}。$message 設定を直してから流し直してください。"
	fi
	if [[ -n $message ]]; then
		ui_notice warn "$settings" "$message" || ui_warning "$message: $settings"
	fi
}

# 更新で置くファイルの一覧。種類は guard（マークのない既存のファイルは止める）、exec（gh と pre-push。マークのない既存のファイルは実行できれば使う）、shared（マークのない既存のファイルは使う）、
# preflight（マークのない squad-preflight は止める）、
# codex-config（Codex の設定。マークのない既存の設定は使う）、claude-settings（共有の settings.json。マークを持たず、置き場へ一時ファイルを作って差し替える）。
# 置く前の確認（host_check_targets）が、使うランタイムに応じてこの一覧を読む。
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
	# バージョンの記録は見張りと別の種類にする。シンボリックリンクと印のない既存のファイルでも止めず、置き換えない結果を残す。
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

# 管理のマークのない起動ファイルと、シンボリックリンクと、通常のファイルでないものは使わずに止まる。
# 人のファイルでは、投稿ガードへの切り替えの道を決められないため（docs/multica-post-guard.md の「起動ファイルの置き方」）。
host_startup_file_error() {
	local dst=$1 detail=${2-}
	die "マークのない既存の起動ファイルがあります: ${dst}。何も書き換えていません。${detail}
中身を確認し、別の名前に移してから流し直してください。セットアップが管理の起動ファイルを置きます。
移したファイルにキットの外で足した設定があれば、その設定は役のシェルに効かなくなります。"
}

# 置き先を読む前に、親の権限とファイルの種類を調べる。新しい置き場は最も近い既存の親で調べる。
# 直接書く管理ファイルは自身にも書き込みが要る。設定・許可・起動ファイルの差し替えは親に一時ファイルを作る。
host_check_target() {
	local kind=$1 dst=$2 dir parent_error
	dir=${dst%/*}
	while [[ -n $dir && ! -e $dir && ! -L $dir ]]; do dir=${dir%/*}; done
	dir=${dir:-/}
	parent_error="置き場がないか、書けません: ${dst%/*}。置き場の書き込みと探索の権限を確認してください。何も書き換えていません。権限を直してから流し直してください。"
	[[ -d $dir && -x $dir ]] || die "$parent_error"
	# 記録がリンクならたどらず、通常のファイルなら 1 行目の管理の印だけを確認する。
	# リンクと印のない記録は中身を使わず、「置き換えない」と結果を残して先へ進む。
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
		die "シンボリックリンクは上書きしません: ${dst}。実体のファイルに置き換えてください。何も書き換えていません。そのリンクを確認し、不要なら消してから流し直してください。"
	fi
	if [[ ! -e $dst && ! -L $dst ]]; then
		[[ -w $dir ]] || die "$parent_error"
		return 0
	fi
	[[ -f $dst ]] || die "更新するファイルが通常のファイルではありません: ${dst}。通常のファイルに置き換えてください。何も書き換えていません。そのファイルを確認し、不要なら移すか消してから流し直してください。"
	[[ -r $dst ]] || die "更新するファイルが読めません: ${dst}。何も書き換えていません。権限を確認してから流し直してください。"
	case $kind in
	claude-settings | allowed-repos)
		[[ -w $dir ]] || die "$parent_error"
		return 0 ;;
	esac
	if grep -qx '# multica-squad-kit-managed' "$dst"; then
		[[ -w $dir ]] || die "$parent_error"
		if [[ $kind != shell-startup ]]; then
			[[ -w $dst ]] || die "更新するファイルが書けません: ${dst}。何も書き換えていません。権限を確認してから流し直してください。"
		fi
	else
		case $kind in
		shell-startup) host_startup_file_error "$dst" ;;
		guard) host_guard_file_error "$dst" 'マークのない既存のファイル' '何も書き換えていません。' ;;
		preflight) die "ガードのディレクトリの squad-preflight は、セットアップが置いたものではありません: ${dst}。何も書き換えていません。このファイルが残ると、役の実行の始めの確認で共通スキルとのバージョンを比べられません。中身を確認し、要らなければ別の名前に移してから、セットアップを流し直してください。既存のファイルは上書きしません。" ;;
		exec) [[ -x $dst ]] || die "既存のガードを利用できません: ${dst}。何も書き換えていません。実行権限・読み取り権限を管理者に確認してもらい、流し直してください。既存のファイルは上書きしません。" ;;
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

# 許可と起動ファイルも、読む前に同じ規則で調べる。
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

# バージョンの記録のうち、セットアップが書いたものではないもの（シンボリックリンク、1 行目に印のない普通のファイル）。
host_record_foreign() {
	[[ -L $1 ]] && return 0
	[[ -f $1 ]] || return 1
	! head -n 1 -- "$1" | grep -aFxq '# multica-squad-kit-managed'
}

# 見張りを置く前に、印のある記録を消す。途中で止まったセットアップが、古いバージョンの記録を残さないようにするため。
# セットアップが書いたものではない記録は、消さず、書かず、置き換えなかった結果を残す。
host_record_remove() {
	local record=$1
	host_version_record_kept=no
	if host_record_foreign "$record"; then
		host_version_record_kept=yes
		return 0
	fi
	[[ ! -e $record ]] || rm -f -- "$record" || die "バージョンの記録を消せません: $record"
}

# 記録の本文。置き換えなかった見張りがあれば、バージョンの代わりに incomplete と、その名前を書く。
# 共通スキルのハッシュは、common/skills の下のファイルを、スキルの名前から始まるパスで、バイト順に並べる。取り直しのあとに中身を比べるファイル（workspace_local_files）と同じ範囲にする。
host_record_content() {
	local -a kept=("$@") files=()
	local file name hash
	printf '# multica-squad-kit-managed\n'
	if [[ ${#kept[@]} -gt 0 ]]; then
		printf 'incomplete\n'
		for name in "${kept[@]}"; do printf 'kept  %s\n' "$name"; done
		return 0
	fi
	printf '%s\n' "${kit_version:-$(cat "$root/VERSION")}"
	[[ -d $root/common/skills ]] || die '共通スキルの置き場がありません。'
	while IFS= read -r -d '' file; do files+=("${file#./}"); done < <(cd "$root/common/skills" && find . -type f -print0 | LC_ALL=C sort -z)
	[[ ${#files[@]} -gt 0 ]] || die '共通スキルのファイルがありません。'
	(cd "$root/common/skills" && shasum -a 256 -- "${files[@]}")
}

# すべての見張りを置いたあとに、記録を書く。実行の権限は付けない。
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
	check_runtime_tools || die '選んだランタイムを導入してから流し直してください。'
	# 置き場を作る前に全件を確認する。書けない置き先が一つでもあれば、既存のファイルや権限を変えない。
	host_check_targets
	(umask 077; mkdir -p "$agent_home/claude" "$agent_home/codex" "$agent_home/bin" "$agent_home/git-hooks" "$agent_home/guard/gh-empty") || die 'ホストの置き場を作れませんでした。'
	# 書き換える前に、前もって判定できる確認をすべて流す（docs/agent-guards.md の「更新の順序」の 1）。どれかが合わなければ、ガード・設定・許可・起動ファイルのどれも書かずに止まる。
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
	# ここから書く。役の GH_CONFIG_DIR に渡す空の置き場は、ファイルがあると認証が成り立つので、権限を絞る。
	chmod 700 "$agent_home/guard/gh-empty" || die '空の gh の置き場の権限を設定できませんでした。'
	# どれかを置き換える前に、印のある記録を消す。止まったセットアップに、古いバージョンの記録を残さない。
	record=$agent_home/bin/kit-version
	host_record_remove "$record"
	# ガードのスクリプトと、Codex の信頼。共有の settings.json のフックか役の引数が指すまで、役の動作を変えない。
	# フックのスクリプトと、PreToolUse が読む分割の部品は、settings.json のフックがこの置き場を指す。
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
	# 作る間の一覧が動いているときは、ガードのパスを手順の値に出す（host_gate_summary）。
	ui_phase_active || printf '使用する gh のガード: %s\n使用する git push のガード: %s\n' "$agent_home/bin/gh" "$agent_home/git-hooks/pre-push" >&2
	[[ -f $agent_home/bin/gh && -x $agent_home/bin/gh && -f $agent_home/git-hooks/pre-push && -x $agent_home/git-hooks/pre-push ]] || die '既存のガードを利用できません。表示したファイルの実行権限・読み取り権限を管理者に確認してもらい、流し直してください。既存のファイルは上書きしません。'
	if uses_runtime codex; then
		host_codex_config
		ui_phase_active || printf '使用する Codex の設定: %s\n' "$agent_home/codex/config.toml" >&2
		[[ -r $agent_home/codex/config.toml ]] || die 'Codex の設定を利用できません。表示したファイルの読み取り権限を管理者に確認してもらい、流し直してください。既存の設定は上書きしません。'
		# 保つ人の設定は書く前に読んだ。ここは、ひな形から書いた設定を確認する。
		if ! host_codex_login_shell_off "$agent_home/codex/config.toml"; then
			die 'Codex の設定で allow_login_shell = false を確認できません。表示した設定が正しい TOML で、トップレベルの値が真偽値の false か管理者に確認してもらってください。既存の設定は上書きしません。'
		fi
		host_codex_unmarked_keys "$agent_home/codex/config.toml"
		host_codex_validate
	fi
	for file in "$root/common/monitor/"squad-*; do
		watcher=${file##*/}
		# 印のない既存の見張りは置き換えない。残した名前を、記録の incomplete の形に書く。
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

# プロジェクトを作るか見つけた直後、エージェント登録前に呼ぶ。
prepare_project_host() {
	[[ $# -ge 2 ]] || die 'prepare_project_host にはプロジェクト ID と、一つ以上の OWNER/REPO を渡してください。'
	local id=$1 repo file content='' previous='' removed='' escaped escaped_bin needle='{{ALLOWED_REPOS_FILE}}' bin_needle='{{AGENT_BIN_DIR}}'
	shift
	# 全件を確認してから置き場を作る。ファイルは選択順で一行に一つとする。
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
	# 既存のガードも含め、全選択を確認してから実際の許可を書き替える。
	# 確認用の起動ファイルは同じひな形から作り、専用の一時許可を指す。
	host_check_guards "$content" || die 'ガードの確認に失敗しました。従来の許可とシェル起動ファイルを保って停止します。'
	# プロジェクト登録から呼ぶ場合は、通信中の紐付け変更も最後に確認する。
	# local のマークは prepare_project が付け、ホスト単体の準備では呼ばない。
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
	# 一重引用符のあるパスも、一重引用符を閉じてエスケープしてから再開する。
	escaped=${allowed_repos_file//\'/\'\\\'\'}
	escaped_bin=${agent_home//\'/\'\\\'\'}/bin
	for file in .zshenv env.sh; do
		content=$(cat "$root/common/shell/$file") || die 'シェルのひな形を読めませんでした。'
		content=${content//"$needle"/"$escaped"}
		content=${content//"$bin_needle"/"$escaped_bin"}
		host_write "$project_shell_dir/$file" "$content"
	done
}

# 役の gh の認証の分離を確認できないときに止める。変数の名前だけを出し、値は出さない。
# 引数は、ガードの外にある本物の gh の置き場。
host_check_isolation() {
	local real_gh_dir=$1 name set_names='' human_gh empty entries status_output status
	for name in GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN; do
		[[ -z ${!name:-} ]] || set_names+=${set_names:+、}$name
	done
	[[ -z $set_names ]] || die "セットアップを流した端末に ${set_names} があります。gh はこの変数を保存した認証より先に使うので、空の置き場でも役の gh が認証されます。端末の設定（シェルの起動ファイルなど）から変数を消し、新しい端末でセットアップを流し直してください。何も変更していません。"
	human_gh=$(host_human_gh_dir) || die '人の gh の置き場を決められませんでした。'
	[[ -d $human_gh ]] || die "人の gh の置き場が見つかりません: ${human_gh}。このホストで gh auth login を済ませてから、セットアップを流し直してください。何も変更していません。"
	empty=$agent_home/guard/gh-empty
	[[ -d $empty ]] || die "空の gh の置き場がありません: ${empty}。セットアップを流し直してください。"
	[[ -r $empty && -x $empty ]] && entries=$(cd "$empty" && find . -mindepth 1 -maxdepth 1 -print) || die "空の gh の置き場を読めませんでした: ${empty}。この置き場の読み取りと探索の権限を確認してから流し直してください。何も変更していません。"
	[[ -z $entries ]] || die "空の gh の置き場にファイルがあります: ${empty}（$(printf '%s' "$entries" | tr '\n' ' ')）。中のファイルを消してから、セットアップを流し直してください。何も変更していません。"
	# 役と同じ空の置き場で、本物の gh が未認証を返すかを見る。
	status=0
	status_output=$(env -u GH_HOST -u GH_TOKEN -u GITHUB_TOKEN -u GH_ENTERPRISE_TOKEN -u GITHUB_ENTERPRISE_TOKEN GH_CONFIG_DIR="$empty" GH_PROMPT_DISABLED=1 "$real_gh_dir/gh" auth status 2>&1) || status=$?
	if [[ $status == 0 ]]; then
		die "空の gh の置き場でも、本物の gh（${real_gh_dir}/gh）が認証されています。gh auth status の表示から認証の置き場（環境変数、キーチェーン、設定ファイルなど）を探して外し、セットアップを流し直してください。何も変更していません。表示: $(printf '%s' "$status_output" | tr '\n' ' ')"
	fi
	# 未認証の終了は、終了コード 1 と「not logged」の表示で見分ける。実行できない・異常終了などは未認証と確認できないので止める。
	if [[ $status != 1 ]] || ! grep -qi 'not logged' <<<"$status_output"; then
		die "空の gh の置き場で、本物の gh が未認証かを確認できませんでした。確認した gh: ${real_gh_dir}/gh。gh auth status の終了コード: ${status}。gh の表示: $(printf '%s' "$status_output" | tr '\n' ' ')。上の gh の実行権限と導入を確認し、セットアップを流し直してください。何も変更していません。"
	fi
}

# ガードの外の PATH にある本物の gh の置き場を返す。ガードの置き場（$agent_home/bin）はまだなくてもよい。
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
	# 認証の分離は、prepare_host が書き換える前に確認する。ここだけを流すときは、ここで確認する。
	[[ ${host_isolation_checked:-no} == yes ]] || host_check_isolation "$real_gh_dir"
	probe_path="$real_gh_dir:$PATH"
	mkdir -p "$root/tmp" || die 'ガードの確認の作業場所を作れませんでした。'
	probe=$(mktemp -d "$root/tmp/guard-check.XXXXXX") || die 'ガードの確認の作業場所を作れませんでした。'
	trap 'rm -rf -- "$probe"' EXIT
	probe_multica="$probe/real-multica"
	# デーモンの CLI のパスをまねる。確認では投稿ガードも、このファイルも実行しない。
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
# 子プロセスにも同じ値が渡ることを見る（export 忘れを見つけるため）。
child=$(/bin/sh -c 'printf "%s\n%s\n%s" "$(command -v multica)" "${MULTICA_CLI_PATH-}" "${SQUAD_KIT_MULTICA_CLI-}"')
if [[ $child != "$multica_guard"$'\n'"$multica_guard"$'\n'"$8" ]]; then
 echo 'Claude の実行の順で、子プロセスの multica と MULTICA_CLI_PATH が投稿ガードに替わらないか、元の CLI が残りません。ひな形の env.sh が export で替えているか確認してください。' >&2
 exit 1
fi
# 同じ選択先でも、空の許可なら両ガードが拒否しなければならない。
# GitHub の422などの失敗や、ガード自体の実行失敗は「ガードで拒否した」と扱わない。
# 拒否の頭は新しい頭だけを受け付ける。標準出力が空で、標準エラーに行があるのに新しい頭で
# 始まる行がないときだけ、頭が違うガード（前のバージョンか、マークのないもの）として分ける。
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
  echo '表示した gh と pre-push が SQUAD_KIT_ALLOWED_REPOS を読むか、共有ホストの管理者と確認してください。固定の共有許可を増やしたりガードを迂回したりせず、manual.md の「既存のガードの確認」に従って対応してから流し直してください。' >&2
  exit 1
 fi
 echo "$guard_check_done"
 exit 0
fi
# GitHub が必ず拒否する ref と、必須の sha を欠く要求で、書き込みの
# ガードを通過して GitHub の入力検証まで届くことを確認する。何も作らない。
# 正しい ref・sha に置き換えてはならない（manual.md の根拠を参照）。
if response=$(gh api --include --method POST "repos/$repo/git/refs" --raw-field ref=invalid 2>"$temporary/gh-error"); then
 echo 'gh の確認が想定外に成功しました。ガードと gh の設定を管理者に確認してもらってください。' >&2
 exit 1
fi
code=$(awk '/^HTTP\/[0-9.]+ / {code=$2} END {gsub("\r","",code); print code}' <<<"$response")
if [[ $code != 422 && $code != 409 ]] || ! awk '/^\{/ {body=1} body {print}' <<<"$response" | jq -e 'type=="object" and (.message|type=="string" and length>0)' >/dev/null; then
 printf 'gh が選択先の入力検証まで届きませんでした: %s（HTTP %s）\n' "$repo" "${code:-応答なし}" >&2
 cat "$temporary/gh-error" >&2
 echo '表示した gh がプロジェクトの SQUAD_KIT_ALLOWED_REPOS を読むか、gh auth status と GitHub の権限・接続先を確認してください。既存のガードを直す場合は、同居するプロジェクトの管理者と調整し、manual.md の「既存のガードの確認」に従って流し直してください。' >&2
 exit 1
fi
# リモートへの git push はせず、実際の hook に新規更新行を渡す。
if ! printf 'refs/heads/template-permission-check 1111111111111111111111111111111111111111 refs/heads/template-permission-check 0000000000000000000000000000000000000000\n' | "$hook" origin "https://github.com/$repo.git"; then
 printf 'pre-push が選択先を拒否しました: %s\n' "$repo" >&2
 echo '表示した pre-push がプロジェクトの SQUAD_KIT_ALLOWED_REPOS を読むか確認してください。同居するプロジェクトの管理者と調整し、manual.md の「既存のガードの確認」に従ってから流し直してください。' >&2
 exit 1
fi
echo "$guard_check_done"
CHECK
	while IFS= read -r repo; do
		# 作る間の一覧には、確認しているリポジトリを添える（止まったときの ✖ にも付く）。
		ui_phase_progress 0 0 "$repo"
		# zsh では .zshenv と env.sh を別々の手順で確認する。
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
				# 確認のコマンドは、0 で終わるだけでは通さない。最後の行まで出したときだけ通す。
				check_output=$probe/check-output
				if ! (cd "$probe/repository" && PATH="$probe_path" ZDOTDIR="$probe/$mode" BASH_ENV="$probe/$mode/env.sh" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 "$shell" -c '
					# デーモンは元の CLI の保存先を渡さない。未設定から始め、子プロセスまで渡るかを見る。
					export PATH="$6" MULTICA_CLI_PATH="$8"
					unset SQUAD_KIT_MULTICA_CLI
					. "$BASH_ENV" && . "$4/check.sh"
				' -- "$agent_home/bin/gh" "$agent_home/git-hooks/pre-push" "$repo" "$probe" "$mode" "$probe_path" "$agent_home/bin/multica" "$probe_multica" "$guard_check_done" >"$check_output"); then
					die "選択したリポジトリの許可と分離を確認できませんでした: ${repo}（${shell}、${mode}）"
				fi
				[[ $(tail -n 1 "$check_output" 2>/dev/null) == "$guard_check_done" ]] || die "ガードの確認のコマンドが、最後の行を出さずに終わりました。確認を最後まで通っていないため、止めます: ${repo}（${shell}、${mode}）"
			done
		done
		# 作る間の一覧が動いているときは、1 件ごとに出さず、手順の値にまとめる。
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
		# 止める直前に読み直す。取得不能やタスク数不明は安全とみなさない。
		read_daemon_status
		active=$(jq -er '[.active_task_count,.running_task_count,.resource_wait_task_count] | map(select(.!=null)) | select(length>0 and all(.[]; type=="number" and .>=0 and floor==.)) | max' <<<"$daemon_status") || die '実行中のタスク数が不明なため、デーモンを止めません。'
		[[ $active == 0 ]] || die '起動し直す必要がありますが、実行中のタスクがあります。終わってから流し直してください。'
		mc daemon stop || die 'デーモンを停止できませんでした。'
	elif [[ -n $claude_runtime_id || -n $codex_runtime_id ]]; then
		die 'CLI 以外のデーモンが動いています。止めてから流し直してください。'
	fi
	# IDE 等の環境を引き継がず、ホストの共有設定で一つのデーモンを起動する。
	env -i HOME="$HOME" USER="${USER:-}" SHELL=/bin/zsh PATH="$agent_home/bin:$PATH" CODEX_HOME="$agent_home/codex" MULTICA_SERVER_URL="$server_url" multica daemon start || die 'デーモンを起動できませんでした。'
	for ((i=0; i<30; i++)); do
		read_daemon_status
		read_host_runtimes
		if host_runtimes_online && daemon_has_agent_env; then return; fi
		sleep 2
	done
	die 'ランタイムがオンラインになりません。daemon status とログを確認してください。'
}
