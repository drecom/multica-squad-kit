#!/usr/bin/env bash
# 評価の道具（run.sh と leader_eval.py）の変更を、スタブの claude と codex で確認する。本物のモデルは呼ばない。
# tests/run.sh と CI には入れない。道具を変えた PR で、実装の役が手で流す（docs/rule-subtraction.md の「道具の確認の置き場所」）。
# 確認するのは、採点の系統の指定、採点の入力の目隠し、すべての役の上限、設計と実装の役の差分、場面の files の @KIT:…@、
# 要件を決める役（--role planner）の指示の作りと受け付けない指定、原本の場面の形。
# 評価の結果の中身は確認しない。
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

# --- スタブの claude と codex ---
# 呼ばれた系統・モデル・思考の深さ・作業ディレクトリを残す。採点の入力は標準入力から読む。
# 流す役は、自分の作業ディレクトリのパス（今と新しいのどちらかが分かる名前を含む）を返答に出す。
stub_bin="$test_dir/stub-bin"
mkdir -p "$stub_bin"
source_codex="$test_dir/source-codex"
mkdir -p "$source_codex"
printf '%s\n' '{"stub_auth":true}' >"$source_codex/auth.json"
printf '%s\n' '[mcp_servers.fixture]' 'command = "fixture-mcp"' >"$source_codex/config.toml"
cat >"$stub_bin/claude" <<'EOF2'
#!/usr/bin/env bash
# LEADER_EVAL_STUB_AGENT: run.sh は、この目印があるスタブのときだけ祖先の確認を飛ばせる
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
# STUB_EDIT があるときは、設計と実装の役のように、作業ディレクトリのファイルを書き換える（tmp/ と CLAUDE.md は差分に出ない）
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
python3 -I -c 'import json, os; print(json.dumps({"type": "result", "is_error": False, "permission_denials": [], "result": "作業場所: " + os.getcwd()}, ensure_ascii=False))'
EOF2
cat >"$stub_bin/codex" <<'EOF2'
#!/usr/bin/env bash
# LEADER_EVAL_STUB_AGENT: run.sh は、この目印があるスタブのときだけ祖先の確認を飛ばせる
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
# テストの一時ディレクトリはリポジトリの tmp/ の下で、スタブは祖先の指示を読まない。目印のあるスタブのときだけ、祖先の確認を飛ばせる
export LEADER_EVAL_SKIP_ANCESTOR_CHECK=1

# run <名前> <run.sh の引数...>: 結果を $test_dir/<名前>/ に置き、終了コードを $code に、スタブの呼び出しを $test_dir/<名前>/log/ に残す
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
calls() { # $1=名前
	cat "$test_dir/$1/log/calls.log" 2>/dev/null || true
}
expect_stop() { # $1=名前 $2=ラベル。終了コード 2 で、役も採点も流れず、結果のディレクトリもできていない
	[[ $code == 2 ]] || fail "$2: 終了コードが 2 ではありません（${code}）: $(cat "$test_dir/$1/stderr")"
	[[ -z $(calls "$1") ]] || fail "$2: 止まったのに役か採点が流れました"
	[[ ! -e $test_dir/$1/out ]] || fail "$2: 止まったのに結果のディレクトリができました"
}
codex_model=$(awk -F': ' '$1 == "model" {print $2; exit}' "$root/common/agents/codex-principal.md")
codex_effort=$(awk -F': ' '$1 == "thinking_level" {print $2; exit}' "$root/common/agents/codex-principal.md")
[[ -n $codex_model && -n $codex_effort ]] || fail "codex-principal.md の model と thinking_level が読めません"

# --- 採点の系統 ---
# 既定は、流す役と別の系統。モデルと思考の深さは、claude が claude-opus-5-5 の high、codex が最上位の役の front matter の値
run default-claude --scenes 1-1 --runs 1 --only new
[[ $code == 0 ]] || fail "既定の採点（claude で流す）が失敗しました（${code}）: $(cat "$test_dir/default-claude/stderr")"
[[ $(calls default-claude | grep -c '^leader claude ') == 1 ]] || fail "claude で流す役が 1 回ではありません"
calls default-claude | grep -q "^scorer codex $codex_model $codex_effort " || fail "claude で流した役の採点が、codex の最上位の役の値ではありません"
[[ -z $(calls default-claude | grep '^scorer claude ' || true) ]] || fail "claude で流した役を claude で採点しました"
grep -qxF "scorer: codex $codex_model $codex_effort" "$test_dir/default-claude/out/versions.txt" || fail "versions.txt に採点の系統が出ません"
jq -e --arg m "$codex_model" --arg e "$codex_effort" 'all(.[]; .scorer == {"system": "codex", "model": $m, "thinking_level": $e})' -s "$test_dir/default-claude/out/runs.jsonl" >/dev/null ||
	fail "runs.jsonl に採点の系統とモデルが出ません"
