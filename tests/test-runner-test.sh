#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/test-runner.XXXXXX")
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
: >"$test_dir/out"
: >"$test_dir/err"

kit="$test_dir/kit"
fixtures="$test_dir/fixtures with spaces"
mkdir -p "$kit/tests" "$fixtures"
cp "$root/tests/run.sh" "$root/tests/run-one.sh" "$root/tests/run-hook.sh" "$root/tests/pre-release-list.sh" \
	"$root/tests/stop-session.py" "$kit/tests/"
: >"$kit/tests/pre-release-tests"
for name in project project-followup squad-dispatch-pick squad-dependabot-merge; do
	printf ':\n' >"$kit/tests/$name-test.sh"
done
printf '# 小さな原本の重み\ntests/project-test.sh 10\n\ntests/squad-dependabot-merge-test.sh 40\n' >"$kit/tests/test-weights"
export TEST_RUNNER_KIT="$kit" TEST_RUNNER_STATE="$test_dir/state"
unset SQUAD_KIT_TEST_SHARD
cat >"$fixtures/a.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
name=$(basename "$0" .sh)
[[ $PWD == "$TEST_RUNNER_KIT" ]] || exit 1
[[ -z $(ls -A "$HOME") && -z $(ls -A "$TMPDIR") ]] || exit 1
[[ ! ${BASH_ENV+x} && ! ${SQUAD_KIT_TEST_ERROR_FILE+x} ]] || exit 1
bash -c '[[ ! ${BASH_ENV+x} && ! ${SQUAD_KIT_TEST_ERROR_FILE+x} ]]'
printf '%s\n%s\n' "$HOME" "$TMPDIR" >"$TEST_RUNNER_STATE/$name.env"
touch "$HOME/marker"
mktemp "$TMPDIR/probe.XXXXXX" >/dev/null
touch "$TEST_RUNNER_STATE/$name.started"
if [[ $name == a ]]; then
	[[ ! -e $TEST_RUNNER_STATE/b.started ]] || exit 1
else
	[[ -e $TEST_RUNNER_STATE/a.finished ]] || exit 1
fi
touch "$TEST_RUNNER_STATE/$name.finished"
echo "PASS fixture: $name"
FIXTURE
cp "$fixtures/a.sh" "$fixtures/b.sh"
run_suite() {
	local expected=$1 jobs=$2 result=0
	shift 2
	SQUAD_KIT_TEST_JOBS="$jobs" bash "$kit/tests/run.sh" "$@" >"$test_dir/out" 2>"$test_dir/err" || result=$?
	[[ $result == "$expected" ]] || exit 1
	if [[ $expected != 0 ]] && grep -q '^PASS suite:' "$test_dir/out"; then exit 1; fi
	[[ -z $(find "$kit/tmp" -name 'test-run.*' -type d -print 2>/dev/null) ]] || exit 1
}
mkdir -p "$TEST_RUNNER_STATE"
run_suite 0 1 "$fixtures/b.sh" "$fixtures/a.sh"
grep -qxF 'PASS suite: すべてのテスト（2 本、並列 1）' "$test_dir/out"
grep -qxF 'PASS fixture: a' "$test_dir/out"
grep -qxF 'PASS fixture: b' "$test_dir/out"
[[ $(sed -n '1p' "$TEST_RUNNER_STATE/a.env") != "$(sed -n '1p' "$TEST_RUNNER_STATE/b.env")" ]] || exit 1
[[ $(sed -n '2p' "$TEST_RUNNER_STATE/a.env") != "$(sed -n '2p' "$TEST_RUNNER_STATE/b.env")" ]] || exit 1
[[ $(awk '/^==== PASS/ {print; getline; print}' "$test_dir/out" | grep '^PASS fixture:') == $'PASS fixture: a\nPASS fixture: b' ]] || exit 1
echo 'PASS runner: 外のファイルを 1 本ずつ実行し、環境とログを分け、後片付けする'

