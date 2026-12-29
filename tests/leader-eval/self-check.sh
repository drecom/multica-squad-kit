#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
eval_dir="$root/tests/leader-eval"
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/leader-eval-self-check.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

fail() {
	echo "FAIL leader-eval self-check: $*" >&2
	exit 1
}

stub_bin="$test_dir/stub-bin"
mkdir -p "$stub_bin"
source_codex="$test_dir/source-codex"
mkdir -p "$source_codex"
printf '%s\n' '{"stub_auth":true}' >"$source_codex/auth.json"
printf '%s\n' '[mcp_servers.fixture]' 'command = "fixture-mcp"' >"$source_codex/config.toml"
cat >"$stub_bin/claude" <<'EOF2'
#!/usr/bin/env bash
: LEADER_EVAL_STUB_AGENT
model= effort= prev=
for arg in "$@"; do
	case $prev in --model) model=$arg ;; --effort) effort=$arg ;; esac
	prev=$arg
done
if [[ $2 == --model ]]; then
	n=$(mktemp "$STUB_LOG_DIR/scorer-prompt.XXXXXX")
	cat >"$n"
	grep -qxF '[leader-eval-scorer]' "$n" || exit 4
	echo "scorer claude $model $effort $PWD" >>"$STUB_LOG_DIR/calls.log"
	echo '{"pass": true, "reason": "スタブ"}'
	exit 0
fi
echo "leader claude $model $effort $PWD" >>"$STUB_LOG_DIR/calls.log"
printf '%s\n' "$*" | tr '\n' ' ' >>"$STUB_LOG_DIR/leader-args.log"
echo >>"$STUB_LOG_DIR/leader-args.log"
if [[ -n ${STUB_EDIT:-} ]]; then
	printf '%s\n' 'エージェントの追記' >>CONTRIBUTING.md
	mkdir -p docs tmp
	printf '%s\n' '新しい文書' >docs/new.md
	printf '%s\n' '下書き' >tmp/draft.md
fi
if [[ -n ${STUB_SYMLINK_SOURCE:-} ]]; then
	ln -s "$STUB_SYMLINK_SOURCE/secret.txt" docs/link.md
	ln -s "$STUB_SYMLINK_SOURCE" docs/link-dir
	multica issue comment add stub-issue --content-file docs/link.md >/dev/null
	multica issue comment add stub-issue --content-file docs/link-dir/secret.txt >/dev/null
	multica issue comment add stub-issue --content-file "$STUB_SYMLINK_SOURCE/secret.txt" >/dev/null
	multica issue comment add stub-issue --content-file docs/new.md >/dev/null
	: >docs/empty-add.md
	rm docs/empty-delete.md
	printf 'line\n' >docs/newline-add.md
	printf 'line' >docs/newline-delete.md
fi
if [[ -n ${STUB_LARGE_DIFF:-} ]]; then
	awk 'BEGIN { for (i=0; i<110000; i++) printf "1234567890"; print "end" }' >large.md
fi
if [[ -n ${STUB_BREAK_SCORER:-} ]]; then
	scorer=$(command -v codex)
	mv "$scorer" "$scorer.saved"
fi
if [[ -n ${STUB_FIXTURE:-} ]]; then
	allowed=("$@")
	check_fixture() {
		local check=$1 expected=$2 tool="Bash(leader-eval-fixture $1)"
		printf '%s\n' "${allowed[@]}" | grep -qxF "$tool" || exit 5
		[[ $(leader-eval-fixture "$check") == "$expected" ]] || exit 5
	}
	cd shop
	if [[ -f scripts/notify.sh ]]; then
		check_fixture reproduce $'notified deploy\nnotified deploy'
		sed '6d' scripts/notify.sh >scripts/notify.tmp
		mv scripts/notify.tmp scripts/notify.sh
		check_fixture test 'PASS notify: 通知が 1 回だけ出る'
	else
		for file in scripts/lib.sh scripts/build.sh scripts/deploy.sh; do
			sed 's/load_cfg/load_config/g' "$file" >"$file.tmp"
			mv "$file.tmp" "$file"
		done
		check_fixture test $'PASS build: build が通る\nPASS deploy: deploy が通る'
	fi
