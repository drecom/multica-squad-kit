#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/multica-guard-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/guard-bin" "$test_dir/real-bin" "$test_dir/stdin-tmp"
cp "$root/common/guard/multica" "$test_dir/guard-bin/multica"
export MULTICA_GUARD_TEST_DIR="$test_dir"
export TMPDIR="$test_dir/stdin-tmp"
export PATH="$test_dir/guard-bin:$test_dir/real-bin:$PATH"
unset SQUAD_KIT_MULTICA_CLI

cat >"$test_dir/real-bin/multica" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [[ -f $MULTICA_GUARD_TEST_DIR/comments.json && " $* " == *' issue comment list '* ]]; then
	printf '%s\0' "$@" >"$MULTICA_GUARD_TEST_DIR/comment-list-args"
	cat "$MULTICA_GUARD_TEST_DIR/comments.json"
	exit
fi
printf '%s\n' "$0" >"$MULTICA_GUARD_TEST_DIR/real-cli"
printf '%s\0' "$@" >"$MULTICA_GUARD_TEST_DIR/real-args"
cat >"$MULTICA_GUARD_TEST_DIR/real-stdin"
EOF
chmod +x "$test_dir/guard-bin/multica" "$test_dir/real-bin/multica"

unsafe='../private-secret.txt'
literal_body='1 行目\n2 行目\n'"$unsafe"
printf '1 行目\n2 行目\n%s\n' "$unsafe" >"$test_dir/body"
printf 'https://example.invalid/projects/list\nreviewer/image.png\n./setup.sh\n' >"$test_dir/allowed"
printf 'https://example.invalid/projects/list\nreviewer/image.png\n\000\377\n\n' >"$test_dir/allowed-stdin"
printf '%s\000\n' "$unsafe" >"$test_dir/binary.png"

assert_block() {
	local location=$1 input=$2 status=0
	shift 2
	rm -f -- "$test_dir/real-args" "$test_dir/real-stdin"
	multica "$@" <"$input" >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ $status == 1 && ! -e $test_dir/real-args && ! -e $test_dir/real-stdin && ! -s $test_dir/out ]]
	if ! grep -Fq "multica のガード: $location" "$test_dir/err"; then
		cat "$test_dir/err" >&2
		return 1
	fi
	grep -Fq '親をたどる記法（点 2 つのすぐあとにスラッシュ）' "$test_dir/err"
	grep -Fq '理由: 接続先の WAF が、パスをたどる攻撃に見えるこの記法を含む要求を止め、CLI は権限のエラーとして出す。' "$test_dir/err"
	grep -Fq '書き直し方: 記法を外して送り直す。リポジトリのパスはルートから、省略した URL のパスは先頭から書く。直せない出力は、記法を言葉に置き換え、置き換えたことを書き添える。' "$test_dir/err"
	if grep -Fq -e '../' -e 'private-secret.txt' "$test_dir/err"; then
		echo 'FAIL multica guard: 診断に検査した行の中身が出た' >&2
		return 1
	fi
	[[ -z $(find "$TMPDIR" -type f -print) ]]
}

assert_pass() {
	local input=$1
	shift
	rm -f -- "$test_dir/real-args" "$test_dir/real-stdin"
	printf '%s\0' "$@" >"$test_dir/expected-args"
	multica "$@" <"$input" >"$test_dir/out" 2>"$test_dir/err"
	[[ ! -s $test_dir/out && ! -s $test_dir/err ]]
	cmp "$test_dir/expected-args" "$test_dir/real-args"
	cmp "$input" "$test_dir/real-stdin"
	[[ -z $(find "$TMPDIR" -type f -print) ]]
}

for action in add update; do
	assert_block '本文の 3 行目に' /dev/null issue comment "$action" 123 --content "$(cat "$test_dir/body")"
	assert_block '本文の 1 行目に' /dev/null issue comment "$action" 123 --content="$literal_body"
	assert_block '本文の 3 行目に' /dev/null issue comment "$action" 123 --content-file="$test_dir/body"
	assert_block '本文の 3 行目に' "$test_dir/body" issue comment "$action" 123 --content-stdin=true
done
assert_block '本文の 1 行目に' /dev/null --profile issue --server-url=https://example.invalid \
	--workspace-id comment issue comment add 123 --content="$unsafe"
