#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

source "$root/tests/review-wait-test-lib.sh"

round_ts=$((now - 120))
round_time=$(jq -nr --argjson ts "$round_ts" '$ts | todateiso8601')
both='result:a:r1:5 result:b:r2:6'
own_record='decide:a:posted-2:90'

cat >"$test_dir/expected-error" <<'EOF'
multica のガード: 本文の 3 行目に、親をたどる記法（点 2 つのすぐあとにスラッシュ）があるため、送らずに止めた。
理由: 接続先の WAF が、パスをたどる攻撃に見えるこの記法を含む要求を止め、CLI は権限のエラーとして出す。
書き直し方: 記法を外して送り直す。リポジトリのパスはルートから、省略した URL のパスは先頭から書く。直せない出力は、記法を言葉に置き換え、置き換えたことを書き添える。
EOF
for line in '検証の出力: docs/../README.md' '返事の回: docs/../README.md'; do
	reset_calls
	build_comments $both >"$test_dir/comments.json"
	printf '%s\n' '確認したコミット: example' '確認したこと:' "$line" >"$test_dir/blocked.md"
	status=0
	bash "$script" report test-issue trigger "$test_dir/blocked.md" >"$test_dir/output" 2>"$test_dir/error" || status=$?
	[[ $status == 1 && ! -s $test_dir/output && ! -s $test_dir/calls.jsonl ]]
	cmp "$test_dir/expected-error" "$test_dir/error"
done
echo 'PASS report: 投稿を止め、元のファイルの 3 行目とガードと同じ理由・書き直し方を出す'

for failure in stderr empty long exit3; do
	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record >"$test_dir/comments.json"
	echo 1 >"$test_dir/decide-status"
	case $failure in
	stderr) printf '途中の経過\n次の依頼を書けません: コメントの投稿に失敗した\n\n' >"$test_dir/decide-err"; expect='コメントの投稿に失敗した' ;;
	empty) expect='squad-review-next decide が 1 で終わった' ;;
	long) expect=$(python3 -I -c 'print("あ" * 400)')
		printf '次の依頼を書けません: %s\n' "$expect" >"$test_dir/decide-err" ;;
	exit3) echo 3 >"$test_dir/decide-status"; printf '別の出力\n' >"$test_dir/decide-out"; expect='squad-review-next decide が 3 で終わった' ;;
	esac
	bash "$script" report test-issue round "$test_dir/result.md"
	if [[ $failure == long ]]; then
		jq -sj '.[2].body' "$test_dir/posted.jsonl" | "$root/common/monitor/squad-card" count -
		grep -qxF "$expect" "$test_dir/posted-attachment-3.txt"
	else
		jq -s -e --arg reason "$expect" '.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 返事がそろいました。\n次の依頼を決められません: " + $reason + "\n\n")' "$test_dir/posted.jsonl" >/dev/null
	fi
done
echo 'PASS report: 決める実行が失敗したときは、標準エラーの最後の行か終了コードを理由にして知らせる'

verify_marker='検証の停止: r2 0123456789012345678901234567890123456789'
verify_reason='レビュー前の検証で止めた: 確認するコミットの結果がない（abc123）'
for shape in valid long absent multiple malformed; do
	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record >"$test_dir/comments.json"
	echo 6 >"$test_dir/decide-status"
	case $shape in
	valid) printf '%s\n%s\n' "$verify_reason" "$verify_marker" ;;
	long) printf '%s%s\n%s\n' "$verify_reason" "$(printf 'あ%.0s' $(seq 1 400))" "$verify_marker" ;;
	absent) printf '%s\n' "$verify_reason" ;;
	multiple) printf '%s\n%s\n%s\n' "$verify_reason" "$verify_marker" "$verify_marker" ;;
	malformed) printf '%s\n%s\n' "$verify_reason" '検証の停止: r2 abc123' ;;
	esac >"$test_dir/decide-out"
	bash "$script" report test-issue round "$test_dir/result.md"
	body=$(jq -sr '.[2].body' "$test_dir/posted.jsonl")
	case $shape in
	valid | long)
		grep -qxF "$verify_marker" <<<"$body"
		grep -qxF "$verify_marker" "$test_dir/posted-attachment-3.txt"
		[[ $shape != long || $body == *'理由は添付を読んでください'* ]] ;;
	*)
		[[ $body == *'検証の停止の行を読めない'* ]]
		! grep -q '^検証の停止:' <<<"$body"
		! grep -q '^検証の停止:' "$test_dir/posted-attachment-3.txt" ;;
	esac