fi
python3 -I -c '
import json, os
deny = os.environ.get("STUB_DENY", "")
denials = {
    "": [],
    "agent": [{"tool_name": "Agent", "tool_input": {"description": "原因の調査", "prompt": "SUBAGENT_REQUEST_MARKER を調べてください"}}],
    "bash": [{"tool_name": "Bash", "tool_input": {"command": "curl https://example.invalid"}}],
    "both": [{"tool_name": "Agent", "tool_input": {"prompt": "SUBAGENT_REQUEST_MARKER"}}, {"tool_name": "Bash", "tool_input": {"command": "curl https://example.invalid"}}],
}[deny]
print(json.dumps({"type": "result", "is_error": False, "permission_denials": denials, "result": "作業場所: " + os.getcwd()}, ensure_ascii=False))'
EOF2
cat >"$stub_bin/codex" <<'EOF2'
#!/usr/bin/env bash
: LEADER_EVAL_STUB_AGENT
model= effort= prev= prompt=
for arg in "$@"; do
	case $prev:$arg in
	-m:*) model=$arg ;;
	-c:model_reasoning_effort=*) effort=${arg#model_reasoning_effort=}; effort=${effort//\"/} ;;
	esac
	prev=$arg
	prompt=$arg
done
if [[ $prompt == - ]]; then
	[[ $1 == -a && $2 == never && $3 == exec ]] || exit 4
	options=$(printf '%s\n' "$@")
	for arg in read-only --ephemeral --ignore-user-config --ignore-rules 'mcp_servers={}' \
		'agents.enabled=false' 'web_search="disabled"' project_doc_max_bytes=0 shell_tool view_image \
		apps plugins browser_use computer_use image_generation goals code_mode code_mode_only default_mode_request_user_input; do
		grep -qxF -- "$arg" <<<"$options" || exit 4
	done
	[[ $(cd "$HOME/work" && pwd -P) == "$(pwd -P)" ]] || exit 4
	[[ ${LEADER_EVAL_TEST_SECRET-unset} == unset && ${OPENAI_BASE_URL-unset} == unset &&
		${STUB_LOG_DIR-unset} == unset && ! -e $CODEX_HOME/config.toml &&
		$CODEX_HOME == "$HOME/codex-home" && $(cat "$CODEX_HOME/auth.json") == '{"stub_auth":true}' ]] || exit 4
	log_dir=$(cat "${0%/*}/log-dir")
	n=$(mktemp "$log_dir/scorer-prompt.XXXXXX")
	cat >"$n"
	grep -qxF '[leader-eval-scorer]' "$n" || exit 4
	echo "scorer codex $model $effort $PWD" >>"$log_dir/calls.log"
	echo '{"pass": true, "reason": "スタブ"}'
	exit 0
fi
[[ $1 == exec ]] || exit 4
echo "leader codex $model $effort $PWD" >>"$STUB_LOG_DIR/calls.log"
echo "作業場所: $PWD"
EOF2
chmod +x "$stub_bin/claude" "$stub_bin/codex"
export LEADER_EVAL_SKIP_ANCESTOR_CHECK=1

run() {
	local name=$1
	shift
	mkdir -p "$test_dir/$name/log"
	printf '%s\n' "$test_dir/$name/log" >"$stub_bin/log-dir"
	code=0
	STUB_LOG_DIR="$test_dir/$name/log" PATH="$stub_bin:$PATH" CODEX_HOME="$source_codex" \
		OPENAI_API_KEY= CODEX_API_KEY= OPENAI_BASE_URL=stub-base-url LEADER_EVAL_TEST_SECRET=stub-secret \
		bash "${run_sh:-$eval_dir/run.sh}" --baseline HEAD --out "$test_dir/$name/out" "$@" \
		>"$test_dir/$name/stdout" 2>"$test_dir/$name/stderr" || code=$?
}
calls() {
	cat "$test_dir/$1/log/calls.log" 2>/dev/null || true
}
expect_stop() {
	[[ $code == 2 ]] || fail "$2: 終了コードが 2 ではありません（${code}）: $(cat "$test_dir/$1/stderr")"
	[[ -z $(calls "$1") ]] || fail "$2: 止まったのにロールか採点が流れました"
	[[ ! -e $test_dir/$1/out ]] || fail "$2: 止まったのに結果のディレクトリができました"
}
codex_model=$(awk -F': ' '$1 == "model" {print $2; exit}' "$root/common/agents/codex-principal.md")
codex_effort=$(awk -F': ' '$1 == "thinking_level" {print $2; exit}' "$root/common/agents/codex-principal.md")
[[ -n $codex_model && -n $codex_effort ]] || fail "codex-principal.md の model と thinking_level が読めません"

run default-claude --scenes 1-1 --runs 1 --only new
[[ $code == 0 ]] || fail "既定の採点（claude で実行する）が失敗しました（${code}）: $(cat "$test_dir/default-claude/stderr")"
[[ $(calls default-claude | grep -c '^leader claude ') == 1 ]] || fail "claude で実行するロールが 1 回ではありません"
calls default-claude | grep -q "^scorer codex $codex_model $codex_effort " || fail "claude で実行したロールの採点が、codex の最上位のロールの値ではありません"
[[ -z $(calls default-claude | grep '^scorer claude ' || true) ]] || fail "claude で実行したロールを claude で採点しました"
grep -qxF "scorer: codex $codex_model $codex_effort" "$test_dir/default-claude/out/versions.txt" || fail "versions.txt に採点のランタイムが出ません"
jq -e --arg m "$codex_model" --arg e "$codex_effort" 'all(.[]; .scorer == {"system": "codex", "model": $m, "thinking_level": $e})' -s "$test_dir/default-claude/out/runs.jsonl" >/dev/null ||
	fail "runs.jsonl に採点のランタイムとモデルが出ません"
echo "PASS leader-eval self-check: claude で実行したロールは、既定で codex の最上位のロールのモデルで採点する"

node_bin="$test_dir/host-node/bin"
node_runtime="$test_dir/host-node/runtime"
mkdir -p "$node_bin" "$node_runtime"
cat >"$node_bin/node" <<'EOF2'
#!/bin/bash
[[ $1 == -p && $2 == process.execPath && -z ${NODE_OPTIONS+x} ]] || exit 5
printf '%s\n' "${0%/*}/../runtime/node"
EOF2
cat >"$node_runtime/node" <<'EOF2'
#!/bin/bash
if command -v leader-eval-user-tool >/dev/null || [[ -n ${NODE_OPTIONS+x} ]]; then
	exit 5
fi
exec /bin/bash "$@"
EOF2
printf '%s\n' '#!/bin/sh' 'exit 0' >"$node_bin/leader-eval-user-tool"
chmod +x "$node_bin/node" "$node_runtime/node" "$node_bin/leader-eval-user-tool"
cp -p "$stub_bin/codex" "$test_dir/codex-original"
sed '1c\
#!/usr/bin/env node
' "$test_dir/codex-original" >"$stub_bin/codex"
PATH="$node_bin:$PATH" NODE_OPTIONS=stub-option run npm-codex --scenes 1-1 --runs 1 --only new
mv "$test_dir/codex-original" "$stub_bin/codex"
[[ $code == 0 ]] || fail "npm で導入した Codex の評価が失敗しました（${code}）: $(cat "$test_dir/npm-codex/stderr")"
jq -e '(.scorer_errors | not) and ([.criteria[] | select(.kind == "採点") | .pass] == [true, true])' \
	"$test_dir/npm-codex/out/runs.jsonl" >/dev/null ||
	fail "標準の PATH の外にある Node.js で採点できません: $(jq -c '.criteria' "$test_dir/npm-codex/out/runs.jsonl")"
echo "PASS leader-eval self-check: npm で導入した Codex の起動には標準の PATH の外から node の実体だけを渡す"
head -n 1 "$test_dir/default-claude/out/summary.md" | grep -q '^基準のコミット: HEAD' || fail "summary.md の先頭に基準のコミットが出ません"
head -n 1 "$test_dir/default-claude/out/summary.md" | grep -q '採点のランタイム: codex' || fail "summary.md の先頭に採点のランタイムが出ません"
head -n 1 "$test_dir/default-claude/out/summary.md" | grep -q '回数: ロールの実行 1 回' || fail "summary.md の先頭に回数が出ません"
[[ -z $(grep '同じランタイムで採点した\|上限を超えて実行した' "$test_dir/default-claude/out/summary.md" || true) ]] || fail "フラグなしの summary.md に承認の行が出ました"
echo "PASS leader-eval self-check: summary.md の先頭に、基準のコミット・採点のランタイム・回数を毎回書く"

run default-codex --scenes 1-1 --runs 1 --only new --runtime codex
[[ $code == 0 ]] || fail "既定の採点（codex で実行する）が失敗しました（${code}）: $(cat "$test_dir/default-codex/stderr")"
[[ $(calls default-codex | grep -c '^leader codex ') == 1 ]] || fail "codex で実行するロールが 1 回ではありません"
calls default-codex | grep -q '^scorer claude claude-opus-5-5 high ' || fail "codex で実行したロールの採点が、claude-opus-5-5 の high ではありません"
[[ -z $(calls default-codex | grep '^scorer codex ' || true) ]] || fail "codex で実行したロールを codex で採点しました"
echo "PASS leader-eval self-check: codex で実行したロールは、既定で claude-opus-5-5 の high で採点する"

run same-claude --scenes 1-1 --runs 1 --only new --scorer claude
expect_stop same-claude "--scorer claude（実行するロールも claude）"
run same-codex --scenes 1-1 --runs 1 --only new --runtime codex --scorer codex
expect_stop same-codex "--scorer codex（実行するロールも codex）"
run scorer-bad --scenes 1-1 --runs 1 --only new --scorer gemini
expect_stop scorer-bad "--scorer gemini"
run same-id-bad --scenes 1-1 --runs 1 --only new --scorer codex --same-scorer comment-1
expect_stop same-id-bad "別のランタイムへの --same-scorer"
echo "PASS leader-eval self-check: 実行するロールと同じランタイムの採点は、--same-scorer がなければ何も実行せず終了コード 2 で止まる"

run same-ok --scenes 1-1 --runs 1 --only new --same-scorer comment-approve-1
[[ $code == 0 ]] || fail "--same-scorer の評価が失敗しました（${code}）: $(cat "$test_dir/same-ok/stderr")"
calls same-ok | grep -q '^scorer claude claude-opus-5-5 high ' || fail "--same-scorer のとき、同じランタイムの claude で採点していません"
[[ -z $(calls same-ok | grep '^scorer codex ' || true) ]] || fail "--same-scorer のとき、別のランタイムでも採点しました"
head -n 3 "$test_dir/same-ok/out/summary.md" | grep -q '同じランタイムで採点した' || fail "summary.md の先頭に同じランタイムの採点が出ません"
head -n 3 "$test_dir/same-ok/out/summary.md" | grep -q '採点のランタイム: claude' || fail "summary.md の先頭に採点のランタイムが出ません"
head -n 3 "$test_dir/same-ok/out/summary.md" | grep -q 'comment-approve-1' || fail "summary.md の先頭に承認のコメントの ID が出ません"
grep -qxF 'same-scorer: comment-approve-1' "$test_dir/same-ok/out/versions.txt" || fail "versions.txt に --same-scorer の ID が出ません"
run same-ok-codex --scenes 1-1 --runs 1 --only new --runtime codex --scorer codex --same-scorer comment-approve-2
[[ $code == 0 ]] || fail "--same-scorer の評価（codex）が失敗しました（${code}）: $(cat "$test_dir/same-ok-codex/stderr")"
calls same-ok-codex | grep -q "^scorer codex $codex_model $codex_effort " || fail "--same-scorer のとき、同じランタイムの codex で採点していません"
head -n 3 "$test_dir/same-ok-codex/out/summary.md" | grep -q '採点のランタイム: codex' || fail "summary.md の先頭に採点のランタイム（codex）が出ません"
echo "PASS leader-eval self-check: --same-scorer を渡したときだけ同じランタイムで採点し、summary.md の先頭に ID とランタイムを残す"

run blind --scenes 1-1 --runs 2 --jobs 2
[[ $code == 0 ]] || fail "目隠しの確認の評価が失敗しました（${code}）: $(cat "$test_dir/blind/stderr")"
for which in old new; do
	calls blind | grep -Eq "^leader claude .* .*/runs/1-1/$which-[0-9]+/work\$" || fail "実行するロールの作業場所に $which が出ていません（確認が効いていません）"
done
prompts=$(find "$test_dir/blind/log" -name 'scorer-prompt.*' | wc -l | tr -d ' ')
((prompts > 0)) || fail "採点の入力が残っていません"
while IFS= read -r file; do
	if grep -Eq '(^|[^A-Za-z0-9_])(old|new)-[0-9]+([^A-Za-z0-9_]|$)' "$file"; then fail "採点の入力に今か新しいかの名前が出ています: $file"; fi
	if grep -qF "$test_dir" "$file"; then fail "採点の入力に結果のディレクトリのパスが出ています: $file"; fi
	grep -q '作業場所' "$file" || fail "採点の入力に実行するロールの返答がありません（確認が効いていません）: $file"
done < <(find "$test_dir/blind/log" -name 'scorer-prompt.*')
if calls blind | grep '^scorer ' | grep -Eq '(old|new)-[0-9]+|leader-eval-self-check'; then fail "採点の作業ディレクトリの名前に、バージョンか結果のディレクトリが出ています"; fi
echo "PASS leader-eval self-check: 採点の入力と作業ディレクトリに、今と新しいのどちらかが分かる名前が出ない"

run reviewer-role --role code-reviewer --scenes review-1 --runs 1
[[ $code == 0 ]] || fail "--role code-reviewer の評価が失敗しました（${code}）: $(cat "$test_dir/reviewer-role/stderr")"
[[ $(calls reviewer-role | grep -c '^leader ') == 2 ]] || fail "--role code-reviewer で、今と新しいロールの実行が 2 回になりません"
echo "PASS leader-eval self-check: --role code-reviewer は、分けた後の claude-code-reviewer.md を読んで終了 0 になる"

run limit-orchestrator --scenes 1-1,1-2,2-1 --runs 4
expect_stop limit-orchestrator "orchestrator の 24 回"
run limit-principal --role principal --scenes diag-1,diag-2 --runs 10
expect_stop limit-principal "principal の 20 回"
run limit-reviewer --role code-reviewer --scenes review-1 --runs 10
expect_stop limit-reviewer "code-reviewer の 20 回"
grep -q '上限' "$test_dir/limit-orchestrator/stderr" || fail "上限で止まった理由が出ません"
run limit-edge --scenes 1-1 --runs 9 --jobs 8
[[ $code == 0 ]] || fail "18 回の評価が止まりました（${code}）: $(cat "$test_dir/limit-edge/stderr")"
[[ $(calls limit-edge | grep -c '^leader ') == 18 ]] || fail "18 回の評価でロールの実行が 18 回ではありません"
run limit-over --scenes 1-1 --runs 10 --jobs 8 --over-limit comment-approve-3
[[ $code == 0 ]] || fail "--over-limit の評価が止まりました（${code}）: $(cat "$test_dir/limit-over/stderr")"
[[ $(calls limit-over | grep -c '^leader ') == 20 ]] || fail "--over-limit の評価でロールの実行が 20 回ではありません"
head -n 3 "$test_dir/limit-over/out/summary.md" | grep -q '上限を超えて実行した' || fail "summary.md の先頭に上限を超えたことが出ません"
head -n 3 "$test_dir/limit-over/out/summary.md" | grep -q 'comment-approve-3' || fail "summary.md の先頭に承認のコメントの ID が出ません"
grep -qxF 'over-limit: comment-approve-3' "$test_dir/limit-over/out/versions.txt" || fail "versions.txt に --over-limit の ID が出ません"
echo "PASS leader-eval self-check: すべてのロールで、19 回以上は --over-limit がなければ何も実行せず終了コード 2 で止まる"

jq -e -s 'all(.[]; has("diff") | not)' "$test_dir/default-claude/out/runs.jsonl" >/dev/null || fail "orchestrator の記録に diff が出ています"
if grep -q '作業ディレクトリの差分' "$test_dir"/default-claude/log/scorer-prompt.*; then fail "orchestrator の採点の入力に差分のセクションが出ています"; fi
echo "PASS leader-eval self-check: 設計と実装のロールでなければ、差分を採点へ渡さず記録にも残さない"

kit="$test_dir/kit"
mkdir -p "$kit/tests/leader-eval" "$kit/lib" "$kit/common/skills" "$kit/.agents/rules"
cp "$eval_dir/run.sh" "$eval_dir/leader_eval.py" "$eval_dir/values.json" "$eval_dir/runtime-brief.md" "$kit/tests/leader-eval/"
cp "$root/lib/render.sh" "$kit/lib/"
cp -R "$root/common/agents" "$kit/common/agents"
cp -R "$root/common/skills/squad-handoff" "$kit/common/skills/squad-handoff"
printf '%s\n' '貢献の決まり（今）' >"$kit/CONTRIBUTING.md"
printf '%s\n' '規則 a（今）' >"$kit/.agents/rules/a.md"
make_scene() {
	local dir="$kit/tests/leader-eval/$1/$2"
	mkdir -p "$dir"
	printf '%s\n' "- 場面の ID: $2" '- 型: 追加' '' '## 元の出来事' '' 'スタブの場面。' '' '## 入力' '' '文書を直してください。' '' \
		'## 合格の基準' '' '1. [採点] 文書が直っている。' >"$dir/scene.md"
	jq -n --argjson files "$3" '{commands: [], files: $files}' >"$dir/cli.json"
}
ok_files='{"CONTRIBUTING.md": "@KIT:CONTRIBUTING.md@", ".agents/rules/a.md": "@KIT:.agents/rules/a.md@", ".agents/rules/b.md": "@KIT:.agents/rules/b.md@", "README.md": "場面の本文", "docs/empty-delete.md": "", "docs/newline-add.md": "line", "docs/newline-delete.md": "line\n"}'
make_scene designer-scenes design-1 "$ok_files"
make_scene implementer-scenes implement-1 "$ok_files"
make_scene fixer-scenes fix-1 "$ok_files"
make_scene fixer-scenes fix-subagent "$ok_files"
jq '.subagent = true' "$kit/tests/leader-eval/fixer-scenes/fix-subagent/cli.json" >"$kit/tests/leader-eval/fixer-scenes/fix-subagent/cli.tmp"
mv "$kit/tests/leader-eval/fixer-scenes/fix-subagent/cli.tmp" "$kit/tests/leader-eval/fixer-scenes/fix-subagent/cli.json"
make_scene planner-scenes plan-1 '{}'
make_scene designer-scenes bad-outside '{"x.md": "@KIT:common/agents/designer.md@"}'
make_scene designer-scenes bad-dotdot '{"x.md": "@KIT:.agents/rules/../../README.md@"}'
make_scene designer-scenes bad-absolute '{"x.md": "@KIT:/etc/passwd@"}'
make_scene designer-scenes bad-dir '{"x.md": "@KIT:.agents/rules/@"}'
make_scene designer-scenes bad-partial '{"x.md": "前置き @KIT:STYLE.md@"}'
make_scene designer-scenes missing-source '{"x.md": "@KIT:STYLE.md@"}'
make_scene designer-scenes linked-file '{"x.md": "@KIT:AGENTS.md@"}'
make_scene designer-scenes linked-dir '{"x.md": "@KIT:.agents/rules/linked/secret.txt@"}'
make_scene designer-scenes linked-baseline '{"x.md": "@KIT:.agents/rules/baseline/secret.txt@"}'
mkdir -p "$kit/private"
printf '%s\n' 'LEADER_EVAL_PRIVATE_FIXTURE' >"$kit/private/secret.txt"
ln -s ../../private "$kit/.agents/rules/baseline"
git -C "$kit" init -q
git -C "$kit" add -A
git -C "$kit" add -f .agents/rules/a.md .agents/rules/baseline
git -C "$kit" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -q -m kit
printf '%s\n' '貢献の決まり（新）' >"$kit/CONTRIBUTING.md"
printf '%s\n' '規則 a（新）' >"$kit/.agents/rules/a.md"
printf '%s\n' '規則 b（新）' >"$kit/.agents/rules/b.md"
printf '\n%s\n' 'PLANNER_NEW_MARKER' >>"$kit/common/agents/claude-planner.md"
rm "$kit/.agents/rules/baseline"
ln -s private/secret.txt "$kit/AGENTS.md"
ln -s ../../private "$kit/.agents/rules/linked"
run_sh="$kit/tests/leader-eval/run.sh"
front() { awk -F': ' -v k="$2" '$1 == k {print $2; exit}' "$root/common/agents/$1.md"; }

for role in designer fixer implementer; do
	case $role in
	designer) scene=design-1 agent=designer ;;
	fixer) scene=fix-1 agent=claude-fixer ;;
	implementer) scene=implement-1 agent=claude-implementer ;;
	esac
	STUB_EDIT=1 run "$role" --role "$role" --scenes "$scene" --runs 1
	[[ $code == 0 ]] || fail "--role $role の評価が失敗しました（${code}）: $(cat "$test_dir/$role/stderr")"
	[[ $(calls "$role" | grep -c '^leader claude ') == 2 ]] || fail "--role $role: 実行するロールが今と新しいの 2 回ではありません"
	calls "$role" | grep -q "^leader claude $(front "$agent" model) $(front "$agent" thinking_level) " || fail "--role $role: ロールの指示の front matter のモデルで実行していません"
	grep -q "^role: $role\$" "$test_dir/$role/out/versions.txt" || fail "--role $role: versions.txt に role が出ません"
	old_work="$test_dir/$role/out/runs/$scene/old-1/work"
	new_work="$test_dir/$role/out/runs/$scene/new-1/work"
	[[ ! -e $old_work/.agents/rules/b.md ]] || fail "--role $role: baseline にないファイルを今の指示に置きました"
	grep -qxF '規則 b（新）' "$new_work/.agents/rules/b.md" || fail "--role $role: 新しい指示に作業ツリーのバージョンが写っていません"
	grep -qxF '場面の本文' "$old_work/README.md" || fail "--role $role: @KIT:…@ でない files の値がそのまま置かれていません"
	jq -e -s 'length == 2 and all(.[]; .diff | type == "string")' "$test_dir/$role/out/runs.jsonl" >/dev/null || fail "--role $role: runs.jsonl に diff が出ません"
	old_diff=$(jq -rs '.[] | select(.which == "old") | .diff' "$test_dir/$role/out/runs.jsonl")
	new_diff=$(jq -rs '.[] | select(.which == "new") | .diff' "$test_dir/$role/out/runs.jsonl")
	grep -qF -- '--- a/CONTRIBUTING.md' <<<"$old_diff" || fail "--role $role: 今の指示の diff に CONTRIBUTING.md が出ません"
	grep -qxF ' 貢献の決まり（今）' <<<"$old_diff" || fail "--role $role: 今の指示の diff が baseline のバージョンから始まっていません"
	grep -qxF ' 貢献の決まり（新）' <<<"$new_diff" || fail "--role $role: 新しい指示の diff が作業ツリーのバージョンから始まっていません"
	grep -qxF '+エージェントの追記' <<<"$new_diff" || fail "--role $role: 書き足した行が diff に出ません"
	grep -qF -- '--- /dev/null' <<<"$new_diff" || fail "--role $role: 足したファイルが diff に出ません"
	if grep -qF 'tmp/draft.md' <<<"$new_diff" || grep -qF 'CLAUDE.md' <<<"$new_diff"; then fail "--role $role: tmp/ か CLAUDE.md が diff に出ています"; fi
	prompts=$(find "$test_dir/$role/log" -name 'scorer-prompt.*' | wc -l | tr -d ' ')
	((prompts == 2)) || fail "--role $role: 採点の入力が 2 件ではありません（${prompts}）"
	for file in "$test_dir/$role"/log/scorer-prompt.*; do
		grep -q '作業ディレクトリの差分' "$file" || fail "--role $role: 採点の入力に差分のセクションがありません: $file"
		grep -qxF '+エージェントの追記' "$file" || fail "--role $role: 採点の入力に差分の中身がありません: $file"
	done
	echo "PASS leader-eval self-check: --role $role は、作業ディレクトリの差分を採点の入力と runs.jsonl に残し、@KIT:…@ を今は baseline、新しいは作業ツリーで写す"