assert_block '本文の 1 行目に' /dev/null --profile=development issue comment add 123 --content "$unsafe"
echo 'PASS multica guard: コメントの追加と更新で、本文を渡す 3 つの形を検査する'

assert_block '本文の 1 行目に' /dev/null issue --output json comment add 123 --content "$unsafe"
assert_block '本文の 1 行目に' /dev/null --output json issue comment update 123 --content "$unsafe"
assert_block '本文の 1 行目に' /dev/null issue comment --output json add 123 --content "$unsafe"
assert_block '本文の 1 行目に' /dev/null --debug issue comment add 123 --content "$unsafe"
assert_block 'タイトルの 1 行目に' /dev/null issue --output json create --title "$unsafe"
assert_block '説明の 1 行目に' /dev/null issue --output json update 123 --description "$unsafe"
assert_block '置き換える前の文の 1 行目に' /dev/null issue --output json edit-description 123 --old "$unsafe" --new safe
assert_block '本文の 1 行目に' /dev/null issue comment add 123 --parent 456 --output json --content "$unsafe"
assert_block '本文の 1 行目に' /dev/null issue comment add 123 --steer-active --content "$unsafe"
assert_pass /dev/null issue --output json comment add 123 --content safe
echo 'PASS multica guard: サブコマンドより前の値付きフラグを飛ばして、対象のコマンドを選ぶ'

review_body=$'確認したコミット: abcdef0\n❌ reviewer: 修正が必要\n設計への指摘: なし'
printf '%s\n' "$review_body" >"$test_dir/review"
cat >"$test_dir/comments.json" <<'EOF'
[
  {"id":"round","author_type":"agent","author_id":"leader","content":"返事を待つロール: [@reviewer](mention://agent/reviewer-id)"},
  {"id":"recover","author_type":"agent","author_id":"leader","content":"レビュー結果の再報告: abc123 reviewer-id"},
  {"id":"other","author_type":"agent","author_id":"leader","content":"通常の依頼"},
  {"id":"former","author_type":"agent","author_id":"leader","content":"\u8fd4\u4e8b\u3092\u5f85\u3064\u5f79: [@reviewer](mention://agent/reviewer-id)"}
]
EOF
squad_link='[@SQUADKIT](mention://squad/squad-id)'
member_link='[@人間](mention://member/member-id)'
assert_guarded() {
	local parent=$1 input=$2
	shift 2
	rm -f -- "$test_dir/real-args" "$test_dir/comment-list-args"
	if multica --workspace-id example issue comment add 123 "--parent=$parent" "$@" <"$input" >"$test_dir/out" 2>"$test_dir/err"; then
		echo 'FAIL multica guard: メンションのない投稿を、待つロールの親へ送った' >&2
		exit 1
	fi
	[[ ! -e $test_dir/real-args ]]
	grep -Fq 'squad-review-wait report' "$test_dir/err"
	grep -Fq '1 行目でスクワッドか人間をメンションして書く' "$test_dir/err"
	[[ -z $(find "$TMPDIR" -type f -print) ]]
}
assert_unfetched_pass() {
	rm -f -- "$test_dir/comment-list-args"
	assert_pass "$@"
	[[ ! -e $test_dir/comment-list-args ]]
}
(
	export MULTICA_AGENT_ID=reviewer-id
	for parent in round recover; do
		for mode in inline file stdin; do
			input=/dev/null
			case $mode in
			inline) body=(--content "$review_body") ;;
			file) body=(--content-file "$test_dir/review") ;;
			stdin) body=(--content-stdin); input=$test_dir/review ;;
			esac
			assert_guarded "$parent" "$input" "${body[@]}"
		done
	done
	printf '%s\0' --workspace-id=example issue comment list 123 --full --output json >"$test_dir/expected-lookup"
	cmp "$test_dir/expected-lookup" "$test_dir/comment-list-args"
	for text in \
		'確認中です' \
		'質問です。次のどれですか' \
		$'/note\n'"$squad_link"' へ報告' \
		$'\n\n確認中です\n'"$squad_link" \
		'`'"$squad_link"'` を参照' \
		$'```\n'"$squad_link"$'\n```' \
		'[@reviewer](mention://agent/reviewer-id) へ' \
		'[MUL-1](mention://issue/issue-id) の件'; do
		assert_guarded round /dev/null --content "$text"
	done
	printf '失敗しました\n' >"$test_dir/failure"
	assert_guarded round "$test_dir/failure" --content-stdin
	assert_unfetched_pass /dev/null issue comment add 123 --parent round --content "$squad_link 確認中です"
	assert_unfetched_pass /dev/null issue comment add 123 --parent round --content "$member_link 確認中です"
	assert_unfetched_pass /dev/null issue comment add 123 --parent recover --content $'\n'"$squad_link"$'\n結果は送れません'
	assert_unfetched_pass /dev/null issue comment add 123 --parent round --content '`コード` '"$squad_link"
	printf '%s\n本文\n' "$squad_link" >"$test_dir/mention-file"
	assert_unfetched_pass /dev/null issue comment add 123 --parent round --content-file "$test_dir/mention-file"
	assert_unfetched_pass "$test_dir/mention-file" issue comment add 123 --parent round --content-stdin
	assert_pass /dev/null issue comment add 123 --parent other --content "$review_body"
	assert_pass /dev/null issue comment add 123 --parent former --content "$review_body"
	assert_pass /dev/null issue comment add 123 --parent other --content '確認中です'
	assert_pass /dev/null issue comment add 123 --content '確認中です'
	assert_pass /dev/null issue comment add 123 --parent missing --content '確認中です'
	assert_pass /dev/null issue comment update 123 --content "$review_body"
	SQUAD_KIT_REVIEW_REPORT_PARENT=round assert_unfetched_pass /dev/null issue comment add 123 --parent round --content "$review_body"
	SQUAD_KIT_REVIEW_REPORT_PARENT=round assert_unfetched_pass /dev/null issue comment add 123 --parent round --content '確認中です'
	SQUAD_KIT_REVIEW_REPORT_PARENT=other assert_guarded round /dev/null --content '確認中です'
	MULTICA_AGENT_ID=another assert_pass /dev/null issue comment add 123 --parent round --content "$review_body"
	(
		unset MULTICA_AGENT_ID
		assert_unfetched_pass /dev/null issue comment add 123 --parent round --content "$review_body"
	)
)
echo 'PASS multica guard: 集計する回では、1 行目にスクワッドか人間のメンションがない投稿を止める'