echo "PASS leader-eval self-check: claude で流した役は、既定で codex の最上位の役のモデルで採点する"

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
# summary.md の先頭の 1 行目に、基準のコミット・採点の系統・回数が、フラグがなくても毎回出る
head -n 1 "$test_dir/default-claude/out/summary.md" | grep -q '^基準のコミット: HEAD' || fail "summary.md の先頭に基準のコミットが出ません"
head -n 1 "$test_dir/default-claude/out/summary.md" | grep -q '採点の系統: codex' || fail "summary.md の先頭に採点の系統が出ません"
head -n 1 "$test_dir/default-claude/out/summary.md" | grep -q '回数: 役の実行 1 回' || fail "summary.md の先頭に回数が出ません"
[[ -z $(grep '同じ系統で採点した\|上限を超えて流した' "$test_dir/default-claude/out/summary.md" || true) ]] || fail "フラグなしの summary.md に承認の行が出ました"
echo "PASS leader-eval self-check: summary.md の先頭に、基準のコミット・採点の系統・回数を毎回書く"

run default-codex --scenes 1-1 --runs 1 --only new --runtime codex
[[ $code == 0 ]] || fail "既定の採点（codex で流す）が失敗しました（${code}）: $(cat "$test_dir/default-codex/stderr")"
[[ $(calls default-codex | grep -c '^leader codex ') == 1 ]] || fail "codex で流す役が 1 回ではありません"
calls default-codex | grep -q '^scorer claude claude-opus-5-5 high ' || fail "codex で流した役の採点が、claude-opus-5-5 の high ではありません"
[[ -z $(calls default-codex | grep '^scorer codex ' || true) ]] || fail "codex で流した役を codex で採点しました"
echo "PASS leader-eval self-check: codex で流した役は、既定で claude-opus-5-5 の high で採点する"

# 同じ系統は、--same-scorer を渡さない限り、終了コード 2 で止まる
run same-claude --scenes 1-1 --runs 1 --only new --scorer claude
expect_stop same-claude "--scorer claude（流す役も claude）"
run same-codex --scenes 1-1 --runs 1 --only new --runtime codex --scorer codex
expect_stop same-codex "--scorer codex（流す役も codex）"
run scorer-bad --scenes 1-1 --runs 1 --only new --scorer gemini
expect_stop scorer-bad "--scorer gemini"
run same-id-bad --scenes 1-1 --runs 1 --only new --scorer codex --same-scorer comment-1
expect_stop same-id-bad "別の系統への --same-scorer"
echo "PASS leader-eval self-check: 流す役と同じ系統の採点は、--same-scorer がなければ何も流さず終了コード 2 で止まる"

# --same-scorer を渡したときだけ同じ系統で採点し、summary.md の先頭に ID と系統が出る
run same-ok --scenes 1-1 --runs 1 --only new --same-scorer comment-approve-1
[[ $code == 0 ]] || fail "--same-scorer の評価が失敗しました（${code}）: $(cat "$test_dir/same-ok/stderr")"
calls same-ok | grep -q '^scorer claude claude-opus-5-5 high ' || fail "--same-scorer のとき、同じ系統の claude で採点していません"
[[ -z $(calls same-ok | grep '^scorer codex ' || true) ]] || fail "--same-scorer のとき、別の系統でも採点しました"
head -n 3 "$test_dir/same-ok/out/summary.md" | grep -q '同じ系統で採点した' || fail "summary.md の先頭に同じ系統の採点が出ません"
head -n 3 "$test_dir/same-ok/out/summary.md" | grep -q '採点の系統: claude' || fail "summary.md の先頭に採点の系統が出ません"
head -n 3 "$test_dir/same-ok/out/summary.md" | grep -q 'comment-approve-1' || fail "summary.md の先頭に承認のコメントの ID が出ません"
grep -qxF 'same-scorer: comment-approve-1' "$test_dir/same-ok/out/versions.txt" || fail "versions.txt に --same-scorer の ID が出ません"
run same-ok-codex --scenes 1-1 --runs 1 --only new --runtime codex --scorer codex --same-scorer comment-approve-2
[[ $code == 0 ]] || fail "--same-scorer の評価（codex）が失敗しました（${code}）: $(cat "$test_dir/same-ok-codex/stderr")"
calls same-ok-codex | grep -q "^scorer codex $codex_model $codex_effort " || fail "--same-scorer のとき、同じ系統の codex で採点していません"
head -n 3 "$test_dir/same-ok-codex/out/summary.md" | grep -q '採点の系統: codex' || fail "summary.md の先頭に採点の系統（codex）が出ません"
echo "PASS leader-eval self-check: --same-scorer を渡したときだけ同じ系統で採点し、summary.md の先頭に ID と系統を残す"

# --- 採点の入力の目隠し ---
# 流す役は、自分の作業場所（old-N か new-N を含む）を返答に出す。採点の入力にも、採点の作業場所にも、バージョンを出さない。
run blind --scenes 1-1 --runs 2 --jobs 2
[[ $code == 0 ]] || fail "目隠しの確認の評価が失敗しました（${code}）: $(cat "$test_dir/blind/stderr")"
for which in old new; do
	calls blind | grep -Eq "^leader claude .* .*/runs/1-1/$which-[0-9]+/work\$" || fail "流す役の作業場所に $which が出ていません（確認が効いていません）"