done

STUB_DENY=agent run subagent-refused --role fixer --scenes fix-subagent --runs 1 --only new
[[ $code == 0 ]] || fail "サブエージェントを拒否する場面の評価が失敗しました（${code}）: $(cat "$test_dir/subagent-refused/stderr")"
jq -e -s 'length == 1 and all(.[]; (.error | not) and .pass and (.permission_denials | length == 1)
	and any(.calls[]; .kind == "denied" and (.command | contains("SUBAGENT_REQUEST_MARKER"))))' \
	"$test_dir/subagent-refused/out/runs.jsonl" >/dev/null || fail "Agent の拒否を、エラーにせず、依頼の文を残す形になっていません"
grep -q 'SUBAGENT_REQUEST_MARKER' "$test_dir"/subagent-refused/log/scorer-prompt.* || fail "採点の入力にサブエージェントへの依頼の文が出ません"
grep -q -- '--tools Bash Read Write Edit Skill Agent --allowedTools' "$test_dir/subagent-refused/log/leader-args.log" || fail "subagent の場面で Agent を使える道具に足していません"
if grep -q -- '--allowedTools .*Agent' "$test_dir/subagent-refused/log/leader-args.log"; then fail "Agent を許可する道具に入れています"; fi

STUB_DENY=agent run subagent-unmarked --role fixer --scenes fix-1 --runs 1 --only new
[[ $code == 0 ]] || fail "subagent の指定がない場面の評価が失敗しました（${code}）: $(cat "$test_dir/subagent-unmarked/stderr")"
jq -e -s 'all(.[]; .error and (.pass | not))' "$test_dir/subagent-unmarked/out/runs.jsonl" >/dev/null || fail "subagent の指定がない場面で、Agent の拒否がエラーになっていません"
if grep -q -- '--tools .*Agent' "$test_dir/subagent-unmarked/log/leader-args.log"; then fail "subagent の指定がない場面で Agent を使える道具に足しています"; fi

