#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/test-runner.XXXXXX")
# 標準エラーを err に向けたまま止まっても、trap が err 自身へ書き足し続けないよう、元の標準エラーを控えて出す。
exec 8>&2
trap 'test_exit=$?; if [[ $test_exit != 0 ]]; then cat "$test_dir/out" "$test_dir/err" >&8; fi; rm -rf -- "$test_dir"' EXIT
: >"$test_dir/out"
: >"$test_dir/err"

# 小さな原本のコピーを使い、本物のテストの再帰実行や一覧の書き換えを避ける。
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
# CI のシャードの指定が、ここで流す小さな走らせ役へ漏れないようにする（シャードの指定は各ケースで渡す）。
unset SQUAD_KIT_TEST_SHARD
cat >"$fixtures/a.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
name=$(basename "$0" .sh)
[[ $PWD == "$TEST_RUNNER_KIT" ]]
[[ -z $(ls -A "$HOME") && -z $(ls -A "$TMPDIR") ]]
[[ ! ${BASH_ENV+x} && ! ${SQUAD_KIT_TEST_ERROR_FILE+x} ]]
bash -c '[[ ! ${BASH_ENV+x} && ! ${SQUAD_KIT_TEST_ERROR_FILE+x} ]]'
printf '%s\n%s\n' "$HOME" "$TMPDIR" >"$TEST_RUNNER_STATE/$name.env"
touch "$HOME/marker"
mktemp "$TMPDIR/probe.XXXXXX" >/dev/null
touch "$TEST_RUNNER_STATE/$name.started"
if [[ $name == a ]]; then
	[[ ! -e $TEST_RUNNER_STATE/b.started ]]
else
	[[ -e $TEST_RUNNER_STATE/a.finished ]]
fi
touch "$TEST_RUNNER_STATE/$name.finished"
echo "PASS fixture: $name"
FIXTURE
cp "$fixtures/a.sh" "$fixtures/b.sh"
run_suite() {
	local expected=$1 jobs=$2 result=0
	shift 2
	SQUAD_KIT_TEST_JOBS="$jobs" bash "$kit/tests/run.sh" "$@" >"$test_dir/out" 2>"$test_dir/err" || result=$?
	[[ $result == "$expected" ]]
	# 成功・失敗にかかわらず、走らせ役の一時ディレクトリが残らない。
	[[ -z $(find "$kit/tmp" -name 'test-run.*' -type d -print 2>/dev/null) ]]
}
mkdir -p "$TEST_RUNNER_STATE"
run_suite 0 1 "$fixtures/b.sh" "$fixtures/a.sh"
grep -qxF 'PASS suite: すべてのテスト（2 本、並列 1）' "$test_dir/out"
grep -qxF 'PASS fixture: a' "$test_dir/out"
grep -qxF 'PASS fixture: b' "$test_dir/out"
[[ $(sed -n '1p' "$TEST_RUNNER_STATE/a.env") != "$(sed -n '1p' "$TEST_RUNNER_STATE/b.env")" ]]
[[ $(sed -n '2p' "$TEST_RUNNER_STATE/a.env") != "$(sed -n '2p' "$TEST_RUNNER_STATE/b.env")" ]]
# ログは引数の順によらず名前順で、ケースの出力が混ざらない。
[[ $(awk '/^==== PASS/ {print; getline; print}' "$test_dir/out" | grep '^PASS fixture:') == $'PASS fixture: a\nPASS fixture: b' ]]
echo 'PASS runner: 外のファイルを 1 本ずつ流し、環境とログを分け、後片付けする'