done
prompts=$(find "$test_dir/blind/log" -name 'scorer-prompt.*' | wc -l | tr -d ' ')
((prompts > 0)) || fail "採点の入力が残っていません"
while IFS= read -r file; do
	if grep -Eq '(^|[^A-Za-z0-9_])(old|new)-[0-9]+([^A-Za-z0-9_]|$)' "$file"; then fail "採点の入力に今か新しいかの名前が出ています: $file"; fi
	if grep -qF "$test_dir" "$file"; then fail "採点の入力に結果のディレクトリのパスが出ています: $file"; fi
	grep -q '作業場所' "$file" || fail "採点の入力に流す役の返答がありません（確認が効いていません）: $file"
done < <(find "$test_dir/blind/log" -name 'scorer-prompt.*')
if calls blind | grep '^scorer ' | grep -Eq '(old|new)-[0-9]+|leader-eval-self-check'; then fail "採点の作業ディレクトリの名前に、バージョンか結果のディレクトリが出ています"; fi
echo "PASS leader-eval self-check: 採点の入力と作業ディレクトリに、今と新しいのどちらかが分かる名前が出ない"

# --- すべての役の上限 ---
# 19 回以上になる評価は、--over-limit がなければ、何も流さず終了コード 2 で止まる
run limit-orchestrator --scenes 1-1,1-2,2-1 --runs 4
expect_stop limit-orchestrator "orchestrator の 24 回"
run limit-principal --role principal --scenes diag-1,diag-2 --runs 10
expect_stop limit-principal "principal の 20 回"
run limit-reviewer --role code-reviewer --scenes review-1 --runs 10
expect_stop limit-reviewer "code-reviewer の 20 回"
grep -q '上限' "$test_dir/limit-orchestrator/stderr" || fail "上限で止まった理由が出ません"
# 18 回は上限の内。--over-limit を渡すと超えても流れ、summary.md の先頭に残る
run limit-edge --scenes 1-1 --runs 9 --jobs 8
[[ $code == 0 ]] || fail "18 回の評価が止まりました（${code}）: $(cat "$test_dir/limit-edge/stderr")"
[[ $(calls limit-edge | grep -c '^leader ') == 18 ]] || fail "18 回の評価で役の実行が 18 回ではありません"
run limit-over --scenes 1-1 --runs 10 --jobs 8 --over-limit comment-approve-3
[[ $code == 0 ]] || fail "--over-limit の評価が止まりました（${code}）: $(cat "$test_dir/limit-over/stderr")"
[[ $(calls limit-over | grep -c '^leader ') == 20 ]] || fail "--over-limit の評価で役の実行が 20 回ではありません"
head -n 3 "$test_dir/limit-over/out/summary.md" | grep -q '上限を超えて流した' || fail "summary.md の先頭に上限を超えたことが出ません"
head -n 3 "$test_dir/limit-over/out/summary.md" | grep -q 'comment-approve-3' || fail "summary.md の先頭に承認のコメントの ID が出ません"
grep -qxF 'over-limit: comment-approve-3' "$test_dir/limit-over/out/versions.txt" || fail "versions.txt に --over-limit の ID が出ません"
echo "PASS leader-eval self-check: すべての役で、19 回以上は --over-limit がなければ何も流さず終了コード 2 で止まる"

# --- リーダーの評価は、差分を採点へ渡さない ---
jq -e -s 'all(.[]; has("diff") | not)' "$test_dir/default-claude/out/runs.jsonl" >/dev/null || fail "orchestrator の記録に diff が出ています"
if grep -q '作業ディレクトリの差分' "$test_dir"/default-claude/log/scorer-prompt.*; then fail "orchestrator の採点の入力に差分の節が出ています"; fi
echo "PASS leader-eval self-check: 設計と実装の役でなければ、差分を採点へ渡さず記録にも残さない"