cat >"$fixtures/multica-env.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
names=(${!MULTICA_@})
printf 'MULTICA_ の変数: %s\n' "${names[*]-}"
[[ ${#names[@]} == 0 ]] || exit 1
echo 'PASS fixture: multica env'
FIXTURE
MULTICA_TASK_ENV_FILE="$test_dir/host-task-env.json" MULTICA_AGENT_ID=host-agent MULTICA_TASK_ID=host-run \
	MULTICA_TOKEN=host-token MULTICA_SERVER_URL=http://host.invalid MULTICA_WORKSPACE_ID=host-workspace \
	run_suite 0 1 "$fixtures/multica-env.sh"
grep -qxF 'PASS fixture: multica env' "$test_dir/out"
echo 'PASS runner: 呼ぶ側の MULTICA_ で始まる環境変数をテストに渡さない'

mkdir -p "$test_dir/shim" "$test_dir/real python" "$test_dir/real-home"
touch "$test_dir/real-home/.tool-versions"
TEST_RUNNER_SYSTEM_PYTHON=$(command -v python3)
export TEST_RUNNER_SYSTEM_PYTHON
cat >"$test_dir/real python/python3" <<'STUB'
#!/usr/bin/env bash
if [[ ${1:-} == -c && ${2:-} == 'import sys; print(sys.executable)' ]]; then printf '%s\n' "$0"
elif [[ ${1:-} == -c || ${1:-} == -I ]]; then exec "$TEST_RUNNER_SYSTEM_PYTHON" "$@"
else printf 'REAL %s\n' "$*"; fi
STUB
cat >"$test_dir/shim/python3" <<'STUB'
#!/usr/bin/env bash
[[ -e $HOME/.tool-versions ]] || { echo 'No version is set for python3' >&2; exit 126; }
exec "$TEST_RUNNER_REAL_PYTHON" "$@"
STUB
chmod +x "$test_dir/real python/python3" "$test_dir/shim/python3"
cat >"$fixtures/python.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
[[ $(python3 'with space') == 'REAL with space' ]] || exit 1
echo 'PASS fixture: python'
FIXTURE
HOME="$test_dir/real-home" PATH="$test_dir/shim:$PATH" TEST_RUNNER_REAL_PYTHON="$test_dir/real python/python3" run_suite 0 1 "$fixtures/python.sh"
grep -qxF 'PASS fixture: python' "$test_dir/out"
echo 'PASS runner: HOME からバージョンを決める python3 の shim でも、本物の HOME で引いた実体を空の HOME のテストへ渡す'

cat >"$fixtures/fail.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
echo 'PASS fixture: before failure'
fail_case() { false; }
fail_case
FIXTURE
cat >"$fixtures/pass.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
echo 'PASS fixture: after failure'
FIXTURE
GITHUB_ACTIONS=true run_suite 1 1 "$fixtures/fail.sh" "$fixtures/pass.sh"
grep -qxF 'PASS fixture: after failure' "$test_dir/out"
grep -qxF "失敗した場所: $fixtures/fail.sh:4: false" "$test_dir/out"
grep -qxF "呼び出し: $fixtures/fail.sh:5: fail_case" "$test_dir/out"
if grep -qF 'パイプの終了コード:' "$test_dir/out"; then exit 1; fi
grep -qxF '直前に通ったケース: PASS fixture: before failure' "$test_dir/out"
grep -qF "::error file=$fixtures/fail.sh,line=4::" "$test_dir/out"
[[ $(grep '^==== ' "$test_dir/out" | head -n 1) == "==== PASS $fixtures/pass.sh"* ]] || exit 1
[[ $(grep '^==== ' "$test_dir/out" | tail -n 1) == "==== FAIL $fixtures/fail.sh"* ]] || exit 1
grep -qxF "FAIL suite: 1 本が失敗: $fixtures/fail.sh" "$test_dir/out"
echo 'PASS runner: 失敗しても最後まで実行し、失敗のログ・行・コマンド・呼び出し・ケース・注釈を出す'

cat >"$fixtures/pipeline.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
false | cat
FIXTURE
run_suite 1 1 "$fixtures/pipeline.sh"
grep -qxF "失敗した場所: $fixtures/pipeline.sh:3: cat" "$test_dir/out"
grep -A1 -xF "失敗した場所: $fixtures/pipeline.sh:3: cat" "$test_dir/out" |
	tail -n 1 | grep -qxF 'パイプの終了コード: 1 0'
echo 'PASS runner: パイプの途中の失敗では、失敗した場所の次の行に各コマンドの終了コードを出す'

for ifs_assignment in "IFS=\$'\\n\\t'" "IFS=''" "IFS=:"; do
	printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' "$ifs_assignment" 'false | cat' >"$fixtures/pipeline-ifs.sh"
	run_suite 1 1 "$fixtures/pipeline-ifs.sh"
	grep -A1 -xF "失敗した場所: $fixtures/pipeline-ifs.sh:4: cat" "$test_dir/out" |
		tail -n 1 | grep -qxF 'パイプの終了コード: 1 0'
	echo "PASS runner: $ifs_assignment でも、失敗した場所の次の行に空白区切りのパイプの終了コードを出す"
	printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' "$ifs_assignment" 'false' >"$fixtures/single-ifs.sh"
	run_suite 1 1 "$fixtures/single-ifs.sh"
	grep -qxF "失敗した場所: $fixtures/single-ifs.sh:4: false" "$test_dir/out"
	if grep -qF 'パイプの終了コード:' "$test_dir/out"; then exit 1; fi
	echo "PASS runner: $ifs_assignment でも、単独の失敗にパイプの終了コードを付けない"
done

cat >"$fixtures/expected-status.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
set +e
false
status=$?
set -e
[[ $status == 1 ]] || exit 1
echo 'PASS fixture: expected status checked'
actual_failure() { false; }
actual_failure
FIXTURE
GITHUB_ACTIONS=true run_suite 1 1 "$fixtures/expected-status.sh"
grep -qxF "失敗した場所: $fixtures/expected-status.sh:9: false" "$test_dir/out"
grep -qxF "呼び出し: $fixtures/expected-status.sh:10: actual_failure" "$test_dir/out"
grep -qxF '直前に通ったケース: PASS fixture: expected status checked' "$test_dir/out"
grep -qF "::error file=$fixtures/expected-status.sh,line=9::" "$test_dir/out"
echo 'PASS runner: 想定内の終了コードを確認した後の、本当の失敗の行と呼び出しを出す'

cat >"$fixtures/unbound.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
trap ':' EXIT
unset TEST_RUNNER_MISSING_VALUE
echo 'PASS fixture: before expansion error'
printf '%s\n' "$TEST_RUNNER_MISSING_VALUE"
FIXTURE
LC_ALL=C GITHUB_ACTIONS=true run_suite 1 1 "$fixtures/unbound.sh"
grep -qF "==== FAIL $fixtures/unbound.sh（終了コード 1、" "$test_dir/out"
grep -qxF "失敗した場所: $fixtures/unbound.sh:6: TEST_RUNNER_MISSING_VALUE: unbound variable" "$test_dir/out"
grep -qxF '直前に通ったケース: PASS fixture: before expansion error' "$test_dir/out"
grep -qF "::error file=$fixtures/unbound.sh,line=6::" "$test_dir/out"
echo 'PASS runner: EXIT の trap がある本物の展開のエラーも、失敗の行と場所を出して失敗にする'

cat >"$fixtures/reported-unbound.sh" <<'FIXTURE'
#!/usr/bin/env bash
printf '%s: line 7: args[@]: unbound variable\n' "$0" >&2
exit 0
FIXTURE
GITHUB_ACTIONS=true run_suite 1 1 "$fixtures/reported-unbound.sh"
grep -qF "==== FAIL $fixtures/reported-unbound.sh（終了コード 1、" "$test_dir/out"
grep -qxF "失敗した場所: $fixtures/reported-unbound.sh:7: args[@]: unbound variable" "$test_dir/out"
grep -qF "::error file=$fixtures/reported-unbound.sh,line=7::" "$test_dir/out"
echo 'PASS runner: 展開のエラーと同じ形式の行があれば、終了コード 0 でも失敗にする'

cat >"$fixtures/unbound-wording.sh" <<'FIXTURE'
#!/usr/bin/env bash
echo 'expected unbound variable in a captured child error' >&2
echo 'PASS fixture: unbound variable wording'
FIXTURE
run_suite 0 1 "$fixtures/unbound-wording.sh"
grep -qxF 'PASS fixture: unbound variable wording' "$test_dir/out"
echo 'PASS runner: unbound variable という語だけでは失敗にしない'

mkdir -p "$test_dir/bin"
export TEST_RUNNER_REAL_SORT
TEST_RUNNER_REAL_SORT=$(command -v sort)
cat >"$test_dir/bin/sort" <<'FIXTURE'
#!/usr/bin/env bash
if [[ $1 == "$TEST_RUNNER_FAIL_SORT" ]]; then
	printf '%s\0' "$TEST_RUNNER_SORT_PARTIAL"
	echo 'sort: simulated temporary-file error' >&2
	exit 1
fi
exec "$TEST_RUNNER_REAL_SORT" "$@"
FIXTURE
chmod +x "$test_dir/bin/sort"
TEST_RUNNER_SORT_PARTIAL="$fixtures/pass.sh" TEST_RUNNER_FAIL_SORT=-z PATH="$test_dir/bin:$PATH" \
	run_suite 1 1 tests/project-test.sh "$fixtures/fail.sh" "$fixtures/pass.sh"
grep -qxF '起こす順の並べ替えに失敗しました' "$test_dir/err"
[[ ! -s $test_dir/out ]] || exit 1
echo 'PASS runner: 起こす順の並べ替えが失敗したら、テストを起こさず失敗する'

for fixture in fail pass; do
	TEST_RUNNER_SORT_PARTIAL="$fixtures/pass.sh" TEST_RUNNER_FAIL_SORT=-zu PATH="$test_dir/bin:$PATH" \
		run_suite 1 2 "$fixtures/$fixture.sh" "$fixtures/pass.sh"
	grep -qxF '結果の並べ替えに失敗しました。起こした順で結果を確認します' "$test_dir/err"
	grep -qxF 'PASS fixture: after failure' "$test_dir/out"
	if [[ $fixture == fail ]]; then
		grep -qxF "失敗した場所: $fixtures/fail.sh:4: false" "$test_dir/out"
		grep -qxF "FAIL suite: 1 本が失敗: $fixtures/fail.sh" "$test_dir/out"
	else
		grep -qxF 'FAIL suite: 0 本が失敗:' "$test_dir/out"
	fi
	if grep -q '^PASS suite:' "$test_dir/out"; then exit 1; fi
done
echo 'PASS runner: 結果の並べ替えが失敗しても全ファイルを確認し、全体を失敗にする'

printf 'exit 255\n' >"$fixtures/exit.sh"
run_suite 1 1 "$fixtures/exit.sh" "$fixtures/pass.sh"
grep -qF '終了コード 255' "$test_dir/out"
grep -qxF "失敗した場所: $fixtures/exit.sh（記録なし）" "$test_dir/out"
grep -qxF 'PASS fixture: after failure' "$test_dir/out"
echo 'PASS runner: ERR の記録がない exit 255 も失敗とし、次のファイルを実行する'

printf 'exit 0\n' >"$kit/tests/run-one.sh"
run_suite 1 2 "$fixtures/pass.sh"
grep -qxF '結果の記録なし: 起こせなかったか途中で止まりました' "$test_dir/out"
grep -qxF "FAIL suite: 1 本が失敗: $fixtures/pass.sh" "$test_dir/out"
cp "$root/tests/run-one.sh" "$kit/tests/run-one.sh"
echo 'PASS runner: 結果を残さないファイルを全体の失敗に数える'

for invalid in '' 0 -1 invalid 1.5; do
	run_suite 2 "$invalid" "$fixtures/pass.sh"
	grep -qF 'SQUAD_KIT_TEST_JOBS は正の整数にしてください' "$test_dir/err"
	[[ ! -s $test_dir/out ]] || exit 1
done
echo 'PASS runner: 並列数が正の整数でなければテストを実行せず 2 で終わる'

for invalid in '' 0 -1 invalid 1.5; do
	SQUAD_KIT_TEST_TIMEOUT="$invalid" run_suite 2 1 "$fixtures/pass.sh"
	grep -qF 'SQUAD_KIT_TEST_TIMEOUT は正の整数（秒）にしてください' "$test_dir/err"
	[[ ! -s $test_dir/out ]] || exit 1
done
echo 'PASS runner: 上限が正の整数でなければテストを実行せず 2 で終わる'

rm "$kit/tests/project-test.sh"
run_suite 2 1 "$fixtures/pass.sh"
grep -qxF '重みの一覧にあるファイルがありません: tests/project-test.sh' "$test_dir/err"
[[ ! -s $test_dir/out ]] || exit 1
printf ':\n' >"$kit/tests/project-test.sh"
echo 'PASS runner: 重みの一覧が古ければテストを実行せず 2 で終わる'

mkdir -p "$fixtures/trap/tests"
{ sed -n "1,/^trap 'test_exit=/p" "$root/tests/installation-test.sh"; cat <<'FIXTURE'
printf 'out of case\n' >"$test_dir/out"
{ echo 'error of case' >&2; false; } 2>"$test_dir/err"
FIXTURE
} >"$fixtures/trap/tests/trap-test.sh"
result=0
perl -e 'alarm 20; exec @ARGV' bash "$fixtures/trap/tests/trap-test.sh" >"$test_dir/trap-out" 2>"$test_dir/trap-err" || result=$?
[[ $result == 1 ]] || exit 1
grep -qxF 'out of case' "$test_dir/trap-err"
grep -qxF 'error of case' "$test_dir/trap-err"
[[ -z $(find "$fixtures/trap/tmp" -mindepth 1 -print) ]] || exit 1
for file in "$root"/tests/*.sh; do
	grep -q "^trap 'test_exit=" "$file" || continue
	[[ $(grep -B1 "^trap 'test_exit=" "$file" | head -n 1) == 'exec 8>&2' ]] || exit 1
	if grep "^trap 'test_exit=" "$file" | grep -qF '>&2'; then exit 1; fi
done
echo 'PASS runner: 標準エラーを err に向けた中で止まっても、失敗の後始末は元の標準エラーへ出して終わる'

rm -f "$kit"/tests/*-test.sh
printf '# 重み\ntests/a-test.sh 50\ntests/b-test.sh 40\ntests/c-test.sh 30\ntests/d-test.sh 20\n tests/e-test.sh   20 \n\n# 一覧にない f・g・h は 30 秒\n' >"$kit/tests/test-weights"
all_tests=(tests/a-test.sh tests/b-test.sh tests/c-test.sh tests/d-test.sh tests/e-test.sh tests/f-test.sh tests/g-test.sh tests/h-test.sh)
for name in a b c d e f g h; do
	printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s" >>"$TEST_RUNNER_ORDER"\necho "PASS fixture: %s"\n' "$name" "$name" >"$kit/tests/$name-test.sh"
done
export TEST_RUNNER_ORDER="$test_dir/order"
shard_suite() {
	local expected=$1 shard=$2 result=0
	shift 2
	: >"$TEST_RUNNER_ORDER"
	SQUAD_KIT_TEST_SHARD="$shard" SQUAD_KIT_TEST_JOBS=1 bash "$kit/tests/run.sh" "$@" >"$test_dir/out" 2>"$test_dir/err" || result=$?
	[[ $result == "$expected" ]] || exit 1
}
SQUAD_KIT_TEST_JOBS=1 bash "$kit/tests/run.sh" >"$test_dir/out" 2>"$test_dir/err"
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'a b c f g h d e ' ]] || exit 1
grep -qxF 'PASS suite: すべてのテスト（8 本、並列 1）' "$test_dir/out"
echo 'PASS runner: 重みの大きい順、同じ重みは名前の順に起動し、一覧にないファイルは 30 秒として扱う'

for count in 1 2 3 4 5 6; do
	: >"$test_dir/union"
	for ((index=1; index<=count; index++)); do
		shard_suite 0 "$index/$count"
		ran=$(wc -l <"$TEST_RUNNER_ORDER" | tr -d ' ')
		grep -qxF "PASS suite: すべてのテスト（${ran} 本、並列 1、シャード ${index}/${count}）" "$test_dir/out"
		cat "$TEST_RUNNER_ORDER" >>"$test_dir/union"
		shard_order=$(tr '\n' ' ' <"$TEST_RUNNER_ORDER")
		expected_order=$(for name in a b c f g h d e; do grep -qx "$name" "$TEST_RUNNER_ORDER" && printf '%s ' "$name"; done; true)
		[[ $shard_order == "$expected_order" ]] || exit 1
	done
	[[ $(LC_ALL=C sort "$test_dir/union" | tr '\n' ' ') == 'a b c d e f g h ' ]] || exit 1
done
echo 'PASS runner: N を 1〜6 にしたとき、各シャードのファイルが重ならず、合わせると選んだ全部になる'

shard_suite 0 1/3 "${all_tests[@]}"
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'a h ' ]] || exit 1
shard_suite 0 2/3 "${all_tests[@]}"
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'b g e ' ]] || exit 1
shard_suite 0 3/3 "${all_tests[@]}"
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'c f d ' ]] || exit 1
echo 'PASS runner: 重みの大きい順に、合計がいちばん小さい（同じなら番号の小さい）シャードへ入れる'

shard_suite 0 2/2 tests/c-test.sh tests/a-test.sh tests/b-test.sh
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'b c ' ]] || exit 1
shard_suite 0 1/2 tests/c-test.sh tests/a-test.sh tests/b-test.sh
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'a ' ]] || exit 1
echo 'PASS runner: 引数でファイルを選んだときは、選んだファイルを分ける'

shard_suite 0 3/3 tests/a-test.sh
[[ ! -s $TEST_RUNNER_ORDER ]] || exit 1
grep -qxF 'PASS suite: すべてのテスト（0 本、並列 1、シャード 3/3）' "$test_dir/out"
echo 'PASS runner: 実行するファイルがないシャードは 0 本と書いて 0 で終わる'

for invalid in '' 0 0/2 3/2 1/0 1 2/ /2 a/b 1/2/3 -1/2 1.5/2 ' 1/2' '1/2 ' 1234567/1234568; do
	shard_suite 2 "$invalid"
	grep -qF 'SQUAD_KIT_TEST_SHARD は k/N の形' "$test_dir/err"
	[[ ! -s $test_dir/out && ! -s $TEST_RUNNER_ORDER ]] || exit 1
done
echo 'PASS runner: シャードの指定が k/N（1 ≦ k ≦ N の正の整数）でなければテストを実行せず 2 で終わる'

mkdir -p "$test_dir/os-bin"
cat >"$test_dir/os-bin/uname" <<'STUB'
#!/usr/bin/env bash
[[ $1 == -s ]] || exit 2
printf '%s\n' "$TEST_RUNNER_OS"
STUB
chmod +x "$test_dir/os-bin/uname"
cat >"$kit/tests/pre-release-tests" <<'LISTDATA'
  # 注記

all tests/[ab]-test.sh # 両 OS で外す
macos tests/c-test.sh
LISTDATA
PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Darwin shard_suite 0 1/1
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'f g h d e ' ]] || exit 1
PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Linux shard_suite 0 1/1
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'c f g h d e ' ]] || exit 1
PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Darwin shard_suite 0 1/1 tests/a-test.sh tests/c-test.sh
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'a c ' ]] || exit 1
echo 'PASS runner: all は両 OS、macos は Darwin の引数なし実行から外し、引数で指定すれば実行する'

for invalid in 'linux tests/a-test.sh' 'all tests/missing-*-test.sh' 'macos tests/missing-*-test.sh' 'all ./tests/a-test.sh' 'all tests/./a-test.sh' 'macos tests/./a-test.sh' 'all tests//a-test.sh' 'macos tests//a-test.sh' 'all tests/../tests/a-test.sh' 'macos tests/../tests/a-test.sh'; do
	printf '%s\n' "$invalid" >"$kit/tests/pre-release-tests"
	PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Linux shard_suite 2 1/1
	grep -qF '出す前のテストの一覧' "$test_dir/err"
	[[ ! -s $test_dir/out && ! -s $TEST_RUNNER_ORDER ]] || exit 1
done
echo 'PASS runner: 未知の区分、当たるファイルがない glob、tests/ 直下以外の別表記の glob では、実行せず 2 で終わる'

printf '%s\n' 'all tests/*-test.sh' >"$kit/tests/pre-release-tests"
shard_suite 2 1/1
[[ ! -s $TEST_RUNNER_ORDER && ! -s $test_dir/out ]] || exit 1
grep -qxF '出す前のテストの一覧がすべてのテストを外しているので、実行しません' "$test_dir/err"
echo 'PASS runner: 一覧で全部を外せば、1 本も実行せず 2 で終わる'

for file in tests/test-runner-test.sh tests/pre-release-test.sh tests/workflow-rules-test.sh tests/release-workflow-test.sh; do
	printf 'printf "%%s\\n" "%s" >>"$TEST_RUNNER_ORDER"\n' "$file" >"$kit/$file"
	for scope in all macos; do
		printf '%s %s\n' "$scope" "$file" >"$kit/tests/pre-release-tests"
		PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Darwin shard_suite 2 1/1
		grep -qxF "出す前のテストの一覧が、外してはならないテストを外しています: $file" "$test_dir/err"
		[[ ! -s $test_dir/out && ! -s $TEST_RUNNER_ORDER ]] || exit 1
	done
done
echo 'PASS runner: 一覧で外してはならないテストを指定すると、実行せず 2 で終わる'

(
	cd "$root"
	macos_globs=$(LC_ALL=C awk '{sub(/#.*/, "")} $1 == "macos" {print $2}' tests/pre-release-tests | LC_ALL=C sort)
	[[ $macos_globs == $'tests/pr-link-no-integration-test.sh\ntests/squad-*-test.sh' ]] || exit 1
)
echo 'PASS runner: 実際の一覧の macos は指定の 2 つの glob'