# HOME の設定からバージョンを決める python3 の shim でも、空の HOME のテストから動く。
mkdir -p "$test_dir/shim" "$test_dir/real python" "$test_dir/real-home"
touch "$test_dir/real-home/.tool-versions"
# 走らせ役は python3 -c で新しいセッションやグループを作るので、実体を尋ねる -c と -I は、shim を通さない本物の python3 へ渡す。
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
[[ $(python3 'with space') == 'REAL with space' ]]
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
! grep -qF 'パイプの終了コード:' "$test_dir/out"
grep -qxF '直前に通ったケース: PASS fixture: before failure' "$test_dir/out"
grep -qF "::error file=$fixtures/fail.sh,line=4::" "$test_dir/out"
[[ $(grep '^==== ' "$test_dir/out" | head -n 1) == "==== PASS $fixtures/pass.sh"* ]]
[[ $(grep '^==== ' "$test_dir/out" | tail -n 1) == "==== FAIL $fixtures/fail.sh"* ]]
grep -qxF "FAIL suite: 1 本が失敗: $fixtures/fail.sh" "$test_dir/out"
echo 'PASS runner: 失敗しても最後まで流し、失敗のログ・行・コマンド・呼び出し・ケース・注釈を出す'

# パイプの途中の部品が失敗したら、場所の次の行に各部品の終了コードを出す。
cat >"$fixtures/pipeline.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
false | cat
FIXTURE
run_suite 1 1 "$fixtures/pipeline.sh"
grep -qxF "失敗した場所: $fixtures/pipeline.sh:3: cat" "$test_dir/out"
grep -A1 -xF "失敗した場所: $fixtures/pipeline.sh:3: cat" "$test_dir/out" |
	tail -n 1 | grep -qxF 'パイプの終了コード: 1 0'
echo 'PASS runner: パイプの途中の失敗では、失敗した場所の次の行に各部品の終了コードを出す'

# テストが IFS を変えても、終了コードの個数と表示の区切りは変わらない。
for ifs_assignment in "IFS=\$'\\n\\t'" "IFS=''" "IFS=:"; do
	printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' "$ifs_assignment" 'false | cat' >"$fixtures/pipeline-ifs.sh"
	run_suite 1 1 "$fixtures/pipeline-ifs.sh"
	grep -A1 -xF "失敗した場所: $fixtures/pipeline-ifs.sh:4: cat" "$test_dir/out" |
		tail -n 1 | grep -qxF 'パイプの終了コード: 1 0'
	echo "PASS runner: $ifs_assignment でも、失敗した場所の次の行に空白区切りのパイプの終了コードを出す"
	# 単独の失敗に、パイプの終了コードを付けない。
	printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' "$ifs_assignment" 'false' >"$fixtures/single-ifs.sh"
	run_suite 1 1 "$fixtures/single-ifs.sh"
	grep -qxF "失敗した場所: $fixtures/single-ifs.sh:4: false" "$test_dir/out"
	! grep -qF 'パイプの終了コード:' "$test_dir/out"
	echo "PASS runner: $ifs_assignment でも、単独の失敗にパイプの終了コードを付けない"
done

cat >"$fixtures/expected-status.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
set +e
false # 想定内の失敗
status=$?
set -e
[[ $status == 1 ]]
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

# bash 3.2 は、展開のエラーで EXIT の trap が成功すると 0 で終わる。
cat >"$fixtures/unbound.sh" <<'FIXTURE'
#!/usr/bin/env bash
set -euo pipefail
trap ':' EXIT
unset TEST_RUNNER_MISSING_VALUE
echo 'PASS fixture: before expansion error'
printf '%s\n' "$TEST_RUNNER_MISSING_VALUE"
FIXTURE
# bash が出す診断と走らせ役の検出を、呼び出し元のロケールによらず同じ条件で確認する。
LC_ALL=C GITHUB_ACTIONS=true run_suite 1 1 "$fixtures/unbound.sh"
grep -qF "==== FAIL $fixtures/unbound.sh（終了コード 1、" "$test_dir/out"
grep -qxF "失敗した場所: $fixtures/unbound.sh:6: TEST_RUNNER_MISSING_VALUE: unbound variable" "$test_dir/out"
grep -qxF '直前に通ったケース: PASS fixture: before expansion error' "$test_dir/out"
grep -qF "::error file=$fixtures/unbound.sh,line=6::" "$test_dir/out"
echo 'PASS runner: EXIT の trap がある本物の展開のエラーも、失敗の行と場所を出して失敗にする'

# 終了コード 0 の場合の検出を、どちらの OS でも通す。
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

