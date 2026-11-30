#!/usr/bin/env bash
# README.md の 1 行のコマンドを取り出して、bash と zsh で流し、スタブの curl・gh と一時の置き場で確認する。本物の GitHub には触れない。
# 手動の手順は tests/install-command-manual-test.sh が確認する。1 行のコマンドは、スタブの curl が返した入口（ルートの install.sh）を、擬似端末の中で流す。入口は最新のバージョンを出して取得・検証・展開し、
# セットアップは端末から答えを読む。切れた入口と端末のないときは、何も取らずに終わる。
set -euo pipefail
source "$(dirname "$0")/install-command-fixture.sh"

# 1 行のコマンド: curl が最新の Release の入口を取り、入口が最新のバージョンを出して、そのバージョンで取得・検証・展開・セットアップを流す。
new_case oneline
for shell in "${shells[@]}"; do
	run_script "$shell" c "$oneline"
	[[ $rc == 0 ]] || fail "$shell: 1 行のコマンドが失敗しました（${rc}）"
	[[ $(<"$case_dir/curl.log") == "-fsSL $curl_url" ]] || fail "$shell: curl の呼び方が違います: $(<"$case_dir/curl.log")"
	[[ $(calls 'release view ') == 1 ]] || fail "$shell: 最新のバージョンの読みが 1 回ではありません"
	[[ $(grep -c '使うバージョン: ' "$case_dir/out") == 1 ]] || fail "$shell: バージョンを 1 回出していません"
	grep -qxF "使うバージョン: $version" "$case_dir/out" || fail "$shell: 読んだバージョンを出していません"
	# バージョンを出してから、取得する。
	[[ $(grep -n '使うバージョン: ' "$case_dir/out" | head -1 | cut -d: -f1) -lt $(grep -n '取得します' "$case_dir/out" | head -1 | cut -d: -f1) ]] || fail "$shell: バージョンを出す前に取得しています"
	# 入口の取得は curl で済んでおり、gh は配布物と SHA256SUMS を 1 回だけ取る。証明は SHA256SUMS、配布物の順に、4 つの指定で検証する。
	[[ $(calls 'release download ') == 1 ]] || fail "$shell: 取得が 1 回ではありません"
	grep -qx "release download $version --repo $repo_name --pattern $asset --pattern SHA256SUMS --dir .*" "$case_dir/gh.log" || fail "$shell: 配布物の取得が違います"
	[[ $(normalized_attestations | tr '\n' '|') == "attestation verify SHA256SUMS$specs|attestation verify $asset$specs|" ]] || fail "$shell: 証明を検証する引数が違います"
	[[ $(<"$case_dir/setup.log") == $'args:\n'"pwd:$case_dir" ]] || fail "$shell: 展開した setup.sh が元の場所で引数なしで流れていません"
	[[ -s $case_dir/err ]] && fail "$shell: 標準エラー出力に出ています: $(<"$case_dir/err")"
done
echo "PASS oneline: bash と zsh の擬似端末で、curl が取った入口が最新のバージョンを出し、そのバージョンで取得・検証・展開・セットアップが流れる"

# セットアップの質問には、端末から答える（標準入力は入口を流すパイプで、答えはそこから読まれない）。
printf 'yes\n' >"$case_dir/answers"
for shell in "${shells[@]}"; do
	TTY_ANSWERS="$case_dir/answers" SETUP_READ=1 run_script "$shell" c "$oneline"
	[[ $rc == 0 ]] || fail "$shell: 答えを読むセットアップが失敗しました（${rc}）"
	grep -qxF 'stdin:yes' "$case_dir/setup.log" || fail "$shell: セットアップが端末から答えを読めていません"
done
echo 'PASS oneline: セットアップは、端末から答えを読める'