serial_state="$test_dir/serial-state"
export TEST_RUNNER_SERIAL_STATE=$serial_state
cat >"$fixtures/serial.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
name=$(basename "$0" -test.sh)
dir=$TEST_RUNNER_SERIAL_STATE
for other in p1 p2; do [[ ! -e $dir/$other.started ]] || exit 1; done
for other in s1 s2; do [[ $other == "$name" || ! -e $dir/$other.started || -e $dir/$other.finished ]] || exit 1; done
touch "$dir/$name.started"
echo run >>"$dir/$name.runs"
touch "$dir/$name.finished"
if [[ ${TEST_RUNNER_FAIL-} == "$name" ]]; then false; fi
echo "PASS fixture: $name"
FIXTURE
cat >"$fixtures/overlap.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
name=$(basename "$0" -test.sh)
dir=$TEST_RUNNER_SERIAL_STATE
for other in ${TEST_RUNNER_SERIAL_EXPECT-s1 s2}; do [[ -e $dir/$other.finished ]] || exit 1; done
touch "$dir/$name.started"
echo run >>"$dir/$name.runs"
if [[ ${TEST_RUNNER_PARALLEL-} == 1 ]]; then
	peer=p1
	if [[ $name == p1 ]]; then peer=p2; fi
	for ((wait_count = 0; wait_count < 300; wait_count++)); do
		if [[ -e $dir/$peer.started ]]; then break; fi
		sleep 0.1
	done
	[[ -e $dir/$peer.started ]] || exit 1