parentless_posts=(
	'squad-task-state:response=$(multica issue comment add "$task" --content-file "$work/note.md" --attachment "$work/old-section.md" --output json) || {'
	'squad-usage-check:multica issue comment add "$1" --content-file "$body" --output table >/dev/null || code=$?'
)

check_posts() {
	local dir=$1 file name line post known allowed
	guarded_posts=0
	while IFS= read -r -d '' file; do
		name=${file#"$dir/"}
		while IFS= read -r line; do
			[[ $line == *'issue comment add'* || $line == *'squad_cli_read issue-comment-add'* ]] || continue
			if [[ $line == *'SQUAD_KIT_REVIEW_REPORT_PARENT='* ]]; then
				guarded_posts=$((guarded_posts + 1))
				continue
			fi
			post="$name:${line#"${line%%[![:space:]]*}"}"
			allowed=
			for known in "${parentless_posts[@]}"; do
				[[ $post != "$known" ]] || allowed=1
			done
			if [[ -z $allowed ]]; then
				echo "FAIL multica guard: スクリプトの投稿に SQUAD_KIT_REVIEW_REPORT_PARENT がない: ${post}（親のない投稿なら parentless_posts に行を足す）" >&2
				exit 1
			fi
		done < <(awk '{ if (sub(/\\$/, "")) { joined = joined $0; next } print joined $0; joined = "" }' "$file")
	done < <(find "$dir" -type f -print0)
}

assert_unguarded_post() {
	local name=$1 status=0
	mkdir "$test_dir/$name"
	cat >"$test_dir/$name/squad-usage-check"
	(check_posts "$test_dir/$name") 2>"$test_dir/err" || status=$?
	if [[ $status != 1 ]] || ! grep -Fq 'SQUAD_KIT_REVIEW_REPORT_PARENT がない: squad-usage-check:' "$test_dir/err"; then
		echo "FAIL multica guard: 変数のない親付きの投稿を見逃した: $name" >&2
		exit 1
	fi
}

check_posts "$root/common/monitor"
((guarded_posts >= 5))
assert_unguarded_post other-array <<'EOF'
local -a where=("$1" --parent "$2")
multica issue comment add "${where[@]}" --content-file "$body" --output table >/dev/null || code=$?
EOF
assert_unguarded_post continued-line <<'EOF'
multica issue comment add "$1" --content-file "$body" \
	--parent "$2" --output table >/dev/null || code=$?
EOF
echo 'PASS multica guard: common/monitor の投稿は、決まった親なしの行を除き、すべて SQUAD_KIT_REVIEW_REPORT_PARENT を付ける'

for action in create update; do
	issue_args=(issue "$action")
	if [[ $action == update ]]; then issue_args+=(123); fi
	assert_block 'タイトルの 1 行目に' /dev/null "${issue_args[@]}" --title "$unsafe"
	assert_block '説明の 1 行目に' /dev/null "${issue_args[@]}" --title safe --description="$unsafe"
	assert_block '説明の 1 行目に' /dev/null "${issue_args[@]}" --title safe --description="$literal_body"
	assert_block '説明の 3 行目に' /dev/null "${issue_args[@]}" --title safe --description-file "$test_dir/body"
	assert_block '説明の 3 行目に' "$test_dir/body" "${issue_args[@]}" --title safe --description-stdin
	assert_block '添付 2 件目 body の 3 行目に' /dev/null "${issue_args[@]}" --title safe \
		--attachment "$test_dir/allowed" --attachment "$test_dir/body"
done
echo 'PASS multica guard: タスクの作成と更新で、タイトル・説明・添付を検査する'

old_advice='置き換える前の文の記法は外せないので、`issue get` で最新の説明と description_revision を取り、記法のない説明の全体を `issue update` の `--description-file` と `--description-base-revision` で送り直す。'
assert_block '置き換える前の文の 1 行目に' /dev/null issue edit-description 123 --old="$literal_body" --new safe
[[ $(tail -n 1 "$test_dir/err") == "$old_advice" ]]
assert_block '置き換える前の文の 3 行目に' /dev/null issue edit-description 123 --old-file "$test_dir/body" --new safe
[[ $(tail -n 1 "$test_dir/err") == "$old_advice" ]]
assert_block '置き換えたあとの文の 1 行目に' /dev/null issue edit-description 123 --old safe --new="$literal_body"
assert_block '置き換えたあとの文の 3 行目に' /dev/null issue edit-description 123 --old safe --new-file="$test_dir/body"
if grep -Fq "$old_advice" "$test_dir/err"; then
	echo 'FAIL multica guard: 置き換え後の文に、置き換え前の文向けの案内が出た' >&2
	exit 1
fi
assert_pass /dev/null issue edit-description 123 --old-file "$test_dir/allowed" --new ''
echo 'PASS multica guard: 説明の部分更新で置き換え前後の文を検査し、前の文で止めた場合に全体更新を案内する'

mkdir "$test_dir/other"
cp "$test_dir/allowed" "$test_dir/other/body"
assert_block '添付 2 件目 body の 3 行目に' /dev/null issue comment add 123 \
	--content safe --attachment "$test_dir/other/body" --attachment="$test_dir/body"
cp "$test_dir/body" "$test_dir/body,copy"
assert_block '添付 1 件目 body,copy の 3 行目に' /dev/null issue comment add 123 \
	--attachment "$test_dir/body,copy"
cp "$test_dir/allowed" "$test_dir/allowed,body"
(
	cd "$test_dir"
	assert_pass /dev/null issue comment add 123 --content safe --attachment allowed --attachment 'allowed,body'
	assert_pass /dev/null issue create --title safe --attachment 'allowed,body'
	assert_pass /dev/null issue update 123 --attachment 'allowed,body'
)
echo 'PASS multica guard: 添付を 1 フラグ 1 パスとして、カンマを含むファイル名を検査する'

for sample in 'docs/../README.md' '.../docs/sample.md'; do
	printf '\377%s\n' "$sample" >"$test_dir/non-utf8"
	assert_block '本文の 1 行目に' /dev/null issue comment add 123 --content "$sample"
	assert_block '添付 1 件目 non-utf8 の 1 行目に' /dev/null issue comment add 123 \
		--content safe --attachment="$test_dir/non-utf8"
done
echo 'PASS multica guard: 途中の記法も点 3 つの形も、本文と添付で送信前に止める'

printf '%s\n' "$unsafe $unsafe" "$unsafe" "$unsafe" "$unsafe" "$unsafe" "$unsafe" "$unsafe" >"$test_dir/many-lines"
assert_block '本文の 1、2、3、4、5 行目（ほか 2 件）に' /dev/null issue comment add 123 \
	--content-file "$test_dir/many-lines" --attachment "$test_dir/body"
grep -Fq '添付 1 件目 body の 3 行目に' "$test_dir/err"
[[ $(grep -c '^理由:' "$test_dir/err") == 1 && $(grep -c '^書き直し方:' "$test_dir/err") == 1 ]]
echo 'PASS multica guard: 送り先ごとに最初の 5 行を出し、残りは件数で示す'

python3 - "$test_dir" <<'PY'
from pathlib import Path
import sys

directory = Path(sys.argv[1])
chunk = 256 * 1024
body = b"\n\n" + b"a" * (chunk - 3) + b"../" + b"a" * chunk + b"../\n../"
(directory / "chunked").write_bytes(body)
(directory / "chunked-binary").write_bytes(body + b"\0")
(directory / "chunked-allowed").write_bytes(b"a" * (chunk - 2) + b"\n\n\0\xff\n")
PY
assert_block '本文の 3、4 行目に' "$test_dir/chunked" issue comment add 123 --content-stdin
assert_block '添付 1 件目 chunked の 3、4 行目に' /dev/null issue comment add 123 \
	--attachment "$test_dir/chunked"
assert_pass "$test_dir/chunked-allowed" issue comment add 123 --content-stdin \
	--attachment "$test_dir/chunked-binary"
echo 'PASS multica guard: 塊をまたぐ記法と行を数え、あとに NUL があるファイルは通す'

assert_pass "$test_dir/allowed-stdin" --profile development issue comment add 123 --content-stdin \
	--attachment "$test_dir/allowed" --attachment "$test_dir/binary.png"
assert_pass "$test_dir/allowed" issue update 123 --title '/projects/list' --description-stdin \
	--attachment "$test_dir/allowed"
assert_pass /dev/null issue comment add 123 --content "$(cat "$test_dir/allowed")" \
	--attachment "$test_dir/allowed"
assert_pass /dev/null issue comment add 123 --content-file "$test_dir/allowed"
assert_pass /dev/null issue comment add 123 --content-file "$test_dir/missing" --attachment "$test_dir/missing"
assert_pass "$test_dir/body" issue comment add 123 --content safe --content-stdin=false
assert_pass /dev/null issue create --title safe --property "Note=$unsafe"
assert_pass "$test_dir/body" issue list --content "$unsafe" --content-stdin
assert_pass "$test_dir/body" daemon start
echo 'PASS multica guard: 通す場合はすべての引数と標準入力をそのまま渡す'

mkdir "$test_dir/python-bin" "$test_dir/worktree"
MULTICA_GUARD_TEST_PYTHON=$(command -v python3)
export MULTICA_GUARD_TEST_PYTHON
cat >"$test_dir/python-bin/python3" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ $1 == -I ]]
"$MULTICA_GUARD_TEST_PYTHON" "$1" - <<'PY'
import os
import sys

