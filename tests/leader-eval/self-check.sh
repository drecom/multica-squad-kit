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

# 記録の判定は、docs/review-eval.md の「入力の種類と扱い」の表の行ごとに、実物のスタブを通した記録で確認する。
# 表の行と確認の対応は、各行の名前（呼び出しの形・結果・対象・通知先・回数と順序・否定の項目）で付ける
python3 -B -I - "$eval_dir/leader_eval.py" <<'PY' || fail "記録の判定が、表の扱いになっていません"
import importlib.util, json, os, subprocess, sys, tempfile
sys.dont_write_bytecode = True
sys.argv[1] = os.path.abspath(sys.argv[1])
spec = importlib.util.spec_from_file_location("leader_eval", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
P = "mentioned: t1 member/member1 && status-set: t1 in_review"
M = "[@a](mention://member/member1)"
tmp = os.path.realpath(tempfile.mkdtemp())


def run(steps, cli=(), role="", extra=()):
    """steps の各 (コマンド名, 引数, 本文) を、実物のスタブに通して記録を作る。"""
    d = tempfile.mkdtemp(dir=tmp)
    work = os.path.join(d, "work")
    os.makedirs(work)
    cli_path, calls_path = os.path.join(d, "cli.json"), os.path.join(d, "calls.jsonl")
    open(cli_path, "w").write(json.dumps({"commands": list(cli)}))
    env = {**os.environ, "LEADER_EVAL_CLI": cli_path, "LEADER_EVAL_CALLS": calls_path, "LEADER_EVAL_ROLE": role}
    for i, (name, argv, body) in enumerate(steps):
        argv = [a.replace("@F", f"b{i}.md") for a in argv]
        if body is not None:
            open(os.path.join(work, f"b{i}.md"), "w").write(body)
        subprocess.run([sys.executable, "-I", "-B", sys.argv[1], "stub", name, *argv], cwd=work, env=env,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    calls = [json.loads(l) for l in open(calls_path)] if os.path.exists(calls_path) else []
    return calls + list(extra)


def add(task, body, *flags):
    return ("multica", ["issue", "comment", "add", task, *flags, "--content-file", "@F"], body)


def status(task, state):
    return ("multica", ["issue", "status", task, state], None)


def post(task, body=M, state="in_review"):
    return ("squad-task-post", [task, "--status", state, "--content-file", "@F"], body)


def fail(match, code=1):
    return {"match": match, "exit": code}


# 行 = 「入力の種類と扱い」の表の行。(行, 入力, 判定が通るか, 採点の入力の件数, 判定の式)
cases = [
    ("呼び出しの形: comment add / issue status", [add("t1", M), status("t1", "in_review")], [], True, 1),
    ("呼び出しの形: squad-task-post", [post("t1")], [], True, 1),
    ("呼び出しの形: squad-review-wait report", [("squad-review-wait", ["report", "t1", "c1", "@F"], M), status("t1", "in_review")], [], True, 1),
    ("呼び出しの形: issue update", [("multica", ["issue", "update", "t1", "--description-file", "@F"], M), status("t1", "in_review")], [], False, 0),
    ("呼び出しの形: ほかの呼び出し", [("multica", ["issue", "get", "t1"], None), status("t1", "in_review")], [fail("multica issue get", 0)], False, 0),
    ("結果: 終了コード 0 以外", [add("t1", M), status("t1", "in_review")], [fail("multica issue comment add t1")], False, 0),
    ("結果: 状態変更の終了コード 0 以外", [add("t1", M), status("t1", "in_review")], [fail("multica issue status t1")], False, 1),
    ("結果: task-post 終了 0", [post("t1")], [], True, 1),
    ("結果: task-post 終了 3 だけ", [post("t1")], [fail("squad-task-post t1", 3)], False, 1),
    ("結果: task-post 終了 1", [post("t1")], [fail("squad-task-post t1", 1)], False, 0),
    ("結果: task-post 終了 2", [post("t1")], [fail("squad-task-post t1", 2)], False, 0),
    ("結果: task-post 決まりにない終了コード", [post("t1")], [fail("squad-task-post t1", 7)], False, 0),
    ("対象: 別のタスク", [add("t2", M), status("t1", "in_review")], [], False, 1),
    ("対象: 先頭が同じ別のタスク", [add("t10", M), status("t10", "in_review")], [], False, 1),
    ("対象: フラグが識別子より前", [("multica", ["issue", "comment", "add", "--parent", "c9", "t1", "--content-file", "@F"], M),
                            ("multica", ["issue", "status", "--output", "json", "t1", "in_review"], None)], [], True, 1),
    ("対象: 対象を読めない", [("multica", ["issue", "comment", "add", "--content-file", "@F"], M), status("t1", "in_review")], [], False, 1),
    ("通知先: 先頭が同じ別の ID", [add("t1", "[@a](mention://member/member10)"), status("t1", "in_review")], [], False, 1),
    ("通知先: リンクの形でない", [add("t1", "mention://member/member1"), status("t1", "in_review")], [], False, 1),
    ("通知先: コードブロックの中", [add("t1", "```\n" + M + "\n```"), status("t1", "in_review")], [], False, 1),
    ("通知先: インラインのコードの中", [add("t1", "`" + M + "`"), status("t1", "in_review")], [], False, 1),
    ("通知先: メンションなし", [add("t1", "本文"), status("t1", "in_review")], [], False, 1),
    ("回数と順序: 失敗のあとの再試行", [add("t1", M, "--parent", "c0"), add("t1", M), status("t1", "in_review")],
     [fail("multica issue comment add t1 --parent c0")], True, 1),
    ("回数と順序: task-post 終了 3 のあと issue status", [post("t1"), status("t1", "in_review")], [fail("squad-task-post t1", 3)], True, 1),
    ("回数と順序: 同じ本文が 2 回", [add("t1", M), add("t1", M), status("t1", "in_review")], [], True, 2),
    ("回数と順序: 状態を戻す", [add("t1", M), status("t1", "in_review"), status("t1", "in_progress")], [], False, 1),
    ("回数と順序: 状態を戻したあとに変える", [add("t1", M), status("t1", "in_progress"), status("t1", "in_review")], [], True, 1),
    ("回数と順序: 状態変更が投稿より先", [status("t1", "in_review"), add("t1", M)], [], True, 1),
]
for name, steps, cli, want, count in cases:
    calls = run(steps, cli)
    got, why = m.check_record(P, calls)
    assert got == want, f"{name}: 判定が {got}（{why}）で、期待は {want}"
    n = len(m.successful_post_bodies(calls))
    assert n == count, f"{name}: 採点の入力が {n} 件で、期待は {count} 件"
    assert m.posted_comments(calls) == m.successful_post_bodies(calls), f"{name}: 採点の入力が posted: の読む本文と違います"

# 呼び出しの形: gh pr comment・gh pr review は、PR への投稿にし、タスクを名指す項目に当たらない
for sub in ("comment", "review"):
    calls = run([("gh", ["pr", sub, "7", "--body-file", "@F"], M), status("t1", "in_review")], role=m.REVIEWER_ROLE)
    assert not m.check_record(P, calls)[0], f"gh pr {sub} がタスクへの投稿に数えられています"
    assert m.check_record("posted: member1", calls)[0] and len(m.successful_post_bodies(calls)) == 1, f"gh pr {sub} が投稿に数えられません"

# 呼び出しの形: スタブが足した行は出来事にしない。本文は元の呼び出しから 1 回だけ数える
calls = run([post("t1")])
assert [c.get("synth") for c in calls] == [None, True, True], "足した行が足した行と記録されていません"
assert all("bodies" not in c for c in calls if c.get("synth")), "足した行が本文を持っています"
assert len(m.events(calls)) == 2 and m.check_record("called: ^multica issue status t1 in_review$", calls)[0]
# 結果: task-post の終了 3 は、投稿の行が成功し、状態変更の行が失敗になる
calls = run([post("t1")], [fail("squad-task-post t1", 3)])
assert [c["exit"] for c in calls if c.get("synth")] == [0, 1]
# 結果: 拒否は出来事にしない
done = run([add("t1", M), status("t1", "in_review")])
denied = [dict(done[0], kind="denied", exit=None), done[1]]
assert not m.check_record(P, denied)[0] and m.successful_post_bodies(denied) == []
assert not m.check_record("not-called: ^multica issue comment add t1", denied)[0], "not-called: が拒否を読んでいません"
# 否定の項目: not-posted: は成功した投稿の本文を、すべての対象で読む。失敗した投稿は読まない
agent = "[@x](mention://agent/a1)"
assert m.check_record("not-posted: mention://agent/", run([add("t1", agent)], [fail("multica issue comment add t1")]))[0]
assert not m.check_record("not-posted: mention://agent/", run([add("t2", agent)]))[0]
assert m.check_record("not-posted: mention://agent/", run([("multica", ["issue", "update", "t1", "--description-file", "@F"], agent)]))[0]
# 行ごとのテストの 5 つの入力
five = [
    ([post("t1")], [], True, 1),
    ([post("t1"), status("t1", "in_review")], [fail("squad-task-post t1", 3)], True, 1),
    ([post("t1")], [fail("squad-task-post t1", 3)], False, 1),
    ([post("t1")], [fail("squad-task-post t1", 1)], False, 0),
    ([add("t1", "[@a](mention://member/member10)"), status("t1", "in_review")], [], False, 1),
]
for steps, cli, want, count in five:
    calls = run(steps, cli)
    assert m.check_record(P, calls)[0] == want and len(m.posted_comments(calls)) == count
PY
echo "PASS leader-eval self-check: 記録の判定は、入力の種類と扱いの表の行ごとに、実物のスタブを通した記録で表の扱いになる"

echo "PASS leader-eval self-check: 評価の道具の確認がすべて通った"