# 並べ替えが一部だけ出力して失敗しても、その一覧で成功扱いしない。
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
[[ ! -s $test_dir/out ]]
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
	! grep -q '^PASS suite:' "$test_dir/out"
done
echo 'PASS runner: 結果の並べ替えが失敗しても全ファイルを確認し、全体を失敗にする'

# 明示した exit は ERR の記録がなくても失敗になる。255 でも次を起こす。
printf 'exit 255\n' >"$fixtures/exit.sh"
run_suite 1 1 "$fixtures/exit.sh" "$fixtures/pass.sh"
grep -qF '終了コード 255' "$test_dir/out"
grep -qxF "失敗した場所: $fixtures/exit.sh（記録なし）" "$test_dir/out"
grep -qxF 'PASS fixture: after failure' "$test_dir/out"
echo 'PASS runner: ERR の記録がない exit 255 も失敗とし、次のファイルを流す'

# 起動に成功したように見えて結果がない場合を、コピー内の補助で再現する。
printf 'exit 0\n' >"$kit/tests/run-one.sh"
run_suite 1 2 "$fixtures/pass.sh"
grep -qxF '結果の記録なし: 起こせなかったか途中で止まりました' "$test_dir/out"
grep -qxF "FAIL suite: 1 本が失敗: $fixtures/pass.sh" "$test_dir/out"
cp "$root/tests/run-one.sh" "$kit/tests/run-one.sh"
echo 'PASS runner: 結果を残さないファイルを全体の失敗に数える'

for invalid in '' 0 -1 invalid 1.5; do
	run_suite 2 "$invalid" "$fixtures/pass.sh"
	grep -qF 'SQUAD_KIT_TEST_JOBS は正の整数にしてください' "$test_dir/err"
	[[ ! -s $test_dir/out ]]
done
echo 'PASS runner: 並列数が正の整数でなければテストを流さず 2 で終わる'

for invalid in '' 0 -1 invalid 1.5; do
	SQUAD_KIT_TEST_TIMEOUT="$invalid" run_suite 2 1 "$fixtures/pass.sh"
	grep -qF 'SQUAD_KIT_TEST_TIMEOUT は正の整数（秒）にしてください' "$test_dir/err"
	[[ ! -s $test_dir/out ]]
done
echo 'PASS runner: 上限が正の整数でなければテストを流さず 2 で終わる'

rm "$kit/tests/project-test.sh"
run_suite 2 1 "$fixtures/pass.sh"
grep -qxF '重みの一覧にあるファイルがありません: tests/project-test.sh' "$test_dir/err"
[[ ! -s $test_dir/out ]]
printf ':\n' >"$kit/tests/project-test.sh"
echo 'PASS runner: 重みの一覧が古ければテストを流さず 2 で終わる'

