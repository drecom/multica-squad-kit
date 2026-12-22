#!/usr/bin/env bash
source "$(dirname "$0")/review-next-machine-check-lib.sh"

mark() { if [[ $1 == marked ]]; then set_issue_labels label-imp; fi; }
pass_reason() { if [[ $1 == marked ]]; then printf 'マーク「重要」があるため、有効な観点をすべて頼む'; else printf '変えたファイル 1 件が対応に当たった（プロジェクト 0 件・既定 1 件）'; fi; }
expect_request_stop() {
	run
	expect_status 4
	[[ $(<"$test_dir/out") == "機械検査で止めた: $1" ]] || fail "標準出力が違う: $(<"$test_dir/out")"
	[[ $(wc -l <"$test_dir/out" | tr -d ' ') == 1 ]] || fail "標準出力が 1 行でない: $(<"$test_dir/out")"
	[[ ! -s $test_dir/err ]] || fail "標準エラーに出力がある: $(<"$test_dir/err")"
	expect_no_comment
	expect_no_writes
	[[ ! -s $test_dir/state-calls ]] || fail "状態を書いてはいけない: $(<"$test_dir/state-calls")"
}
files_reads() { grep -c 'pulls/7/files' "$test_dir/calls-gh.jsonl" || true; }

for kind in marked unmarked; do
	ready
	mark "$kind"
	echo '[]' >"$test_dir/comments.json"
	expect_request_stop "確認するコミットの結果がない（${sha}）"
done
echo 'PASS machine-check request: 結果がないときは、重要のマークの有無に依らず、投稿も監視もせず、止めた行を出して終了 4'

for kind in marked unmarked; do
	ready
	mark "$kind"
	set_files src/run.sh README.md
	expect_request_stop "対象の一覧が PR の差分と違う $(url_of 9001): src/run.sh（ほか 0 件）"
	[[ $(files_reads) == 1 ]] || fail "変えたファイルの一覧を 1 回だけ読むはず: $(files_reads)"
done
echo 'PASS machine-check request: 一覧にないファイルを変えているときは止まり、変えたファイルの一覧は 1 回だけ読む（重要は照合が読み、重要でないときは観点の選び方の一覧を使う）'

for kind in marked unmarked; do
	ready
	mark "$kind"
	expect_gate="機械検査: 通った $(url_of 9001)"
	run
	expect_request code-reviewer "$(pass_reason "$kind")"
	unset expect_gate
	[[ $(files_reads) == 1 ]] || fail "変えたファイルの一覧を 1 回だけ読むはず: $(files_reads)"
done
echo 'PASS machine-check request: 通ったときは、対象の PR の次の行に通った行を置いて投稿する'

for kind in marked unmarked; do
	ready
	mark "$kind"
	set_skill "$(skill_content demo/project no)"
	run
	expect_request code-reviewer "$(pass_reason "$kind")"
	ready
	mark "$kind"
	set_skill "$(printf '# demo-verify\n\n## `demo/project`\n\n### 結果の報告（demo/project）\n\n本文\n')"
	run
	expect_request code-reviewer "$(pass_reason "$kind")"
done
echo 'PASS machine-check request: 検証のスキルに機械検査の欄がなければ、定義なしの行を置いて投稿する'

template=$(sed -e 's/{{repository}}/demo\/project/g' -e 's/^#/##/' "$root/skeleton/verify-repository.md")
grep -q '^### 機械検査（demo/project）$' <<<"$template" || fail 'ひな形を検証のスキルに写した形に機械検査の見出しがない'
for kind in marked unmarked; do
	ready
	mark "$kind"
	set_skill "$template"
	run
	expect_request code-reviewer "$(pass_reason "$kind")"
	ready
	mark "$kind"
	set_skill "$(awk '/^```/ {code = !code} {print} !code && /^\| --- \| --- \| --- \| --- \|$/ {print "| [記入: 種類] | [記入: 検査のコマンド] | [記入: 基準] | [記入: 例外] |"}' <<<"$template")"
	expect_request_stop '機械検査の欄が未記入（demo/project）'
done
echo 'PASS machine-check request: ひな形のままの検証のスキルは定義なしで通し、表に [記入: があれば未記入として止める'

ready
jq --arg head "$other" '.headRefOid = $head' "$test_dir/state.json" >"$test_dir/state.next" && mv "$test_dir/state.next" "$test_dir/state.json"
expect_request_stop "PR の head が確認するコミットと違う（head ${other}）"
ready
touch "$test_dir/skill-fail"
run
expect_status 1
[[ ! -s $test_dir/out ]] || fail "標準出力に出してはいけない: $(<"$test_dir/out")"
grep -q '^依頼を書けません: 検証のスキルを読めない' "$test_dir/err" || fail "標準エラーが違う: $(<"$test_dir/err")"
expect_no_comment
expect_no_writes
echo 'PASS machine-check request: head が違うときは止め、読めないときは依頼を書けませんで終了 1 にして、投稿も監視もしない'