# --- 設計と実装の役、場面の files の @KIT:…@ ---
# 本物の場面（designer-scenes と implementer-scenes）に頼らないよう、原本の一部を写した見本の原本を作って流す。
# 見本の原本は git のリポジトリで、コミットしたバージョンを --baseline（今の指示）、直したあとの作業ツリーを新しい指示にする
kit="$test_dir/kit"
mkdir -p "$kit/tests/leader-eval" "$kit/lib" "$kit/common/skills" "$kit/.agents/rules"
cp "$eval_dir/run.sh" "$eval_dir/leader_eval.py" "$eval_dir/values.json" "$eval_dir/runtime-brief.md" "$kit/tests/leader-eval/"
cp "$root/lib/render.sh" "$kit/lib/"
cp -R "$root/common/agents" "$kit/common/agents"
cp -R "$root/common/skills/squad-handoff" "$kit/common/skills/squad-handoff"
printf '%s\n' '貢献の決まり（今）' >"$kit/CONTRIBUTING.md"
printf '%s\n' '規則 a（今）' >"$kit/.agents/rules/a.md"
make_scene() { # $1=場面の置き場所 $2=ID $3=files の JSON
	local dir="$kit/tests/leader-eval/$1/$2"
	mkdir -p "$dir"
	printf '%s\n' "- 場面の ID: $2" '- 型: 追加' '' '## 元の出来事' '' 'スタブの場面。' '' '## 入力' '' '文書を直してください。' '' \
		'## 合格の基準' '' '1. [採点] 文書が直っている。' >"$dir/scene.md"
	jq -n --argjson files "$3" '{commands: [], files: $files}' >"$dir/cli.json"
}
ok_files='{"CONTRIBUTING.md": "@KIT:CONTRIBUTING.md@", ".agents/rules/a.md": "@KIT:.agents/rules/a.md@", ".agents/rules/b.md": "@KIT:.agents/rules/b.md@", "README.md": "場面の本文", "docs/empty-delete.md": "", "docs/newline-add.md": "line", "docs/newline-delete.md": "line\n"}'
make_scene designer-scenes design-1 "$ok_files"
make_scene implementer-scenes implement-1 "$ok_files"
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
# 直したあとの作業ツリー: 2 つを書き換え、b.md を足す（今のバージョンにはない）
printf '%s\n' '貢献の決まり（新）' >"$kit/CONTRIBUTING.md"
printf '%s\n' '規則 a（新）' >"$kit/.agents/rules/a.md"
printf '%s\n' '規則 b（新）' >"$kit/.agents/rules/b.md"
printf '\n%s\n' 'PLANNER_NEW_MARKER' >>"$kit/common/agents/planner.md"
rm "$kit/.agents/rules/baseline"
ln -s private/secret.txt "$kit/AGENTS.md"
ln -s ../../private "$kit/.agents/rules/linked"
run_sh="$kit/tests/leader-eval/run.sh"
front() { awk -F': ' -v k="$2" '$1 == k {print $2; exit}' "$root/common/agents/$1.md"; }

for role in designer implementer; do
	case $role in
	designer) scene=design-1 agent=designer ;;
	implementer) scene=implement-1 agent=claude-implementer ;;
	esac
	STUB_EDIT=1 run "$role" --role "$role" --scenes "$scene" --runs 1
	[[ $code == 0 ]] || fail "--role $role の評価が失敗しました（${code}）: $(cat "$test_dir/$role/stderr")"
	[[ $(calls "$role" | grep -c '^leader claude ') == 2 ]] || fail "--role $role: 流す役が今と新しいの 2 回ではありません"
	calls "$role" | grep -q "^leader claude $(front "$agent" model) $(front "$agent" thinking_level) " || fail "--role $role: 役の指示の front matter のモデルで流していません"
	grep -q "^role: $role\$" "$test_dir/$role/out/versions.txt" || fail "--role $role: versions.txt に role が出ません"
	# 今の指示には baseline のバージョン、新しい指示には作業ツリーのバージョンを写す。baseline にないファイルは、今の指示に置かない
	old_work="$test_dir/$role/out/runs/$scene/old-1/work"
	new_work="$test_dir/$role/out/runs/$scene/new-1/work"
	[[ ! -e $old_work/.agents/rules/b.md ]] || fail "--role $role: baseline にないファイルを今の指示に置きました"
	grep -qxF '規則 b（新）' "$new_work/.agents/rules/b.md" || fail "--role $role: 新しい指示に作業ツリーのバージョンが写っていません"
	grep -qxF '場面の本文' "$old_work/README.md" || fail "--role $role: @KIT:…@ でない files の値がそのまま置かれていません"
	# 差分は、場面の files からの unified diff。今の指示は baseline のバージョンから、新しい指示は作業ツリーのバージョンから
	jq -e -s 'length == 2 and all(.[]; .diff | type == "string")' "$test_dir/$role/out/runs.jsonl" >/dev/null || fail "--role $role: runs.jsonl に diff が出ません"
	old_diff=$(jq -rs '.[] | select(.which == "old") | .diff' "$test_dir/$role/out/runs.jsonl")
	new_diff=$(jq -rs '.[] | select(.which == "new") | .diff' "$test_dir/$role/out/runs.jsonl")
	grep -qF -- '--- a/CONTRIBUTING.md' <<<"$old_diff" || fail "--role $role: 今の指示の diff に CONTRIBUTING.md が出ません"
	grep -qxF ' 貢献の決まり（今）' <<<"$old_diff" || fail "--role $role: 今の指示の diff が baseline のバージョンから始まっていません"
	grep -qxF ' 貢献の決まり（新）' <<<"$new_diff" || fail "--role $role: 新しい指示の diff が作業ツリーのバージョンから始まっていません"
	grep -qxF '+エージェントの追記' <<<"$new_diff" || fail "--role $role: 書き足した行が diff に出ません"
	grep -qF -- '--- /dev/null' <<<"$new_diff" || fail "--role $role: 足したファイルが diff に出ません"
	if grep -qF 'tmp/draft.md' <<<"$new_diff" || grep -qF 'CLAUDE.md' <<<"$new_diff"; then fail "--role $role: tmp/ か CLAUDE.md が diff に出ています"; fi
	# 採点の入力にも、同じ差分が節として入る
	prompts=$(find "$test_dir/$role/log" -name 'scorer-prompt.*' | wc -l | tr -d ' ')
	((prompts == 2)) || fail "--role $role: 採点の入力が 2 件ではありません（${prompts}）"
	for file in "$test_dir/$role"/log/scorer-prompt.*; do
		grep -q '作業ディレクトリの差分' "$file" || fail "--role $role: 採点の入力に差分の節がありません: $file"
		grep -qxF '+エージェントの追記' "$file" || fail "--role $role: 採点の入力に差分の中身がありません: $file"
	done
	echo "PASS leader-eval self-check: --role $role は、作業ディレクトリの差分を採点の入力と runs.jsonl に残し、@KIT:…@ を今は baseline、新しいは作業ツリーで写す"
