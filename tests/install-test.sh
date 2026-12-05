#!/usr/bin/env bash
# install.sh の検証（gh のバージョン、証明、チェックサム、一覧、--verify、引数、バージョンの省略、標準入力からの実行）と、
# 取得・展開・セットアップの流し・片付けを、スタブの gh と一時の置き場で確認する。本物の GitHub には触れない。展開した setup.sh はスタブで、受けた引数を残す。
# 表示の部品は lib/ui.sh と同じかも照らす。
set -euo pipefail
source "$(dirname "$0")/install-fixture.sh"

# 全部が合う置き場: 両方の OS で通る。証明は SHA256SUMS、配布物の順に、4 つの指定をそろえて検証する。展開も実行もしない。
new_case ok
for os in Darwin Linux; do
	FAKE_UNAME=$os run_install --verify "$version" "$assets"
	[[ $rc == 0 ]]
	grep -qF "検証が通りました: $version" "$case_dir/out"
	grep -qF '展開も実行もしていません' "$case_dir/out"
	[[ ! -s $case_dir/err ]]
	{
		echo '--version'
		expected_call "$assets/SHA256SUMS"
		expected_call "$assets/$asset"
	} >"$case_dir/expected.log"
	cmp "$case_dir/gh.log" "$case_dir/expected.log"
	no_extract
done
# 相対の置き場も使える。
run_install --verify "$version" assets
[[ $rc == 0 ]]
grep -qF -- 'attestation verify assets/SHA256SUMS ' "$case_dir/gh.log"
# 対応しない OS では、gh を呼ぶ前に止まる。
FAKE_UNAME=FreeBSD run_install --verify "$version" "$assets"
expect_stop 1 '対応するのは macOS と Linux'
[[ ! -s $case_dir/gh.log ]]

# gh のバージョン: 2.102.0 以上を数として比べ、足りない・読めないときは証明を検証せずに止まる。
new_case gh-version
for ok_out in 'gh version 2.102.0' 'gh version 2.102.1' 'gh version 2.103.0 (2026-02-01)' 'gh version 3.0.0' 'gh version 10.0.0' 'gh version 2.200.7'; do
	gh_out=$ok_out run_install --verify "$version" "$assets"
	[[ $rc == 0 ]] || {
		echo "通るはずが止まりました: $ok_out" >&2
		exit 1
	}
done
for old_out in 'gh version 2.101.9' 'gh version 2.99.0' 'gh version 2.10.0' 'gh version 1.999.0' 'gh version 2.101.99 (2026-01-01)'; do
	gh_out=$old_out run_install --verify "$version" "$assets"
	expect_stop 1 'gh のバージョンが古く'
	grep -qF '必要: 2.102.0 以上' "$case_dir/err"
	[[ $(attest_calls) == 0 ]]
done
for bad_out in '' 'unknown' 'gh version' 'gh version dev' 'gh version 2.102' 'GH version 2.102.0' 'x gh version 2.102.0'; do
	gh_out=$bad_out run_install --verify "$version" "$assets"
	expect_stop 1 'gh のバージョンを読めません'
	[[ $(attest_calls) == 0 ]]
done
# 1 行目が読めなければ、2 行目にバージョンがあっても通さない。
gh_out=$'unknown\ngh version 2.102.0' run_install --verify "$version" "$assets"
expect_stop 1 'gh のバージョンを読めません'
# gh --version が失敗しても、読めないときと同じに止まる。
GH_VERSION_FAIL=1 run_install --verify "$version" "$assets"
expect_stop 1 'gh のバージョンを読めません'
[[ $(attest_calls) == 0 ]]
# 通常の流し方（--verify なし）も、取得の前にバージョンで止まる。
gh_out='gh version 2.101.9' run_install "$version"
expect_stop 1 'gh のバージョンが古く'
! grep -q '^release ' "$case_dir/gh.log"

