#!/usr/bin/env bash
# README の手動の導入手順を bash と zsh で確認する。
set -euo pipefail
source "$(dirname "$0")/install-command-fixture.sh"

new_case manual
# 手動の手順: 同じシェルで順に流すと、取り直しがなく、1 行のコマンドと同じ検証をして、同じ setup.sh が同じ引数で流れる。
manual_ext="$test_dir/manual-ext.sh"
sed '$ s|$| --extension /ext/dir|' "$test_dir/manual.sh" >"$manual_ext"
for shell in "${shells[@]}"; do
	run_script "$shell" e "$test_dir/manual.sh"
	[[ $rc == 0 ]] || fail "$shell: 手動の手順が失敗しました（${rc}）"
	[[ $(calls 'release download ') == 1 ]] || fail "$shell: 手動の手順で取得が 1 回ではありません（取り直しています）"
	grep -qx "release download $version --repo $repo_name --pattern $asset --pattern SHA256SUMS --dir .*" "$case_dir/gh.log" || fail "$shell: 手動の手順の取得が違います"
	[[ $(normalized_attestations | tr '\n' '|') == "attestation verify SHA256SUMS$specs|attestation verify $asset$specs|" ]] || fail "$shell: 手動の手順の証明を検証する引数が違います"
	grep -qxF "使うバージョン: $version" "$case_dir/out" || fail "$shell: 手動の手順がバージョンを出していません"
	grep -qxF "$asset: OK" "$case_dir/out" || fail "$shell: 手動の手順のチェックサムの照合が通っていません"
	grep -q " multica-squad-kit-$version/\$" "$case_dir/out" || fail "$shell: 一覧を出していません"
	grep -qF 'exit 0' "$case_dir/out" || fail "$shell: 展開した setup.sh を読んでいません"
	# 1 行のコマンドと同じ setup.sh が、同じ引数と同じ場所から流れる。
	[[ $(<"$case_dir/setup.log") == $'args:\n'"pwd:$case_dir" ]] || fail "$shell: 1 行のコマンドと setup.sh の流れ方が違います"
	[[ -s $case_dir/err ]] && fail "$shell: 標準エラー出力に出ています: $(<"$case_dir/err")"
	run_script "$shell" e "$manual_ext"
	[[ $rc == 0 ]] || fail "$shell: 拡張を足した手動の手順が失敗しました（${rc}）"
	[[ $(<"$case_dir/setup.log") == $'args:--extension /ext/dir\n'"pwd:$case_dir" ]] || fail "$shell: 拡張を渡した 1 行のコマンドと setup.sh の流れ方が違います"
done
echo 'PASS manual: bash と zsh で、手動の手順は取り直さず、1 行のコマンドと同じ検証をして、同じ setup.sh を同じ引数で流す'

# 手動の手順は、検証が通らなければそこで止まり、展開も実行もしない。
for shell in "${shells[@]}"; do
	GH_FAIL_ON=SHA256SUMS run_script "$shell" e "$test_dir/manual.sh"
	[[ $rc != 0 ]] || fail "$shell: SHA256SUMS の証明が通らないのに手動の手順が通りました"
	[[ $(calls 'attestation ') == 1 ]] || fail "$shell: SHA256SUMS の証明の失敗のあとに進んでいます"
	[[ ! -e $case_dir/setup.log ]] || fail "$shell: セットアップが流れています"
	GH_FAIL_ON=$asset run_script "$shell" e "$test_dir/manual.sh"
	[[ $rc != 0 ]] || fail "$shell: 配布物の証明が通らないのに手動の手順が通りました"
	[[ ! -e $case_dir/setup.log ]] || fail "$shell: セットアップが流れています"
done
cp "$assets/SHA256SUMS" "$assets/SHA256SUMS.saved"
printf '%064d  %s\n' 0 "$asset" >"$assets/SHA256SUMS"
for shell in "${shells[@]}"; do
	run_script "$shell" e "$test_dir/manual.sh"
	[[ $rc != 0 ]] || fail "$shell: チェックサムが合わないのに手動の手順が通りました"
	[[ ! -e $case_dir/setup.log ]] || fail "$shell: セットアップが流れています"
	[[ $(calls 'release download ') == 1 ]] || fail "$shell: 取り直しています"
done
mv "$assets/SHA256SUMS.saved" "$assets/SHA256SUMS"
echo 'PASS manual: 証明かチェックサムが通らないときは、そこで止まり、展開もセットアップも流さない'