fi
touch "$dir/$name.finished"
echo "PASS fixture: $name"
FIXTURE
for name in s1 s2; do cp "$fixtures/serial.sh" "$kit/tests/$name-test.sh"; done
for name in p1 p2; do cp "$fixtures/overlap.sh" "$kit/tests/$name-test.sh"; done
printf 'all tests/s[12]-test.sh\n' >"$kit/tests/pre-release-tests"
serial_suite() {
	rm -rf "$serial_state"
	mkdir -p "$serial_state"
	run_suite "$@"
}
runs_of() {
	if [[ -f $serial_state/$1.runs ]]; then wc -l <"$serial_state/$1.runs" | tr -d ' '; else printf '0'; fi
}
for prefix in '' './' "$kit/"; do
	TEST_RUNNER_PARALLEL=1 serial_suite 0 4 "${prefix}tests/p1-test.sh" "${prefix}tests/s1-test.sh" "${prefix}tests/p2-test.sh" "${prefix}tests/s2-test.sh"
	for name in s1 s2 p1 p2; do [[ $(runs_of "$name") == 1 ]] || exit 1; done
	grep -qxF 'PASS suite: すべてのテスト（4 本、並列 4、うち 2 本は 1 本ずつ）' "$test_dir/out"
done
echo 'PASS runner: 一覧の all のファイルを渡すと、どの書き方のパスでも 1 本ずつ先に実行し、ほかのファイルは並列数のまま重ねて 1 回ずつ実行する'

