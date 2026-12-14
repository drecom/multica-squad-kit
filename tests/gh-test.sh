#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
guard="$root/common/guard/gh"
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/gh-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
export GH_GUARD_TEST_DIR="$test_dir"
export SQUAD_KIT_ALLOWED_REPOS="$test_dir/allowed-repos"
printf '%s\n' example/template >"$SQUAD_KIT_ALLOWED_REPOS"
mkdir -p "$test_dir/bin"
export PATH="$test_dir/bin:$PATH"
unset SQUAD_KIT_GH_DEPENDABOT_MERGE GH_HOST

cat >"$test_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
dir=$GH_GUARD_TEST_DIR
jq -cn --args '$ARGS.positional' -- "$@" >>"$dir/calls.jsonl"
printf '%s\n' "${GH_CONFIG_DIR-unset}" >>"$dir/config-dirs"
printf '%s\n' "${GH_HOST-unset}" >>"$dir/gh-hosts"
if [[ ${*: -1} == --help ]]; then
	if [[ $# == 2 ]]; then
		case $1 in
		api | status) ;;
		*)
			[[ ! -f $dir/fail-parent ]] || exit 1
			echo "Parent help of $1 (fake)"
			echo
			echo 'USAGE'
			echo "  gh $1 <command> [flags]"
			echo
			if [[ $1 == issue ]]; then echo 'COMMANDS'; else echo 'GENERAL COMMANDS'; fi
			case $1 in
			pr) printf '  %s\n' 'create:        Create a pull request' 'list:          List pull requests' ;;
			repo) printf '  %s\n' 'list:          List repositories' 'create:        Create a repository' ;;
			attestation) printf '  %s\n' 'verify:        Verify an artifact attestation' ;;
			auth) printf '  %s\n' 'status:        Show authentication status' 'login:         Log in to a host' ;;
			*) printf '  %s\n' 'list:          List things' ;;
			esac
			echo
			if [[ $1 != issue ]]; then echo 'TARGETED COMMANDS'; fi
			case $1 in
			pr) printf '  %s\n' 'comment:       Add a comment' 'merge:         Merge a pull request' 'view:          View a pull request' ;;
			repo) printf '  %s\n' 'deploy-key:    Manage deploy keys' 'view:          View a repository' ;;
			attestation) printf '  %s\n' 'download:      Download attestations' ;;
			*) printf '  %s\n' 'view:          View a thing' ;;
			esac
			echo
			echo 'ALIAS COMMANDS'
			printf '  %s\n' "aliasonly:     Alias for \"$1 list\""
			echo
			echo 'FLAGS'
			echo '  -R, --repo [HOST/]OWNER/REPO   Select repository'
			echo
			echo 'INHERITED FLAGS'
			echo '  --help[=true|false]   Show help for command'
			echo
			exit
			;;
		esac
	fi
	[[ ! -f $dir/fail-two-word || $# != 3 ]] || exit 1
	case "$1 ${2:-}" in
	'--help ') echo 'Top-level help (fake)' ;;
	'auth status' | 'auth login')
		cat <<'HELP'
FLAGS
  -h, --hostname string   The hostname of the GitHub instance
      --show-token        Display the auth token

INHERITED FLAGS
  --help[=true|false]   Show help for command
HELP
		;;
	'attestation download' | 'repo deploy-key' | 'issue list' | 'status --help')
		cat <<'HELP'
FLAGS
  -e, --exclude strings   Comma separated list of repos to exclude

INHERITED FLAGS
  --help[=true|false]   Show help for command
HELP
		;;
	'pr merge')
		cat <<'HELP'
FLAGS
      --admin                   Use administrator privileges
      --auto                    Automatically merge
      --match-head-commit SHA   Commit SHA
  -m, --merge                   Merge commits
  -b, --body text               Commit body

INHERITED FLAGS
  -R, --repo [HOST/]OWNER/REPO   Select repository
HELP
		;;
	'pr comment')
		echo 'FLAGS'
		if [[ ! -f $dir/no-attach ]]; then
			echo "      --attach file            Attach an image or video file, in '<file>#<image alt text>' format"
		fi
		cat <<'HELP'
  -b, --body text               Comment body
  -F, --body-file file          Read body text from file (use "-" to read from standard input)

INHERITED FLAGS
  -R, --repo [HOST/]OWNER/REPO   Select repository
      --help[=true|false]        Show help for command
HELP
		;;
	'api --help' | 'api '* )
		cat <<'HELP'
FLAGS
  -X, --method string          HTTP method
  -f, --raw-field key=value    String parameter
      --input file            Request body
      --hostname string       Host