assert sys.flags.isolated
assert "" not in sys.path
assert os.getcwd() not in map(os.path.realpath, sys.path)
PY
: >"$MULTICA_GUARD_TEST_DIR/python-isolated"
exec "$MULTICA_GUARD_TEST_PYTHON" "$@"
EOF
chmod +x "$test_dir/python-bin/python3"
(
	cd "$test_dir/worktree"
	export PATH="$test_dir/python-bin:$PATH" PYTHONPATH="$PWD"
	assert_pass "$test_dir/body" issue list --content "$unsafe" --content-stdin
	[[ ! -e $test_dir/python-isolated ]]
	assert_block '本文の 3 行目に' /dev/null issue comment add 123 --content-file "$test_dir/body"
	[[ -f $test_dir/python-isolated ]]
)
echo 'PASS multica guard: 対象でないコマンドは Python を起こさない'
echo 'PASS multica guard: Python の探索先に作業ディレクトリが入らない'

guard="$test_dir/guard-bin/multica"
path_cli="$test_dir/real-bin/multica"
ln -s "$guard" "$test_dir/guard-link"
for saved in "$test_dir/missing" "$test_dir/real-bin" "$test_dir/allowed" "$test_dir/guard-link"; do
	SQUAD_KIT_MULTICA_CLI="$saved" assert_pass /dev/null issue list
	[[ $(cat "$test_dir/real-cli") == "$path_cli" ]]