mkdir -p "$test_dir/xargs-bin"
real_xargs=$(command -v xargs)
cat >"$test_dir/xargs-bin/xargs" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"\$TEST_RUNNER_XARGS_LOG"
exec "$real_xargs" "\$@"
STUB
chmod +x "$test_dir/xargs-bin/xargs"
export TEST_RUNNER_XARGS_LOG="$test_dir/xargs-log"
: >"$TEST_RUNNER_XARGS_LOG"
PATH="$test_dir/xargs-bin:$PATH" TEST_RUNNER_PARALLEL=1 serial_suite 0 4 tests/p1-test.sh tests/s1-test.sh tests/p2-test.sh tests/s2-test.sh
[[ $(grep -c . "$TEST_RUNNER_XARGS_LOG") == 2 ]] || exit 1
[[ $(sed -n 1p "$TEST_RUNNER_XARGS_LOG") == *' -P 1 '* && $(sed -n 2p "$TEST_RUNNER_XARGS_LOG") == *' -P 4 '* ]] || exit 1
echo 'PASS runner: 1 本ずつ実行するファイルは xargs の並列数 1、ほかのファイルは指定の並列数で起動する'

TEST_RUNNER_FAIL=s2 TEST_RUNNER_PARALLEL=1 serial_suite 1 4 tests/p1-test.sh tests/s1-test.sh tests/p2-test.sh tests/s2-test.sh
for name in s1 s2 p1 p2; do [[ $(runs_of "$name") == 1 ]] || exit 1; done
grep -qF '==== FAIL tests/s2-test.sh（終了コード 1、' "$test_dir/out"
grep -qF '失敗した場所: tests/s2-test.sh:' "$test_dir/out"
grep -qxF 'FAIL suite: 1 本が失敗: tests/s2-test.sh' "$test_dir/out"
grep -qF '==== PASS tests/p1-test.sh（' "$test_dir/out"
grep -qF '==== PASS tests/p2-test.sh（' "$test_dir/out"
echo 'PASS runner: 1 本ずつ実行するファイルが落ちても、ほかのファイルを実行し、失敗の記録と終了コード 1 を今と同じ形で出す'