# 標準エラーを err に向けた中で止まったときも、失敗の後始末が err へ書き足し続けず、元の標準エラーへ出して終わる。
mkdir -p "$fixtures/trap/tests"
{ sed -n "1,/^trap 'test_exit=/p" "$root/tests/webhooks-test.sh"; cat <<'FIXTURE'
printf 'out of case\n' >"$test_dir/out"
{ echo 'error of case' >&2; false; } 2>"$test_dir/err"
FIXTURE
} >"$fixtures/trap/tests/trap-test.sh"
result=0
perl -e 'alarm 20; exec @ARGV' bash "$fixtures/trap/tests/trap-test.sh" >"$test_dir/trap-out" 2>"$test_dir/trap-err" || result=$?
[[ $result == 1 ]]
grep -qxF 'out of case' "$test_dir/trap-err"
grep -qxF 'error of case' "$test_dir/trap-err"
[[ -z $(find "$fixtures/trap/tmp" -mindepth 1 -print) ]]
# 失敗の後始末で out と err を出すテストは、どれも控えた標準エラーへ出す。
for file in "$root"/tests/*.sh; do
	grep -q "^trap 'test_exit=" "$file" || continue
	[[ $(grep -B1 "^trap 'test_exit=" "$file" | head -n 1) == 'exec 8>&2' ]]
	! grep "^trap 'test_exit=" "$file" | grep -qF '>&2'
done
echo 'PASS runner: 標準エラーを err に向けた中で止まっても、失敗の後始末は元の標準エラーへ出して終わる'

# 重みと分け方。重みの一覧と流す順は、小さな原本のコピーで確認する。
rm -f "$kit"/tests/*-test.sh
printf '# 重み\ntests/a-test.sh 50\ntests/b-test.sh 40\ntests/c-test.sh 30\ntests/d-test.sh 20\n tests/e-test.sh   20 \n\n# 一覧にない f・g・h は 30 秒\n' >"$kit/tests/test-weights"
all_tests=(tests/a-test.sh tests/b-test.sh tests/c-test.sh tests/d-test.sh tests/e-test.sh tests/f-test.sh tests/g-test.sh tests/h-test.sh)
# 1 本ずつ流し、テストが起こされた順を記録する。
for name in a b c d e f g h; do
	printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s" >>"$TEST_RUNNER_ORDER"\necho "PASS fixture: %s"\n' "$name" "$name" >"$kit/tests/$name-test.sh"
done
export TEST_RUNNER_ORDER="$test_dir/order"
shard_suite() {
	local expected=$1 shard=$2 result=0
	shift 2
	: >"$TEST_RUNNER_ORDER"
	SQUAD_KIT_TEST_SHARD="$shard" SQUAD_KIT_TEST_JOBS=1 bash "$kit/tests/run.sh" "$@" >"$test_dir/out" 2>"$test_dir/err" || result=$?
	[[ $result == "$expected" ]]
}
# 重みの大きい順、同じ重みは名前の順に、1 本ずつ起こす。f・g・h は 30 秒の扱い。
SQUAD_KIT_TEST_JOBS=1 bash "$kit/tests/run.sh" >"$test_dir/out" 2>"$test_dir/err"
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'a b c f g h d e ' ]]
grep -qxF 'PASS suite: すべてのテスト（8 本、並列 1）' "$test_dir/out"
echo 'PASS runner: 重みの大きい順、同じ重みは名前の順に起こし、一覧にないファイルは 30 秒として扱う'

# どのシャードの分け方でも、各ファイルがちょうど 1 つのシャードに入り、合わせると選んだ全部になる。
for count in 1 2 3 4 5 6; do
	: >"$test_dir/union"
	for ((index=1; index<=count; index++)); do
		shard_suite 0 "$index/$count"
		ran=$(wc -l <"$TEST_RUNNER_ORDER" | tr -d ' ')
		grep -qxF "PASS suite: すべてのテスト（${ran} 本、並列 1、シャード ${index}/${count}）" "$test_dir/out"
		cat "$TEST_RUNNER_ORDER" >>"$test_dir/union"
		# シャードの中の起こす順も、重みの大きい順。
		shard_order=$(tr '\n' ' ' <"$TEST_RUNNER_ORDER")
		expected_order=$(for name in a b c f g h d e; do grep -qx "$name" "$TEST_RUNNER_ORDER" && printf '%s ' "$name"; done; true)
		[[ $shard_order == "$expected_order" ]]
	done
	[[ $(LC_ALL=C sort "$test_dir/union" | tr '\n' ' ') == 'a b c d e f g h ' ]]
done
echo 'PASS runner: N を 1〜6 にしたとき、各シャードのファイルが重ならず、合わせると選んだ全部になる'

# 分け方は重みの合計がいちばん小さいシャードへ入れる決まりで、同じ合計なら番号の小さいほうへ入れる。
shard_suite 0 1/3 "${all_tests[@]}"
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'a h ' ]]
shard_suite 0 2/3 "${all_tests[@]}"
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'b g e ' ]]
shard_suite 0 3/3 "${all_tests[@]}"
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'c f d ' ]]
echo 'PASS runner: 重みの大きい順に、合計がいちばん小さい（同じなら番号の小さい）シャードへ入れる'

# 引数でファイルを選んだときは、選んだファイルを分ける。
shard_suite 0 2/2 tests/c-test.sh tests/a-test.sh tests/b-test.sh
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'b c ' ]]
shard_suite 0 1/2 tests/c-test.sh tests/a-test.sh tests/b-test.sh
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'a ' ]]
echo 'PASS runner: 引数でファイルを選んだときは、選んだファイルを分ける'

# 流すファイルがないシャードは、0 本と書いて 0 で終わる。
shard_suite 0 3/3 tests/a-test.sh
[[ ! -s $TEST_RUNNER_ORDER ]]
grep -qxF 'PASS suite: すべてのテスト（0 本、並列 1、シャード 3/3）' "$test_dir/out"
echo 'PASS runner: 流すファイルがないシャードは 0 本と書いて 0 で終わる'

# 指定が正しくなければ、テストを流さず 2 で終わる。
for invalid in '' 0 0/2 3/2 1/0 1 2/ /2 a/b 1/2/3 -1/2 1.5/2 ' 1/2' '1/2 ' 1234567/1234568; do
	shard_suite 2 "$invalid"
	grep -qF 'SQUAD_KIT_TEST_SHARD は k/N の形' "$test_dir/err"
	[[ ! -s $test_dir/out && ! -s $TEST_RUNNER_ORDER ]]
done
echo 'PASS runner: シャードの指定が k/N（1 ≦ k ≦ N の正の整数）でなければテストを流さず 2 で終わる'

# 出す前のテストは、引数なしの選択から OS ごとに外す。
mkdir -p "$test_dir/os-bin"
cat >"$test_dir/os-bin/uname" <<'STUB'
#!/usr/bin/env bash
[[ $1 == -s ]] || exit 2
printf '%s\n' "$TEST_RUNNER_OS"
STUB
chmod +x "$test_dir/os-bin/uname"
cat >"$kit/tests/pre-release-tests" <<'LIST'
  # 注記

all tests/[ab]-test.sh # 両 OS で外す
macos tests/c-test.sh
LIST
PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Darwin shard_suite 0 1/1
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'f g h d e ' ]]
PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Linux shard_suite 0 1/1
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'c f g h d e ' ]]
PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Darwin shard_suite 0 1/1 tests/a-test.sh tests/c-test.sh
[[ $(tr '\n' ' ' <"$TEST_RUNNER_ORDER") == 'a c ' ]]
echo 'PASS runner: all は両 OS、macos は Darwin の引数なし実行から外し、引数で指定すれば流す'

for invalid in 'linux tests/a-test.sh' 'all tests/missing-*-test.sh' 'macos tests/missing-*-test.sh' 'all ./tests/a-test.sh' 'all tests/./a-test.sh' 'macos tests/./a-test.sh' 'all tests//a-test.sh' 'macos tests//a-test.sh' 'all tests/../tests/a-test.sh' 'macos tests/../tests/a-test.sh'; do
	printf '%s\n' "$invalid" >"$kit/tests/pre-release-tests"
	PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Linux shard_suite 2 1/1
	grep -qF '出す前のテストの一覧' "$test_dir/err"
	[[ ! -s $test_dir/out && ! -s $TEST_RUNNER_ORDER ]]
done
echo 'PASS runner: 未知の区分、当たるファイルがない glob、tests/ 直下以外の別表記の glob では、流さず 2 で終わる'

printf '%s\n' 'all tests/*-test.sh' >"$kit/tests/pre-release-tests"
shard_suite 2 1/1
[[ ! -s $TEST_RUNNER_ORDER && ! -s $test_dir/out ]]
grep -qxF '出す前のテストの一覧がすべてのテストを外しているので、流しません' "$test_dir/err"
echo 'PASS runner: 一覧で全部を外せば、1 本も流さず 2 で終わる'

for file in tests/test-runner-test.sh tests/pre-release-test.sh tests/workflow-rules-test.sh tests/release-workflow-test.sh; do
	printf 'printf "%%s\\n" "%s" >>"$TEST_RUNNER_ORDER"\n' "$file" >"$kit/$file"
	for scope in all macos; do
		printf '%s %s\n' "$scope" "$file" >"$kit/tests/pre-release-tests"
		PATH="$test_dir/os-bin:$PATH" TEST_RUNNER_OS=Darwin shard_suite 2 1/1
		grep -qxF "出す前のテストの一覧が、外してはならないテストを外しています: $file" "$test_dir/err"
		[[ ! -s $test_dir/out && ! -s $TEST_RUNNER_ORDER ]]
	done
done
echo 'PASS runner: 一覧で外してはならないテストを指定すると、流さず 2 で終わる'

# 本物の一覧は、仕分けで移すテストだけを all に置き、macos は決めた 2 つの glob を持つ。
(
	cd "$root"
	source tests/pre-release-list.sh
	load_pre_release_tests
	# awk の文字列の比較をロケールに依存させず、仕分けの「移す」を照合する。
	moved_names=$(LC_ALL=C awk -F '\t' '$2 == "移す" { print "tests/" $1 "-test.sh" }' docs/ci-scope-list.tsv)
	moved=()
	while IFS= read -r file; do
		[[ -n $file ]] || continue
		moved+=("$file")
	done <<<"$moved_names"
	for file in ${pre_release_all[@]+"${pre_release_all[@]}"}; do
		if [[ $file != tests/*-pre-release-test.sh ]] &&
			! has_pre_release_file "$file" ${moved[@]+"${moved[@]}"}; then
			printf 'all に移す対象でないテストがあります: %s\n' "$file" >&2
			exit 1
		fi
	done
	# 元のファイルごと移したテストと、分割して移したテストのどれも all にある。
	shopt -s nullglob
	for file in ${moved[@]+"${moved[@]}"} tests/*-pre-release-test.sh; do
		if ! has_pre_release_file "$file" ${pre_release_all[@]+"${pre_release_all[@]}"}; then
			printf '移すテストが all にありません: %s\n' "$file" >&2
			exit 1
		fi
	done
	macos_globs=$(LC_ALL=C awk '{sub(/#.*/, "")} $1 == "macos" {print $2}' tests/pre-release-tests | LC_ALL=C sort)
	[[ $macos_globs == $'tests/pr-link-no-integration-test.sh\ntests/squad-*-test.sh' ]]
)
echo 'PASS runner: 実際の一覧の all は移すテストだけ、macos は指定の 2 つの glob'

