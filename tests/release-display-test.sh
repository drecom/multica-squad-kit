#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/release-assertions.sh"

expect_failed_verification() {
	local name=$1
	python3 - "$case_dir/out" "$name" <<'PYVERIFY'
from pathlib import Path
import sys
lines=Path(sys.argv[1]).read_text().splitlines()
failed=[line for line in lines if line.startswith('      ✖ ')]
if sys.argv[2]:
    assert len(failed)==1 and failed[0].startswith('      ✖ '+sys.argv[2]+'  '),failed
    assert not any(line.startswith('      ✔ '+sys.argv[2]+'  ') for line in lines),lines
else:
    assert not failed,failed
assert '  ✖ 配布物を検証する' in lines
assert not any(line.startswith('✔ v1.6.0  ') for line in lines)
PYVERIFY
}

expect_verify_stop() {
	run_release "$test_dir/answer-y"
	[[ $rc == 1 ]]
	grep -qF "$1" "$case_dir/err"
	grep -qF '公開しません。下書きと配布物は残してあります。' "$case_dir/err"
	grep -qF '人が確認するまで再実行しないでください。' "$case_dir/err"
	log_lacks '^release \(edit\|delete\)'
	log_lacks '^api -X\|^api --method'
	log_lacks '^workflow run'
	[[ $(draft_flag) == true ]]
	[[ $(jq -r '.[] | select(.tag_name == "v1.6.0") | .assets | length' "$GH_RELEASES") == 4 ]]
	no_leftover
	expect_failed_verification "${2-}"
}
for file in install.sh SHA256SUMS multica-squad-kit-v1.6.0.tar.gz; do
	make_case "verify-bundle-$file"
	tag_here
	add_release true
	seed_assets
	if [[ $file == install.sh ]]; then failed_item='配布物の install.sh'; else failed_item=証明; fi
	GH_ATTEST_FAIL=$file GH_ATTEST_FAIL_WITH=bundle expect_verify_stop "証明の束で、$file の証明を検証できませんでした。" "$failed_item"
	grep -qF 'stub: attestation failed' "$case_dir/err"
done
make_case verify-nobundle
tag_here
add_release true
seed_assets
GH_ATTEST_FAIL=SHA256SUMS GH_ATTEST_FAIL_WITH=nobundle expect_verify_stop 'タグの install.sh の --verify が通りませんでした。' 'タグの install.sh'
grep -qF '証明を検証できませんでした: SHA256SUMS' "$case_dir/err"
python3 - "$case_dir/err" <<'PY'
from pathlib import Path
import re
import sys
output = Path(sys.argv[1]).read_text(encoding='utf-8')
command = re.search(r'\$ bash \S+/verify/tag-install\.sh --verify v1\.6\.0 \S+/verify/assets$', output, re.M)
assert command
guide = output.index('エラー: タグの install.sh の --verify が通りませんでした。')
assert command.end() < output.index('証明を検証できませんでした: SHA256SUMS') < guide
assert '出力 ここから' not in output
PY
grep -qxF '  ✖ 配布物を検証する' "$case_dir/out"
! grep -q '^      ✔ ' "$case_dir/out"
log_lacks '^attestation verify .* --bundle '
make_case verify-checksum
tag_here
add_release true
seed_assets sums
expect_verify_stop 'タグの install.sh の --verify が通りませんでした。' 'タグの install.sh'
grep -qF 'のチェックサムが、SHA256SUMS と違います' "$case_dir/err"
make_case verify-install-differs
tag_here
add_release true
seed_assets install
expect_verify_stop '配布物の install.sh が、タグの install.sh と違います。' '配布物の install.sh'
grep -qxF '      ✔ タグの install.sh    証明  チェックサム  tar.gz の中の一覧' "$case_dir/out"
! grep -qF '✔ 配布物の install.sh ' "$case_dir/out"
grep -qxF '  ✖ 配布物を検証する' "$case_dir/out"
make_case verify-install-sum
tag_here
add_release true
seed_assets install-sum
expect_verify_stop 'install.sh のチェックサムが、SHA256SUMS と違います。' '配布物の install.sh'
make_case verify-content
tag_here
add_release true
seed_assets content
expect_verify_stop '配布物の中身が、git archive で取り出したタグの中身と違います。' '配布物の中身'
grep -qF 'evil.txt' "$case_dir/err"
expect_failed_verification '配布物の中身'
make_case verify-download
tag_here
add_release true
seed_assets
GH_DL_FAIL=104 expect_verify_stop '配布物を取得できませんでした: multica-squad-kit-v1.6.0.sigstore.json'
make_case verify-after-workflow
GH_TAMPER=content run_release "$test_dir/answer-y"
[[ $rc == 1 ]]
grep -qF '配布物の中身が、git archive で取り出したタグの中身と違います。' "$case_dir/err"
log_lacks '^release edit'
[[ $(draft_flag) == true ]]
! grep -qF '✔ v1.6.0  ' "$case_dir/out"

make_case verify-generated-manifest
git -C "$work" rm -q MANIFEST
commit_work 'Generate MANIFEST for this tag'
tag_here
add_release true
seed_assets
run_release "$test_dir/answer-y"
[[ $rc == 0 && $(draft_flag) == false ]]
grep -qF '✔ 配布物の中身' "$case_dir/out"
no_leftover

make_case edit-fails
tag_here
add_release true
seed_assets
GH_EDIT_FAIL=1 run_release "$test_dir/answer-y"
[[ $rc == 1 ]]
grep -qF 'Release の公開に失敗しました。下書きは残してあります。' "$case_dir/err"
[[ $(draft_flag) == true ]]
rm -f "$case_dir/gh.log"
run_release "$test_dir/answer-y"
[[ $rc == 0 ]]
log_lacks '^release create'
log_lacks '^workflow run'
[[ $(log_count 'releases/assets/') == 4 ]]
log_has '^release edit v1.6.0 --repo example/kit --draft=false$'
expect_steps 4
[[ $(draft_flag) == false ]]

echo 'PASS release-display: 失敗した検証の行を表示し、公開に失敗しても下書きから再実行できる'