# bash -s -- のあとのバージョンと拡張は、入口へ届く。バージョンを渡したときは最新を読まず、拡張は setup.sh へ渡る。
for shell in "${shells[@]}"; do
	run_script "$shell" c "$(one_line_args "$version")"
	[[ $rc == 0 ]] || fail "$shell: バージョンを渡した 1 行のコマンドが失敗しました（${rc}）"
	[[ $(calls 'release view ') == 0 ]] || fail "$shell: 渡したのに最新を読んでいます"
	grep -qxF "取得します: $version" "$case_dir/out" || fail "$shell: 渡したバージョンで取得していません"
	[[ $(<"$case_dir/setup.log") == $'args:\n'"pwd:"* ]] || fail "$shell: バージョンだけを渡したのに setup.sh へ引数が渡っています"
	run_script "$shell" c "$(one_line_args "--extension /ext/dir")"
	[[ $rc == 0 ]] || fail "$shell: 拡張を渡した 1 行のコマンドが失敗しました（${rc}）"
	[[ $(calls 'release view ') == 1 ]] || fail "$shell: バージョンを省いたのに最新を 1 回読んでいません"
	[[ $(<"$case_dir/setup.log") == $'args:--extension /ext/dir\n'"pwd:$case_dir" ]] || fail "$shell: 展開した setup.sh が元の場所で拡張つきで流れていません"
	cp "$case_dir/setup.log" "$case_dir/setup.log.$shell.oneline-ext"
	run_script "$shell" c "$(one_line_args "$version --extension /ext/dir")"
	[[ $rc == 0 ]] || fail "$shell: バージョンと拡張を渡した 1 行のコマンドが失敗しました（${rc}）"
	[[ $(calls 'release view ') == 0 ]] || fail "$shell: バージョンを渡したのに最新を読んでいます"
	cmp "$case_dir/setup.log" "$case_dir/setup.log.$shell.oneline-ext" || fail "$shell: バージョンを足しても setup.sh の流れ方が変わっています"
done
echo 'PASS oneline: bash -s -- のあとのバージョンと拡張が届く（バージョンを渡せば最新を読まず、拡張は setup.sh へ渡る）'

# 入口が途中で切れたとき（最後の呼び出しの閉じ括弧が欠けた、関数の途中で切れた）は、何も取らず、何も流さない。curl の失敗も、何も流さない。
main_line=$(grep -n '^main() {' "$root/install.sh" | cut -d: -f1)
for shell in "${shells[@]}"; do
	CURL_MODE=trunc run_script "$shell" c "$oneline"
	[[ $rc != 0 ]] || fail "$shell: 閉じ括弧が欠けた入口が通りました"
	nothing_ran
	[[ ! -s $case_dir/out ]] || fail "$shell: 閉じ括弧が欠けた入口が何かを出しています"
	CURL_MODE=cut CURL_CUT_LINES=$((main_line + 3)) run_script "$shell" c "$oneline"
	[[ $rc != 0 ]] || fail "$shell: 関数の途中で切れた入口が通りました"
	nothing_ran
	# 最後の呼び出しの行の途中で切れても、指定したバージョンや拡張が失われて最新のバージョンへ進まない。
	CURL_MODE=mid run_script "$shell" c "$(one_line_args "$version --extension /ext/dir")"
	[[ $rc != 0 ]] || fail "$shell: 最後の行の途中で切れた入口が通りました"
	nothing_ran
	CURL_FAIL=1 run_script "$shell" c "$oneline"
	[[ $(curl_calls) == 1 ]] || fail "$shell: curl が 1 回呼ばれていません"
	grep -qF 'curl: (22)' "$case_dir/err" || fail "$shell: curl の失敗が出ていません"
	nothing_ran
done
echo 'PASS oneline: 切れた入口と curl の失敗は、何も取らず、何も流さない'

