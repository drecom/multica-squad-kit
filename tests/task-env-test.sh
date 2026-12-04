#!/usr/bin/env bash
# squad-task-id と task_env.py の、実行の ID の読み方を確認する。設計は docs/task-env-file.md。実際のタスクには触れない。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$PWD/tmp/task-env-test.XXXXXX")
trap 'chmod -R u+rwx "$test_dir" 2>/dev/null || true; rm -rf -- "$test_dir"' EXIT

# エージェント用の置き場（bin と guard が隣り合う）と同じ並びに写す。
agent_home=$test_dir/agent
mkdir -p "$agent_home/bin" "$agent_home/guard" "$test_dir/files"
cp common/monitor/squad-task-id "$agent_home/bin/squad-task-id"
cp common/guard/task_env.py "$agent_home/guard/task_env.py"
chmod +x "$agent_home/bin/squad-task-id"

token='fake-token-9f3a7c1e5b2d4086'
files=$test_dir/files

# 実行する側の環境を引き継がず、渡した変数だけで流す。FIFO で待ち続けても 20 秒で止める（終了コード 124）。
# 使い方: run_tid <script> [NAME=値 ...] [引数 ...]。出力は $test_dir/out と $test_dir/err、終了コードは status に入る。
run_tid() {
	local script=$1
	shift
	status=0
	python3 -I - "$script" "$test_dir/out" "$test_dir/err" "$@" <<'PY' || status=$?
import os
import subprocess
import sys

script, out, err = sys.argv[1:4]
env = {"PATH": os.environ["PATH"], "HOME": os.environ.get("HOME", "/")}
args = []
for item in sys.argv[4:]:
    # 名前=値 は環境変数、それ以外はスクリプトの引数。
    if "=" in item:
        name, _, value = item.partition("=")
        env[name] = value
    else:
        args.append(item)
with open(out, "wb") as o, open(err, "wb") as e:
    try:
        sys.exit(subprocess.run(["/bin/sh", script] + args, env=env, stdout=o, stderr=e, stdin=subprocess.DEVNULL, timeout=20).returncode)
    except subprocess.TimeoutExpired:
        sys.exit(124)
PY
	# どの状態でも、ガードの置き場にバイトコードのキャッシュを残さない（残ると task_env.py を更新しても古い方が読まれる恐れがある）。
	if [[ -e $agent_home/guard/__pycache__ ]]; then
		echo "ガードの置き場に __pycache__ が残った: $*" >&2
		ls -A "$agent_home/guard/__pycache__" >&2
		exit 1
	fi
	# どの場合でも、ファイルの MULTICA_TOKEN は出力に出ない。
	if grep -qF -- "$token" "$test_dir/out" "$test_dir/err"; then
		echo "トークンが出力に出た: $*" >&2
		exit 1
	fi
}

run() { run_tid "$agent_home/bin/squad-task-id" "$@"; }

fail() {
	echo "失敗: $1" >&2
	echo "終了コード: $status" >&2
	echo '--- 標準出力' >&2
	cat "$test_dir/out" >&2
	echo '--- 標準エラー' >&2
	cat "$test_dir/err" >&2
	exit 1
}

# 役の実行: ID を出して 0。標準エラーには何も出さない。
expect_task() {
	local label=$1 expected=$2
	shift 2
	run "$@"
	[[ $status == 0 && $(cat "$test_dir/out") == "$expected" && ! -s $test_dir/err ]] || fail "$label"
}

# 役の実行でない: 標準出力は空、標準エラーに状態と理由の 1 行を出して 1。
expect_refuse() {
	local label=$1 expected=$2
	shift 2
	run "$@"
	[[ $status == 1 && ! -s $test_dir/out && $(wc -l <"$test_dir/err" | tr -d ' ') == 1 ]] || fail "$label"
	grep -qF -- "$expected" "$test_dir/err" || fail "$label（表示が違う: $expected）"
}