# 証明が通らない: SHA256SUMS の証明で止まれば、チェックサムも配布物の証明も見ない。
new_case attest-sums
GH_FAIL_ON=SHA256SUMS run_install --verify "$version" "$assets"
expect_stop 1 '証明を検証できませんでした: SHA256SUMS'
grep -qF 'stub: attestation failed' "$case_dir/err"
[[ $(attest_calls) == 1 ]]
no_extract
# 配布物の証明が通らない: SHA256SUMS の証明とチェックサムは通ったあとで止まる。
GH_FAIL_ON=$asset run_install --verify "$version" "$assets"
expect_stop 1 "証明を検証できませんでした: $asset"
[[ $(attest_calls) == 2 ]]
no_extract

# チェックサム: 配布物と SHA256SUMS の行が違えば、配布物の証明の前に止まる。
new_case sums-mismatch
write_sums "$(printf '%064d' 0)"
run_install --verify "$version" "$assets"
expect_stop 1 'チェックサムが、SHA256SUMS と違います'
[[ $(attest_calls) == 1 ]]
no_extract
# 配布物の中身を差し替えると、SHA256SUMS の行と合わなくなる。
new_case swapped
make_archive absolute "$assets/$asset.new"
mv "$assets/$asset.new" "$assets/$asset"
run_install --verify "$version" "$assets"
expect_stop 1 'チェックサムが、SHA256SUMS と違います'
# 配布物の行がない。ほかのファイル名の行や、名前が似た行は数えない。
new_case sums-missing
printf '%s  install.sh\n%s  %s.bak\n%s  x%s\n' "$(sha_of "$assets/install.sh")" "$(sha_of "$assets/$asset")" "$asset" "$(sha_of "$assets/$asset")" "$asset" >"$assets/SHA256SUMS"
run_install --verify "$version" "$assets"
expect_stop 1 "SHA256SUMS に $asset の行がありません"
# 配布物の行が 2 行ある: 同じ値でも止まる。
new_case sums-dup
sums_hash=$(sha_of "$assets/$asset")
printf '%s  %s\n%s  %s\n' "$sums_hash" "$asset" "$sums_hash" "$asset" >"$assets/SHA256SUMS"
run_install --verify "$version" "$assets"
expect_stop 1 "SHA256SUMS に $asset の行が 2 行以上あります"
# 値が 16 進 64 桁でない行は、配布物の行に数えない。
new_case sums-short
printf '%s  %s\n' 'abc123' "$asset" >"$assets/SHA256SUMS"
run_install --verify "$version" "$assets"
expect_stop 1 "SHA256SUMS に $asset の行がありません"
# 末尾の改行がない最後の行も読む。
new_case sums-nonl
printf '%s  %s' "$(sha_of "$assets/$asset")" "$asset" >"$assets/SHA256SUMS"
run_install --verify "$version" "$assets"
[[ $rc == 0 ]]

# 置き場: ないもの、ディレクトリでないもの、リンクは、証明を検証せずに止まる。
new_case place
run_install --verify "$version" "$case_dir/none"
expect_stop 1 '置き場がディレクトリではありません'
: >"$case_dir/file"
run_install --verify "$version" "$case_dir/file"
expect_stop 1 '置き場がディレクトリではありません'
mv "$assets/SHA256SUMS" "$case_dir/SHA256SUMS.keep"
run_install --verify "$version" "$assets"
expect_stop 1 '通常のファイルの SHA256SUMS がありません'
ln -s ../SHA256SUMS.keep "$assets/SHA256SUMS"
run_install --verify "$version" "$assets"
expect_stop 1 '通常のファイルの SHA256SUMS がありません'
rm "$assets/SHA256SUMS"
mv "$case_dir/SHA256SUMS.keep" "$assets/SHA256SUMS"
mv "$assets/$asset" "$case_dir/asset.keep"
run_install --verify "$version" "$assets"
expect_stop 1 "通常のファイルの $asset がありません"
ln -s ../asset.keep "$assets/$asset"
run_install --verify "$version" "$assets"
expect_stop 1 "通常のファイルの $asset がありません"
[[ $(attest_calls) == 0 ]]
# 別のバージョンの置き場: 配布物の名前が違うので止まる。
rm "$assets/$asset"
mv "$case_dir/asset.keep" "$assets/$asset"
run_install --verify v1.6.1 "$assets"
expect_stop 1 'multica-squad-kit-v1.6.1.tar.gz がありません'