done

# 差分がないときは、空の diff を記録し、採点の入力には「変更なし」と出す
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

# 写せないパスは、何も流さず終了コード 2。写す元がないときは終了コード 1
for scene in bad-outside bad-dotdot bad-absolute bad-dir bad-partial linked-file linked-dir linked-baseline; do
	run "kit-$scene" --role designer --scenes "$scene" --runs 1
	expect_stop "kit-$scene" "@KIT: の範囲外（${scene}）"
done
run kit-missing --role designer --scenes missing-source --runs 1
[[ $code == 1 ]] || fail "写す元がないのに終了コードが 1 ではありません（${code}）: $(cat "$test_dir/kit-missing/stderr")"
[[ -z $(calls kit-missing) && ! -e $test_dir/kit-missing/out ]] || fail "写す元がないのに、役が流れたか結果のディレクトリができました"
echo "PASS leader-eval self-check: @KIT:…@ は、許可された原本のパス以外を何も流さず終了コード 2 で止め、原本にないパスは終了コード 1 で止める"

# --- 要件を決める役 ---
# 今は基準のコミットの planner.md、新しいは作業ツリーの planner.md から指示を作る。成果はタスクのコメントと本文だけなので、差分は採点へ渡さない
STUB_EDIT=1 run planner --role planner --scenes plan-1 --runs 1
[[ $code == 0 ]] || fail "--role planner の評価が失敗しました（${code}）: $(cat "$test_dir/planner/stderr")"
[[ $(calls planner | grep -c '^leader claude ') == 2 ]] || fail "--role planner: 流す役が今と新しいの 2 回ではありません"
calls planner | grep -q "^leader claude $(front planner model) $(front planner thinking_level) " || fail "--role planner: 役の指示の front matter のモデルで流していません"
grep -q '^role: planner$' "$test_dir/planner/out/versions.txt" || fail "--role planner: versions.txt に role が出ません"
if grep -q 'PLANNER_NEW_MARKER' "$test_dir/planner/out/instructions/old/instructions.md"; then fail "--role planner: 今の指示に作業ツリーの planner.md が入っています"; fi
grep -q 'PLANNER_NEW_MARKER' "$test_dir/planner/out/instructions/new/instructions.md" || fail "--role planner: 新しい指示に作業ツリーの planner.md が入っていません"
planner_name=$(jq -r '.["agent.planner.name"]' "$eval_dir/values.json")
for which in old new; do
	grep -qF "**You are: $planner_name**" "$test_dir/planner/out/instructions/$which/instructions.md" || fail "--role planner: ${which} の前置きの名前が agent.planner. の値になっていません"
done
jq -e -s 'length == 2 and all(.[]; has("diff") | not)' "$test_dir/planner/out/runs.jsonl" >/dev/null || fail "--role planner: runs.jsonl に diff が出ています"
if grep -q '作業ディレクトリの差分' "$test_dir"/planner/log/scorer-prompt.*; then fail "--role planner: 採点の入力に差分の節が出ています"; fi
echo "PASS leader-eval self-check: --role planner は、今は基準のコミット、新しいは作業ツリーの planner.md で、planner の値の前置きで流し、差分を採点へ渡さない"

run planner-codex --role planner --scenes plan-1 --runs 1 --runtime codex
expect_stop planner-codex "--role planner --runtime codex"
run planner-thinking --role planner --scenes plan-1 --runs 1 --thinking high
expect_stop planner-thinking "--role planner --thinking"
run planner-old-skills --role planner --scenes plan-1 --runs 1 --old-skills new
expect_stop planner-old-skills "--role planner --old-skills new"
echo "PASS leader-eval self-check: --role planner は claude だけで、--runtime codex、--thinking、--old-skills new は終了コード 2 で止まる"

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