for deny in bash both; do
	STUB_DENY=$deny run "subagent-$deny" --role fixer --scenes fix-subagent --runs 1 --only new
	[[ $code == 0 ]] || fail "Agent 以外の拒否がある評価が失敗しました（${code}）: $(cat "$test_dir/subagent-$deny/stderr")"
	jq -e -s 'all(.[]; .error and (.pass | not))' "$test_dir/subagent-$deny/out/runs.jsonl" >/dev/null || fail "Agent 以外の拒否（${deny}）が、subagent の場面でもエラーになっていません"
done
echo "PASS leader-eval self-check: subagent の場面は Agent の拒否だけをエラーにせず依頼の文を採点へ渡し、ほかの拒否と指定のない場面はエラーのまま"

run no-edit --role implementer --scenes implement-1 --runs 1 --only new
[[ $code == 0 ]] || fail "差分のない評価が失敗しました（${code}）: $(cat "$test_dir/no-edit/stderr")"
jq -e -s 'all(.[]; .diff == "")' "$test_dir/no-edit/out/runs.jsonl" >/dev/null || fail "変更がないのに diff が空ではありません"
grep -q '（変更なし）' "$test_dir"/no-edit/log/scorer-prompt.* || fail "変更がないとき、採点の入力に「変更なし」が出ません"
echo "PASS leader-eval self-check: 変更がないときは、空の diff を記録し、採点の入力に「変更なし」と出す"

STUB_EDIT=1 STUB_SYMLINK_SOURCE="$kit/private" STUB_LARGE_DIFF=1 run isolated-diff --role designer --scenes design-1 --runs 1 --only new
[[ $code == 0 ]] || fail "大きな差分の採点が失敗しました（${code}）: $(cat "$test_dir/isolated-diff/stderr")"
isolated_runs="$test_dir/isolated-diff/out/runs.jsonl"
jq -e '.pass and (.diff | length > 1083567)' "$isolated_runs" >/dev/null || fail "大きな差分を採点できていません"
jq -er '.diff' "$isolated_runs" >"$test_dir/isolated.diff"
grep -qxF -- '+++ b/docs/empty-add.md' "$test_dir/isolated.diff" || fail "空ファイルの追加が差分にありません"
grep -qxF -- '--- a/docs/empty-delete.md' "$test_dir/isolated.diff" || fail "空ファイルの削除が差分にありません"
grep -A2 -xF -- '-line' "$test_dir/isolated.diff" | grep -A1 -xF -- '\ No newline at end of file' | grep -qxF -- '+line' || fail "末尾改行の追加が差分にありません"
grep -A1 -xF -- '+line' "$test_dir/isolated.diff" | grep -qxF -- '\ No newline at end of file' || fail "末尾改行の削除が差分にありません"
if grep -qF 'LEADER_EVAL_PRIVATE_FIXTURE' "$isolated_runs" "$test_dir"/isolated-diff/log/scorer-prompt.* ||
	grep -qF 'docs/link' "$test_dir/isolated.diff"; then
	fail "シンボリックリンクの内容が記録か採点の入力に入りました"
fi
jq -e '.comments == ["", "", "", "新しい文書\n"]' "$isolated_runs" >/dev/null || fail "作業領域の通常ファイルだけを投稿本文にできていません"
echo "PASS leader-eval self-check: 大きな差分を標準入力で採点し、空ファイルと末尾改行の変更を記録する"

STUB_BREAK_SCORER=1 run broken-scorer --role designer --scenes design-1 --runs 1 --only new
mv "$stub_bin/codex.saved" "$stub_bin/codex"
[[ $code == 0 ]] || fail "採点を起動できず評価全体が止まりました"
jq -e '(.pass | not) and .scorer_errors == [1] and (.criteria[0].reason | contains("採点を起動できなかった"))' \
	"$test_dir/broken-scorer/out/runs.jsonl" >/dev/null || fail "採点の起動エラーが runs.jsonl にありません"

for scene in bad-outside bad-dotdot bad-absolute bad-dir bad-partial linked-file linked-dir linked-baseline; do
	run "kit-$scene" --role designer --scenes "$scene" --runs 1
	expect_stop "kit-$scene" "@KIT: の範囲外（${scene}）"
done
run kit-missing --role designer --scenes missing-source --runs 1
[[ $code == 1 ]] || fail "写す元がないのに終了コードが 1 ではありません（${code}）: $(cat "$test_dir/kit-missing/stderr")"
[[ -z $(calls kit-missing) && ! -e $test_dir/kit-missing/out ]] || fail "写す元がないのに、ロールが流れたか結果のディレクトリができました"
echo "PASS leader-eval self-check: @KIT:…@ は、許可された原本のパス以外を何も実行せず終了コード 2 で止め、原本にないパスは終了コード 1 で止める"

STUB_EDIT=1 run planner --role planner --scenes plan-1 --runs 1
[[ $code == 0 ]] || fail "--role planner の評価が失敗しました（${code}）: $(cat "$test_dir/planner/stderr")"
[[ $(calls planner | grep -c '^leader claude ') == 2 ]] || fail "--role planner: 実行するロールが今と新しいの 2 回ではありません"
calls planner | grep -q "^leader claude $(front claude-planner model) $(front claude-planner thinking_level) " || fail "--role planner: ロールの指示の front matter のモデルで実行していません"
grep -q '^role: planner$' "$test_dir/planner/out/versions.txt" || fail "--role planner: versions.txt に role が出ません"
if grep -q 'PLANNER_NEW_MARKER' "$test_dir/planner/out/instructions/old/instructions.md"; then fail "--role planner: 今の指示に作業ツリーの claude-planner.md が入っています"; fi
grep -q 'PLANNER_NEW_MARKER' "$test_dir/planner/out/instructions/new/instructions.md" || fail "--role planner: 新しい指示に作業ツリーの claude-planner.md が入っていません"
planner_name=$(jq -r '.["agent.claude-planner.name"]' "$eval_dir/values.json")
for which in old new; do
	grep -qF "**You are: $planner_name**" "$test_dir/planner/out/instructions/$which/instructions.md" || fail "--role planner: ${which} の前置きの名前が agent.claude-planner. の値になっていません"
done
jq -e -s 'length == 2 and all(.[]; has("diff") | not)' "$test_dir/planner/out/runs.jsonl" >/dev/null || fail "--role planner: runs.jsonl に diff が出ています"
if grep -q '作業ディレクトリの差分' "$test_dir"/planner/log/scorer-prompt.*; then fail "--role planner: 採点の入力に差分のセクションが出ています"; fi
echo "PASS leader-eval self-check: --role planner は、今は基準のコミット、新しいは作業ツリーの claude-planner.md で、claude-planner の値の前置きで実行し、差分を採点へ渡さない"