for shard in 1/2 2/2; do
	if [[ $shard == 1/2 ]]; then expected=s1; else expected=s2; fi
	TEST_RUNNER_SERIAL_EXPECT=$expected SQUAD_KIT_TEST_SHARD=$shard serial_suite 0 4 tests/p1-test.sh tests/s1-test.sh tests/p2-test.sh tests/s2-test.sh
	if [[ $shard == 1/2 ]]; then
		[[ $(runs_of s1) == 1 && $(runs_of p1) == 1 && $(runs_of s2) == 0 && $(runs_of p2) == 0 ]] || exit 1
		grep -qxF 'PASS suite: すべてのテスト（2 本、並列 4、うち 1 本は 1 本ずつ、シャード 1/2）' "$test_dir/out"
	else
		[[ $(runs_of s2) == 1 && $(runs_of p2) == 1 && $(runs_of s1) == 0 && $(runs_of p1) == 0 ]] || exit 1
		grep -qxF 'PASS suite: すべてのテスト（2 本、並列 4、うち 1 本は 1 本ずつ、シャード 2/2）' "$test_dir/out"
	fi
done
echo 'PASS runner: シャードで選んだファイルは今と同じで、その中だけを 1 本ずつ実行するものとそれ以外に分ける'

TEST_RUNNER_SERIAL_EXPECT= serial_suite 0 4 tests/p1-test.sh tests/p2-test.sh
grep -qxF 'PASS suite: すべてのテスト（2 本、並列 4）' "$test_dir/out"
echo 'PASS runner: 一覧の all のファイルを渡さないときは、最後の行に 1 本ずつの本数を書かない'