HELP
		if [[ -f $dir/bool-brackets ]]; then
			cat <<'HELP'
  -i, --include[=true|false]              Include HTTP response headers
      --paginate[=true|false]             Make additional HTTP requests
      --silent[=true|false]               Do not print the response body
HELP
		else
			cat <<'HELP'
  -i, --include                Include HTTP response headers
      --paginate               Make additional HTTP requests
      --silent                 Do not print the response body
HELP
		fi
		;;
	'pr create')
		echo 'FLAGS'
		if [[ -f $dir/bool-brackets ]]; then
			echo '  -d, --draft[=true|false]     Mark pull request as a draft'
		else
			echo '  -d, --draft                  Mark pull request as a draft'
		fi
		cat <<'HELP'
  -t, --title string            Title for the pull request

INHERITED FLAGS
  -R, --repo [HOST/]OWNER/REPO   Select repository
HELP
		;;
	*) echo "Unexpected help: $*" >&2; exit 1 ;;
	esac
	exit
fi
case "$1 ${2:-}" in
'help ') echo 'Top-level help (fake)' ;;
'repo view')
	[[ ! -f $dir/no-repo ]] || exit 1
	echo example/template
	;;
'pr view')
	[[ ! -f $dir/fail-author ]] || exit 1
	jq -r '.author | select(.is_bot == true) | .login' "$dir/pr.json"
	;;
'pr merge' | 'pr comment' | 'pr create' | 'api '* | 'attestation verify' | 'auth status')
	if [[ "$2 ${4-}" == 'graphql query=query{node(id:'* ]]; then
		[[ ! -f $dir/fail-comment ]] || exit 1
		cat "$dir/comment.json"
		exit
	fi
	jq -cn --args '$ARGS.positional' -- "$@" >>"$dir/writes.jsonl"
	echo 'mock success'
	;;
*) echo "Unexpected mock call: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$test_dir/bin/gh"

reset_calls() {
	: >"$test_dir/calls.jsonl"
	: >"$test_dir/writes.jsonl"
	: >"$test_dir/config-dirs"
	: >"$test_dir/gh-hosts"
}

allow() {
	reset_calls
	bash "$guard" "$@" >"$test_dir/output" 2>"$test_dir/error"
	jq -se --argjson expected "$(jq -cn --args '$ARGS.positional' -- "$@")" \
		'. == [$expected]' "$test_dir/writes.jsonl" >/dev/null
	[[ ! -s $test_dir/error ]]
}

block() {
	local reason=$1
	shift
	reset_calls
	if bash "$guard" "$@" >"$test_dir/output" 2>"$test_dir/error"; then
		echo "拒否されなかった: $*" >&2
		exit 1
	fi
	[[ ! -s $test_dir/writes.jsonl && ! -s $test_dir/output ]]
	grep -qF -- "$reason" "$test_dir/error"
}

printf '%s\n' '{"author":{"is_bot":true,"login":"app/dependabot"}}' >"$test_dir/pr.json"
block '専用エージェントだけ' pr merge 367 --merge --match-head-commit abc123
SQUAD_KIT_GH_DEPENDABOT_MERGE=0 block '専用エージェントだけ' pr merge 367 --merge --match-head-commit abc123
echo 'PASS merge: 環境変数なし・1 以外は拒否'

export SQUAD_KIT_GH_DEPENDABOT_MERGE=1
allow pr merge 367 --merge --match-head-commit abc123
jq -se 'any(.[]; . == ["pr", "view", "367", "--repo", "example/template",
	"--json", "author", "--jq", ".author | select(.is_bot == true) | .login"])' "$test_dir/calls.jsonl" >/dev/null
allow pr merge 367 -Rexample/template --merge --match-head-commit=abc123
allow pr merge https://github.com/example/template/pull/367 --repo example/template --merge --match-head-commit abc123
allow pr merge dependabot/go_modules/example --merge --match-head-commit abc123
allow pr merge --merge --match-head-commit abc123
jq -se 'any(.[]; .[0:4] == ["pr", "view", "--repo", "example/template"])' "$test_dir/calls.jsonl" >/dev/null
echo 'PASS merge: 番号・URL・ブランチ・省略、短い repo フラグ、SHA の = 形式を元の引数で実行'

block '--match-head-commit が必要' pr merge 367 --merge
block '--match-head-commit が必要' pr merge 367 --merge --match-head-commit=
block '--match-head-commit が必要' pr merge 367 --match-head-commit abc123 --match-head-commit=
block '値がない' pr merge 367 --match-head-commit
for flag in --admin --auto --admin=true --auto=false; do
	block 'は使えない' pr merge 367 --merge --match-head-commit abc123 "$flag"