write_env_file() { # 役の実行のファイルを書く。第 1 引数はパス、第 2 引数は active、第 3 引数は ID
	printf '{"active": %s, "env": {"MULTICA_TASK_ID": "%s", "MULTICA_TOKEN": "%s", "MULTICA_SERVER_URL": "https://example.invalid"}}\n' "$2" "$3" "$token" >"$1"
	chmod 600 "$1"
}

# 1. 環境変数だけ・ファイルだけ・両方（ファイルを使う）。
expect_task '環境変数だけ' env-id-1 MULTICA_TASK_ID=env-id-1
expect_task '環境変数の前後の空白' env-id-1 'MULTICA_TASK_ID=  env-id-1 '
write_env_file "$files/active.json" true file-id-1
expect_task 'ファイルだけ' file-id-1 "MULTICA_TASK_ENV_FILE=$files/active.json"
expect_task '両方ではファイル' file-id-1 "MULTICA_TASK_ENV_FILE=$files/active.json" MULTICA_TASK_ID=env-id-1
expect_task '前後の空白のパス' file-id-1 "MULTICA_TASK_ENV_FILE= $files/active.json "

# 2. 人の実行・実行の外。
expect_refuse '人の実行' '人の実行'
expect_refuse '人の実行（空の変数）' '人の実行' MULTICA_TASK_ID= MULTICA_TASK_ENV_FILE=
write_env_file "$files/inactive.json" false file-id-2
expect_refuse '実行の外' '実行の外' "MULTICA_TASK_ENV_FILE=$files/inactive.json"
expect_refuse '実行の外では環境変数を読まない' '実行の外' "MULTICA_TASK_ENV_FILE=$files/inactive.json" MULTICA_TASK_ID=env-id-1
printf '{"active":false}\n' >"$files/cleared.json"
chmod 600 "$files/cleared.json"
expect_refuse 'デーモンがクリアしたファイル' '実行の外' "MULTICA_TASK_ENV_FILE=$files/cleared.json"

# 3. 空白だけの MULTICA_TASK_ENV_FILE は、ないものとして扱う。
expect_task '空白だけのファイル指定と環境変数' env-id-1 'MULTICA_TASK_ENV_FILE=   ' MULTICA_TASK_ID=env-id-1
expect_refuse '空白だけのファイル指定だけ' '人の実行' 'MULTICA_TASK_ENV_FILE=   '

# 4. 確認できない状態。ファイルを指すとき、環境変数は読まない。
expect_refuse 'ファイルがない' 'ファイルがない' "MULTICA_TASK_ENV_FILE=$files/none.json" MULTICA_TASK_ID=env-id-1
expect_refuse 'ディレクトリ' '通常のファイルでない' "MULTICA_TASK_ENV_FILE=$files" MULTICA_TASK_ID=env-id-1
head -c 65537 /dev/zero | tr '\0' ' ' >"$files/big.json"
chmod 600 "$files/big.json"
expect_refuse '64 KiB を超える' '読めない' "MULTICA_TASK_ENV_FILE=$files/big.json"
{ printf '{"active": true, "env": {"MULTICA_TASK_ID": "big-1", "MULTICA_TOKEN": "%s"}, "pad": "' "$token"; head -c 65536 /dev/zero | tr '\0' 'x'; printf '"}\n'; } >"$files/big-valid.json"
chmod 600 "$files/big-valid.json"
expect_refuse '64 KiB を超える（中身は正しい）' '読めない' "MULTICA_TASK_ENV_FILE=$files/big-valid.json"
printf '{"active": true, "env": {"MULTICA_TASK_ID": "id-1", "MULTICA_TOKEN": "%s"\n' "$token" >"$files/broken.json"
chmod 600 "$files/broken.json"
expect_refuse 'JSON でない' 'JSON でない' "MULTICA_TASK_ENV_FILE=$files/broken.json"
printf '\xff\xfe' >"$files/binary.json"
chmod 600 "$files/binary.json"
expect_refuse 'UTF-8 でない' 'JSON でない' "MULTICA_TASK_ENV_FILE=$files/binary.json"
printf '[true]\n' >"$files/array.json"
chmod 600 "$files/array.json"
expect_refuse '配列' '形が違う' "MULTICA_TASK_ENV_FILE=$files/array.json"
printf '{"active": "true", "env": {"MULTICA_TASK_ID": "id-1", "MULTICA_TOKEN": "%s"}}\n' "$token" >"$files/active-string.json"
chmod 600 "$files/active-string.json"
expect_refuse 'active が真偽値でない' '形が違う' "MULTICA_TASK_ENV_FILE=$files/active-string.json"
printf '{"env": {"MULTICA_TASK_ID": "id-1"}}\n' >"$files/no-active.json"
chmod 600 "$files/no-active.json"
expect_refuse 'active がない' '形が違う' "MULTICA_TASK_ENV_FILE=$files/no-active.json"
printf '{"active": true}\n' >"$files/no-env.json"
chmod 600 "$files/no-env.json"
expect_refuse 'env がない' '形が違う' "MULTICA_TASK_ENV_FILE=$files/no-env.json"
invalid_path="$files/invalid.json"
(umask 077 && touch "$invalid_path")
for constant in NaN Infinity -Infinity; do
	printf '{"active":true,"env":{"MULTICA_TASK_ID":"id-1","MULTICA_TOKEN":"%s"},"unused":%s}\n' "$token" "$constant" >"$invalid_path"
	expect_refuse "使わない欄に $constant" 'JSON でない' "MULTICA_TASK_ENV_FILE=$invalid_path" MULTICA_TASK_ID=env-id-1