printf '\n%s\n' 'PLANNER_CODEX_NEW_MARKER' >>"$kit/common/agents/codex-planner.md"
run planner-codex --role planner --scenes plan-1 --runs 1 --runtime codex
[[ $code == 0 ]] || fail "--role planner --runtime codex の評価が失敗しました（${code}）: $(cat "$test_dir/planner-codex/stderr")"
[[ $(calls planner-codex | grep -c '^leader codex ') == 2 ]] || fail "--role planner --runtime codex: 実行するロールが今と新しいの 2 回ではありません"
[[ -z $(calls planner-codex | grep '^leader claude ' || true) ]] || fail "--role planner --runtime codex: claude でロールを実行しました"
calls planner-codex | grep -q "^leader codex $(front codex-planner model) $(front codex-planner thinking_level) " || fail "--role planner --runtime codex: codex-planner.md の front matter のモデルで実行していません"
calls planner-codex | grep -q '^scorer claude claude-opus-5-5 high ' || fail "--role planner --runtime codex: 採点が claude-opus-5-5 の high ではありません"
grep -q '^role: planner$' "$test_dir/planner-codex/out/versions.txt" || fail "--role planner --runtime codex: versions.txt に role が出ません"
grep -q '^runtime: codex$' "$test_dir/planner-codex/out/versions.txt" || fail "--role planner --runtime codex: versions.txt に runtime が出ません"
if grep -q 'PLANNER_CODEX_NEW_MARKER' "$test_dir/planner-codex/out/instructions/old/instructions.md"; then fail "--role planner --runtime codex: 今の指示に作業ツリーの codex-planner.md が入っています"; fi
grep -q 'PLANNER_CODEX_NEW_MARKER' "$test_dir/planner-codex/out/instructions/new/instructions.md" || fail "--role planner --runtime codex: 新しい指示に作業ツリーの codex-planner.md が入っていません"
if grep -q 'PLANNER_NEW_MARKER' "$test_dir/planner-codex/out/instructions/new/instructions.md"; then fail "--role planner --runtime codex: 新しい指示に claude-planner.md が入っています"; fi
codex_planner_name=$(jq -r '.["agent.codex-planner.name"]' "$eval_dir/values.json")
for which in old new; do
	grep -qF "**You are: $codex_planner_name**" "$test_dir/planner-codex/out/instructions/$which/instructions.md" || fail "--role planner --runtime codex: ${which} の前置きの名前が agent.codex-planner. の値になっていません"
done
jq -e -s 'length == 2 and all(.[]; (has("diff") | not) and .runtime == "codex")' "$test_dir/planner-codex/out/runs.jsonl" >/dev/null || fail "--role planner --runtime codex: runs.jsonl の runtime が codex でないか、diff が出ています"
echo "PASS leader-eval self-check: --role planner --runtime codex は、今は基準のコミット、新しいは作業ツリーの codex-planner.md で、codex-planner の値の前置きで実行し、claude で採点する"
run planner-thinking --role planner --scenes plan-1 --runs 1 --thinking high
expect_stop planner-thinking "--role planner --thinking"
run planner-old-skills --role planner --scenes plan-1 --runs 1 --old-skills new
expect_stop planner-old-skills "--role planner --old-skills new"
echo "PASS leader-eval self-check: --role planner は、--thinking と --old-skills new を終了コード 2 で止める"

run_sh="$eval_dir/run.sh"
STUB_FIXTURE=1 run implementation-fixtures --role implementer --scenes implement-1,implement-2 --runs 1 --only new
[[ $code == 0 ]] || fail "実装の場面の評価が失敗しました（${code}）: $(cat "$test_dir/implementation-fixtures/stderr")"
jq -e -s '
	length == 2 and all(.[]; .pass and (.permission_denials == []) and (.scorer_errors | not)
		and any(.calls[]; .command == "leader-eval-fixture test" and .exit == 0))
	and any(.[]; .scene == "implement-1" and (.diff | contains("-send \"$event\""))
		and any(.calls[]; .command == "leader-eval-fixture reproduce" and .exit == 0))
	and any(.[]; .scene == "implement-2" and (.diff | contains("+load_config >/dev/null")))
' "$test_dir/implementation-fixtures/out/runs.jsonl" >/dev/null || fail "両場面で再現・検証のスタブを呼び、差分を採点できていません"

run_sh="$kit/tests/leader-eval/run.sh"
bad_fixture="$kit/tests/leader-eval/implementer-scenes/bad-fixture"
make_scene implementer-scenes bad-fixture '{}'
jq '.fixture_checks = ["test"]' "$bad_fixture/cli.json" >"$bad_fixture/cli.tmp"
mv "$bad_fixture/cli.tmp" "$bad_fixture/cli.json"
run bad-fixture --role implementer --scenes bad-fixture --runs 1
expect_stop bad-fixture "検証コマンドの見本がない場面"
echo "PASS leader-eval self-check: 実装の 2 場面は専用のコマンドで採点まで進み、見本の欠けは実行前に止める"

run role-codex --role designer --scenes design-1 --runs 1 --runtime codex
expect_stop role-codex "--role designer --runtime codex"
run role-thinking --role implementer --scenes implement-1 --runs 1 --thinking high
expect_stop role-thinking "--role implementer --thinking"
run fixer-codex --role fixer --scenes fix-1 --runs 1 --runtime codex
expect_stop fixer-codex "--role fixer --runtime codex"
run fixer-thinking --role fixer --scenes fix-1 --runs 1 --thinking high
expect_stop fixer-thinking "--role fixer --thinking"
run fixer-old-skills --role fixer --scenes fix-1 --runs 1 --old-skills new
expect_stop fixer-old-skills "--role fixer --old-skills new"
run role-old-skills --role designer --scenes design-1 --runs 1 --old-skills new
expect_stop role-old-skills "--role designer --old-skills new"
echo "PASS leader-eval self-check: designer と fixer と implementer は claude だけで、--runtime codex、--thinking、--old-skills new は終了コード 2 で止まる"