done
block '一意に判定できない' pr merge 367 368 --merge --match-head-commit abc123
echo 'PASS merge: SHA なし・空、禁止フラグ（= 形式を含む）、複数 PR は拒否'

printf '%s\n' '{"author":{"is_bot":false,"login":"human"}}' >"$test_dir/pr.json"
block 'Dependabot 以外' pr merge 367 --merge --match-head-commit abc123
printf '%s\n' '{"author":{"is_bot":true,"login":"app/other"}}' >"$test_dir/pr.json"
block 'Dependabot 以外' pr merge 367 --merge --match-head-commit abc123
printf '%s\n' '{"author":{"is_bot":false,"login":"app/dependabot"}}' >"$test_dir/pr.json"
block 'Dependabot 以外' pr merge 367 --merge --match-head-commit abc123
printf '%s\n' '{"author":null}' >"$test_dir/pr.json"
block 'Dependabot 以外' pr merge 367 --merge --match-head-commit abc123
touch "$test_dir/fail-author"
block '作者を確認できない' pr merge 367 --merge --match-head-commit abc123
rm "$test_dir/fail-author"
echo 'PASS merge: 人間・別 bot・作者不明・取得失敗は拒否'

printf '%s\n' '{"author":{"is_bot":true,"login":"app/dependabot"}}' >"$test_dir/pr.json"
block 'への gh pr merge は止めた' pr merge https://github.com/other/repo/pull/1 --repo example/template --merge --match-head-commit abc123
block 'への gh pr merge は止めた' pr merge 367 --repo other/repo --merge --match-head-commit abc123
GH_HOST=example.com block 'github.com 以外' pr merge 367 --merge --match-head-commit abc123
echo 'PASS merge: 専用の許可があっても、URL 優先・許可先・ホストの制限を守る'

for endpoint in repos/example/template/pulls/367/merge /repos/example/template/pulls/367/merge \
	'repos/example/template/pulls/367/merge?x=1' 'repos/{owner}/{repo}/pulls/367/merge' \
	repos/example/template/pulls/367/merge/; do
	block 'API でのマージは止めた' api -X PUT "$endpoint" -f sha=abc123
done
SQUAD_KIT_GH_DEPENDABOT_MERGE=0 block 'API でのマージは止めた' api repos/example/template/pulls/367/merge --method=put --input body.json
block 'mutation は止めた' api graphql -f 'query=mutation { mergePullRequest(input: {}) { clientMutationId } }'
echo 'PASS api: マージは許可変数によらず拒否（先頭 /・query・プレースホルダー・GraphQL も含む）'

comment_fixture() {
	jq -n '{data: {node: {__typename: "IssueComment", body: "✅ demo-qa-test: 成功\n\n中身",
		createdAt: "2026-01-01T00:00:00Z", viewerDidAuthor: true, viewerCanMinimize: true,
		pullRequest: {repository: {nameWithOwner: "example/template"}, comments: {nodes: [
			{body: "❌ demo-qa-test: 失敗", createdAt: "2026-01-02T00:00:00Z"}
		]}}}}} | '"$1" >"$test_dir/comment.json"
}
minimize() { printf 'query=mutation{minimizeComment(input:{subjectId:"%s",classifier:%s}){minimizedComment{isMinimized}}}' "$1" "$2"; }
fold_query=$(minimize IC_kwDOab-c_1 OUTDATED)

comment_fixture .
allow api graphql -f "$fold_query"
jq -se 'any(.[]; .[0:3] == ["api", "graphql", "-f"] and (.[3] | startswith("query=query{node(id:\"IC_kwDOab-c_1\")")))' \
	"$test_dir/calls.jsonl" >/dev/null
allow api graphql -f 'query=mutation {
  minimizeComment(input: {subjectId: "IC_kwDOab-c_1", classifier: OUTDATED}) {
    minimizedComment { isMinimized }
  }
}'
comment_fixture '.data.node.body = "⚠️ demo-qa-test: 一部"'
allow api graphql -f "$fold_query"
echo 'PASS minimize: 同じ名前のより新しい結果がある自分の PR のコメントは OUTDATED で畳める'

comment_fixture .
for query in "${fold_query/minimizeComment(/unminimizeComment(}" "$(minimize IC_kwDOab-c_1 SPAM)" \
	"$(minimize PRRC_kwDOab OUTDATED)" "${fold_query%\}} deleteIssueComment(input:{id:\"IC_x\"}){clientMutationId}}" \
	"$fold_query mutation{mergePullRequest(input:{}){clientMutationId}}" \
	'query=mutation{updateIssueComment(input:{id:"IC_x",body:""}){clientMutationId}}'; do
	block 'mutation は止めた' api graphql -f "$query"
	[[ ! -s $test_dir/calls.jsonl ]] || ! grep -qF 'query=query{node' "$test_dir/calls.jsonl"