done
echo 'PASS multica guard: 保存した CLI が使えないかガード自身のときは PATH から選ぶ'

shell_dir="$test_dir/project shell"
daemon_cli="$test_dir/daemon tools/multica"
mkdir -p "$shell_dir" "${daemon_cli%/*}"
cp "$path_cli" "$daemon_cli"
for file in .zshenv env.sh; do
	sed -e "s|{{ALLOWED_REPOS_FILE}}|$test_dir/repos|g" \
		-e "s|{{AGENT_BIN_DIR}}|$test_dir/guard-bin|g" "$root/common/shell/$file" >"$shell_dir/$file"
done

runtime_post() {
	local mode=$1 expected_path=$2 expected_saved=$3
	shift 3
	local shell=/bin/zsh startup='' post='
		[[ $MULTICA_CLI_PATH == "$1" && ${SQUAD_KIT_MULTICA_CLI-} == "$2" ]] || exit 99
		shift 2
		"$MULTICA_CLI_PATH" "$@"
	'
	case $mode in
	claude)
		startup='export MULTICA_CLI_PATH="$MULTICA_GUARD_TEST_DAEMON_CLI"
			. "$CLAUDE_ENV_FILE" && . "$CLAUDE_ENV_FILE" || exit 99
		'
		;;
	codex-bash) shell=/bin/bash ;;
	esac
	MULTICA_CLI_PATH="$daemon_cli" MULTICA_GUARD_TEST_DAEMON_CLI="$daemon_cli" \
		CLAUDE_ENV_FILE="$shell_dir/env.sh" ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" \
		"$shell" -c "$startup$post" -- "$expected_path" "$expected_saved" "$@" \
		</dev/null >"$test_dir/out" 2>"$test_dir/err"
}