printf 'linux tests/s1-test.sh\n' >"$kit/tests/pre-release-tests"
serial_suite 2 4 tests/p1-test.sh
grep -qF '出す前のテストの一覧の行が正しくありません' "$test_dir/err"
[[ ! -s $test_dir/out && $(runs_of p1) == 0 ]] || exit 1
echo 'PASS runner: ファイルを渡したときも、一覧が誤っていれば実行せず 2 で終わる'

for bad in 'tests/a-test.sh' 'tests/a-test.sh abc' 'tests/a-test.sh -5' 'tests/a-test.sh 1.5' 'tests/a-test.sh 1 2' 'tests/a-test.sh 1234567890' $'tests/a-test.sh 5\ntests/a-test.sh 6'; do
	printf '%b\n' "$bad" >"$kit/tests/test-weights"
	run_suite 2 1 tests/a-test.sh
	grep -qE '重みの一覧(の行が正しくありません|に同じファイルが 2 回あります)' "$test_dir/err"
	[[ ! -s $test_dir/out ]] || exit 1
done
rm "$kit/tests/test-weights"
run_suite 2 1 tests/a-test.sh
grep -qxF '重みの一覧がありません: tests/test-weights' "$test_dir/err"
echo 'PASS runner: 重みの一覧がないか書き方が正しくなければ、テストを実行せず 2 で終わる'

weighted=$(LC_ALL=C grep -vE '^[[:space:]]*(#|$)' "$root/tests/test-weights" | LC_ALL=C awk '{print $1}' | LC_ALL=C sort)
[[ -z $(printf '%s\n' "$weighted" | LC_ALL=C uniq -d) ]] || exit 1
actual=$(cd "$root" && ls tests/*-test.sh | LC_ALL=C sort)
if [[ $weighted != "$actual" ]]; then
	diff <(printf '%s\n' "$weighted") <(printf '%s\n' "$actual") >&2 || :
	echo 'tests/test-weights が tests/*-test.sh と一致しません（重みのないファイルは追記し、なくなったファイルは消す）' >&2
	false
fi
while read -r name seconds extra; do
	case $name in ''|'#'*) continue ;; esac
	[[ -f $root/$name && -z $extra && $seconds =~ ^[0-9]+$ ]] || exit 1
done <"$root/tests/test-weights"
echo 'PASS runner: 重みの一覧の名前が tests/*-test.sh と一致し、重複や存在しないファイルがない'