done
block 'ID に空白がある' api graphql -f "$(minimize 'IC_kwDO ab' OUTDATED)"
block 'ほかのフラグがある' api graphql -f "$fold_query" -f owner=example
block 'ほかのフラグがある' api graphql -f "$fold_query" --silent
block 'ほかのフラグがある' api graphql --hostname example.com -f "$fold_query"
block 'ほかのフラグがある' api graphql --method POST -f "$fold_query"
block 'query の重複指定は止めた' api graphql -f "$fold_query" -f "$fold_query"
block 'ファイル・標準入力・プレースホルダー' api graphql -f "$fold_query" --input body.json
GH_HOST=example.com block 'github.com 以外' api graphql -f "$fold_query"
echo 'PASS minimize: 解除・ほかの分類・ほかの mutation・追加のフィールドやフラグは止める'

while IFS='|' read -r filter reason; do
	comment_fixture "$filter"
	block "$reason" api graphql -f "$fold_query"
done <<'CASES'
.data.node = null|PR のコメントでない
.data.node.__typename = "PullRequestReviewComment"|PR のコメントでない
.data.node.pullRequest = null|PR のコメントでない
.data.node.pullRequest.repository.nameWithOwner = "other/repo"|other/repo への コメントを畳むこと
.data.node.viewerDidAuthor = false|この認証で書いたコメントでない
.data.node.viewerCanMinimize = false|この認証では畳めないコメント
.data.node.body = "demo-qa-test: 結果のマークがない"|1 行目が結果の形でない
.data.node.body = "見出し\n✅ demo-qa-test: 2 行目"|1 行目が結果の形でない
.data.node.pullRequest.comments.nodes = []|同じ名前のより新しい結果がない
.data.node.pullRequest.comments.nodes[0].body = "✅ demo-code-reviewer-test: 成功"|同じ名前のより新しい結果がない
.data.node.pullRequest.comments.nodes[0].createdAt = "2025-12-31T00:00:00Z"|同じ名前のより新しい結果がない
.data.node.pullRequest.comments.nodes[0].createdAt = .data.node.createdAt|同じ名前のより新しい結果がない
del(.data.node.pullRequest.comments)|コメントを読めないので止めた
CASES
printf 'not json' >"$test_dir/comment.json"
block 'コメントを読めないので止めた' api graphql -f "$fold_query"
comment_fixture .
touch "$test_dir/fail-comment"
block 'コメントを読めないので止めた' api graphql -f "$fold_query"
rm "$test_dir/fail-comment"
echo 'PASS minimize: ほかのロール・ほかの認証・許可先の外・いちばん新しい結果・読めないコメントは畳めない'

for permission in 0 1; do
	for author in '{"is_bot":true,"login":"app/dependabot"}' '{"is_bot":false,"login":"human"}'; do
		jq -n --argjson author "$author" '{author:$author}' >"$test_dir/pr.json"
		for endpoint in 'repos/example/template/pulls/367/merge#review-proof' \
			'/repos/example/template/pulls/367/merge#' \
			'repos/example/template/pulls/367/merge/#review-proof' \
			'repos/example/template/pulls/367/merge?x=1#review-proof' \
			'repos/{owner}/{repo}/pulls/367/merge#review-proof'; do
			SQUAD_KIT_GH_DEPENDABOT_MERGE=$permission block '正規化できない endpoint' api -X PUT "$endpoint" -f sha=abc123
		done
	done
done
echo 'PASS api: フラグメント付きのマージは、専用の許可や作者によらず本物の gh へ渡さない'

allow api repos/example/template/pulls/367/merge
allow api -X HEAD repos/example/template/pulls/367/merge
allow api repos/example/template/issues/367/comments -f body=test
allow pr comment 367 --body '--admin --auto --match-head-commit'
block 'への 書き込み' api -X POST repos/other/repo/issues -f title=test
echo 'PASS 既存操作: マージ済みかの取得、コメント、許可先以外への書き込みの拒否'

allow pr comment 367 --body-file body.md --attach './shot.png#説明'
allow pr comment https://github.com/example/template/pull/367 --attach shot.png
allow pr comment https://github.com/example/template/pull/367 --attach=shot.png
echo 'PASS attach: 本文ファイル・画像の説明・PR の URL・= 形式を元の引数で実行'