# 端末を使えないとき（端末のない CI など）は、取得の前に止まり、ファイルに取ってから流すことを出す。
for shell in "${shells[@]}"; do
	TTY_MODE=notty run_script "$shell" c "$oneline"
	[[ $rc == 1 ]] || fail "$shell: 端末がないときの終了コードが 1 ではありません（${rc}）"
	grep -qF '端末（/dev/tty）を開けません' "$case_dir/err" || fail "$shell: 端末がないことを出していません"
	grep -qF 'bash install.sh' "$case_dir/err" || fail "$shell: ファイルに取ってから流すことを出していません"
	[[ $(calls 'release ') == 0 && $(calls 'attestation ') == 0 ]] || fail "$shell: 端末がないのに取得か検証に進んでいます"
	not_started
done
echo 'PASS oneline: 端末がないときは、取得の前に止まる'

# gh のバージョン: 2.102.0 以上を数として比べ、足りない・読めないときは、必要なバージョンを出して、何も取らずに止まる。
for shell in "${shells[@]}"; do
	for ok_out in 'gh version 2.102.0' 'gh version 2.103.0 (2026-02-01)' 'gh version 3.0.0' 'gh version 10.0.0'; do
		gh_out=$ok_out run_script "$shell" c "$oneline"
		[[ $rc == 0 ]] || fail "$shell: 通るはずが止まりました: $ok_out"
	done
	for old_out in 'gh version 2.101.9' 'gh version 2.99.0' 'gh version 1.999.0' '' 'unknown' 'gh version dev'; do
		gh_out=$old_out run_script "$shell" c "$oneline"
		[[ $rc != 0 ]] || fail "$shell: 止まるはずが通りました: $old_out"
		grep -qF '2.102.0 以上' "$case_dir/err" || fail "$shell: 必要なバージョンを出していません: $old_out"
		[[ $(calls 'release ') == 0 && $(calls 'attestation ') == 0 ]] || fail "$shell: 古い gh で取得か検証に進んでいます: $old_out"
		not_started
	done
	GH_VERSION_FAIL=1 run_script "$shell" c "$oneline"
	[[ $rc != 0 ]] || fail "$shell: gh --version が失敗したのに通りました"
	grep -qF '2.102.0 以上' "$case_dir/err" || fail "$shell: gh --version の失敗で必要なバージョンを出していません"
	not_started
done
echo 'PASS oneline: gh が 2.102.0 より古いか読めないときは、必要なバージョンを出して、取得も検証も流さない'

# 失敗したらその先を流さない: 最新を読めない・形が違う、SHA256SUMS か配布物の証明が通らない。
for shell in "${shells[@]}"; do
	GH_LATEST_FAIL=1 run_script "$shell" c "$oneline"
	[[ $rc != 0 ]] || fail "$shell: 最新を読めないのに通りました"
	[[ $(calls 'release download ') == 0 ]] || fail "$shell: バージョンが決まらないのに取得しています"
	not_started
	latest='' run_script "$shell" c "$oneline"
	[[ $rc != 0 ]] || fail "$shell: バージョンが空なのに通りました"
	[[ $(calls 'release download ') == 0 ]] || fail "$shell: バージョンが空なのに取得しています"
	not_started
	GH_FAIL_ON=SHA256SUMS run_script "$shell" c "$oneline"
	[[ $rc != 0 ]] || fail "$shell: SHA256SUMS の証明が通らないのに通りました"
	grep -qF 'stub: attestation failed' "$case_dir/err" || fail "$shell: 証明の失敗が出ていません"
	[[ $(calls 'attestation ') == 1 ]] || fail "$shell: SHA256SUMS の証明の失敗のあとに進んでいます"
	setup_not_run
	GH_FAIL_ON=$asset run_script "$shell" c "$oneline"
	[[ $rc != 0 ]] || fail "$shell: 配布物の証明が通らないのに通りました"
	grep -qF "証明を検証できませんでした: $asset" "$case_dir/err" || fail "$shell: 配布物の証明の失敗が出ていません"
	setup_not_run
done
echo 'PASS oneline: 最新を読めない・証明が通らないときは、その先（展開とセットアップ）を流さない'
