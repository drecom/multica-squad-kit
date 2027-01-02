#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
refs="$root/common/skills/squad-handoff/references"
script="$root/common/monitor/squad-review-next"
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/review-verify-procedure.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

sed -n '/^## レビュー前の検証$/,/^## 止まるときの書き方$/p' "$refs/work-check.md" >"$test_dir/writer"
sed -n '/^## レビュー前の検証で止まったとき$/,/^## 他のきっかけで起きたとき$/p' "$refs/leader-review-request.md" >"$test_dir/leader"

need() {
	local file=$1 text=$2 reader=$3
	if ! grep -qF -- "$text" "$file"; then
		echo "FAIL: ${reader}が読む「${text}」が見つかりません" >&2
		exit 1
	fi
}

[[ -s $test_dir/writer ]] || { echo 'FAIL: work-check.md に「レビュー前の検証」のセクションがありません（squad-review-next の結果の書き手が読む）' >&2; exit 1; }
[[ -s $test_dir/leader ]] || { echo 'FAIL: leader-review-request.md に「レビュー前の検証で止まったとき」のセクションがありません（リーダーが読む）' >&2; exit 1; }

for head in 'レビュー前の検証:' '確認したコミット:' 'base のコミット:' '続き:' 'レビュー前の検証の続き:' '種類ごとの扱い:' '対象の一覧:' '検出の一覧:' '検出の一覧: なし' '`+` と半角の空白 1 つ'; do
	need "$test_dir/writer" "$head" 'work-check.md の結果の書き手'
done

for head in '確認したコミット:' 'base のコミット:' 'レビュー前の検証の続き: %d/%d' '種類ごとの扱い:' '対象の一覧:' '検出の一覧:' '検出の一覧: なし'; do
	need "$script" "$head" 'work-check.md が書き手に示した行を読む squad-review-next'
done

need "$test_dir/writer" 'レビュー前の検証: <通った | 失敗> <主のコメントの URL>' '引き継ぎの行を読む squad-review-next'
need "$script" 'line.startswith("+ ")' '`+` の行を前の行につなぐ読み手として work-check.md が示した squad-review-next'
need "$script" 'r"レビュー前の検証: (通った|失敗) "' '引き継ぎの行を読む squad-review-next'
need "$script" '（引き継ぎの行の形が違う）' '引き継ぎの行を検査する squad-review-next'
need "$test_dir/writer" '種類なし（<n> ファイル）' 'work-check.md の種類ごとの扱いを読む squad-review-next'
need "$script" '種類なし（' 'work-check.md の種類ごとの扱いを読む squad-review-next'
need "$test_dir/writer" ' → ' 'work-check.md の対象の一覧を読む squad-review-next'
need "$script" ' → ' 'work-check.md の対象の一覧を読む squad-review-next'
need "$test_dir/writer" '- <パス>:-: 検査できない項目（<サブモジュール | シンボリックリンク | head にない>）' 'work-check.md の検出の行を読む squad-review-next'
need "$test_dir/writer" '種類なし' 'work-check.md の種類の欄を読む squad-review-next'

for reason in 'レビュー前の検証で止めた:' 'レビュー前の検証の欄が未記入' 'PR の head が確認するコミットと違う' '確認の間に PR が変わった' '確認するコミットの結果がない' '引き継ぎの結果を使えない' '新しい結果が引き継ぎにない' 'base が今の PR と違う' '結果が失敗' '結果を読めない' '対象の一覧が PR の差分と違う'; do
	need "$script" "$reason" 'レビュー前の検証の停止理由を出す squad-review-next'
done

need "$test_dir/leader" '検証の停止: <きっかけの ID> <確認するコミットの完全な SHA>' 'squad-review-wait の知らせを読むリーダー'
need "$test_dir/leader" 'squad-review-next failure <タスク> <きっかけの ID> --kind verify --commit <SHA>' '停止のきっかけと SHA を渡すリーダー'
need "$root/common/monitor/squad-review-wait" '検証の停止:' '停止の行を知らせに載せる squad-review-wait'
for result in '検証のやり直し' '今の head でレビューの依頼をやり直す' 'レビューの依頼を元の入口からやり直す' 'レビュー前の検証の欄の記入'; do
	need "$script" "次の依頼: $result" '検証のやり直しの行き先を返す squad-review-next'
	need "$test_dir/leader" "\`$result\`" '検証のやり直しの結果を読むリーダー'
done

for file in role-implementer.md role-fixer.md; do
	need "$refs/$file" 'work-check.md' "${file} を読む実装と修正のロール"
	need "$refs/$file" 'レビュー前の検証' "${file} を読む実装と修正のロール"
done
need "$refs/leader-review-reply.md" 'leader-review-request.md#レビュー前の検証で止まったとき' 'leader-review-reply.md を読むリーダー'
need "$refs/leader-pr-merge.md" 'レビュー前の検証で止まったとき' 'leader-pr-merge.md を読むリーダー'
need "$root/common/agents/orchestrator.md" 'leader-review-request.md' 'orchestrator.md の場面の表を読むリーダー'
need "$root/common/agents/orchestrator.md" '検証の停止:' 'orchestrator.md の場面の表を読むリーダー'
need "$test_dir/writer" 'leader-review-request.md#レビュー前の検証で止まったとき' 'work-check.md の結果の読み手のリンクをたどる人'

if [[ $(grep -c '^## レビュー前の検証$' "$refs/work-check.md") != 1 ]]; then
	echo 'FAIL: work-check.md の「レビュー前の検証」の見出しが 1 つではありません（role-implementer.md と role-fixer.md が参照する）' >&2
	exit 1
fi
if [[ $(grep -c '^## レビュー前の検証で止まったとき$' "$refs/leader-review-request.md") != 1 ]]; then
	echo 'FAIL: leader-review-request.md の「レビュー前の検証で止まったとき」の見出しが 1 つではありません（leader-review-reply.md と leader-pr-merge.md が参照する）' >&2
	exit 1
fi

need "$root/manual.md" 'work-check.md' 'manual.md を読む導入の担当'
need "$root/manual.md" '### レビュー前の検証の欄' 'manual.md を読む導入の担当'
need "$root/CHANGELOG.md" 'manual.md#レビュー前の検証の欄' 'CHANGELOG.md を読む導入の担当'

echo 'review-verify-procedure ok'