block 'other/repo への gh pr comment は止めた' pr comment https://github.com/other/repo/pull/1 --attach shot.png
block 'other/repo への gh pr comment は止めた' pr comment 367 --repo other/repo --attach shot.png
block '値がない' pr comment 367 --attach
echo 'PASS attach: URL・repo フラグの許可先以外と、値なしは拒否'

touch "$test_dir/no-attach"
block 'フラグの種類が分からない' pr comment 367 --attach shot.png
rm "$test_dir/no-attach"
echo 'PASS attach: 古い gh のヘルプでは拒否し、本物に書き込まない'

for form in plain brackets; do
	if [[ $form == brackets ]]; then touch "$test_dir/bool-brackets"; else rm -f "$test_dir/bool-brackets"; fi
	allow api --include --silent --paginate repos/example/template/issues/367/comments
	allow api -i repos/example/template/issues/367/comments
	allow api --include=false --paginate=true repos/example/template/issues/367/comments
	allow api --include -X POST repos/example/template/issues -f title=test
	allow pr create --draft --title test
	allow pr create -d -t test
	allow pr create --draft=false --title test
	block 'other/repo への 書き込み' api --include --hostname github.com repos/other/repo/issues -X POST -f title=test
	block 'への gh pr create は止めた' pr create --draft --repo other/repo --title test
	block '値がない' api --include -X
	block 'フラグの種類が分からない' api --unknown repos/example/template/issues
	echo "PASS bool: help が $form の形でも、bool・値を取るフラグ・許可先の判定が変わらない"
done
rm -f "$test_dir/bool-brackets"

