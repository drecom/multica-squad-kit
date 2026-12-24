#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "$root/tests/project-test-lib.sh"

reset_db
TEST_STEPS=yes run
steps=$(grep -E '^  ✔ ' "$test_dir/err" | sed -E 's/^  ✔ ([^ ]+( [^ ]+)*)( {2}.*)?$/\1/' | sed -E 's/ +$//')
printf '%s\n' 共通スキルのバージョン ホストを準備 共通のラベルとスキル プロジェクトとリポジトリ 'エージェントの ID' スクワッド 指示とスキル エージェントを設定 エージェントを公開 導入の確認 タスクの起票 >"$test_dir/expected-steps"
printf '%s\n' "$steps" >"$test_dir/actual-steps"
cmp "$test_dir/expected-steps" "$test_dir/actual-steps"
! grep -qE '^エージェント[0-9 ]*[0-9]+/[0-9]+|^エージェントの(設定|公開) [0-9]+/|^許可の確認:|^スクワッドの準備|ID の準備' "$test_dir/err"
grep -qE '^  ✔ エージェントの ID +18  [0-9]+[sm]' "$test_dir/err"
grep -qE '^  ✔ エージェントを設定 +18  [0-9]+[sm]' "$test_dir/err"
grep -qE '^  ✔ エージェントを公開 +18  [0-9]+[sm]' "$test_dir/err"
echo 'PASS project-progress: 作る間の一覧は手順の行を順に出し、1 件ごとの行と文を出さず、ID・設定・公開に件数と時間を添える'

reset_db
TEST_STEPS=yes TEST_FAIL_STEP=yes TEST_RUNTIMES='[]' deny || true
grep -qF '実装のランタイムを一つ以上選んでください。' "$test_dir/err"
grep -qE '^  ✖ プロジェクトとリポジトリ  ' "$test_dir/err"
[[ $(grep -c '✖' "$test_dir/err") == 1 ]]
echo 'PASS project-progress: 手順の途中で止まると ✖ を 1 度だけ出し、同じ理由のエラーで止まる'