done
for value in null false 42 '[]' '{}'; do
	printf '{"active":true,"env":{"MULTICA_TASK_ID":"id-1","MULTICA_TOKEN":"%s","MULTICA_TASK_SLOT":%s}}\n' "$token" "$value" >"$invalid_path"
	expect_refuse "env に文字列以外の値 $value" '形が違う' "MULTICA_TASK_ENV_FILE=$invalid_path" MULTICA_TASK_ID=env-id-1
done
for fields in '"active":true,"active":true' '"ACTIVE":false,"active":true'; do
	printf '{%s,"env":{"MULTICA_TASK_ID":"id-1","MULTICA_TOKEN":"%s"}}\n' "$fields" "$token" >"$invalid_path"
	expect_refuse 'active の名前が重なる' '形が違う' "MULTICA_TASK_ENV_FILE=$invalid_path" MULTICA_TASK_ID=env-id-1
done
for key in MULTICA_TASK_ID multica_task_id; do
	printf '{"active":true,"env":{"MULTICA_TASK_ID":"id-1","%s":"id-2","MULTICA_TOKEN":"%s"}}\n' "$key" "$token" >"$invalid_path"
	expect_refuse 'env の中で名前が重なる' '形が違う' "MULTICA_TASK_ENV_FILE=$invalid_path" MULTICA_TASK_ID=env-id-1
done
printf '{"active":false,"Env":{"MULTICA_TOKEN":"%s"}}\n' "$token" >"$invalid_path"
expect_refuse 'env が大文字・小文字違い' '形が違う' "MULTICA_TASK_ENV_FILE=$invalid_path" MULTICA_TASK_ID=env-id-1
printf '{"active":false,"env":[]}\n' >"$invalid_path"
expect_refuse 'active が偽でも env があればオブジェクト' '形が違う' "MULTICA_TASK_ENV_FILE=$invalid_path"
for bad_id in '' '..' '.' 'a/b' 'a b' ' file-id-1 ' "$(printf 'x%.0s' $(seq 1 129))"; do
	write_env_file "$files/bad-id.json" true "$bad_id"
	expect_refuse "ファイルの ID の形が違う（${bad_id:0:12}）" 'ID の形でない' "MULTICA_TASK_ENV_FILE=$files/bad-id.json"
done
expect_task 'ファイルの ID は 128 字まで' "$(printf 'x%.0s' $(seq 1 128))" "MULTICA_TASK_ENV_FILE=$(write_env_file "$files/long-id.json" true "$(printf 'x%.0s' $(seq 1 128))"; echo "$files/long-id.json")"
expect_refuse '環境変数の ID の形が違う' 'ID の形でない' 'MULTICA_TASK_ID=a/b'
expect_refuse '環境変数の ID が ..' 'ID の形でない' 'MULTICA_TASK_ID=..'