guard_bin="$test_dir/agent's home/bin"
shell_dir="$test_dir/project shell"
mkdir -p "$guard_bin" "$shell_dir"
cp "$guard" "$guard_bin/gh"
chmod +x "$guard_bin/gh"
escaped_bin=${guard_bin//\'/\'\\\'\'}
for file in .zshenv env.sh; do
	content=$(cat "$root/common/shell/$file")
	content=${content//\{\{ALLOWED_REPOS_FILE\}\}/$SQUAD_KIT_ALLOWED_REPOS}
	content=${content//\{\{AGENT_BIN_DIR\}\}/$escaped_bin}
	printf '%s\n' "$content" >"$shell_dir/$file"
done
for shell in /bin/bash /bin/zsh; do
	reset_calls
	PATH="$test_dir/bin:$guard_bin:$PATH" ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" \
		"$shell" -c 'command -v gh' >"$test_dir/selected-gh"
	[[ $(cat "$test_dir/selected-gh") == "$guard_bin/gh" ]]
	PATH="$test_dir/bin:$guard_bin:$PATH" ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" \
		"$shell" -c 'gh api -X POST repos/example/template/issues -f title=test' >"$test_dir/output" 2>"$test_dir/error"
	jq -se 'length==1' "$test_dir/writes.jsonl" >/dev/null
	reset_calls
	if PATH="$test_dir/bin:$guard_bin:$PATH" ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" \
		"$shell" -c 'gh api -X POST repos/other/repo/issues -f title=test' >"$test_dir/output" 2>"$test_dir/error"; then
		echo "通常の $shell からの許可外の書き込みが拒否されなかった" >&2
		exit 1
	fi
	[[ ! -s $test_dir/writes.jsonl && ! -s $test_dir/output ]]
	grep -q '^gh のガード:.*other/repo.*への 書き込み' "$test_dir/error"
done
echo 'PASS PATH: 本物の gh が先でも bash・zsh の起動時にガードが先になり、許可先だけを本物へ渡す'

runtime_path="$test_dir/bin:$guard_bin:$PATH"
printf 'export PATH=%q\n' "$runtime_path" >"$test_dir/claude-snapshot.sh"
snapshot_command=$(printf 'source %q' "$test_dir/claude-snapshot.sh")
export CLAUDE_ENV_FILE="$shell_dir/env.sh"
claude_env=$(cat "$CLAUDE_ENV_FILE")
for shell in /bin/bash /bin/zsh; do
	reset_calls
	PATH="$runtime_path" ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" \
		"$shell" -c "$snapshot_command && command -v gh" >"$test_dir/selected-gh"
	[[ $(cat "$test_dir/selected-gh") == "$test_dir/bin/gh" ]]
	echo "PASS Claude PATH ($shell): env の中身なしでは snapshot が本物の gh を先に戻す"

	PATH="$runtime_path" ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" \
		"$shell" -c "$snapshot_command && $claude_env && command -v gh" >"$test_dir/selected-gh"
	[[ $(cat "$test_dir/selected-gh") == "$guard_bin/gh" ]]
	echo "PASS Claude PATH ($shell): snapshot のあとに env の中身を渡すとガードを選ぶ"

	: >"$SQUAD_KIT_ALLOWED_REPOS"
	reset_calls
	if PATH="$runtime_path" ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" \
		"$shell" -c "$snapshot_command && $claude_env && gh api -X POST repos/example/template/issues -f title=test" >"$test_dir/output" 2>"$test_dir/error"; then
		echo "Claude の順の $shell からの空の許可での書き込みが拒否されなかった" >&2
		exit 1
	fi
	[[ ! -s $test_dir/writes.jsonl && ! -s $test_dir/output ]]
	grep -q '^gh のガード:.*example/template.*への 書き込み' "$test_dir/error"
	echo "PASS Claude PATH ($shell): 空の許可ではガードの文言で拒否し、本物に書き込まない"

	printf '%s\n' example/template >"$SQUAD_KIT_ALLOWED_REPOS"
	reset_calls
	PATH="$runtime_path" ZDOTDIR="$shell_dir" BASH_ENV="$shell_dir/env.sh" \
		"$shell" -c "$snapshot_command && $claude_env && gh api -X POST repos/example/template/issues -f title=test" >"$test_dir/output" 2>"$test_dir/error"
	jq -se '. == [["api","-X","POST","repos/example/template/issues","-f","title=test"]]' "$test_dir/writes.jsonl" >/dev/null
	[[ ! -s $test_dir/error ]]
	echo "PASS Claude PATH ($shell): 許可先への書き込みを本物に 1 回だけ渡す"
done

human_dir="$test_dir/human-gh"
empty_dir="$test_dir/gh-empty"
unset_dirs() { unset GH_CONFIG_DIR SQUAD_KIT_GH_CONFIG_DIR; }
only_dir() {
	[[ -s $test_dir/config-dirs ]] || return 1
	[[ $(sort -u "$test_dir/config-dirs") == "$1" ]]
}
export SQUAD_KIT_GH_DEPENDABOT_MERGE=1
printf '%s\n' '{"author":{"is_bot":true,"login":"app/dependabot"}}' >"$test_dir/pr.json"
(
	export GH_CONFIG_DIR=$empty_dir SQUAD_KIT_GH_CONFIG_DIR=$human_dir
	allow pr comment 367 --body test
	only_dir "$human_dir"
	allow pr merge --merge --match-head-commit abc123
	only_dir "$human_dir"
	allow api -X POST repos/example/template/issues -f title=test
	only_dir "$human_dir"
)
echo 'PASS 置き場: SQUAD_KIT_GH_CONFIG_DIR があると、書き込みの実行・help・リポジトリの判定・作者の取得のすべてで本物の gh に人の置き場を渡す'

(
	unset_dirs
	export GH_CONFIG_DIR=$empty_dir
	allow pr comment 367 --body test
	only_dir "$empty_dir"
	allow pr merge --merge --match-head-commit abc123
	only_dir "$empty_dir"
)
echo 'PASS 置き場: SQUAD_KIT_GH_CONFIG_DIR がなければ、渡された GH_CONFIG_DIR のまま本物の gh を呼ぶ'

(
	unset_dirs
	allow pr comment 367 --body test
	only_dir unset
)
echo 'PASS 置き場: どちらもなければ、GH_CONFIG_DIR を設定せずに本物の gh を呼ぶ'

(
	unset_dirs
	export GH_CONFIG_DIR=$empty_dir SQUAD_KIT_GH_CONFIG_DIR=''
	allow pr comment 367 --body test
	only_dir "$empty_dir"
)
echo 'PASS 置き場: SQUAD_KIT_GH_CONFIG_DIR が空なら、ないときと同じに動く'

only_host() {
	[[ -s $test_dir/gh-hosts ]] || return 1
	[[ $(sort -u "$test_dir/gh-hosts") == "$1" ]]
}
(
	unset_dirs
	unset GH_HOST
	allow attestation verify "$test_dir/SHA256SUMS" --repo drecom/multica-squad-kit \
		--signer-workflow drecom/multica-squad-kit/.github/workflows/release.yml --cert-oidc-issuer https://token.actions.githubusercontent.com
	allow attestation verify ./asset.tar.gz --owner other --repo other/repo
	allow attestation verify ./asset.tar.gz
)
echo 'PASS attestation: 許可していないリポジトリを --repo に指す verify を、元の引数のまま本物に渡す'

(
	unset_dirs
	for value in unset empty; do
		if [[ $value == empty ]]; then export GH_HOST=''; else unset GH_HOST; fi
		allow attestation verify ./asset.tar.gz --repo other/repo
		only_host github.com
	done
	GH_HOST=github.com allow attestation verify ./asset.tar.gz --repo other/repo
	only_host github.com
)
echo 'PASS attestation: GH_HOST が未設定・空・github.com の verify は、本物に GH_HOST=github.com を渡す'

block_verify() {
	local reason=$1
	shift
	block "$reason" attestation verify "$@"
	printf 'gh のガード: %s\n' "$reason" | cmp - "$test_dir/error"
	[[ ! -s $test_dir/calls.jsonl ]]
}

for host in example.com github.example.com GITHUB.COM ' ' 'github.com '; do
	GH_HOST=$host block_verify 'gh attestation verify の GH_HOST は空か github.com にする' \
		./asset.tar.gz --repo other/repo
done
echo 'PASS attestation: GH_HOST が github.com でない verify は止め、本物の gh を呼ばない'

unset GH_HOST
for arg in oci://ghcr.io/other/image --bundle-from-oci --bundle-from-oci=true; do
	block_verify 'gh attestation verify は、OCI の参照を止めた。通常のファイルパスを使う' \
		./asset.tar.gz --repo other/repo "$arg"
done
block_verify 'gh attestation verify は、OCI の参照を止めた。通常のファイルパスを使う' \
	oci://ghcr.io/other/image --repo other/repo
block_verify 'gh attestation verify の認証先は github.com に固定するため、--hostname は使えない' \
	./asset.tar.gz --hostname example.com --repo other/repo
for arg in --hostname --hostname=example.com; do
	block_verify 'gh attestation verify の認証先は github.com に固定するため、--hostname は使えない' \
		./asset.tar.gz --repo other/repo "$arg"
done
echo 'PASS attestation: oci:// の成果物、--bundle-from-oci、--hostname（= の形も）のある verify は止め、本物の gh を呼ばない'

printf '%s\n' 'test artifact' >"$test_dir/artifact.txt"
allow attestation verify "$test_dir/artifact.txt" --repo other/repo
block_verify 'gh attestation verify は、ファイル URI を止めた。通常のファイルパスを使う' \
	"file://$test_dir/artifact.txt" --repo other/repo
echo 'PASS attestation: 通常のファイルパスは通し、ファイル URI は本物の gh を呼ぶ前に止める'

block 'は止めた' attestation download ./asset.tar.gz --repo other/repo
[[ ! -s $test_dir/calls.jsonl ]]
block 'は止めた' attestation download
[[ ! -s $test_dir/calls.jsonl ]]
block 'は止めた' attestation
[[ ! -s $test_dir/calls.jsonl ]]
block 'は止めた' attestation trusted-root
[[ ! -s $test_dir/calls.jsonl ]]
echo 'PASS attestation: verify 以外のサブコマンドと、2 語目のない attestation は止め、本物の gh を呼ばない'

calls_are() {
	printf '%s\n' "$@" | jq -es --slurpfile actual "$test_dir/calls.jsonl" '. == $actual' >/dev/null
}
help_ok() {
	reset_calls
	bash "$guard" "$@" >"$test_dir/output" 2>"$test_dir/error"
	[[ ! -s $test_dir/writes.jsonl && ! -s $test_dir/error ]]
}
unset GH_HOST

help_ok attestation --help
calls_are '["attestation","--help"]'
help_ok attestation download --help
calls_are '["attestation","--help"]' '["attestation","download","--help"]'
echo 'PASS ヘルプ: gh attestation --help と gh attestation download --help は、組み直したヘルプの呼び出しだけを本物に渡す'

touch "$test_dir/no-repo"
help_ok pr comment --help
calls_are '["pr","--help"]' '["pr","comment","--help"]'
help_ok pr create -h
calls_are '["pr","--help"]' '["pr","create","--help"]' '["pr","create","--help"]'
help_ok api --help
calls_are '["api","--help"]'
help_ok api -h
calls_are '["api","--help"]' '["api","--help"]'
help_ok pr -R other/repo --help
calls_are '["pr","--help"]'
help_ok status --help
calls_are '["status","--help"]'
rm "$test_dir/no-repo"
echo 'PASS ヘルプ: クローンの外で gh pr comment --help・gh pr create -h・gh api --help は、組み直した形だけを本物に渡す'

help_ok issue list --help
calls_are '["issue","--help"]' '["issue","list","--help"]'
echo 'PASS ヘルプ: 見出しが COMMANDS だけのセクションも、コマンドのセクションとして読む'

"$test_dir/bin/gh" pr --help >"$test_dir/parent-help"
for flag in --help -h; do
	help_ok pr nosuch "$flag"
	calls_are '["pr","--help"]'
	cmp "$test_dir/parent-help" "$test_dir/output"
	help_ok pr ls 1 --body "$flag"
	calls_are '["pr","--help"]'
	cmp "$test_dir/parent-help" "$test_dir/output"
done
echo 'PASS ヘルプ: 親のヘルプに載らない 2 語目は、--help でも -h でも本物に渡さず、親のヘルプの出力を返す'

for group in pr repo auth; do
	"$test_dir/bin/gh" "$group" --help >"$test_dir/parent-help"
	for flag in --help -h; do
		help_ok "$group" aliasonly "$flag"
		calls_are "[\"$group\",\"--help\"]"
		cmp "$test_dir/parent-help" "$test_dir/output"
	done
done
echo 'PASS ヘルプ: ALIAS COMMANDS のセクションにだけ載る 2 語目は、--help でも -h でも本物に渡さない'

touch "$test_dir/fail-parent"
for flag in --help -h; do
	block 'gh のサブコマンドを確認できないので止めた' pr comment "$flag"
	calls_are '["pr","--help"]'
	block 'gh のサブコマンドを確認できないので止めた' pr nosuch "$flag"
	calls_are '["pr","--help"]'
done
rm "$test_dir/fail-parent"
echo 'PASS ヘルプ: 親のヘルプを読めないときは、サブコマンドを確認できない文で止め、2 語目を本物に渡さない'

for value in --help -h; do
	help_ok pr comment 1 --repo other/repo --body "$value"
	if [[ $value == -h ]]; then
		calls_are '["pr","--help"]' '["pr","comment","--help"]' '["pr","comment","--help"]'
	else
		calls_are '["pr","--help"]' '["pr","comment","--help"]'
	fi
	help_ok pr comment 1 --repo other/repo --body "$value" --help
	calls_are '["pr","--help"]' '["pr","comment","--help"]'
done
help_ok pr comment 1 --repo other/repo -- --help
calls_are '["pr","--help"]' '["pr","comment","--help"]'
echo 'PASS ヘルプ: --body の値が --help か -h の gh pr comment は、許していないリポジトリでも pr --help と pr comment --help だけを本物に渡す'

allow auth status -h github.com
block 'gh auth login は止めた' auth login -h github.com
block 'gh auth login は止めた' auth login --help=true -h github.com
! grep -qF login "$test_dir/writes.jsonl"
echo 'PASS ヘルプ: gh auth status -h github.com は元の引数で通り、gh auth login -h github.com は止める'

touch "$test_dir/fail-two-word"
block 'gh のフラグを確認できないので止めた' auth status -h github.com
block 'gh のフラグを確認できないので止めた' pr create -h
[[ ! -s $test_dir/writes.jsonl ]]
rm "$test_dir/fail-two-word"
echo 'PASS ヘルプ: -h で読む 2 語のヘルプを出せないときは、フラグを確認できない文で止める'

help_ok api repos/example/template/issues --help
calls_are '["api","--help"]'
help_ok api repos/other/repo/issues -X POST -f title=x --help
calls_are '["api","--help"]'
help_ok repo deploy-key add --help
calls_are '["repo","--help"]' '["repo","deploy-key","--help"]'
help_ok repo deploy-key add -h
calls_are '["repo","--help"]' '["repo","deploy-key","--help"]' '["repo","deploy-key","--help"]'
echo 'PASS ヘルプ: gh api <エンドポイント> --help は api --help だけ、gh repo deploy-key add --help は repo --help と repo deploy-key --help だけを本物に渡す'

for command in nosuch at extension alias; do
	for flag in --help -h; do
		block 'ガードが知らないコマンドなので止めた' "$command" "$flag"
		[[ ! -s $test_dir/calls.jsonl ]]
		block 'ガードが知らないコマンドなので止めた' "$command" list "$flag"
		[[ ! -s $test_dir/calls.jsonl ]]
	done
done
echo 'PASS ヘルプ: 知らないコマンドと別名の gh at は、--help でも -h でも止め、本物の gh を呼ばない'

block 'への gh pr comment は止めた' pr comment 1 --repo other/repo --body x --help=true
help_ok --help
calls_are '["--help"]'
help_ok help
calls_are '["help"]'
echo 'PASS ヘルプ: --help=true は今の判定に回り、1 語目の --help は元の引数で通る'
if grep -nE '(declare|local|typeset) +-[a-zA-Z]*A' "$root/common/guard/gh" "$root/common/guard/git-credential" "$root/common/monitor/squad-dependabot-merge"; then
	echo 'FAIL bash 3.2: gh、git-credential、squad-dependabot-merge に連想配列がある' >&2
	exit 1
else
	[[ $? == 1 ]] || exit 1
fi
echo 'PASS bash 3.2: gh・git-credential・squad-dependabot-merge は連想配列を使わない'
