#!/usr/bin/env bash
# シグナルで止まった導入と、標準入力の入口で端末を使う場合を確認する。
set -euo pipefail
source "$(dirname "$0")/install-fixture.sh"

new_case run
mkdir -p "$case_dir/tmp"
# setup.sh の流れている途中で止められても、一時の置き場を消す（終了コードは 128 + シグナル）。
# INT は、バックグラウンドで流すと無視される設定で始まるので、ここでは確認しない（install.sh は INT でも同じに止まる trap を持つ）。
for entry in TERM:143 HUP:129; do
	sig=${entry%%:*}
	: >"$case_dir/gh.log"
	rm -f "$case_dir/started"
	(cd "$case_dir" && exec env -u BASH_ENV PATH="$test_dir/bin:$PATH" TMPDIR="$case_dir/tmp" GH_LOG="$case_dir/gh.log" GH_ASSETS="$assets" \
		GH_VERSION_OUT="$gh_out" TAR_LOG="$case_dir/tar.log" REAL_TAR="$real_tar" SETUP_LOG="$case_dir/setup.log" \
		SETUP_STARTED="$case_dir/started" SETUP_SLEEP=1 REAL_UNAME="$real_uname" bash "$root/install.sh" "$version") \
		>"$case_dir/out" 2>"$case_dir/err" </dev/null &
	install_pid=$!
	waited=0
	until [[ -e $case_dir/started ]]; do
		waited=$((waited + 1))
		[[ $waited -le 100 ]] || {
			kill -KILL "$install_pid" 2>/dev/null || true
			echo "setup.sh が流れ始めません" >&2
			exit 1
		}
		sleep 0.1
	done
	[[ -n $(ls -A "$case_dir/tmp") ]]
	kill "-$sig" "$install_pid"
	rc=0
	wait "$install_pid" || rc=$?
	[[ $rc == "${entry#*:}" ]] || {
		echo "シグナル $sig で終わった終了コードが違います（${rc}、期待 ${entry#*:}）" >&2
		exit 1
	}
	[[ -z $(ls -A "$case_dir/tmp") ]] || {
		echo "シグナル $sig のあとに一時の置き場が残っています" >&2
		exit 1
	}
done

# 標準入力から流す（cat install.sh | bash -s -- と同じ）: 端末から答えを読み、入口の残りを子のプロセスに読ませない。
new_case stdin
printf 'yes\n' >"$case_dir/answers"
TTY_ANSWERS="$case_dir/answers" SETUP_READ=1 run_stdin tty
[[ $rc == 0 ]]
[[ ! -s $case_dir/err ]]
grep -qxF "使うバージョン: $version" "$case_dir/out"
grep -qxF 'stdin:yes' "$case_dir/setup.log"
[[ $(grep -c '^release view ' "$case_dir/gh.log") == 1 ]]
[[ $(sed -n 's/^args://p' "$case_dir/setup.log") == '' && $(grep -c '^release download ' "$case_dir/gh.log") == 1 ]]
[[ -z $(ls -A "$case_dir/tmp") ]]
# bash -s -- のあとの引数（バージョンと拡張）が届く。
TTY_ANSWERS="$case_dir/answers" SETUP_READ=1 run_stdin tty "$version" --extension ext
[[ $rc == 0 ]]
! grep -q '^release view ' "$case_dir/gh.log"
grep -qxF 'args:--extension ext' "$case_dir/setup.log"
grep -qxF 'stdin:yes' "$case_dir/setup.log"
# 引数の誤りと --help は、標準入力から流しても同じ（端末は要らない）。
run_stdin notty --bogus
[[ $rc == 2 ]]
grep -qF '使い方:' "$case_dir/err"
run_stdin notty --help
[[ $rc == 0 ]]
grep -qF '使い方:' "$case_dir/out"
# setup.sh の終了コードで終わり、一時の置き場を消す。
SETUP_EXIT=7 run_stdin tty
[[ $rc == 7 && -z $(ls -A "$case_dir/tmp") ]]
# 端末を開けないときは、取得の前に、ファイルに取ってから流すことを出して 1 で止まる。
run_stdin notty
expect_stop 1 '端末（/dev/tty）を開けません'
grep -qF 'bash install.sh' "$case_dir/err"
[[ $(cat "$case_dir/gh.log") == '--version' ]]
not_run 0
# --verify は、セットアップを流さないので、端末がなくても検証できる。
run_stdin notty --verify "$version" "$assets"
[[ $rc == 0 ]]
grep -qF '展開も実行もしていません' "$case_dir/out"
# ファイルとして流すときは、端末を確認せず、標準入力をそのまま setup.sh へ渡す（上の「質問に答えられるよう」と同じ）。
# 最後の呼び出し（main を波括弧で囲んだ塊）は、閉じ括弧まで届かなければ構文の誤りで止まる。行の途中で切れても、引数のない main は流れない。
[[ $(tail -n 3 "$root/install.sh") == $'{\n\tmain "$@"\n}' ]]
# 切れ方ごとに入口を作る: 閉じ括弧の行が欠けた / main の引数の手前（`main` まで）で切れた / 波括弧の行で切れた。
sed '$d' "$root/install.sh" >"$case_dir/cut-brace.sh"
{ sed '$d' "$root/install.sh" | sed '$d'; printf '\tmain'; } >"$case_dir/cut-main.sh"
{ sed '$d' "$root/install.sh" | sed '$d' | sed '$d'; printf '{'; } >"$case_dir/cut-open.sh"
[[ $(tail -c 5 "$case_dir/cut-main.sh") == $'\tmain' && $(tail -c 1 "$case_dir/cut-open.sh") == '{' ]]
for cut in cut-brace cut-main cut-open; do
	# 引数なし、バージョン、拡張つき、--verify のどれでも、何も取らず、何も流さない（バージョンや --verify が失われて最新のバージョンの導入へ進まない）。
	for args in "" "$version" "$version --extension /ext" "--verify $version $assets"; do
		# shellcheck disable=SC2086 # 引数は空白で分ける
		TTY_ANSWERS="$case_dir/answers" INSTALL_SCRIPT="$case_dir/$cut.sh" run_stdin tty $args
		[[ $rc != 0 && ! -s $case_dir/out && ! -s $case_dir/gh.log ]] || { echo "FAIL: $cut 引数「${args}」: 切れた入口が何かを流しました（rc=${rc}）" >&2; exit 1; }
		not_run 0
	done
done
# 途中で切れた入口（関数の途中まで）は、構文の誤りで止まり、何も取らない。
head -n "$(($(grep -n '^main() {' "$root/install.sh" | cut -d: -f1) + 3))" "$root/install.sh" >"$case_dir/cut.sh"
TTY_ANSWERS="$case_dir/answers" INSTALL_SCRIPT="$case_dir/cut.sh" run_stdin tty
[[ $rc != 0 && ! -s $case_dir/gh.log ]]
not_run 0
