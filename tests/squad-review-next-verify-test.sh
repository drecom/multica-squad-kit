#!/usr/bin/env bash
source "$(dirname "$0")/review-next-verify-lib.sh"

section=$(awk '/^## レビュー前の検証（\{\{repository\}\}）$/ {on = 1; next} /^## / {on = 0} on' "$root/skeleton/verify-repository.md")
[[ -n $section ]] || fail 'ひな形に レビュー前の検証（{{repository}}） の見出しがない'
grep -q '^| 種類 | 検査のコマンド | 成功の基準・対象外の理由 | 例外の形と理由 |$' <<<"$section" || fail 'ひな形のレビュー前の検証の表の見出しの行が違う'
[[ $(grep -c '^| --- | --- | --- | --- |$' <<<"$section") == 1 ]] || fail 'ひな形のレビュー前の検証の表の区切り行が 1 行でない'
! grep -q '\[記入:' <<<"$section" || fail 'ひな形のレビュー前の検証の欄に [記入: がある'
[[ $(awk '/^```/ {code = !code; next} !code && /^\|/' <<<"$section" | wc -l | tr -d ' ') == 2 ]] || fail 'ひな形のレビュー前の検証の表に、見出しと区切りのほかの行がある'
echo 'PASS verify: ひな形にレビュー前の検証の欄があり、表は見出しだけで、[記入: がない'

ready
expect_mc 0 "レビュー前の検証: 通った $(url_of 9001)"
expect_no_writes
upper=$(printf '%s' "$sha" | tr 'a-f' 'A-F')
ready
expect_mc 0 "レビュー前の検証: 通った $(url_of 9001)" "$upper"
ready
set_issue_labels label-imp
expect_mc 0 "レビュー前の検証: 通った $(url_of 9001)"
echo 'PASS verify: 結果が読めて PR の差分と合うときは、通った行を返す（SHA の大文字小文字、重要のラベルに依らない）'

ready
set_skill "$(skill_content demo/project no)"
expect_mc 0 'レビュー前の検証: 定義なし'
set_skill "$(skill_content other/repo yes)"
expect_mc 0 'レビュー前の検証: 定義なし'
set_skill "$(printf '# demo-verify\n\n## `demo/project`\n\n### 結果の報告（demo/project）\n\n本文\n')"
expect_mc 0 'レビュー前の検証: 定義なし'
set_skill "$(skill_content Demo/Project yes)"
expect_mc 0 "レビュー前の検証: 通った $(url_of 9001)"
set_skill "$(skill_content demo/project yes | sed 's/対象外/[記入: 検査のコマンド]/')"
expect_stop 'レビュー前の検証の欄が未記入（demo/project）'
echo 'PASS verify: 欄がない・行がない（コードブロックの例は数えない）なら定義なし、記入の途中なら止まる'

ready
echo '[]' >"$test_dir/comments.json"
expect_stop "確認するコミットの結果がない（${sha}）"
ready
echo '[]' >"$test_dir/comments.json"
add_task_comment c1 agent claude-implementer "$stamp" $'実装を積みました\n```text\nレビュー前の検証: 通った '"$(url_of 9001)"$'\n```'
expect_stop "確認するコミットの結果がない（${sha}）"
ready
echo '[]' >"$test_dir/comments.json"
add_task_comment c1 member claude-implementer "$stamp" "レビュー前の検証: 通った $(url_of 9001)"
add_task_comment c2 agent security-reviewer "$stamp" "レビュー前の検証: 通った $(url_of 9001)"
expect_stop "確認するコミットの結果がない（${sha}）"
echo 'PASS verify: 結果の行がない、コードブロックの中だけ、実装・修正のロール以外の行しかないときは止まる'

ready
echo '[]' >"$test_dir/comments.json"
hand_comment 通った 9001 c1 claude-implementer "$stamp"
hand_comment 通った 9002 c2 claude-implementer "$later"
add_pr_comment 9002 "$viewer" "$later" "$later" "$(result_body 通った "$sha" "$base" なし)"
expect_mc 0 "レビュー前の検証: 通った $(url_of 9002)"
ready
echo '[]' >"$test_dir/comments.json"
add_task_comment c1 agent claude-implementer "$stamp" "レビュー前の検証: 通った https://github.com/demo/project/pull/8#issuecomment-9001"
expect_stop "結果を読めない $(printf 'https://github.com/demo/project/pull/8#issuecomment-9001')"
ready
echo '[]' >"$test_dir/comments.json"
add_task_comment c1 agent claude-implementer "$stamp" "レビュー前の検証: 通った 結果"
expect_stop '結果を読めない（引き継ぎの行の形が違う）'
ready
echo '[]' >"$test_dir/comments.json"
add_task_comment c1 agent claude-implementer "$stamp" $'レビュー前の検証: 通った https://github.com/demo/project/pull/7#issuecomment-9001\nレビュー前の検証: 失敗 https://github.com/demo/project/pull/7#issuecomment-9002'
expect_stop '結果を読めない（引き継ぎの行の形が違う）'
echo 'PASS verify: 引き継ぎの行は最新のコメントの 1 行で、形と PR が合わなければ止まる'

ready
echo '[]' >"$test_dir/comments.json"
echo '[]' >"$test_dir/pr-comments.json"
hand_comment 失敗
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 失敗)"
expect_stop "結果が失敗 $(url_of 9001)"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 失敗)"
expect_stop "結果を読めない $(url_of 9001)"
echo 'PASS verify: 結果が失敗なら止まり、引き継ぎの結論と結果のコメントの結論が違えば読めない'

ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$other")"
expect_stop "確認するコミットの結果がない（${sha}）"
ready
echo '[]' >"$test_dir/pr-comments.json"
add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body 通った "$sha" "$other")"
expect_stop "base が今の PR と違う $(url_of 9001)"
ready
jq --arg head "$other" '.headRefOid = $head' "$test_dir/state.json" >"$test_dir/state.next" && mv "$test_dir/state.next" "$test_dir/state.json"
expect_stop "PR の head が確認するコミットと違う（head ${other}）"
ready
jq --arg head "$other" '.headRefOid = $head' "$test_dir/state.json" >"$test_dir/state-second.json"
expect_stop '確認の間に PR が変わった'
ready
jq --arg base "$other" '.baseRefOid = $base' "$test_dir/state.json" >"$test_dir/state-second.json"
expect_stop '確認の間に PR が変わった'
echo 'PASS verify: 古いコミットの結果、base の違い、head の違い、確認の間の head・base の変化は止まる'

ready
set_reply_run handoff-1
echo '[]' >"$test_dir/pr-comments.json"
expect_mc 6 "レビュー前の検証で止めた: 引き継ぎの結果を使えない $(url_of 9001)"$'\n'"検証の停止: handoff-1 $sha"
expect_no_writes