# 5. 4 つの異常なファイル。
mkfifo "$files/fifo.json"
expect_refuse 'FIFO（書き手がいなくても待たない）' '通常のファイルでない' "MULTICA_TASK_ENV_FILE=$files/fifo.json"
ln -s "$files/active.json" "$files/link.json"
expect_refuse '正しい中身へのシンボリックリンク' '通常のファイルでない' "MULTICA_TASK_ENV_FILE=$files/link.json" MULTICA_TASK_ID=env-id-1
if [[ $(id -u) != 0 ]]; then
	# 持ち主が自分でない読める通常のファイル。中身が正しくても使わない。
	for foreign in /etc/hosts /etc/passwd; do
		[[ -f $foreign && -r $foreign && ! -O $foreign ]] || continue
		expect_refuse "利用者の持ち物でないファイル（${foreign}）" '持ち主か権限が違う' "MULTICA_TASK_ENV_FILE=$foreign"
		break
	done
fi
for mode in 620 602; do
	write_env_file "$files/mode-$mode.json" true file-id-1
	chmod "$mode" "$files/mode-$mode.json"
	expect_refuse "権限 $mode" '持ち主か権限が違う' "MULTICA_TASK_ENV_FILE=$files/mode-$mode.json"
done
# 権限が 400 や 644 でも、自分の持ち物で、ほかの人が書けなければ読む。
chmod 400 "$files/active.json"
expect_task '権限 400' file-id-1 "MULTICA_TASK_ENV_FILE=$files/active.json"
chmod 644 "$files/active.json"
expect_task '権限 644' file-id-1 "MULTICA_TASK_ENV_FILE=$files/active.json"

# 6. 引数があれば使い方を出して 2。部品がなければ確認できない状態として 1。
run extra MULTICA_TASK_ID=env-id-1
[[ $status == 2 && ! -s $test_dir/out ]] && grep -qF '使い方: squad-task-id' "$test_dir/err" || fail '引数'
mkdir -p "$test_dir/lonely/bin"
cp common/monitor/squad-task-id "$test_dir/lonely/bin/squad-task-id"
run_tid "$test_dir/lonely/bin/squad-task-id" MULTICA_TASK_ID=env-id-1
[[ $status == 1 && ! -s $test_dir/out && $(wc -l <"$test_dir/err" | tr -d ' ') == 1 ]] || fail '部品がない'
grep -qF '部品を読み込めない' "$test_dir/err" || fail '部品がない（表示が違う）'

# 7. PYTHONPATH にある同名の部品を読まない。
mkdir -p "$test_dir/evil"
printf 'raise SystemExit(0)\n' >"$test_dir/evil/task_env.py"
expect_task 'PYTHONPATH を読まない' env-id-1 MULTICA_TASK_ID=env-id-1 "PYTHONPATH=$test_dir/evil"

# 8. 部品を直接読むときも、同じ状態と理由を返す（フックが読む形）。
python3 -I - "$agent_home/guard/task_env.py" "$files/active.json" "$files/inactive.json" <<'PY'
import importlib.util
import sys

spec = importlib.util.spec_from_file_location("task_env", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
active, inactive = sys.argv[2:4]
assert module.resolve({}) == (module.HUMAN, None, None)
assert module.resolve({"MULTICA_TASK_ID": "abc"}) == (module.TASK, "abc", None)
assert module.resolve({"MULTICA_TASK_ENV_FILE": active, "MULTICA_TASK_ID": "abc"}) == (module.TASK, "file-id-1", None)
assert module.resolve({"MULTICA_TASK_ENV_FILE": inactive}) == (module.OUTSIDE, None, None)
state, task_id, reason = module.resolve({"MULTICA_TASK_ENV_FILE": active + ".none"})
assert (state, task_id, reason) == (module.UNCONFIRMED, None, module.REASON_MISSING)
assert module.is_task_id("a.b_c-1") and not module.is_task_id("..") and not module.is_task_id("a" * 129) and not module.is_task_id(None)
PY

echo "task-env-test: ok"