# 一覧: 展開先の外へ書くもの、読み違えのおそれがあるものは、2 つの証明とチェックサムが通っても拒む。
evil_cases=(
	'absolute|絶対パスがあります'
	'dotdot|上へ出るパスがあります'
	'dotdot-end|上へ出るパスがあります'
	'prefix|の下ではないものがあります'
	'bare-file|の下ではないものがあります'
	'symlink|リンクか特殊なファイル'
	'hardlink|リンクか特殊なファイル'
	'fifo|リンクか特殊なファイル'
	'backslash|制御文字かバックスラッシュ'
	'control|制御文字かバックスラッシュ'
)
for entry in "${evil_cases[@]}"; do
	mode=${entry%%|*}
	reason=${entry#*|}
	new_case "evil-$mode" "$mode"
	run_install --verify "$version" "$assets"
	expect_stop 1 "$reason"
	[[ $(attest_calls) == 2 ]]
	no_extract
	[[ ! -e $case_dir/escape.txt ]]
done
# 名前に改行がある: 2 つの一覧のどちらかの検証で止まる。
new_case evil-newline newline
run_install --verify "$version" "$assets"
[[ $rc == 1 ]]
grep -qF 'エラー:' "$case_dir/err"
no_extract
# 配布物が tar.gz として読めない。
new_case not-tar
printf 'not a tar\n' >"$assets/$asset"
write_sums "$(sha_of "$assets/$asset")"
run_install --verify "$version" "$assets"
expect_stop 1 '配布物の一覧を読めません'

# 一覧専用の入口: 証明とチェックサムがなくても、配布物の一覧だけを検証する。
new_case listing-ok printable
rm "$assets/SHA256SUMS" "$assets/install.sh"
FAKE_UNAME=unsupported gh_out=garbage run_install --check-listing "$version" "$assets/$asset"
[[ $rc == 0 && ! -s $case_dir/err && ! -s $case_dir/gh.log ]]
grep -qF '一覧の検証が通りました' "$case_dir/out"
grep -qF '証明とチェックサムは検証していません' "$case_dir/out"
grep -qF '展開も実行もしていません' "$case_dir/out"
[[ $(tar_extracts) == 0 && ! -e $case_dir/setup.log && -z $(ls -A "$case_dir/tmp") ]]
[[ $(wc -l <"$case_dir/tar.log") -eq 2 ]]

# gh、shasum、uname のない PATH でも通る。端末も要らない。
mkdir "$test_dir/listing-bin" "$test_dir/no-tar-bin"
for tool in cat wc; do
	ln -s "$(command -v "$tool")" "$test_dir/listing-bin/$tool"
	ln -s "$(command -v "$tool")" "$test_dir/no-tar-bin/$tool"
done
ln -s "$test_dir/bin/tar" "$test_dir/listing-bin/tar"
# GNU tar は tar.gz を読むとき PATH から gzip を起こすので、gzip だけは足す。gh と shasum は置かない。
ln -s "$(command -v gzip)" "$test_dir/listing-bin/gzip"
reset_logs
rc=0
env -u BASH_ENV PATH="$test_dir/listing-bin" TAR_LOG="$case_dir/tar.log" REAL_TAR="$real_tar" \
	/bin/bash "$root/install.sh" --check-listing "$version" "$assets/$asset" \
	>"$case_dir/out" 2>"$case_dir/err" </dev/null || rc=$?
[[ $rc == 0 && ! -s $case_dir/gh.log && $(tar_extracts) == 0 && ! -e $case_dir/setup.log ]]
rc=0
env -u BASH_ENV PATH="$test_dir/no-tar-bin" /bin/bash "$root/install.sh" --check-listing "$version" "$assets/$asset" \
	>"$case_dir/out" 2>"$case_dir/err" </dev/null || rc=$?
expect_stop 1 'tar がありません'
run_stdin notty --check-listing "$version" "$assets/$asset"
[[ $rc == 0 && ! -s $case_dir/gh.log && $(tar_extracts) == 0 ]]

# 既存の拒否条件を、一覧専用の入口にも同じ配布物で当てる。
for entry in "${evil_cases[@]}"; do
	mode=${entry%%|*}
	reason=${entry#*|}
	new_case "listing-evil-$mode" "$mode"
	run_install --check-listing "$version" "$assets/$asset"
	expect_stop 1 "$reason"
	[[ ! -s $case_dir/gh.log && $(tar_extracts) == 0 && ! -e $case_dir/setup.log ]]
	no_extract
done
for mode in newline non-ascii; do
	new_case "listing-$mode" "$mode"
	run_install --check-listing "$version" "$assets/$asset"
	[[ $rc == 1 && ! -s $case_dir/gh.log && $(tar_extracts) == 0 && ! -e $case_dir/setup.log ]]
	no_extract
done
new_case listing-unreadable
printf 'not a tar\n' >"$assets/$asset"
run_install --check-listing "$version" "$assets/$asset"
expect_stop 1 '配布物の一覧を読めません'
run_install --check-listing "$version" "$assets/missing.tar.gz"
expect_stop 1 '配布物の一覧を読めません'

# tar が漢字をバイトのまま返しても、共通の一覧検査が全入口で拒む。
new_case raw-name
TAR_RAW_NAME=保-1/scene.md run_install --check-listing "$version" "$assets/$asset"
expect_stop 1 '印字できる ASCII ではない文字'
grep -qF '保-1/scene.md' "$case_dir/err"
TAR_RAW_NAME=保-1/scene.md run_install --verify "$version" "$assets"
expect_stop 1 '印字できる ASCII ではない文字'
TAR_RAW_NAME=保-1/scene.md run_install "$version"
expect_stop 1 '印字できる ASCII ではない文字'
not_run 0

# 引数の誤り: 2 で終わり、使い方を出し、gh は呼ばない。
new_case args
for args in "--verify" "--verify $version" "--verify $version $assets extra" "$version --bogus" "--bogus" "$version --extension" "$version --extension a --extension b" "$version stray"; do
	# shellcheck disable=SC2086
	run_install $args
	[[ $rc == 2 ]] || {
		echo "終了コードが 2 ではありません: $args" >&2
		exit 1
	}
	grep -qF '使い方:' "$case_dir/err"
	[[ ! -s $case_dir/gh.log ]]
done
for args in '--check-listing' "--check-listing $version" "--check-listing $version $assets/$asset extra" "--check-listing $version $assets/$asset --extension ext"; do
	# shellcheck disable=SC2086
	run_install $args
	[[ $rc == 2 && ! -s $case_dir/gh.log && ! -s $case_dir/tar.log ]]
	grep -qF '使い方:' "$case_dir/err"
done
run_install --check-listing "$version" ''
[[ $rc == 2 && ! -s $case_dir/gh.log && ! -s $case_dir/tar.log ]]
for bad in 1.6.0 v1.6 v1.6.0.1 v1.6.x 'v1.6.0 ' vv1.6.0; do
	run_install "$bad"
	[[ $rc == 2 ]] || {
		echo "終了コードが 2 ではありません: $bad" >&2
		exit 1
	}
	grep -qF 'vX.Y.Z の形' "$case_dir/err"
	run_install --verify "$bad" "$assets"
	[[ $rc == 2 ]]
	run_install --check-listing "$bad" "$assets/$asset"
	[[ $rc == 2 && ! -s $case_dir/tar.log ]]
done
run_install ''
[[ $rc == 2 ]]
run_install --verify "$version" ''
[[ $rc == 2 ]]
run_install "$version" --extension ''
[[ $rc == 2 ]]
[[ ! -s $case_dir/gh.log ]]
# --help と -h は、使い方を標準出力に出して 0 で終わる。ほかの引数を付けると 2。
for flag in --help -h; do
	run_install "$flag"
	[[ $rc == 0 ]]
	grep -qF '使い方:' "$case_dir/out"
	grep -qF -- '--verify <バージョン> <置き場>' "$case_dir/out"
	grep -qF -- '--check-listing <バージョン> <配布物>' "$case_dir/out"
	[[ ! -s $case_dir/err && ! -s $case_dir/gh.log ]]
done
run_install --help "$version"
[[ $rc == 2 ]]

# 流す: 取得、検証、展開、検証のあとで、展開した setup.sh を子のプロセスとして流し、一時の置き場を消す。
new_case run
for os in Darwin Linux; do
	FAKE_UNAME=$os run_install "$version"
	[[ $rc == 0 ]]
	[[ ! -s $case_dir/err ]]
	grep -qF "取得します: $version" "$case_dir/out"
	grep -qF 'セットアップを流します' "$case_dir/out"
	# 引数は渡さず、流した場所のまま流す。
	[[ $(cat "$case_dir/setup.log") == "args:
pwd:$case_dir" ]]
	# 取得は 1 回で、検証は取ってきたファイルに、証明は SHA256SUMS、配布物の順に行う。
	dl_dir=$(sed -n 's/.* --dir //p' "$case_dir/gh.log")
	[[ $dl_dir == "$case_dir"/tmp/*/assets && $(printf '%s\n' "$dl_dir" | wc -l) -eq 1 ]]
	{
		echo '--version'
		echo "release download $version --repo $repo_name --pattern $asset --pattern SHA256SUMS --dir $dl_dir"
		expected_call "$dl_dir/SHA256SUMS"
		expected_call "$dl_dir/$asset"
	} >"$case_dir/expected.log"
	cmp "$case_dir/gh.log" "$case_dir/expected.log"
	# 展開は 1 回で、検証した配布物を、新しい空のディレクトリへ。
	[[ $(tar_extracts) == 1 ]]
	grep -qF -- "-xzf $dl_dir/$asset -C ${dl_dir%/assets}/src" "$case_dir/tar.log"
	# 片付け: 一時の置き場は消え、置いてあった配布物はそのまま、流した場所には何も増えない。
	[[ -z $(ls -A "$case_dir/tmp") ]]
	no_extract
	[[ $(ls "$case_dir" | LC_ALL=C sort | tr '\n' ' ') == "assets err expected.log gh.log out setup.log tar.log tmp " ]]
done
# --extension は、そのまま setup.sh へ渡す（相対のまま。絶対にするのは setup.sh）。--no-checkout は渡さない。
run_install "$version" --extension ext
[[ $rc == 0 ]]
[[ $(cat "$case_dir/setup.log") == "args:--extension ext
pwd:$case_dir" ]]
run_install "$version" --extension "$case_dir/ext dir"
[[ $rc == 0 ]]
[[ $(cat "$case_dir/setup.log") == "args:--extension $case_dir/ext dir
pwd:$case_dir" ]]
[[ -z $(ls -A "$case_dir/tmp") && ! -e $case_dir/ext && ! -e "$case_dir/ext dir" ]]
# setup.sh の終了コードで終わり、成否によらず一時の置き場を消す。
for code in 1 2 7 130; do
	SETUP_EXIT=$code run_install "$version"
	[[ $rc == "$code" ]] || {
		echo "setup.sh の終了コード $code で終わっていません（${rc}）" >&2
		exit 1
	}
	[[ -e $case_dir/setup.log && -z $(ls -A "$case_dir/tmp") ]]
done
# 質問に答えられるよう、標準入力は setup.sh へ渡る。
printf 'yes\n' >"$case_dir/stdin"
INSTALL_STDIN="$case_dir/stdin" SETUP_READ=1 run_install "$version"
[[ $rc == 0 ]]
grep -qxF 'stdin:yes' "$case_dir/setup.log"
# 展開した中が読み取り専用のディレクトリでも、片付けられる。
new_case readonly-dir readonly-dir
run_install "$version"
[[ $rc == 0 ]]
[[ -z $(ls -A "$case_dir/tmp") ]]

# バージョンの省略: 最新を gh release view で 1 回だけ読み、使うバージョンとして出して、そのバージョンで取る。読み直さない。
new_case latest
run_install
[[ $rc == 0 ]]
[[ ! -s $case_dir/err ]]
grep -qxF "使うバージョン: $version" "$case_dir/out"
grep -qF "取得します: $version" "$case_dir/out"
dl_dir=$(sed -n 's/.* --dir //p' "$case_dir/gh.log")
{
	echo '--version'
	echo "release view --repo $repo_name --json tagName --jq .tagName"
	echo "release download $version --repo $repo_name --pattern $asset --pattern SHA256SUMS --dir $dl_dir"
	expected_call "$dl_dir/SHA256SUMS"
	expected_call "$dl_dir/$asset"
} >"$case_dir/expected.log"
cmp "$case_dir/gh.log" "$case_dir/expected.log"
[[ $(grep -c '^release view ' "$case_dir/gh.log") == 1 ]]
[[ $(cat "$case_dir/setup.log") == "args:
pwd:$case_dir" ]]
[[ -z $(ls -A "$case_dir/tmp") ]]
# バージョンを渡したときは、最新を読まない。
run_install "$version"
[[ $rc == 0 ]]
! grep -q '^release view ' "$case_dir/gh.log"
! grep -q '使うバージョン' "$case_dir/out"
# バージョンを省いても、--extension は setup.sh へ渡る。
run_install --extension ext
[[ $rc == 0 ]]
[[ $(cat "$case_dir/setup.log") == "args:--extension ext
pwd:$case_dir" ]]
# 最新を読めない、vX.Y.Z の形でない: 何も取らず、検証も流しもせずに 1 で止まる。
GH_LATEST_FAIL=1 run_install
expect_stop 1 '最新のバージョンを読めませんでした'
grep -qF 'stub: no release' "$case_dir/err"
grep -qF 'gh auth status' "$case_dir/err"
! grep -q '^release download ' "$case_dir/gh.log"
not_run 0
for bad_latest in '' latest v1.6 1.6.0 v1.6.0-rc1 'v1.6.0 x'; do
	GH_LATEST=$bad_latest run_install
	expect_stop 1 '最新の Release のバージョンが vX.Y.Z の形ではありません'
	! grep -q '^release download ' "$case_dir/gh.log"
	not_run 0
done
# --verify は、バージョンを省けない（最新を読まない）。
run_install --verify
[[ $rc == 2 ]]
! grep -q '^release view ' "$case_dir/gh.log"

# 取得できない: gh の出した理由と gh auth status の確認を出して 1 で止まる。検証も展開も流しもしない。取り直さない。
new_case fetch-fail
GH_DOWNLOAD_FAIL=1 run_install "$version"
expect_stop 1 "$version を取得できませんでした"
grep -qF 'stub: release not found' "$case_dir/err"
grep -qF 'gh auth status' "$case_dir/err"
[[ $(attest_calls) == 0 ]]
not_run 0
# Release に配布物がない、SHA256SUMS がない: 取れなかったものとして止まる。
mv "$assets/$asset" "$case_dir/asset.keep"
run_install "$version"
expect_stop 1 "$version を取得できませんでした"
grep -qF "no assets match the file pattern $asset" "$case_dir/err"
not_run 0
mv "$case_dir/asset.keep" "$assets/$asset"
mv "$assets/SHA256SUMS" "$case_dir/sums.keep"
run_install "$version"
expect_stop 1 "$version を取得できませんでした"
not_run 0
mv "$case_dir/sums.keep" "$assets/SHA256SUMS"
# gh が成功と言いながらファイルを置かなかったときも、検証の前に止まる。
GH_DOWNLOAD_EMPTY=1 run_install "$version"
expect_stop 1 '通常のファイルの SHA256SUMS がありません'
not_run 0

# 検証に通らないものは、展開も流しもしない（取得のあとの 5 つのどれで止まっても、一時の置き場は消える）。
new_case run-attest-sums
GH_FAIL_ON=SHA256SUMS run_install "$version"
expect_stop 1 '証明を検証できませんでした: SHA256SUMS'
[[ $(attest_calls) == 1 ]]
not_run 0
GH_FAIL_ON=$asset run_install "$version"
expect_stop 1 "証明を検証できませんでした: $asset"
[[ $(attest_calls) == 2 ]]
not_run 0
# 配布物を 1 バイト書き換える。
new_case run-tampered
printf 'x' >>"$assets/$asset"
run_install "$version"
expect_stop 1 'チェックサムが、SHA256SUMS と違います'
[[ $(attest_calls) == 1 ]]
not_run 0
# SHA256SUMS の配布物の行がない、2 行ある。
new_case run-sums-missing
printf '%s  install.sh\n' "$(sha_of "$assets/install.sh")" >"$assets/SHA256SUMS"
run_install "$version"
expect_stop 1 "SHA256SUMS に $asset の行がありません"
not_run 0
new_case run-sums-dup
sums_hash=$(sha_of "$assets/$asset")
printf '%s  %s\n%s  %s\n' "$sums_hash" "$asset" "$sums_hash" "$asset" >"$assets/SHA256SUMS"
run_install "$version"
expect_stop 1 "SHA256SUMS に $asset の行が 2 行以上あります"
not_run 0
# 絶対パス、..、別の置き場の下、リンク、特殊なファイルを含む配布物は、展開の前に拒む（展開先の外に何もできない）。
for entry in "${evil_cases[@]}"; do
	mode=${entry%%|*}
	reason=${entry#*|}
	new_case "run-evil-$mode" "$mode"
	run_install "$version"
	expect_stop 1 "$reason"
	[[ $(attest_calls) == 2 ]]
	not_run 0
	[[ ! -e $case_dir/escape.txt && ! -e $case_dir/tmp/escape.txt ]]
done
new_case run-evil-newline newline
run_install "$version"
[[ $rc == 1 ]]
not_run 0

# 展開したものの検証: 一覧の検証をすり抜けたものがあっても、流す前に止まる。
for entry in 'bad-version||VERSION が、指定したバージョン' 'no-version||VERSION がありません' 'no-setup||setup.sh がありません'; do
	mode=${entry%%||*}
	reason=${entry#*||}
	new_case "run-$mode" "$mode"
	run_install "$version"
	expect_stop 1 "$reason"
	not_run 1
done
for plant in symlink hardlink fifo; do
	new_case "run-plant-$plant"
	PLANT=$plant run_install "$version"
	[[ $rc == 1 ]]
	grep -q '^エラー: ' "$case_dir/err"
	not_run 1
done
grep -qF 'リンクか特殊なファイル' "$case_dir/err"
new_case run-plant-hardlink
PLANT=hardlink run_install "$version"
expect_stop 1 'ハードリンクのファイルがあります'
not_run 1
# 展開できない配布物（tar.gz として読めるが、展開に失敗する）は、tar のスタブで再現できないので、検証しない。

# 表示の部品は、lib/ui.sh と同じ値と同じ書き方を持つ（install.sh は lib/ui.sh を読めないので、写しを持つ）。
func_body() { awk -v n="$1" 'index($0, n "() {") == 1 { p = 1; if ($0 ~ /\}$/) { print; exit } } p { print } p && /^}$/ { exit }' "$2"; }
for fn in ui_tty ui_tty_tput ui_init ui_paint ui_line ui_error ui_warning; do
	reference="$root/lib/ui.sh"
	case $fn in ui_tty|ui_tty_tput) reference="$root/lib/terminal.sh" ;; esac
	[[ -n $(func_body "$fn" "$reference") ]]
	[[ $(func_body "$fn" "$reference") == "$(func_body "$fn" "$root/install.sh")" ]] || {
		echo "install.sh の $fn が lib/ui.sh と違います" >&2
		exit 1
	}
done
for kind in success warning error; do
	[[ -n $(grep -E "^[[:space:]]+$kind\)" "$root/lib/ui.sh") ]]
	[[ $(grep -E "^[[:space:]]+$kind\)" "$root/lib/ui.sh") == "$(grep -E "^[[:space:]]+$kind\)" "$root/install.sh")" ]] || {
		echo "install.sh の $kind の色が lib/ui.sh と違います" >&2
		exit 1
	}
done
# マークは色の有無によらず同じ文字を出す（端末ではないので、色は付かない）。
new_case ui
gh_out=garbage run_install --verify "$version" "$assets"
grep -q '^エラー: ' "$case_dir/err"
! grep -q $'\033' "$case_dir/err"
cd "$root"
! grep -nE '(declare|local|typeset) +-[a-zA-Z]*A' install.sh setup.sh lib/*.sh scripts/*.sh vm/lima.sh vm/guest/provision.sh vm/guest/verify.sh vm/guest/start-daemon vm/guest/record-server
echo 'PASS install: gh のバージョン・証明・チェックサム・一覧・--verify・引数・バージョンの省略・標準入力からの実行・取得・展開・setup.sh の流し・片付けを、スタブの gh と一時の置き場で検証した。表示の部品は lib/ui.sh と揃っている'