done
echo 'PASS report: 検証で止まった理由と一意で正しいきっかけ・SHA を本文と添付に残す'

for shape in japanese mixed invalid; do
	case $shape in
	japanese) printf '次の依頼を書けません: %s\n' "$(printf 'あ%.0s' $(seq 1 400))" >"$test_dir/decide-err.src"
		expect=$(python3 -I -c 'print("あ" * 400, end="")') ;;
	mixed) printf '次の依頼を書けません: 理由: %s\n' "$(printf 'あ%.0s' $(seq 1 400))" >"$test_dir/decide-err.src"
		expect=$(python3 -I -c 'print("理由: " + "あ" * 400, end="")') ;;
	invalid) { printf '次の依頼を書けません: 理由: '; printf '\377\376'; printf 'あ%.0s' $(seq 1 400); printf '\n'; } >"$test_dir/decide-err.src"
		expect=$(python3 -I -c 'print("理由: \ufffd\ufffd" + "あ" * 400, end="")') ;;
	esac
	for locale in C C.UTF-8 en_US.UTF-8; do
		reset_calls
		build_comments $both >"$test_dir/comments.1.json"
		cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
		build_comments $both $own_record >"$test_dir/comments.json"
		echo 1 >"$test_dir/decide-status"
		cp "$test_dir/decide-err.src" "$test_dir/decide-err"
		LC_ALL=$locale bash "$script" report test-issue round "$test_dir/result.md"
		jq -s -j '.[2].body' "$test_dir/posted.jsonl" >"$test_dir/body.$shape.$locale"
		"$root/common/monitor/squad-card" count - <"$test_dir/body.$shape.$locale"
		grep -qxF '成果物: 添付 orchestrator-review-stop.txt' "$test_dir/body.$shape.$locale"
		grep -qxF '次の依頼を決められません。理由は添付を読んでください。' "$test_dir/body.$shape.$locale"
		head -n 1 "$test_dir/posted-attachment-3.txt" | grep -qxF "$expect"
		grep -qxF '返したロール:' "$test_dir/posted-attachment-3.txt"
	done
	cmp "$test_dir/body.$shape.C" "$test_dir/body.$shape.C.UTF-8"
	cmp "$test_dir/body.$shape.C" "$test_dir/body.$shape.en_US.UTF-8"
done
echo 'PASS report: 長い理由は添付で全文を届け、C と UTF-8 のロケールで同じ 300 字以内の本文になる'