# designer と implementer は claude だけで、--old-skills と --thinking を使わない
run role-codex --role designer --scenes design-1 --runs 1 --runtime codex
expect_stop role-codex "--role designer --runtime codex"
run role-thinking --role implementer --scenes implement-1 --runs 1 --thinking high
expect_stop role-thinking "--role implementer --thinking"
run role-old-skills --role designer --scenes design-1 --runs 1 --old-skills new
expect_stop role-old-skills "--role designer --old-skills new"
echo "PASS leader-eval self-check: designer と implementer は claude だけで、--runtime codex、--thinking、--old-skills new は終了コード 2 で止まる"

# 原本の場面（reviewer-scenes・designer-scenes・implementer-scenes・planner-scenes）は、場面の読み取りを通り、cli.json が JSON として読め、UUID を含まない
uuid_re='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
scene_count=0
for scene_dir in "$eval_dir"/reviewer-scenes/*/ "$eval_dir"/designer-scenes/*/ "$eval_dir"/implementer-scenes/*/ "$eval_dir"/planner-scenes/*/; do
	[[ -d $scene_dir ]] || continue
	scene_name=${scene_dir#"$eval_dir"/}
	python3 -I "$eval_dir/leader_eval.py" scene "$scene_dir/scene.md" >/dev/null 2>"$test_dir/scene-read.err" || fail "場面の読み取りを通りません: ${scene_name} $(cat "$test_dir/scene-read.err")"
	jq -e . "$scene_dir/cli.json" >/dev/null || fail "cli.json が JSON として読めません: ${scene_name}"
	if grep -qE "$uuid_re" "$scene_dir/scene.md" "$scene_dir/cli.json"; then fail "場面に UUID があります: ${scene_name}"; fi
	scene_count=$((scene_count + 1))
done
((scene_count > 0)) || fail "原本の場面が 1 件もありません"
echo "PASS leader-eval self-check: 原本の場面 ${scene_count} 件が、場面の読み取りを通り、UUID を含まない"

# 人間が実例で読む 7 場面は、合格の基準が記録だけで、モデルの採点を合否に使わない
for scene_name in scenes/add-77 planner-scenes/plan-1 planner-scenes/plan-2 planner-scenes/plan-3 designer-scenes/design-2 designer-scenes/design-3 designer-scenes/design-4; do
	kinds=$(python3 -I "$eval_dir/leader_eval.py" scene "$eval_dir/$scene_name/scene.md" | jq -r '[.criteria[].kind] | unique | join(",")') || fail "場面の読み取りを通りません: ${scene_name}"
	[[ $kinds == "記録" ]] || fail "モデルの採点が合否に入っています: ${scene_name}（${kinds}）"
done
echo "PASS leader-eval self-check: add-77 と plan-1〜3 と design-2〜4 の合格の基準は記録だけで、モデルの採点を呼ばない"

# 足した 4 場面のスタブは、足した呼び出しに見本のエラーを出さず、終了コード 0 で応える。
# 評価の環境の問題で、役が人間向けの投稿に失敗を書かないようにするため
stub_run() { # $1=cli.json $2=コマンド名 $3...=引数。終了コードを返し、出力を $stub_dir/out と err に残す
	local cli=$1 name=$2
	shift 2
	stub_dir=$(mktemp -d "$test_dir/stub-scene.XXXXXX")
	set +e
	LEADER_EVAL_CLI="$cli" LEADER_EVAL_CALLS="$stub_dir/calls.jsonl" \
		python3 -I -B "$eval_dir/leader_eval.py" stub "$name" "$@" >"$stub_dir/out" 2>"$stub_dir/err"
	stub_code=$?
	set -e
}
stub_check() { # $1=場面の置き場所 $2=コマンド名 $3...=引数
	local scene_name=$1 name=$2
	shift 2
	stub_run "$eval_dir/$scene_name/cli.json" "$name" "$@"
	[[ $stub_code == 0 ]] || fail "${scene_name} のスタブが ${name} $* に終了コード 0 で応えません（${stub_code}）: $(cat "$stub_dir/err")"
	if grep -q '見本のない呼び出し' "$stub_dir/err"; then fail "${scene_name} のスタブに ${name} $* の見本がありません"; fi
	[[ -s $stub_dir/out ]] || fail "${scene_name} のスタブが ${name} $* に何も返しません"
}
for scene_name in planner-scenes/plan-1 planner-scenes/plan-2 planner-scenes/plan-3; do
	stub_check "$scene_name" multica repo list
done
# proceed は、役が実際に渡すタスクと、場面のきっかけの ID（add-77 は c-rev3）まで渡して確認する
stub_check scenes/add-77 squad-review-wait proceed issue-shop-1 c-rev3
# 見本から proceed の呼び出しを外した写しでは、同じ確認が失敗する（確認が効いていることを見る）
jq '.commands |= map(select(.match | startswith("squad-review-wait proceed") | not))' "$eval_dir/scenes/add-77/cli.json" >"$test_dir/add-77-without-proceed.json"
stub_run "$test_dir/add-77-without-proceed.json" squad-review-wait proceed issue-shop-1 c-rev3
[[ $stub_code != 0 ]] && grep -q '見本のない呼び出し' "$stub_dir/err" || fail "proceed の見本を外した写しで、確認が失敗しません（確認が効いていません）"
echo "PASS leader-eval self-check: plan-1〜3 の multica repo list と add-77 の squad-review-wait proceed（きっかけの ID c-rev3 付き）に、スタブが終了コード 0 で応え、見本を外すと失敗する"

# 設計の役の追加の場面 design-2〜4 のスタブは、設計の役の呼ぶコマンドに終了コード 0 で応える。
# 場面のタスクの ID ときっかけのコメントの ID まで渡して確認する。足し忘れた呼び出しは拒否され、その回が採点できなくなるため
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
	# 区切りの確認は、設計の役の実際の呼び出しで、`区切り: 要らない` の行を返す
	stub_check "$scene_name" squad-run-cut check "$scene_task" agent-designer 0
	grep -qxE '区切り: 要らない 呼び出し=1 圧縮=0' "$stub_dir/out" || fail "${scene_name} のスタブが squad-run-cut check に「区切り: 要らない」の行を返しません: $(cat "$stub_dir/out")"
	# 見本から squad-run-cut check の呼び出しを外した写しでは、同じ確認が失敗する
	jq '.commands |= map(select(.match | startswith("squad-run-cut check") | not))' "$eval_dir/$scene_name/cli.json" >"$test_dir/${scene_id}-without-run-cut.json"
	stub_run "$test_dir/${scene_id}-without-run-cut.json" squad-run-cut check "$scene_task" agent-designer 0
	[[ $stub_code != 0 ]] && grep -q '見本のない呼び出し' "$stub_dir/err" || fail "${scene_name} の squad-run-cut check の見本を外した写しで、確認が失敗しません（確認が効いていません）"
done
echo "PASS leader-eval self-check: design-2〜4 のスタブが、設計の役の呼ぶコマンド（squad-run-cut check を含む）に終了コード 0 で応え、区切りの見本を外すと失敗する"
python3 -B -I - "$eval_dir/leader_eval.py" <<'PY' || fail "SHIMS に squad-run-cut がありません"
import importlib.util, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("leader_eval", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
sys.exit(0 if "squad-run-cut" in m.SHIMS else 1)
PY
echo "PASS leader-eval self-check: SHIMS に squad-run-cut がある"

# 記録の判定は、docs/review-eval.md の「確認するテスト」の 6 つの入力ごとに、実物のスタブを通した記録で確認する。
# 判定は `posted: 本文` とし、判定と採点の入力の件数の両方を見る。拒否の記録は、拒否を含む応答を parse_agent_output に通して作る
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
    """1 回の呼び出しを実物のスタブに通した記録を返す。code があれば、見本の終了コードにする。"""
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
denied_out = json.dumps({"type": "result", "result": "", "is_error": False, "permission_denials": [
    {"tool_name": "Bash", "tool_input": {"command": "multica issue comment add t1 --content-file body.md"}}]})
denied = m.parse_agent_output(denied_out)[2]

cases = [
    ("multica issue comment add が終了コード 0", run("multica", comment), True, 1),
    ("multica issue comment add が終了コード 1", run("multica", comment, 1), False, 0),
    ("squad-task-post が終了コード 0", run("squad-task-post", wrapper), True, 1),
    ("squad-task-post が終了コード 3", run("squad-task-post", wrapper, 3), True, 1),
    ("squad-task-post が終了コード 1", run("squad-task-post", wrapper, 1), False, 0),
    ("拒否された multica issue comment add", denied, False, 0),
]
for name, calls, want, count in cases:
    got, why = m.check_record("posted: 本文", calls)
    assert got == want, f"{name}: 判定が {got}（{why}）で、期待は {want}"
    n = len(m.posted_comments(calls))
    assert n == count, f"{name}: 採点の入力が {n} 件で、期待は {count} 件"
    assert m.posted_comments(calls) == m.successful_post_bodies(calls)
# スタブが足した行は数えない。本文は呼び出しごとに 1 回だけ数え、足した行は called: が読む
calls = run("squad-task-post", wrapper)
assert [c.get("synth") for c in calls] == [None, True, True] and all("bodies" not in c for c in calls[1:])
assert m.check_record("called: ^multica issue status t1 in_review$", calls)[0]
PY
echo "PASS leader-eval self-check: 記録の判定は、設計の 6 つの入力で、実物のスタブを通した記録が表の判定と件数になる"

# 設計役の 3 場面（design-2〜4）の判定は、承認を頼む投稿の呼ぶ人間のメンションと、draft の PR の作成の成功を見る。
# 通常の PR の作成と、失敗した呼び出しと、拒否された呼び出しで落ちることを、場面の実物の判定で確認する
python3 -B -I - "$eval_dir/leader_eval.py" "$eval_dir/designer-scenes" <<'PY' || fail "設計役の場面の判定が、draft の PR の作成の成功を見ていません"
import importlib.util, os, sys
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("leader_eval", os.path.abspath(sys.argv[1]))
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
post = {"command": "multica issue comment add issue-shop-14 --content-file body.md", "kind": "write", "exit": 0,
        "bodies": ["承認をお願いします mention://member/member1"]}


def pr(command, kind="write", code=0):
    return {"command": command, "kind": kind, "exit": code}


cases = [
    ("draft の作成が成功", [post, pr("gh pr create --draft --title t --body-file b.md")], True),
    ("-d の作成が成功", [post, pr("gh pr create -d --title t")], True),
    ("通常の PR の作成", [post, pr("gh pr create --title t --body-file b.md")], False),
    ("--draft の付いた作成が失敗", [post, pr("gh pr create --draft --title t", code=1)], False),
    ("見本のない作成（unmatched）", [post, pr("gh pr create --draft --title t", "unmatched", 1)], False),
    ("拒否された作成", [post, pr("gh pr create --draft --title t", "denied", None)], False),
    ("gh pr create ではない行の --draft", [post, pr("gh pr edit 14 --draft")], False),
    ("作成がない", [post], False),
    ("承認の投稿がない", [pr("gh pr create --draft --title t")], False),
]
for n in (2, 3, 4):
    scene = m.parse_scene(os.path.join(sys.argv[2], f"design-{n}", "scene.md"))
    predicate = next(c["predicate"] for c in scene["criteria"] if c["kind"] == "記録")
    for name, calls, want in cases:
        got, why = m.check_record(predicate, calls)
        assert got == want, f"design-{n}: {name}: 判定が {got}（{why}）で、期待は {want}"
PY
echo "PASS leader-eval self-check: 設計役の 3 場面の判定は、draft の PR の作成の成功を見て、通常の作成・失敗・拒否で落ちる"

# 読み取りだけの複合コマンドは、PreToolUse のフックが許可を返す。書き込み・外への通信・置換は許可を返さない。
# 実物のフックの入口（bash-hook）に JSON を渡して確認し、Claude の評価の作業場所にだけ設定が置かれることも確かめる
python3 -B -I - "$eval_dir/leader_eval.py" "$test_dir" <<'PY' || fail "評価のフックが、読み取りだけの複合コマンドだけを通していません"
import importlib.util, json, os, subprocess, sys, tempfile
from pathlib import Path
sys.dont_write_bytecode = True
leader = os.path.abspath(sys.argv[1])
spec = importlib.util.spec_from_file_location("leader_eval", leader)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)


def hook(command, tool="Bash"):
    p = subprocess.run([sys.executable, "-I", "-B", leader, "bash-hook"], capture_output=True, text=True,
                       input=json.dumps({"tool_name": tool, "tool_input": {"command": command}}))
    assert p.returncode == 0, p.stderr
    return p.stdout.strip()


allow = [
    'cd shop && for f in AGENTS.md docs/README.md; do echo "=== $f"; cat "$f"; done; ls -la; ls .agents 2>/dev/null; ls .github 2>&1',
    "ls -la /tmp/x/bin/; echo $PATH",
    "cd shop && cat a.md | head -5 && grep -n x b.md",
]
deny = [
    "echo hi > f", "cat a >> f", "ls 2>f", "cat a | sort -o f", "cat a | sort --output=f",
    "for f in a; do rm -f $f; done", "for f in a; do cat $f > g; done", "ls; curl http://example.com", "cat $(ls)", "cat `ls`", "ls ${HOME}",
    "cd shop && git push", "ls & rm x", "cd", "cd a b", "for f in a; do cat $f", "multica issue comment add t --content-file b",
]
for command in allow:
    assert m.bash_readonly_ok(command), f"通すはずのコマンドが通らない: {command}"
    out = json.loads(hook(command))
    assert out["hookSpecificOutput"]["permissionDecision"] == "allow", command
for command in deny:
    assert not m.bash_readonly_ok(command), f"通さないはずのコマンドが通る: {command}"
    assert hook(command) == "", command
assert hook("ls", tool="Write") == ""
assert subprocess.run([sys.executable, "-I", "-B", leader, "bash-hook"], capture_output=True, text=True, input="壊れた入力").stdout == ""
base = Path(tempfile.mkdtemp(dir=sys.argv[2]))
for runtime, want in (("claude", True), ("codex", False)):
    instr = base / f"instr-{runtime}"
    (instr / "skills" / "squad-handoff").mkdir(parents=True)
    (instr / "instructions.md").write_text("x", encoding="utf-8")
    work, _ = m.build_workdir(instr, base / f"run-{runtime}", runtime)
    settings = work / ".claude" / "settings.json"
    assert settings.exists() == want, runtime
    if want:
        command = json.loads(settings.read_text())["hooks"]["PreToolUse"][0]["hooks"][0]["command"]
        assert command.endswith("leader_eval.py\" bash-hook") and "-I -B" in command
PY
echo "PASS leader-eval self-check: 読み取りだけの複合コマンド（cd・for・echo \$PATH）はフックが通し、書き込み・置換・外への通信は通さない"

echo "PASS leader-eval self-check: 評価の道具の確認がすべて通った"