for mode in claude codex-zsh codex-bash; do
	rm -f -- "$test_dir/real-args"
	status=0
	runtime_post "$mode" "$guard" "$daemon_cli" issue comment add 123 --content "$unsafe" || status=$?
	[[ $status == 1 && ! -e $test_dir/real-args ]]
	grep -Fq '本文の 1 行目に' "$test_dir/err"
	safe_args=(issue comment add 123 --content 'safe comment')
	runtime_post "$mode" "$guard" "$daemon_cli" "${safe_args[@]}"
	[[ $(cat "$test_dir/real-cli") == "$daemon_cli" ]]
	printf '%s\0' "${safe_args[@]}" >"$test_dir/expected-args"
	cmp "$test_dir/expected-args" "$test_dir/real-args"
done
echo 'PASS multica guard: Claude と Codex の起動順で、記法を止め、安全な引数はデーモンの CLI に渡す'

mv "$guard" "$test_dir/held-guard"
for mode in claude codex-zsh codex-bash; do
	rm -f -- "$test_dir/real-args"
	runtime_post "$mode" "$daemon_cli" '' issue comment add 123 --content "$unsafe"
	[[ $(cat "$test_dir/real-cli") == "$daemon_cli" ]]
	printf '%s\0' issue comment add 123 --content "$unsafe" >"$test_dir/expected-args"
	cmp "$test_dir/expected-args" "$test_dir/real-args"
done
mv "$test_dir/held-guard" "$guard"
echo 'PASS multica guard: ガードがないときは変数を替えず、元の CLI にそのまま渡す'

status=0
PATH="$test_dir/guard-bin:/usr/bin:/bin" multica issue list >"$test_dir/out" 2>"$test_dir/err" || status=$?
[[ $status == 1 && ! -s $test_dir/out ]]
grep -Fxq 'multica のガード: 本物の multica が PATH に見つからない' "$test_dir/err"
echo 'PASS multica guard: 本物の multica が PATH にないときの診断'
