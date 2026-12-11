#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/install-fixture.sh"

new_case run
mkdir -p "$case_dir/tmp"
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
TTY_ANSWERS="$case_dir/answers" SETUP_READ=1 run_stdin tty "$version" --extension ext
[[ $rc == 0 ]]
! grep -q '^release view ' "$case_dir/gh.log"
grep -qxF 'args:--extension ext' "$case_dir/setup.log"
grep -qxF 'stdin:yes' "$case_dir/setup.log"
run_stdin notty --bogus
[[ $rc == 2 ]]
grep -qF '使い方:' "$case_dir/err"
run_stdin notty --help
[[ $rc == 0 ]]
grep -qF '使い方:' "$case_dir/out"
SETUP_EXIT=7 run_stdin tty
[[ $rc == 7 && -z $(ls -A "$case_dir/tmp") ]]
run_stdin notty
expect_stop 1 '端末（/dev/tty）を開けません'
grep -qF 'bash install.sh' "$case_dir/err"
[[ $(cat "$case_dir/gh.log") == '--version' ]]
not_run 0
run_stdin notty --verify "$version" "$assets"
[[ $rc == 0 ]]
grep -qF '展開も実行もしていません' "$case_dir/out"
[[ $(tail -n 3 "$root/install.sh") == $'{\n\tmain "$@"\n}' ]]
sed '$d' "$root/install.sh" >"$case_dir/cut-brace.sh"
{ sed '$d' "$root/install.sh" | sed '$d'; printf '\tmain'; } >"$case_dir/cut-main.sh"
{ sed '$d' "$root/install.sh" | sed '$d' | sed '$d'; printf '{'; } >"$case_dir/cut-open.sh"
[[ $(tail -c 5 "$case_dir/cut-main.sh") == $'\tmain' && $(tail -c 1 "$case_dir/cut-open.sh") == '{' ]]
for cut in cut-brace cut-main cut-open; do
	for args in "" "$version" "$version --extension /ext" "--verify $version $assets"; do
		TTY_ANSWERS="$case_dir/answers" INSTALL_SCRIPT="$case_dir/$cut.sh" run_stdin tty $args
		[[ $rc != 0 && ! -s $case_dir/out && ! -s $case_dir/gh.log ]] || { echo "FAIL: $cut 引数「${args}」: 切れた入口が何かを実行しました（rc=${rc}）" >&2; exit 1; }
		not_run 0
	done
done
head -n "$(($(grep -n '^main() {' "$root/install.sh" | cut -d: -f1) + 3))" "$root/install.sh" >"$case_dir/cut.sh"
TTY_ANSWERS="$case_dir/answers" INSTALL_SCRIPT="$case_dir/cut.sh" run_stdin tty
[[ $rc != 0 && ! -s $case_dir/gh.log ]]
not_run 0