# 重みの一覧の誤りは、テストを流さず 2 で終わる。
for bad in 'tests/a-test.sh' 'tests/a-test.sh abc' 'tests/a-test.sh -5' 'tests/a-test.sh 1.5' 'tests/a-test.sh 1 2' 'tests/a-test.sh 1234567890' $'tests/a-test.sh 5\ntests/a-test.sh 6'; do
	printf '%b\n' "$bad" >"$kit/tests/test-weights"
	run_suite 2 1 tests/a-test.sh
	grep -qE '重みの一覧(の行が正しくありません|に同じファイルが 2 回あります)' "$test_dir/err"
	[[ ! -s $test_dir/out ]]
done
rm "$kit/tests/test-weights"
run_suite 2 1 tests/a-test.sh
grep -qxF '重みの一覧がありません: tests/test-weights' "$test_dir/err"
echo 'PASS runner: 重みの一覧がないか書き方が正しくなければ、テストを流さず 2 で終わる'

# 本物の重みの一覧は、すべてのテストに重みがあり、存在しないファイルがない。
weighted=$(LC_ALL=C grep -vE '^[[:space:]]*(#|$)' "$root/tests/test-weights" | LC_ALL=C awk '{print $1}' | LC_ALL=C sort)
[[ -z $(printf '%s\n' "$weighted" | LC_ALL=C uniq -d) ]]
actual=$(cd "$root" && ls tests/*-test.sh | LC_ALL=C sort)
if [[ $weighted != "$actual" ]]; then
	diff <(printf '%s\n' "$weighted") <(printf '%s\n' "$actual") >&2 || :
	echo 'tests/test-weights が tests/*-test.sh と一致しません（重みのないファイルは追記し、なくなったファイルは消す）' >&2
	false
fi
while read -r name seconds extra; do
	case $name in ''|'#'*) continue ;; esac
	[[ -f $root/$name && -z $extra && $seconds =~ ^[0-9]+$ ]]
done <"$root/tests/test-weights"
echo 'PASS runner: 重みの一覧の名前が tests/*-test.sh と一致し、重複や存在しないファイルがない'