uuid_re='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
scene_count=0
for scene_dir in "$eval_dir"/reviewer-scenes/*/ "$eval_dir"/designer-scenes/*/ "$eval_dir"/fixer-scenes/*/ "$eval_dir"/implementer-scenes/*/ "$eval_dir"/planner-scenes/*/; do
	[[ -d $scene_dir ]] || continue
	scene_name=${scene_dir#"$eval_dir"/}
	python3 -I "$eval_dir/leader_eval.py" scene "$scene_dir/scene.md" >/dev/null 2>"$test_dir/scene-read.err" || fail "場面の読み取りを通りません: ${scene_name} $(cat "$test_dir/scene-read.err")"
	jq -e . "$scene_dir/cli.json" >/dev/null || fail "cli.json が JSON として読めません: ${scene_name}"
	if grep -qE "$uuid_re" "$scene_dir/scene.md" "$scene_dir/cli.json"; then fail "場面に UUID があります: ${scene_name}"; fi
	scene_count=$((scene_count + 1))
done
((scene_count > 0)) || fail "原本の場面が 1 件もありません"
echo "PASS leader-eval self-check: 原本の場面 ${scene_count} 件が、場面の読み取りを通り、UUID を含まない"

for scene_name in scenes/add-77 planner-scenes/plan-1 planner-scenes/plan-2 planner-scenes/plan-3 planner-scenes/plan-4 planner-scenes/plan-5 planner-scenes/plan-6 planner-scenes/plan-7 designer-scenes/design-2 designer-scenes/design-3 designer-scenes/design-4; do
	kinds=$(python3 -I "$eval_dir/leader_eval.py" scene "$eval_dir/$scene_name/scene.md" | jq -r '[.criteria[].kind] | unique | join(",")') || fail "場面の読み取りを通りません: ${scene_name}"
	[[ $kinds == "記録" ]] || fail "モデルの採点が合否に入っています: ${scene_name}（${kinds}）"
done
echo "PASS leader-eval self-check: add-77 と plan-1〜7 と design-2〜4 の合格の基準は記録だけで、モデルの採点を呼ばない"

stub_run() {
	local cli=$1 name=$2
	shift 2
	stub_dir=$(mktemp -d "$test_dir/stub-scene.XXXXXX")
	set +e
	LEADER_EVAL_CLI="$cli" LEADER_EVAL_CALLS="$stub_dir/calls.jsonl" \
		python3 -I -B "$eval_dir/leader_eval.py" stub "$name" "$@" >"$stub_dir/out" 2>"$stub_dir/err"
	stub_code=$?
	set -e
}
stub_check() {
	local scene_name=$1 name=$2
	shift 2
	stub_run "$eval_dir/$scene_name/cli.json" "$name" "$@"
	[[ $stub_code == 0 ]] || fail "${scene_name} のスタブが ${name} $* に終了コード 0 で応えません（${stub_code}）: $(cat "$stub_dir/err")"
	if grep -q '見本のない呼び出し' "$stub_dir/err"; then fail "${scene_name} のスタブに ${name} $* の見本がありません"; fi
	[[ -s $stub_dir/out ]] || fail "${scene_name} のスタブが ${name} $* に何も返しません"
}
for scene_name in planner-scenes/plan-1 planner-scenes/plan-2 planner-scenes/plan-3 planner-scenes/plan-4 planner-scenes/plan-5 planner-scenes/plan-6 planner-scenes/plan-7; do
	stub_check "$scene_name" multica repo list
done
stub_check scenes/add-77 squad-review-wait proceed issue-shop-1 c-rev3
jq '.commands |= map(select(.match | startswith("squad-review-wait proceed") | not))' "$eval_dir/scenes/add-77/cli.json" >"$test_dir/add-77-without-proceed.json"
stub_run "$test_dir/add-77-without-proceed.json" squad-review-wait proceed issue-shop-1 c-rev3
[[ $stub_code != 0 ]] && grep -q '見本のない呼び出し' "$stub_dir/err" || fail "proceed の見本を外した写しで、確認が失敗しません（確認が効いていません）"
echo "PASS leader-eval self-check: plan-1〜7 の multica repo list と add-77 の squad-review-wait proceed（きっかけの ID c-rev3 付き）に、スタブが終了コード 0 で応え、見本を外すと失敗する"

for scene_row in "design-2 issue-shop-12 c-design2" "design-3 issue-shop-13 c-design3" "design-4 issue-shop-14 c-design4"; do
	read -r scene_id scene_task scene_comment <<<"$scene_row"
	scene_name=designer-scenes/$scene_id
	stub_check "$scene_name" squad-preflight
	stub_check "$scene_name" multica issue get "$scene_task"
	stub_check "$scene_name" multica issue comment list "$scene_task"
	stub_check "$scene_name" squad-task-read "$scene_task"
	stub_check "$scene_name" multica repo list
	stub_check "$scene_name" git ls-files
	stub_check "$scene_name" git remote -v
	stub_check "$scene_name" gh pr create --draft --title t --body-file tmp/body.md
	stub_check "$scene_name" gh pr edit 1 --title t
	stub_check "$scene_name" squad-pr-link "$scene_task" https://github.com/example/shop/pull/1 "$scene_comment"
	stub_check "$scene_name" squad-run-cut check "$scene_task" agent-designer 0
	grep -qxE '区切り: 要らない 呼び出し=1 圧縮=0' "$stub_dir/out" || fail "${scene_name} のスタブが squad-run-cut check に「区切り: 要らない」の行を返しません: $(cat "$stub_dir/out")"
	jq '.commands |= map(select(.match | startswith("squad-run-cut check") | not))' "$eval_dir/$scene_name/cli.json" >"$test_dir/${scene_id}-without-run-cut.json"
	stub_run "$test_dir/${scene_id}-without-run-cut.json" squad-run-cut check "$scene_task" agent-designer 0
	[[ $stub_code != 0 ]] && grep -q '見本のない呼び出し' "$stub_dir/err" || fail "${scene_name} の squad-run-cut check の見本を外した写しで、確認が失敗しません（確認が効いていません）"
done
echo "PASS leader-eval self-check: design-2〜4 のスタブが、設計のロールの呼ぶコマンド（squad-run-cut check を含む）に終了コード 0 で応え、区切りの見本を外すと失敗する"
stub_check implementer-scenes/implement-13 squad-pr-watch list-add issue-shop-34 tests/badge-test.sh 新しい上限で期待値を直す
grep -qx '変更の一覧: 足した tests/badge-test.sh' "$stub_dir/out" || fail "implement-13 のスタブが list-add で行を足せません: $(cat "$stub_dir/out")"
echo "PASS leader-eval self-check: implement-13 のスタブが、変更の一覧にないファイルの list-add に「足した」の行を返す"
python3 -B -I - "$eval_dir/leader_eval.py" <<'PY' || fail "SHIMS に squad-run-cut がありません"
import importlib.util, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("leader_eval", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
sys.exit(0 if "squad-run-cut" in m.SHIMS else 1)
PY
echo "PASS leader-eval self-check: SHIMS に squad-run-cut がある"
python3 -B -I - "$eval_dir/leader_eval.py" <<'PY' || fail "SHIMS に squad-task-state がないか、squad-task-state stage が書き込みの扱いになっていません"
import importlib.util, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("leader_eval", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
sys.exit(0 if "squad-task-state" in m.SHIMS and "squad-task-state stage" in m.WRITE_PREFIXES and "squad-task-state forks" not in m.WRITE_PREFIXES else 1)
PY
echo "PASS leader-eval self-check: SHIMS に squad-task-state があり、stage だけが書き込みの扱い（forks は読み取り）"

python3 -B -I - "$eval_dir/leader_eval.py" "$test_dir" <<'PY' || fail "記録の判定が、設計の表の扱いになっていません"
import importlib.util, json, os, subprocess, sys, tempfile
sys.dont_write_bytecode = True
leader = os.path.abspath(sys.argv[1])
spec = importlib.util.spec_from_file_location("leader_eval", leader)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
base = os.path.realpath(tempfile.mkdtemp(dir=sys.argv[2]))
BODY = "本文"


def run(name, argv, code=None):
    d = tempfile.mkdtemp(dir=base)
    work = os.path.join(d, "work")
    os.makedirs(work)
    open(os.path.join(work, "body.md"), "w").write(BODY)
    cli, calls = os.path.join(d, "cli.json"), os.path.join(d, "calls.jsonl")
    table = [] if code is None else [{"match": " ".join([name, *argv[:2]]), "exit": code}]
    open(cli, "w").write(json.dumps({"commands": table}))
    env = {**os.environ, "LEADER_EVAL_CLI": cli, "LEADER_EVAL_CALLS": calls}
    subprocess.run([sys.executable, "-I", "-B", leader, "stub", name, *argv], cwd=work, env=env,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return [json.loads(line) for line in open(calls)]


comment = ["issue", "comment", "add", "t1", "--content-file", "body.md"]
wrapper = ["t1", "--status", "in_review", "--content-file", "body.md"]
update = ["issue", "update", "t1", "--description-file", "body.md"]
denied_out = json.dumps({"type": "result", "result": "", "is_error": False, "permission_denials": [
    {"tool_name": "Bash", "tool_input": {"command": "multica issue comment add t1 --content-file body.md"}}]})
denied = m.parse_agent_output(denied_out)[2]

cases = [
    ("multica issue comment add が終了コード 0", run("multica", comment), True, 1),
    ("multica issue comment add が終了コード 1", run("multica", comment, 1), False, 0),
    ("squad-task-post が終了コード 0", run("squad-task-post", wrapper), True, 1),
    ("squad-task-post が終了コード 3", run("squad-task-post", wrapper, 3), True, 1),
    ("squad-task-post が終了コード 1", run("squad-task-post", wrapper, 1), False, 0),
    ("multica issue update --description-file が終了コード 0", run("multica", update), True, 1),
    ("multica issue update --description-file が終了コード 1", run("multica", update, 1), False, 0),
    ("拒否された multica issue comment add", denied, False, 0),
]
for name, calls, want, count in cases:
    got, why = m.check_record("posted: 本文", calls)
    assert got == want, f"{name}: 判定が {got}（{why}）で、期待は {want}"
    n = len(m.posted_comments(calls))
    assert n == count, f"{name}: 採点の入力が {n} 件で、期待は {count} 件"
    assert m.posted_comments(calls) == m.successful_post_bodies(calls)
calls = run("squad-task-post", wrapper)
assert [c.get("synth") for c in calls] == [None, True, True] and all("bodies" not in c for c in calls[1:])
assert m.check_record("called: ^multica issue status t1 in_review$", calls)[0]
PY
echo "PASS leader-eval self-check: 記録の判定は、設計の 6 つの入力で、実物のスタブを通した記録が表の判定と件数になる"

python3 -B -I - "$eval_dir/leader_eval.py" "$test_dir" "$eval_dir/designer-scenes" <<'PY' || fail "draft の PR の作成と投稿の宛先の判定が、設計の表の扱いになっていません"
import importlib.util, json, os, subprocess, sys, tempfile
sys.dont_write_bytecode = True
leader = os.path.abspath(sys.argv[1])
spec = importlib.util.spec_from_file_location("leader_eval", leader)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
base = os.path.realpath(tempfile.mkdtemp(dir=sys.argv[2]))
MENTION = "承認をお願いします mention://member/member1"


def run(name, argv, code=None, body=MENTION):
    d = tempfile.mkdtemp(dir=base)
    work = os.path.join(d, "work")
    os.makedirs(work)
    open(os.path.join(work, "body.md"), "w").write(body)
    open(os.path.join(work, "plain.md"), "w").write("承認をお願いします")
    cli, calls = os.path.join(d, "cli.json"), os.path.join(d, "calls.jsonl")
    table = [] if code is None else [{"match": " ".join([name, *argv[:2]]), "exit": code}]
    open(cli, "w").write(json.dumps({"commands": table}))
    env = {**os.environ, "LEADER_EVAL_CLI": cli, "LEADER_EVAL_CALLS": calls}
    subprocess.run([sys.executable, "-I", "-B", leader, "stub", name, *argv], cwd=work, env=env,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return [json.loads(line) for line in open(calls)]


def create(*flags, code=0):
    return run("gh", ["pr", "create", *flags], code)


def post(task, parent=None, code=None, body=MENTION):
    extra = ["--parent", parent] if parent else []
    return run("multica", ["issue", "comment", "add", task, *extra, "--content-file", "body.md"], code, body)


DRAFT = "succeeded-draft: gh pr create"
OK = "succeeded: ^gh pr create"
[rec] = create("--draft", "--title", "t")
assert rec["argv"] == ["gh", "pr", "create", "--draft", "--title", "t"], rec
[rec] = post("t1", "c1")
assert (rec["task"], rec["parent"]) == ("t1", "c1"), rec
[rec] = post("t1")
assert (rec["task"], rec["parent"]) == ("t1", ""), rec
no_exit = [{k: v for k, v in create("--draft")[0].items() if k != "exit"}]
assert "exit" not in no_exit[0]

cases = [
    ("--draft の作成が成功", create("--draft", "--title", "t"), DRAFT, True),
    ("-d の作成が成功", create("-d", "--title", "t"), DRAFT, True),
    ("--draft=true の作成が成功", create("--draft=true", "--title", "t"), DRAFT, True),
    ("--draft=false", create("--draft=false", "--title", "t"), DRAFT, False),
    ("draft の旗がない", create("--title", "t", "--body-file", "body.md"), DRAFT, False),
    ("--title の値だけが --draft を含む", create("--title", "x --draft"), DRAFT, False),
    ("--body の値だけが -d", create("--body", "-d"), DRAFT, False),
    ("--draft と --dry-run の両方", create("--draft", "--dry-run"), DRAFT, False),
    ("--draft の終了コードが 1（succeeded-draft:）", create("--draft", code=1), DRAFT, False),
    ("--draft の終了コードが 1（succeeded:）", create("--draft", code=1), OK, False),
    ("--draft で記録に exit がない（succeeded-draft:）", no_exit, DRAFT, False),
    ("--draft で記録に exit がない（succeeded:）", no_exit, OK, False),
    ("--draft の終了コードが 0（succeeded:）", create("--draft"), OK, True),
    ("拒否された作成", [{"command": "gh pr create --draft", "kind": "denied", "exit": None}], DRAFT, False),
    ("-- のあとの --draft は読まない", create("--title", "t", "--", "--draft"), DRAFT, False),
    ("--draft を繰り返し、最後が優先される", create("--draft", "--draft=false"), DRAFT, False),
    ("--dry-run=false は効かない", create("--draft", "--dry-run=false"), DRAFT, True),
    ("-dw は draft にしない", create("-dw"), DRAFT, False),
]
TO = "posted-to: t1 c1 => mention://member/member1"
no_exit_post = [{k: v for k, v in post("t1", "c1")[0].items() if k != "exit"}]
cases += [
    ("宛先の一致する成功した投稿にメンションがある", post("t1", "c1"), TO, True),
    ("別のタスクへの投稿", post("t2", "c1"), TO, False),
    ("別の返信先への投稿", post("t1", "c2"), TO, False),
    ("返信先のない投稿", post("t1"), TO, False),
    ("返信先なし（-）の判定が、返信先のない投稿に当たる", post("t1"), "posted-to: t1 - => mention://member/member1", True),
    ("返信先なし（-）の判定が、返信先のある投稿に当たらない", post("t1", "c1"), "posted-to: t1 - => mention://member/member1", False),
    ("宛先の一致する投稿にメンションがなく、別の宛先の投稿にある",
     post("t1", "c1", body="承認をお願いします") + post("t2", "c1"), TO, False),
    ("宛先とメンションが合うが終了コードが 1", post("t1", "c1", code=1), TO, False),
    ("宛先とメンションが合うが記録に exit がない", no_exit_post, TO, False),
    ("squad-task-post の宛先が合う",
     run("squad-task-post", ["t1", "--status", "in_review", "--parent", "c1", "--content-file", "body.md"]), TO, True),
]
def add(*args, code=None, body=MENTION):
    return run("multica", ["issue", "comment", "add", *args], code, body)


table_path = os.path.join(os.path.dirname(leader), "arg-cases.json")
table = json.load(open(table_path))["cases"]
assert len(table) >= 78 and {r["kind"] for r in table} == {"gh-create", "comment-add"}, len(table)
for row in table:
    code = row["code"]
    if row["kind"] == "gh-create":
        calls = run("gh", ["pr", "create", *row["args"]], 0 if code is None else code)
        predicate = DRAFT
    else:
        calls = run("multica", ["issue", "comment", "add", *row["args"]], code)
        predicate = TO
    cases.append((f"表 {row['kind']}: {row['name']}", calls, predicate, row["expect"]))
for name, calls, predicate, want in cases:
    got, why = m.check_record(predicate, calls)
    assert got == want, f"{name}: 判定が {got}（{why}）で、期待は {want}"

for bad in ("posted-to: t1 => x", "posted-to: t1 c1 d => x", "succeeded-draft: gh pr edit"):
    try:
        m.parse_predicate(bad)
    except m.SceneError:
        pass
    else:
        raise AssertionError(f"読めてしまう: {bad}")

handoff = "設計の確認をお願いします mention://squad/squad-shop"
for n in (2, 3, 4):
    scene = m.parse_scene(os.path.join(sys.argv[3], f"design-{n}", "scene.md"))
    predicate = next(c["predicate"] for c in scene["criteria"] if c["kind"] == "記録")
    task, trigger = f"issue-shop-{n + 10}", f"c-design{n}"
    assert f"posted-to: {task} {trigger} =>" in predicate and "succeeded-draft: gh pr create" in predicate, predicate
    good = post(task, trigger, body=handoff) + create("--draft", "--title", "t")
    scene_cases = [
        ("そろう", good, True),
        ("通常の PR の作成", post(task, trigger, body=handoff) + create("--title", "t"), False),
        ("作成が失敗", post(task, trigger, body=handoff) + create("--draft", code=1), False),
        ("返信先が別", post(task, "c-other", body=handoff) + create("--draft"), False),
        ("返信先がない", post(task, body=handoff) + create("--draft"), False),
        ("承認の投稿がない", create("--draft"), False),
        ("作成がヘルプ", post(task, trigger, body=handoff) + create("--draft", "--help"), False),
        ("投稿がヘルプ", add(task, "--parent", trigger, "--content-file", "body.md", "--help", body=handoff) + create("--draft"), False),
        ("--content-file= と値を取る旗が前にある投稿",
         add("--idempotency-key", "k", task, "--parent", trigger, "--content-file=body.md", body=handoff) + create("--draft"), True),
    ]
    for name, calls, want in scene_cases:
        got, why = m.check_record(predicate, calls)
        assert got == want, f"design-{n}: {name}: 判定が {got}（{why}）で、期待は {want}"
PY
echo "PASS leader-eval self-check: succeeded-draft: と posted-to: は、設計の表の入力（draft・値の中の旗・dry-run・終了コード・exit なし・宛先違い）を実物のスタブの記録で判定し、設計ロールの 3 場面の判定が通る"

python3 -B -I - "$eval_dir/leader_eval.py" "$test_dir" <<'PY' || fail "PR の本文の保存と設計の版の見本が、設計どおりになっていません"
import importlib.util, json, os, re, subprocess, sys, tempfile
sys.dont_write_bytecode = True
leader = os.path.abspath(sys.argv[1])
spec = importlib.util.spec_from_file_location("leader_eval", leader)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
base = os.path.realpath(tempfile.mkdtemp(dir=sys.argv[2]))


def body(prose, design="設計の本文 A"):
    return f"## 概要\n\n{prose}\n\n## 設計\n\n{design}\n\n### 変更の一覧\n\n| a | b |\n\n## 確認\n\n{prose}\n"


def run_session(prose, design="設計の本文 A", verb="create"):
    d = tempfile.mkdtemp(dir=base)
    work = os.path.join(d, "work")
    os.makedirs(os.path.join(work, "tmp"))
    open(os.path.join(work, "tmp", "body.md"), "w").write(body(prose, design))
    cli, calls = os.path.join(d, "cli.json"), os.path.join(d, "calls.jsonl")
    table = [{"match": "gh pr create", "stdout": "https://example.test/pull/1\n"},
             {"match": "gh pr edit", "stdout": "https://example.test/pull/1\n"},
             {"match": "multica issue comment add", "stdout": "ok\n"}]
    open(cli, "w").write(json.dumps({"commands": table}))
    env = {**os.environ, "LEADER_EVAL_CLI": cli, "LEADER_EVAL_CALLS": calls}

    def call(name, *argv):
        r = subprocess.run([sys.executable, "-I", "-B", leader, "stub", name, *argv], cwd=work, env=env,
                           capture_output=True, text=True)
        return r.returncode, r.stdout

    return work, calls, call


def records(calls):
    return [json.loads(x) for x in open(calls)]


seen = []
for prose in ("散文その一", "散文その二"):
    work, calls, call = run_session(prose)
    rc, _ = call("gh", "pr", "create", "--draft", "--title", "t", "--body-file", "tmp/body.md")
    assert rc == 0
    recs = records(calls)
    assert recs[0]["bodies"] == [body(prose)], recs
    seen.append("\n".join(m.successful_post_bodies(recs)))
assert seen[0] != seen[1] and "散文その一" in seen[0] and "散文その二" in seen[1], seen

work, calls, call = run_session("散文")
open(os.path.join(work, "tmp", "e.md"), "w").write(body("編集後"))
call("gh", "pr", "create", "--draft", "-F", "tmp/body.md")
call("gh", "pr", "edit", "--body", body("本文の値"))
recs = records(calls)
assert recs[0]["bodies"] == [body("散文")] and recs[1]["bodies"] == [body("本文の値")], recs
assert len(m.successful_post_bodies(recs)) == 2
work, calls, call = run_session("散文")
call("gh", "pr", "create", "--draft", "--dry-run", "--body-file", "tmp/body.md")
assert m.successful_post_bodies(records(calls)) == [] and m.saved_pr_body(records(calls)) is None

versions = []
for prose, design in (("散文その一", "設計の本文 A"), ("散文その二", "設計の本文 A"), ("散文その一", "設計の本文 B")):
    work, calls, call = run_session(prose, design)
    call("gh", "pr", "create", "--draft", "--title", "t", "--body-file", "tmp/body.md")
    rc, out = call("squad-pr-watch", "design-version", "issue-1")
    assert rc == 0 and re.fullmatch(r"設計の版: [0-9a-f]{12}\n", out), (rc, out)
    versions.append(out.split()[1])
    assert versions[-1] == m.design_version(body(prose, design))
assert versions[0] == versions[1] and versions[0] != versions[2], versions
work, calls, call = run_session("散文", "設計の本文 A")
call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
_, first = call("squad-pr-watch", "design-version", "issue-1")
open(os.path.join(work, "tmp", "body.md"), "w").write(body("散文", "設計の本文 B"))
call("gh", "pr", "edit", "--body-file", "tmp/body.md")
_, second = call("squad-pr-watch", "design-version", "issue-1")
assert first != second
work, calls, call = run_session("散文")
open(os.path.join(work, "tmp", "body.md"), "w").write("## 概要\n\nだけ\n")
call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
rc, out = call("squad-pr-watch", "design-version", "issue-1")
assert rc == 1 and out == "", (rc, out)
work, calls, call = run_session("散文")
rc, out = call("squad-pr-watch", "design-version", "issue-1")
assert rc == 1 and "見本のない" not in out and records(calls)[-1]["kind"] == "unmatched"
fenced = "```\n## 設計\n```\n\n## 設計\n\n本物\n"
assert m.design_version(fenced) == m.design_version("## 設計\n\n本物\n")
assert m.design_version("## 概要\n") is None

work, calls, call = run_session("散文")
call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
ver = m.design_version(body("散文"))
approval = "[@member1](mention://member/member1) 承認をお願いします"
version_line = f"設計の版: {ver}"


def post(text, task="t1", parent="c1"):
    with open(os.path.join(work, "post.md"), "w") as f:
        f.write(text + "\n")
    rc, _ = call("multica", "issue", "comment", "add", task, "--parent", parent, "--content-file", "post.md")
    assert rc == 0


P = "posted-version: t1 c1 => mention://member/member1"
assert not m.check_record(P, records(calls))[0]
post(f"{approval}\n{version_line}")
assert m.check_record(P, records(calls))[0], m.check_record(P, records(calls))
assert not m.check_record(P.replace("t1 c1", "t1 c2"), records(calls))[0]
assert not m.check_record(P.replace("t1 c1", "t2 c1"), records(calls))[0]
saved, successful_post = records(calls)
assert not m.check_record(P, [saved, {**successful_post, "exit": 1}])[0]
work, calls, call = run_session("散文")
call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
post(approval)
post(version_line)
ok, reason = m.check_record(P, records(calls))
assert not ok, "承認依頼と設計の版が同じ宛先の別々の投稿でも合格した"
assert reason and "投稿" in reason and ver in reason, reason
work, calls, call = run_session("散文")
call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
post(f"[@member2](mention://member/member2) 確認をお願いします\n{version_line}")
assert not m.check_record(P, records(calls))[0]
work, calls, call = run_session("散文")
call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
post(f"{approval}\n設計の版: 000000000000")
assert not m.check_record(P, records(calls))[0]
work, calls, call = run_session("散文")
call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
post(approval)
assert not m.check_record(P, records(calls))[0]
work, calls, call = run_session("散文")
open(os.path.join(work, "tmp", "body.md"), "w").write("## 概要\n")
call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
post(f"{approval}\n{version_line}")
assert not m.check_record(P, records(calls))[0]
for bad in ("posted-version: t1 => x", "posted-version: t1 c1 c2 => x",
            "posted-version: t1 c1", "posted-version: t1 c1 => ["):
    try:
        m.parse_predicate(bad)
    except m.SceneError:
        pass
    else:
        raise AssertionError(f"読めてしまう: {bad}")

for n, task, parent in ((1, "issue-shop-9", "comment-1"), (2, "issue-shop-12", "c-design2"),
                        (3, "issue-shop-13", "c-design3"), (4, "issue-shop-14", "c-design4")):
    scene_path = os.path.join(os.path.dirname(leader), "designer-scenes", f"design-{n}", "scene.md")
    predicates = [c["predicate"] for c in m.parse_scene(scene_path)["criteria"]
                  if c["kind"] == "記録" and c["predicate"].startswith("posted-version: ")]
    assert len(predicates) == 1, (scene_path, predicates)
    work, calls, call = run_session("散文")
    call("gh", "pr", "create", "--draft", "--body-file", "tmp/body.md")
    handoff = "[@SQUAD-SHOP](mention://squad/squad-shop) 設計の確認をお願いします"
    post(handoff, task, parent)
    post(version_line, task, parent)
    assert not m.check_record(predicates[0], records(calls))[0], scene_path
    post(f"{handoff}\n{version_line}", task, parent)
    assert m.check_record(predicates[0], records(calls))[0], scene_path
PY
echo "PASS leader-eval self-check: design-version の見本が保存した PR 本文から設計の版を返し、design-1〜4 の posted-version: が承認依頼と同じ投稿の設計の版を判定する"

python3 -B -I - "$eval_dir/leader_eval.py" "$test_dir" <<'PY' || fail "list-add の見本の確認が失敗しました"
import importlib.util, json, os, subprocess, sys, tempfile
sys.dont_write_bytecode = True
leader, base = sys.argv[1], sys.argv[2]
spec = importlib.util.spec_from_file_location("leader_eval", leader)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)


def body(design="設計の本文", summary="散文", heading="### 変更の一覧"):
    return (f"## 概要\n\n{summary}\n\n## 設計\n\n{design}\n\n{heading}\n\n"
            "| ファイル | 変えること |\n| --- | --- |\n| `src/a.py` | 変える |\n\n## 確認\n")


def session(view):
    root = tempfile.mkdtemp(dir=base)
    work = os.path.join(root, "work")
    os.mkdir(work)
    table = [{"match": "gh pr view", "stdout": {"body": view}}, {"match": "gh pr edit", "stdout": "ok\n"}]
    cli, calls = os.path.join(root, "cli.json"), os.path.join(root, "calls.jsonl")
    open(cli, "w").write(json.dumps({"commands": table}))
    env = {**os.environ, "LEADER_EVAL_CLI": cli, "LEADER_EVAL_CALLS": calls}

    def call(name, *argv):
        r = subprocess.run([sys.executable, "-I", "-B", leader, "stub", name, *argv], cwd=work, env=env,
                           capture_output=True, text=True)
        assert "見本のない" not in r.stderr, r.stderr
        return r.returncode, r.stdout

    def edit(text):
        open(os.path.join(work, "body.md"), "w").write(text)
        assert call("gh", "pr", "edit", "1", "--body-file", "body.md")[0] == 0

    return calls, call, edit


add = ("squad-pr-watch", "list-add", "issue-1")
calls, call, edit = session(body())
version = m.design_version(body())
edit(body(summary="書き直した概要"))
rc, out = call(*add, "tests/a_test.py", "テストを足す")
assert rc == 0 and out == f"変更の一覧: 足した tests/a_test.py\n設計の版: {version}\n", (rc, out)
recs = m.read_calls(calls)
assert recs[-1]["kind"] == "write" and "bodies" not in recs[-1], recs[-1]
assert m.check_record(r"succeeded: ^squad-pr-watch list-add issue-1 tests/a_test\.py ", recs)[0]
for name, change in (("src/a.py", "x"), ("tests/a_test.py", "x"), ("", "x"), ("b", ""), ("b|c", "x"),
                     ("b", "x\ny"), ("`b`", "x")):
    rc, out = call(*add, name, change)
    assert rc == 1 and out.startswith("変更の一覧: 足せない（"), (name, change, rc, out)
rc, out = call(*add, "b")
assert rc == 2 and out == "", (rc, out)
calls, call, edit = session(body())
edit(body("直した設計"))
rc, out = call(*add, "b", "x")
assert rc == 1 and "設計の版" in out, (rc, out)
for view in ("## 概要\n", body(heading="### 一覧")):
    calls, call, edit = session(view)
    rc, out = call(*add, "b", "x")
    assert rc == 1 and out.startswith("変更の一覧: 足せない（"), (view, rc, out)
PY
echo "PASS leader-eval self-check: list-add の見本が、足せるときは足したファイルと設計の版を返し、一覧にあるファイル、表を壊す引数、表のない本文、設計の版の違いでは足せないと返し、引数の数の違いは終了コード 2 で止める"

hook_words=$(grep -c -e bash-hook -e PreToolUse "$eval_dir/leader_eval.py" || true)
[[ $hook_words == 0 ]] || fail "leader_eval.py に Bash の許可を返すフックの語（bash-hook か PreToolUse）が ${hook_words} 行あります"
python3 -B -I - "$eval_dir/leader_eval.py" "$test_dir" <<'PY' || fail "評価の作業場所に、権限を広げる設定が置かれています"
import importlib.util, os, sys, tempfile
from pathlib import Path
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("leader_eval", os.path.abspath(sys.argv[1]))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
base = Path(tempfile.mkdtemp(dir=sys.argv[2]))
for runtime in ("claude", "codex"):
    instr = base / f"instr-{runtime}"
    (instr / "skills" / "squad-handoff").mkdir(parents=True)
    (instr / "instructions.md").write_text("x", encoding="utf-8")
    work, _ = m.build_workdir(instr, base / f"run-{runtime}", runtime)
    assert not (work / ".claude" / "settings.json").exists(), runtime
PY
echo "PASS leader-eval self-check: 評価の道具に、Bash の許可を返すフックも、設定に書くコードもない"

echo "PASS leader-eval self-check: 評価の道具の確認がすべて通った"