overlap="重なった診断: squad-review-next diagnose test-issue auto abc auto auto --round round sign same-error '$(printf 'あ%.0s' {1..320})'"
for shape in short long; do
	reset_calls
	build_comments $both >"$test_dir/comments.1.json"
	cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
	build_comments $both $own_record >"$test_dir/comments.json"
	echo 3 >"$test_dir/decide-status"
	reason=テスト
	shown='次の依頼を決められません: テスト'
	if [[ $shape == long ]]; then
		reason=$(printf 'あ%.0s' {1..400})
		shown='次の依頼を決められません。理由は添付を読んでください。'
	fi
	printf '次の依頼を決められません: %s\n%s\n返事の一覧:\n- 一覧の行\n' "$reason" "$overlap" >"$test_dir/decide-out"
	bash "$script" report test-issue round "$test_dir/result.md"
	jq -s -j '.[2].body' "$test_dir/posted.jsonl" >"$test_dir/body.overlap"
	[[ $(sed -n 2p "$test_dir/body.overlap") == "$shown" && $(sed -n 3p "$test_dir/body.overlap") == "$overlap" ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認: $(<"$test_dir/body.overlap")" >&2; exit 1; }
	[[ $(sed -n 2p "$test_dir/posted-attachment-3.txt") == "$overlap" ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
	"$root/common/monitor/squad-card" count - <"$test_dir/body.overlap"
done
echo 'PASS report: 重なった診断の行は、理由の次の行と添付にそのまま載り、長い理由でも残る'

reset_calls
build_comments $both >"$test_dir/comments.1.json"
cp "$test_dir/comments.1.json" "$test_dir/comments.2.json"
build_comments $both $own_record >"$test_dir/comments.json"
printf '次の依頼: 修正\n' >"$test_dir/decide-out"
bash "$script" report test-issue round "$test_dir/result.md"
[[ $(posted_ready_count) == 0 && $(jq -s length "$test_dir/posted.jsonl") == 2 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS report: 決めて書けたときは知らせを書かない'

reset_calls
printf '[]' >"$test_dir/comments.json"
if bash "$script" report test-issue round "$test_dir/result.md" 2>"$test_dir/error"; then exit 1; fi
[[ ! -s $test_dir/posted.jsonl && -z $(slept) && -z $(decide_calls) ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
echo 'PASS report: 回がなければ投稿しない'

chain_comments() {
	local hops=$1 leader=${2:-orchestrator}
	jq -n --slurpfile comment "$test_dir/comment-prototype.json" --arg a "$a" --arg b "$b" --arg leader "$leader" --argjson ts "$round_ts" --argjson hops "$hops" '
		def waited: "返事を待つロール: [@review](mention://agent/" + $a + ") [@qa](mention://agent/" + $b + ")";
		def at($n): ($ts - 3600 + $n) | todateiso8601;
		def round($id; $author; $n; $content): $comment[0] + {id: $id, author_type: "agent", author_id: $author, created_at: at($n), content: $content};
		[round("r0"; $leader; 0; waited + "\n観点: qa（テスト）")]
		+ [range(0; $hops) as $k
			| round("d\($k)"; $a; 10 * $k + 5; "/note\n返事の待ち: 次の依頼を決めます"),
			round("r\($k + 1)"; $a; 10 * $k + 10; "コミットが合わず頼み直すロール: qa\n前の回: r\($k)\n" + waited)]
		+ [$comment[0] + {id: "x1", author_type: "agent", author_id: $a, created_at: (($ts + 5) | todateiso8601), content: ("result\n返事の回: r\($hops)")},
			$comment[0] + {id: "x2", author_type: "agent", author_id: $b, created_at: (($ts + 6) | todateiso8601), content: ("result\n返事の回: r\($hops)")}]'
}
for hops in 1 10; do
	reset_calls
	chain_comments "$hops" >"$test_dir/comments.json"
	echo 3 >"$test_dir/decide-status"
	printf '次の依頼を決められません: テスト\n' >"$test_dir/decide-out"
	jq --slurpfile comment "$test_dir/comment-prototype.json" --arg a "$a" --argjson ts "$round_ts" \
		'. + [$comment[0] + {id: "posted-2", author_type: "agent", author_id: $a, created_at: (($ts + 90) | todateiso8601), content: "/note\n返事の待ち: 次の依頼を決めます"}]' \
		"$test_dir/comments.json" >"$test_dir/comments.tmp"
	cp "$test_dir/comments.json" "$test_dir/comments.1.json"
	cp "$test_dir/comments.json" "$test_dir/comments.2.json"
	mv "$test_dir/comments.tmp" "$test_dir/comments.json"
	bash "$script" report test-issue "r$hops" "$test_dir/result.md"
	jq -s -e --arg round "r$hops" '.[0].body | endswith("返事の回: " + $round + "\n")' "$test_dir/posted.jsonl" >/dev/null
	jq -s -e '.[2].body | startswith("[@demo-squad](mention://squad/squad-test) 返事がそろいました。\n")' "$test_dir/posted.jsonl" >/dev/null
done
echo 'PASS report: ロールが書いた回は、前の回を 10 回までたどり、リーダーが書いた回のスクワッドで知らせる'
reset_calls
chain_comments 3 not-a-leader >"$test_dir/comments.json"
if bash "$script" report test-issue round "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error"; then exit 1; fi
[[ ! -s $test_dir/output && $(<"$test_dir/error") == '返事を待つロールの登録がありません'* ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
[[ ! -s $test_dir/posted.jsonl && -z $(slept) && -z $(decide_calls) && $(list_count) == 1 ]] || { echo "失敗: ${0##*/} の $LINENO 行目の確認" >&2; exit 1; }
reset_calls
chain_comments 11 >"$test_dir/comments.json"
bash "$script" report test-issue r10 "$test_dir/result.md" >"$test_dir/output" 2>"$test_dir/error" || true
jq -s -e '.[0].body | endswith("返事の回: r10\n")' "$test_dir/posted.jsonl" >/dev/null
echo 'PASS report: 前の回を 10 回たどってもリーダーの回に着かない回は認めず、結果を紐付けない'
