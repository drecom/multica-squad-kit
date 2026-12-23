source "$(dirname "$0")/review-next-test-lib.sh"

base=89abcdef0123456789abcdef0123456789abcdef
other=fedcba9876543210fedcba9876543210fedcba98
stamp=2026-12-01T00:00:00Z
later=2026-12-01T00:10:00Z
viewer=$(fixture gh-viewer | jq -r .login)

url_of() { printf 'https://github.com/demo/project/pull/7#issuecomment-%s' "$1"; }

skill_content() {
	local repo=${1:-demo/project} rows=${2:-yes}
	printf '# demo-verify\n\n## `%s`\n\n### レビュー前の検証（%s）\n\n| 種類 | 検査のコマンド | 成功の基準・対象外の理由 | 例外の形と理由 |\n| --- | --- | --- | --- |\n' "$repo" "$repo"
	[[ $rows != yes ]] || printf '| `*.md` | 対象外 | 文書のため | なし |\n'
	printf '\n記入の例です。\n\n```text\n| `*.go` | `go vet ./...` | 終了コード 0 | なし |\n```\n\n### 結果の報告（%s）\n\n実行したコマンドを書く。\n' "$repo"
}
set_skill() {
	jq -n --arg content "$1" '{id: "skill-demo", name: "demo-verify", content: $content}' >"$test_dir/skill.json"
}

add_task_comment() {
	local id=$1 type=$2 author=$3 created=$4 content=$5
	jq -s '.[0] + [.[1]]' "$test_dir/comments.json" <(fixture issue-comments agent | jq --arg id "$id" --arg type "$type" --arg author "$author" \
		--arg created "$created" --arg content "$content" \
		'. + {id: $id, author_type: $type, author_id: $author, created_at: $created, updated_at: $created, content: $content}') >"$test_dir/comments.next"
	mv "$test_dir/comments.next" "$test_dir/comments.json"
}
add_pr_comment() {
	local id=$1 login=$2 created=$3 updated=$4 body=$5
	jq -s '.[0] + [.[1]]' "$test_dir/pr-comments.json" <(fixture gh-pr-comments | jq --argjson id "$id" --arg login "$login" --arg created "$created" \
		--arg updated "$updated" --arg body "$body" --arg url "$(url_of "$id")" \
		'. + {id: $id, user: (.user + {login: $login}), created_at: $created, updated_at: $updated, body: $body, html_url: $url}') >"$test_dir/pr-comments.next"
	mv "$test_dir/pr-comments.next" "$test_dir/pr-comments.json"
}

default_list=$'種類ごとの扱い:\n- 文書: 対象外\n対象の一覧:\n- 25 25 README.md → 文書\n検出の一覧: なし'
result_body() {
	local conclusion=${1:-通った} commit=${2:-$sha} on=${3:-$base} follow=${4:-なし} list=${5:-$default_list} fence='```'
	printf 'レビュー前の検証: %s\n確認したコミット: %s\nbase のコミット: %s\n続き: %s\n\n%stext\n%s\n%s' "$conclusion" "$commit" "$on" "$follow" "$fence" "$list" "$fence"
}
part_body() {
	local number=$1 total=$2 list=$3 fence='```'
	printf 'レビュー前の検証の続き: %s/%s\n確認したコミット: %s\nbase のコミット: %s\n\n%stext\n%s\n%s' "$number" "$total" "$sha" "$base" "$fence" "$list" "$fence"
}
hand_comment() {
	add_task_comment "${3:-handoff-1}" agent "${4:-claude-implementer}" "${5:-$stamp}" "実装を積みました。"$'\n'"レビュー前の検証: ${1:-通った} $(url_of "${2:-9001}")"
}

ready() {
	reset
	set_roster orchestrator claude-implementer code-reviewer
	jq --arg head "$sha" --arg base "$base" '.headRefOid = $head | .baseRefOid = $base' <(fixture gh-pr-branch-state) >"$test_dir/state.json"
	set_skill "$(skill_content)"
	hand_comment
	add_pr_comment 9001 "$viewer" "$stamp" "$stamp" "$(result_body)"
}

run_mc() {
	status=0
	(cd "$test_dir" && bash monitor/squad-review-next verify test-issue "${1:-$sha}") >"$test_dir/out" 2>"$test_dir/err" || status=$?
}
expect_mc() {
	local code=$1 line=$2
	run_mc "${3:-$sha}"
	expect_status "$code"
	[[ $(<"$test_dir/out") == "$line" ]] || { printf '標準出力が違う。期待:\n%s\n実際:\n%s\n標準エラー:\n%s\n' "$line" "$(<"$test_dir/out")" "$(<"$test_dir/err")" >&2; exit 1; }
}
expect_stop() {
	expect_mc 6 "レビュー前の検証で止めた: $1" "${2:-$sha}"
	[[ ! -s $test_dir/err ]] || fail "標準エラーに出力がある: $(<"$test_dir/err")"
}
expect_read_failure() {
	run_mc
	expect_status 1
	[[ ! -s $test_dir/out ]] || fail "標準出力に出してはいけない: $(<"$test_dir/out")"
	grep -q '^依頼を書けません: ' "$test_dir/err" || fail "標準エラーが違う: $(<"$test_dir/err")"
}
expect_no_writes() {
	[[ ! -s $test_dir/posted.jsonl ]] || fail "コメントを書いてはいけない: $(<"$test_dir/posted.jsonl")"
	[[ ! -s $test_dir/watch-calls ]] || fail "監視を呼んではいけない"
}
