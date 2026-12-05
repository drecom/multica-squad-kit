#!/usr/bin/env bash
# ひな形の契約だけを、全構成で確認する。確認するのは、構成ごとに残る役、役の欄、差し込みとマーク、大きさ、機械やほかのファイルが読む文字列、構成による出し分けである。
# 役の指示・共通スキル・参照の文や句は、固定の文字列で確認しない。役が文に従うかは tests/leader-eval/ の範囲である。
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/agent-templates.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
roles='orchestrator planner designer claude-implementer codex-implementer claude-fixer codex-fixer claude-principal codex-principal code-reviewer ux-reviewer security-reviewer performance-reviewer qa ci-monitor usage-monitor dependabot-merger'

# 無いことの確認。`! grep` は set -e では失敗にならないので、見つかったら自分で止める。
absent() {
	if grep "$@" >/dev/null; then
		echo "あってはならない語句があります: $*" >&2
		exit 1
	fi
}

source "$root/lib/render.sh"
render() {
 template_filter "$1" "$3" >"$test_dir/filter" || return
 if [[ ${4:-0} == 1 ]]; then cat "$test_dir/filter"; return; fi
 jq -Rn '[inputs | split("\t") | {(.[0]): (.[1:]|join("\t"))}] | add' <"$2" >"$test_dir/values.json"
 template_apply "$test_dir/values.json" "$test_dir/filter"
}

# 構成による出し分けの表。ひな形の条件の塊（IF から ELSE か ENDIF まで、ELSE から ENDIF まで）ごとに 1 行を置く。入れ子の IF だけを包む枝は数えない。
# 1 行は「展開したファイル|条件」である。展開したファイルは、役の名前か squad・autopilots。
# 条件は、塊を包む IF を外側から順に読んだまとまりを ' & ' でつなぐ。まとまりは役かランタイムのマーク（runtime-claude・runtime-codex）の並びで、どれかが有効なら成り立ち、先頭の ! で反転する。ELSE の側は、その IF のまとまりに ! を付ける。
# 同じファイルに同じ条件の塊が 2 つ以上あれば、その数だけ行を置く。塊の中の文言は見ない。新しい出し分けを足したら、ここに行を足す。
cat >"$test_dir/branch-table" <<'BRANCH_TABLE'
ci-monitor|runtime-codex
ci-monitor|!runtime-codex
ci-monitor|orchestrator
ci-monitor|orchestrator
claude-fixer|orchestrator
claude-implementer|orchestrator
claude-principal|!planner
claude-principal|!designer
claude-principal|planner
claude-principal|!planner
claude-principal|!planner
claude-principal|!security-reviewer
claude-principal|!planner
claude-principal|orchestrator
code-reviewer|runtime-codex & codex-implementer
code-reviewer|runtime-codex & !codex-implementer
code-reviewer|!runtime-codex
code-reviewer|orchestrator
codex-fixer|orchestrator
codex-implementer|orchestrator
codex-principal|!planner
codex-principal|!designer
codex-principal|planner
codex-principal|!planner
codex-principal|!planner
codex-principal|!security-reviewer
codex-principal|!planner
codex-principal|orchestrator
dependabot-merger|runtime-codex
dependabot-merger|!runtime-codex
dependabot-merger|orchestrator
designer|runtime-claude
designer|!runtime-claude
designer|runtime-claude
designer|planner
designer|!planner
designer|orchestrator
designer|planner
orchestrator|runtime-claude
orchestrator|!runtime-claude
orchestrator|claude-principal codex-principal
orchestrator|!claude-principal codex-principal
orchestrator|planner
orchestrator|!planner
orchestrator|designer
orchestrator|!designer
orchestrator|!designer & claude-principal codex-principal
orchestrator|!designer & !claude-principal codex-principal
orchestrator|claude-implementer & codex-implementer
orchestrator|claude-implementer & !codex-implementer
orchestrator|!claude-implementer
orchestrator|claude-implementer
orchestrator|codex-implementer
orchestrator|claude-fixer
orchestrator|codex-fixer
orchestrator|claude-principal codex-principal
orchestrator|claude-principal codex-principal & claude-principal
orchestrator|claude-principal codex-principal & codex-principal
orchestrator|!claude-principal codex-principal
orchestrator|code-reviewer ux-reviewer security-reviewer performance-reviewer qa
orchestrator|code-reviewer ux-reviewer security-reviewer performance-reviewer qa & code-reviewer
orchestrator|code-reviewer ux-reviewer security-reviewer performance-reviewer qa & ux-reviewer
orchestrator|code-reviewer ux-reviewer security-reviewer performance-reviewer qa & security-reviewer
orchestrator|code-reviewer ux-reviewer security-reviewer performance-reviewer qa & performance-reviewer
orchestrator|code-reviewer ux-reviewer security-reviewer performance-reviewer qa & qa
orchestrator|!code-reviewer ux-reviewer security-reviewer performance-reviewer qa
orchestrator|qa
orchestrator|ci-monitor
orchestrator|!ci-monitor
orchestrator|planner
orchestrator|designer
orchestrator|claude-implementer
orchestrator|codex-implementer
orchestrator|claude-fixer
orchestrator|codex-fixer
orchestrator|claude-principal
orchestrator|codex-principal
orchestrator|code-reviewer
orchestrator|ux-reviewer
orchestrator|security-reviewer
orchestrator|performance-reviewer
orchestrator|qa
orchestrator|ci-monitor
orchestrator|usage-monitor
orchestrator|dependabot-merger
performance-reviewer|runtime-codex & codex-implementer
performance-reviewer|runtime-codex & !codex-implementer
performance-reviewer|!runtime-codex
performance-reviewer|orchestrator
planner|runtime-claude
planner|!runtime-claude
planner|orchestrator
qa|runtime-claude
qa|!runtime-claude
qa|!runtime-claude
qa|orchestrator
security-reviewer|runtime-codex & codex-implementer
security-reviewer|runtime-codex & !codex-implementer
security-reviewer|!runtime-codex
security-reviewer|runtime-codex & !codex-implementer
security-reviewer|!runtime-codex
security-reviewer|orchestrator
usage-monitor|runtime-codex
usage-monitor|!runtime-codex
usage-monitor|runtime-claude & runtime-codex
usage-monitor|runtime-claude & !runtime-codex
usage-monitor|!runtime-claude
usage-monitor|orchestrator
ux-reviewer|runtime-codex & codex-implementer
ux-reviewer|runtime-codex & codex-implementer
ux-reviewer|runtime-codex & !codex-implementer
ux-reviewer|!runtime-codex
ux-reviewer|orchestrator
squad|orchestrator
squad|!planner & claude-principal codex-principal
squad|!designer & claude-principal codex-principal & security-reviewer
squad|!designer & claude-principal codex-principal & !security-reviewer
squad|claude-implementer
squad|codex-implementer
squad|orchestrator & claude-principal
squad|orchestrator & codex-principal
squad|code-reviewer
squad|qa ux-reviewer security-reviewer performance-reviewer
squad|qa
squad|ux-reviewer
squad|security-reviewer
squad|performance-reviewer
squad|dependabot-merger
squad|dependabot-merger
squad|orchestrator
autopilots|security-reviewer
autopilots|dependabot-merger
autopilots|usage-monitor
autopilots|usage-monitor & runtime-codex
autopilots|usage-monitor & !runtime-codex
autopilots|usage-monitor & runtime-claude
autopilots|usage-monitor & runtime-claude & runtime-codex
autopilots|usage-monitor & runtime-claude & !runtime-codex
autopilots|usage-monitor & !runtime-claude
BRANCH_TABLE
# 形の照合: ひな形のマークを読み、塊ごとに条件を出す（list）。または塊の直下の行を、塊の番号を持つ 1 行に替える（mark）。
branch_scan() {
	awk -v mode="$1" '
		function cond_of(d,   i, s) {s=cond[1]; for(i=2;i<=d;i++) s=s " & " cond[i]; return s}
		/^<!-- IF .* -->$/ {
			g=$0; sub(/^<!-- IF /,"",g); sub(/ -->$/,"",g)
			depth++; group[depth]=g; cond[depth]=g; seen[depth]=0
			if (mode=="mark") print
			next
		}
		/^<!-- ELSE -->$/ {cond[depth]="!" group[depth]; seen[depth]=0; if (mode=="mark") print; next}
		/^<!-- ENDIF -->$/ {depth--; if (mode=="mark") print; next}
		depth==0 {if (mode=="mark") print; next}
		!seen[depth] {seen[depth]=1; n++; if (mode=="list") print cond_of(depth); else print "@@BLOCK " n "@@"}
	' "$2"
}
branch_template() {
	case $1 in squad|autopilots) echo "$root/common/$1.md" ;; *) echo "$root/common/agents/$1.md" ;; esac
}
group_holds() {
	local cond=$1 invert=0 word hold=0
	case $cond in '!'*) invert=1; cond=${cond#!} ;; esac
	for word in $cond; do
		case $word in
		runtime-claude) if [[ $runtimes == *'"claude"'* ]]; then hold=1; fi ;;
		runtime-codex) if [[ $runtimes == *'"codex"'* ]]; then hold=1; fi ;;
		*) if [[ $enabled == *" $word "* ]]; then hold=1; fi ;;
		esac
	done
	[[ $hold -eq $((1 - invert)) ]]
}
cond_holds() {
	local rest=$1 group
	while :; do
		group=${rest%% & *}
		group_holds "$group" || return 1
		[[ $rest != "$group" ]] || return 0
		rest=${rest#* & }
	done
}
# 表の行を読み込み、ファイルと条件の書き方を照合する。
table_file=(); table_cond=(); table_yes=(); table_no=()
while IFS='|' read -r file cond; do
	case " $roles squad autopilots " in *" $file "*) ;; *) echo "出し分けの表のファイルが不正です: $file|$cond" >&2; exit 1 ;; esac
	rest=$cond
	while :; do
		group=${rest%% & *}
		[[ -n ${group#!} ]] || { echo "出し分けの表の条件が空です: $file|$cond" >&2; exit 1; }
		for word in ${group#!}; do
			case " $roles runtime-claude runtime-codex " in *" $word "*) ;; *) echo "出し分けの表の条件が不正です: $file|$cond" >&2; exit 1 ;; esac
		done
		[[ $rest != "$group" ]] || break
		rest=${rest#* & }
	done
	table_file+=("$file"); table_cond+=("$cond"); table_yes+=(0); table_no+=(0)
done <"$test_dir/branch-table"
# 形の照合: 表とひな形の塊が、ファイルと条件の組と、その数まで一致する。
for name in $roles squad autopilots; do
	branch_scan list "$(branch_template "$name")" | sed "s/^/$name|/"
done | LC_ALL=C sort >"$test_dir/branch-template"
LC_ALL=C sort "$test_dir/branch-table" >"$test_dir/branch-table-sorted"
if ! cmp -s "$test_dir/branch-table-sorted" "$test_dir/branch-template"; then
	echo '出し分けの表とひな形の塊が一致しません。' >&2
	echo '表にない塊（ひな形にあり、表にない。足した人が表に行を足す）:' >&2
	LC_ALL=C comm -13 "$test_dir/branch-table-sorted" "$test_dir/branch-template" | sed 's/^/  /' >&2
	echo 'ひな形にない行（表にあり、ひな形にない）:' >&2
	LC_ALL=C comm -23 "$test_dir/branch-table-sorted" "$test_dir/branch-template" | sed 's/^/  /' >&2
	exit 1
fi
echo "PASS templates: 出し分けの表が、ひな形の塊 ${#table_file[@]} とファイル・条件・数まで一致する"
# 展開の照合: 塊の直下の行を番号の行に替えた写しを展開し、表の読み方で条件が成り立つ塊だけが出る。展開したファイルがその構成にないときは飛ばす。
check_branches() {
	local name i cond
	for name in $roles squad autopilots; do
		[[ -f $test_dir/$scenario/$name ]] || continue
		branch_scan mark "$(branch_template "$name")" >"$test_dir/branch-marked"
		template_filter "$enabled" "$test_dir/branch-marked" | grep -E '^@@BLOCK [0-9]+@@$' >"$test_dir/branch-got" || true
		i=0
		: >"$test_dir/branch-want"
		while IFS= read -r cond; do
			i=$((i + 1))
			if cond_holds "$cond"; then echo "@@BLOCK $i@@" >>"$test_dir/branch-want"; fi
		done < <(branch_scan list "$(branch_template "$name")")
		if ! cmp -s "$test_dir/branch-want" "$test_dir/branch-got"; then
			echo "$scenario の $name の展開が、出し分けの表の条件と合いません。" >&2
			diff "$test_dir/branch-want" "$test_dir/branch-got" >&2 || true
			exit 1
		fi
	done
	for i in "${!table_file[@]}"; do
		[[ -f $test_dir/$scenario/${table_file[$i]} ]] || continue
		if cond_holds "${table_cond[$i]}"; then table_yes[$i]=$((${table_yes[$i]} + 1)); else table_no[$i]=$((${table_no[$i]} + 1)); fi
	done
}
for scenario in all no-planner no-designer no-planning claude-only codex-only no-reviews minimum runtime-claude-only runtime-codex-only; do
	enabled=" $roles "
	runtimes='["claude","codex"]'
	case $scenario in
	no-planner) enabled=${enabled/ planner / } ;;
	no-designer) enabled=${enabled/ designer / } ;;
	no-planning) enabled=${enabled/ planner / }; enabled=${enabled/ designer / } ;;
	claude-only) enabled=${enabled/ codex-implementer / }; enabled=${enabled/ codex-fixer / } ;;
	codex-only) enabled=${enabled/ claude-implementer / }; enabled=${enabled/ claude-fixer / } ;;
	runtime-claude-only) enabled=${enabled/ codex-implementer / }; enabled=${enabled/ codex-fixer / }; enabled=${enabled/ codex-principal / } ;;
	runtime-codex-only) enabled=${enabled/ claude-implementer / }; enabled=${enabled/ claude-fixer / }; enabled=${enabled/ claude-principal / } ;;
	no-reviews) for role in code-reviewer ux-reviewer security-reviewer performance-reviewer qa; do enabled=${enabled/ $role / }; done ;;
	minimum) enabled=' orchestrator codex-implementer codex-fixer ' ;;
	esac
	case $scenario in runtime-claude-only) runtimes='["claude"]' ;; runtime-codex-only) runtimes='["codex"]' ;; esac
	mkdir "$test_dir/$scenario"
	cat >"$test_dir/values" <<'EOF'
project_key	demo
member_key	member-a
member_name	Owner
project_name	Demo & literal $HOME
project_id	project-a
repository	example/project
repositories	`example/project`、`example/client`
squad_id	squad-a
squad_mention	[@Squad](mention://squad/squad-a)
owner_mention	[@Owner](mention://member/member-a)
EOF
	for role in $enabled; do
		printf 'agent.%s.name\tdemo-%s-member-a\nagent.%s.id\tagent-%s\nagent.%s.mention\t[@Role](mention://agent/agent-%s)\n' "$role" "$role" "$role" "$role" "$role" "$role" >>"$test_dir/values"
	done
	[[ $scenario != all ]] || cp "$test_dir/values" "$test_dir/all-values"
	for file in "$root/common/agents/"*.md; do
		role=$(basename "$file" .md)
		[[ $enabled == *" $role "* ]] || continue
		cp "$test_dir/values" "$test_dir/file-values"
		render "$enabled" "$test_dir/file-values" "$file" 1 >"$test_dir/filtered"
		awk -F': ' '$1=="model" {print "model\t" $2} $1=="thinking_level" {print "thinking_level\t" $2}' "$test_dir/filtered" >>"$test_dir/file-values"
		render "$enabled" "$test_dir/file-values" "$file" >"$test_dir/$scenario/$role"
		grep -qx "name: \"demo-$role-member-a\"" "$test_dir/$scenario/$role"
		grep -qF 'Demo & literal $HOME' "$test_dir/$scenario/$role"
		grep -q '^## このプロジェクトの値$' "$test_dir/$scenario/$role"
		grep -qx -- '- プロジェクトのリポジトリの一覧: `example/project`、`example/client`' "$test_dir/$scenario/$role"
		if grep -Eq '\{\{|<!-- (IF|ELSE|ENDIF)' "$test_dir/$scenario/$role"; then exit 1; fi
		# 役のモデルと、試しで外した道具が指示に出ないことを確認する。
		case $role in
			claude-principal|code-reviewer)
				[[ $role != claude-principal ]] || grep -q '^model: claude-' "$test_dir/filtered"
				if grep -qF '/code-review medium' "$test_dir/$scenario/$role"; then
					printf '%s\n' '外したコードレビューの呼び出しが残っています' >&2
					exit 1
				fi ;;
			claude-implementer|claude-fixer)
				grep -q '^model: claude-' "$test_dir/filtered"
				if grep -qxF '## アドバイザー' "$test_dir/$scenario/$role"; then
					printf '%s\n' '外したアドバイザーの指示が残っています' >&2
					exit 1
				fi ;;
			security-reviewer)
				# Claude のモデルには /security-review の呼び出しを出し、それ以外のモデルには出さない。
				if grep -q '^model: claude-' "$test_dir/filtered"; then
					grep -qF '`/security-review` は `origin/HEAD...`' "$test_dir/$scenario/$role" || { printf '%s\n' 'Claude のモデルの指示に /security-review の呼び出しがありません' >&2; exit 1; }
				elif grep -qF '/security-review' "$test_dir/$scenario/$role"; then
					printf '%s\n' 'Claude でないモデルの指示に /security-review が出ています' >&2
					exit 1
				fi ;;
			ux-reviewer|qa)
				# Codex のモデルには view_image の呼び出しを出し、それ以外のモデルには出さない。
				if grep -q '^model: gpt-' "$test_dir/filtered"; then
					grep -qF '実行の中の `view_image` で読む' "$test_dir/$scenario/$role" || { printf '%s\n' 'Codex のモデルの指示に view_image の呼び出しがありません' >&2; exit 1; }
				elif grep -qF 'view_image' "$test_dir/$scenario/$role"; then
					printf '%s\n' 'Codex でないモデルの指示に view_image が出ています' >&2
					exit 1
				fi ;;
		esac
	done
	for config in squad autopilots; do
		render "$enabled" "$test_dir/values" "$root/common/$config.md" >"$test_dir/$scenario/$config"
		if grep -Eq '\{\{|<!-- (IF|ELSE|ENDIF)' "$test_dir/$scenario/$config"; then exit 1; fi
	done
	grep -qx -- '- プロジェクトのリポジトリの一覧: `example/project`、`example/client`' "$test_dir/$scenario/squad"
	for role in $roles; do
		[[ $enabled != *" $role "* ]] || continue
		if grep -RFq "demo-$role-member-a" "$test_dir/$scenario"; then exit 1; fi
	done
	check_branches
	echo "PASS templates: $scenario の有効な役だけが残り、値を文字列のまま差し込み、出し分けた塊が表の条件に合う"
done
# 10 構成で成り立たないか外れない入れ子の枝のための補助の構成。a〜e は確認せず、その枝を持つ squad だけを展開して、出し分けの表を照合する。
scenario=no-designer-no-security
enabled=" $roles "
enabled=${enabled/ designer / }; enabled=${enabled/ security-reviewer / }
runtimes='["claude","codex"]'
mkdir "$test_dir/$scenario"
render "$enabled" "$test_dir/all-values" "$root/common/squad.md" >"$test_dir/$scenario/squad"
check_branches
# & を含む行は、条件が成り立つ構成と外れる構成を、補助の構成を含めて 1 つ以上ずつ通す。
for i in "${!table_file[@]}"; do
	[[ ${table_cond[$i]} == *' & '* ]] || continue
	[[ ${table_yes[$i]} -ge 1 && ${table_no[$i]} -ge 1 ]] || {
		echo "出し分けの表の条件を通す構成が足りません: ${table_file[$i]}|${table_cond[$i]}（成り立つ ${table_yes[$i]}、外れる ${table_no[$i]}）" >&2
		exit 1
	}
done
echo "PASS templates: 出し分けの表の & を含む行のすべてが、成り立つ構成と外れる構成を持つ"

# 読む側: squad-cli-lib の squad_cli_read_ci_monitor。展開したリーダーの指示を agent-get の応答に入れる。
(
	source "$root/common/monitor/squad-cli-lib"
	fixture="$root/tests/fixtures/cli/agent-get.json"
	squad=$(jq -c '.[0][0] + {name: "DEMO-MEMBERA", leader_id: "agent-orchestrator", creator_id: "owner"}' \
		"$root/tests/fixtures/cli/squad-list.json")
	multica() {
		case "$*" in
		'agent get agent-orchestrator --output json')
			jq --rawfile instructions "$test_dir/orchestrator.body" \
				'.[0] + {id: "agent-orchestrator", owner_id: "owner", archived_at: null, instructions: $instructions}' "$fixture" ;;
		'agent get agent-ci-monitor --output json')
			[[ $scenario == all ]] || return 1
			jq '.[0] + {id: "agent-ci-monitor", name: "demo-ci-monitor-membera", owner_id: "owner", archived_at: null}' "$fixture" ;;
		*) return 1 ;;
		esac
	}
	for scenario in all minimum; do
		template_body "$test_dir/$scenario/orchestrator" >"$test_dir/orchestrator.body"
		expected=''
		[[ $scenario != all ]] || expected=agent-ci-monitor
		actual=$(squad_cli_read_ci_monitor "$squad")
		[[ $actual == "$expected" ]] || {
			printf '失敗: %s の CI の見張り役は %s（期待: %s）\n' "$scenario" "$actual" "$expected" >&2
			exit 1
		}
		echo "PASS templates: $scenario で展開したリーダーの指示から CI の見張り役の有無を読める"
	done
)

# 原則・索引・人間の待ちは、役の構成によらず残る。
for dir in "$test_dir/"*/; do
	file=$dir/orchestrator
	[[ -f $file ]] || continue
	[[ $(wc -c <"$file") -le 12288 ]]
	awk '/^## 判断の優先の原則$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file" >"$test_dir/principles"
	[[ $(grep -cE '^[1-7]\. \*\*' "$test_dir/principles") -eq 7 ]]
	# 原則 7 に数え方の行は書かない。数え方は参照のファイルだけに書く。
	absent -qF '往復' "$test_dir/principles"
	absent -qF '同じ失敗' "$test_dir/principles"
	awk '/^## / {print}' "$file" >"$test_dir/headings"
	printf '%s\n' '## 判断の優先の原則' '## 受け取ったら確認すること' '## 場面と手順' '## 重要の基準' '## このスクワッドの役' '## 人間を待つところ' '## このプロジェクトの値' >"$test_dir/want-headings"
	cmp "$test_dir/headings" "$test_dir/want-headings"
	awk '/^## 場面と手順$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file" >"$test_dir/index"
	for ref in $(grep -oE 'leader-[a-z-]+\.md' "$test_dir/index" | sort -u); do
		[[ -s $root/common/skills/squad-handoff/references/$ref ]]
	done
done
echo 'PASS templates: 全構成のリーダーは見出しの並び・索引の参照先・12KB 以内を保つ'
# 思考の深さ: Claude で動くリーダーと修正の役は medium、Codex で動くリーダーは high、QA は medium、Codex の修正の役は high のまま。
for dir in "$test_dir/"*/; do
	scenario=$(basename "$dir")
	[[ -f $dir/orchestrator ]] || continue
	if [[ $scenario == runtime-codex-only ]]; then want=high; else want=medium; fi
	[[ $(template_field "$dir/orchestrator" thinking_level) == "$want" ]]
	[[ $(template_field "$dir/orchestrator" model) == "$(if [[ $want == high ]]; then echo gpt-6.2-sol; else echo claude-sonnet-5-5; fi)" ]]
	[[ ! -f $dir/claude-fixer ]] || [[ $(template_field "$dir/claude-fixer" thinking_level) == medium ]]
	[[ ! -f $dir/codex-fixer ]] || [[ $(template_field "$dir/codex-fixer" thinking_level) == high ]]
	[[ ! -f $dir/qa ]] || [[ $(template_field "$dir/qa" thinking_level) == medium ]]
done
echo 'PASS templates: 思考の深さは Claude のリーダーと claude-fixer が medium、Codex のリーダーと codex-fixer が high、QA が medium'
runtimes='["claude","codex"]'

# 全分岐で長い方を足した上限を測る。役の相関を無視するので、すべての組み合わせを上回る。
python3 - "$root/common/agents/orchestrator.md" "$root/tests/leader-eval/values.json" <<'PY_SIZE'
import json, re, sys
from pathlib import Path
values = json.loads(Path(sys.argv[2]).read_text())
text = re.sub(r"\{\{([^}]+)\}\}", lambda m: values[m[1]], Path(sys.argv[1]).read_text())
stack = [[0]]
for line in text.splitlines(keepends=True):
    if line.startswith("<!-- IF "):
        stack.append([0])
    elif line.strip() == "<!-- ELSE -->":
        stack[-1].append(0)
    elif line.strip() == "<!-- ENDIF -->":
        size = max(stack.pop())
        stack[-1][-1] += size
    else:
        stack[-1][-1] += len(line.encode())
assert len(stack) == 1
assert stack[0][0] <= 12288, stack[0][0]
print(f"PASS templates: 全分岐の大きさの上限 {stack[0][0]} bytes <= 12KB")
PY_SIZE

# 上限の余白: 役のメンションのリンクは「このスクワッドの役」だけに置き、「このプロジェクトの値」には名前と ID の行、スクワッドと呼ぶ人間のリンク、見張りの 3 役のリンクだけを残す。
for dir in "$test_dir/"*/; do
	file=$dir/orchestrator
	[[ -f $file ]] || continue
	awk '/^## このプロジェクトの値$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file" >"$test_dir/project-values"
	grep -qF '「このスクワッドの役」' "$test_dir/project-values"
	for role in planner designer claude-implementer codex-implementer claude-fixer codex-fixer claude-principal codex-principal code-reviewer ux-reviewer security-reviewer performance-reviewer qa; do
		if grep -qE -- "^- $role のメンションのリンク:" "$test_dir/project-values"; then
			echo "$role のメンションのリンクの行が「このプロジェクトの値」に戻っています" >&2; exit 1
		fi
	done
done
for role in ci-monitor usage-monitor dependabot-merger; do
	grep -qE -- "^- $role のメンションのリンク:" "$test_dir/all/orchestrator"
done
echo 'PASS templates: 13 の役のメンションのリンクの行は「このプロジェクトの値」に戻らず、見張りの 3 役のリンクは残る'

# 画像の添付の手順の見出しと、添付のコマンドの形。読む側は、「squad-handoff の「画像を載せる」」と名前で指す qa・実装・修正の役の指示。
image_skill="$root/common/skills/squad-handoff/references/pr.md"
grep -qxF '## 画像を載せる' "$image_skill"
grep -qxF '## 人間に操作を頼む前に' "$root/common/skills/squad-handoff/references/human-ops.md"
awk '/^## 画像を載せる$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$image_skill" >"$test_dir/image-section"
for text in 'gh pr comment' --attach 'multica issue comment add' --attachment; do
	grep -qF -- "$text" "$test_dir/image-section"
done
echo 'PASS image templates: 共通スキルの画像の節の見出しと、添付のコマンドの形を保つ'

# 開始時の確認の見出しと呼び方。読む側は、見出しを名前で指す orchestrator・usage-monitor・ci-monitor・dependabot-merger の指示と、SKILL.md の「実行の始めの確認」。
preflight_section() {
	awk '/^## 実行の始めの確認$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$1"
}
assert_preflight() {
	preflight_section "$1" >"$test_dir/preflight"
	grep -qF -- squad-preflight "$test_dir/preflight"
}
assert_preflight "$root/common/skills/squad-handoff/SKILL.md"
# バージョンのずれの設計の受け入れ条件 9-2 で保つ範囲と終了コード。
grep -qF 'GitHub に書き込む、または `squad-` の見張りを呼ぶ実行は、ほかの処理より先に `squad-preflight` を流す。' "$test_dir/preflight"
grep -qF 'どちらもしない実行では、この確認は流さない。' "$test_dir/preflight"
grep -qF '終了コード 0 のときだけ、以降の処理へ進む。' "$test_dir/preflight"
grep -qF -- '`squad-preflight --skill squad-handoff <タスク>`' "$test_dir/preflight"
grep -qF -- '`squad-preflight --skill squad-handoff`' "$test_dir/preflight"
for dir in "$test_dir/"*/; do
	[[ -f $dir/orchestrator ]] || continue
	first_check=$(awk '/^## 受け取ったら確認すること$/ {inside=1; next} inside && /^- / {print; exit}' "$dir/orchestrator")
	[[ $first_check == *'squad-handoff の「実行の始めの確認」'* ]]
	[[ $first_check != *'squad-preflight'* ]]
	for role in ci-monitor dependabot-merger usage-monitor; do
		file=$dir/$role
		[[ -f $file ]] || continue
		assert_preflight "$file"
		grep -qF '引数なしで `squad-preflight`' "$test_dir/preflight"
		grep -qF '終了コード 0 のときだけ' "$test_dir/preflight"
		grep -qF '[@Owner](mention://member/member-a)' "$test_dir/preflight"
		preflight_line=$(awk '/^## 実行の始めの確認$/ {print NR; exit}' "$file")
		watch_line=$(awk '/squad-(pr-watch|dependabot-merge|usage-check)/ {print NR; exit}' "$file")
		[[ $preflight_line -lt $watch_line ]]
		if [[ $role == ci-monitor ]]; then
			grep -qF -- '--content-file' "$test_dir/preflight"
			grep -qF 'squad-pr-watch unlinked-check <タスク> agent-orchestrator agent-ci-monitor' "$file"
			grep -qF 'squad-pr-watch ci-check <タスク> agent-orchestrator agent-ci-monitor' "$file"
		fi
	done
done
echo 'PASS preflight templates: 共通スキルと全構成のリーダー・見張りに、開始時の確認の見出しと呼び方を残す'

for runtime in claude codex; do
	if [[ $runtime == claude ]]; then expected=claude-sonnet-5-5; else expected=gpt-6.2-sol; fi
	for file in "$test_dir/runtime-$runtime-only/"*; do
		case ${file##*/} in squad|autopilots) continue ;; esac
		role=${file##*/}
		model=$(template_field "$file" model)
		if [[ $role == *-principal ]]; then
			[[ $model == "$(template_field "$test_dir/all/$role" model)" ]]
		elif [[ $role == planner ]]; then
			if [[ $runtime == claude ]]; then [[ $model == claude-fable-5-2 ]]; else [[ $model == gpt-6.2-astra ]]; fi
			[[ $(template_field "$file" thinking_level) == high ]]
		elif [[ $role == designer ]]; then
			if [[ $runtime == claude ]]; then [[ $model == claude-opus-5-5 ]]; else [[ $model == gpt-6.2-sol ]]; fi
			[[ $(template_field "$file" thinking_level) == high ]]
		else [[ $model == "$expected" ]]; fi
		for field in thinking_level max_concurrent_tasks skills; do
			# Codex だけの構成のリーダーは high。Claude を使う構成の medium とは別の値で、上の思考の深さの確認が見る。
			[[ $role == orchestrator && $field == thinking_level && $runtime == codex ]] && continue
			[[ $(template_field "$file" "$field") == "$(template_field "$test_dir/all/$role" "$field")" ]]
		done
	done
done
echo 'PASS templates: 片方だけのランタイムでは設計表のモデルへ移し、思考の深さ（Codex のリーダーを除く）・同時実行数・スキルを保つ'

# 要件を決める役は、Claude を使う構成では Fable 5.2、Codex だけでは GPT-6.2 Astra で、どの構成でも high にする。
for scenario in all no-designer claude-only codex-only no-reviews runtime-claude-only; do
	[[ $(template_field "$test_dir/$scenario/planner" model) == claude-fable-5-2 ]]
	[[ $(template_field "$test_dir/$scenario/planner" thinking_level) == high ]]
done
[[ $(template_field "$test_dir/runtime-codex-only/planner" model) == gpt-6.2-astra ]]
[[ $(template_field "$test_dir/runtime-codex-only/planner" thinking_level) == high ]]
echo 'PASS templates: 要件を決める役は Claude を使う構成で Fable 5.2、Codex だけで GPT-6.2 Astra の high にする'

# 設計の役は、Claude を使う構成では Opus 5.5、Codex だけでは GPT-6.2 Sol で、どの構成でも high にする。
for scenario in all no-planner claude-only codex-only no-reviews runtime-claude-only; do
	[[ $(template_field "$test_dir/$scenario/designer" model) == claude-opus-5-5 ]]
	[[ $(template_field "$test_dir/$scenario/designer" thinking_level) == high ]]
done
[[ $(template_field "$test_dir/runtime-codex-only/designer" model) == gpt-6.2-sol ]]
[[ $(template_field "$test_dir/runtime-codex-only/designer" thinking_level) == high ]]
[[ $(template_field "$test_dir/all/qa" model) == claude-sonnet-5-5 ]]
[[ $(template_field "$test_dir/all/orchestrator" model) == claude-sonnet-5-5 ]]
echo 'PASS templates: 設計の役は Claude を使う構成で Opus 5.5、Codex だけで GPT-6.2 Sol の high にし、ほかの役のモデルは変えない'

printf '<!-- IF runtime-claude -->\nclaude\n<!-- ELSE -->\ncodex\n<!-- ENDIF -->\n<!-- IF planner runtime-codex -->\neither\n<!-- ENDIF -->\n' >"$test_dir/runtime-conditions"
runtimes='["codex"]' template_filter '' "$test_dir/runtime-conditions" >"$test_dir/runtime-result"
printf 'codex\neither\n' >"$test_dir/runtime-want"
cmp "$test_dir/runtime-result" "$test_dir/runtime-want"
echo 'PASS templates: ランタイムのマークを役とは別に評価し、ELSEと役とのOR条件を展開する'

# 読む側: common/monitor/squad-usage-check が、環境変数 USAGE_CHECK_RUNTIMES と CLAUDE_CONFIG_DIR を読む。
# 使用上限の役とオートパイロットの指示が、ランタイムと、Claude を使うときだけの CLAUDE_CONFIG_DIR を渡す。
for scenario in all runtime-claude-only runtime-codex-only; do
	case $scenario in all) expected='claude codex' ;; runtime-claude-only) expected=claude ;; runtime-codex-only) expected=codex ;; esac
	for file in usage-monitor autopilots; do
		grep -qE "USAGE_CHECK_RUNTIMES.*\"$expected\"" "$test_dir/$scenario/$file"
	done
	sed -n '/^## 使用上限の見張り /,$p' "$test_dir/$scenario/autopilots" >"$test_dir/usage-pilot"
	if [[ $scenario == runtime-codex-only ]]; then
		! grep -q 'CLAUDE_CONFIG_DIR' "$test_dir/usage-pilot"
	else grep -q 'CLAUDE_CONFIG_DIR' "$test_dir/usage-pilot"; fi
done
echo 'PASS templates: 使用上限の役とオートパイロットに、選択したランタイムの値と環境だけを残す'

# 読む側: common/monitor/squad-pr-watch の conflicts-check・conflicts・unlinked を、リーダーが leader-pr-merge.md の手順で呼ぶ。
# コンフリクトの状態の確認と規則の入れ直しは別の節で、呼び方を持つ。
pr_link_ref="$root/common/skills/squad-handoff/references/leader-pr-link.md"
pr_ci_ref="$root/common/skills/squad-handoff/references/leader-pr-ci.md"
pr_merge_ref="$root/common/skills/squad-handoff/references/leader-pr-merge.md"
check_section=$(awk '/^## コンフリクトの状態の確認$/ {inside=1; next} inside && /^##/ {exit} inside {print}' "$pr_merge_ref")
rearm_section=$(awk '/^## 規則の入れ直し$/ {inside=1; next} inside && /^##/ {exit} inside {print}' "$pr_merge_ref")
grep -qF 'squad-pr-watch conflicts-check <タスク>' <<<"$check_section"
if grep -qF 'squad-pr-watch conflicts <タスク>' <<<"$check_section"; then exit 1; fi
# 手でマージへ回す経路（decide が止まり、解消の引き継ぎのあとに戻る経路）から、conflicts と unlinked を登録できる。
# 最上位の役の有無で分けず、conflicts を unlinked より先に流す。
grep -qF 'squad-pr-watch conflicts <タスク>' <<<"$rearm_section"
grep -qF 'squad-pr-watch unlinked <タスク>' <<<"$rearm_section"
if grep -qF 'squad-pr-watch conflicts-check' <<<"$rearm_section"; then exit 1; fi
before_conflicts=${rearm_section%%squad-pr-watch conflicts <タスク>*}
before_unlinked=${rearm_section%%squad-pr-watch unlinked <タスク>*}
((${#before_conflicts} < ${#before_unlinked}))
recovery_stop=$(grep -F 'CI の見張り役を読めない' <<<"$rearm_section")
[[ $recovery_stop == *'終了 3'*'終了 1'*'(leader-pr-link.md#ci-の見張り役の復旧)'* ]]
state_skill="$root/common/skills/squad-handoff/references/pr.md"
grep -qxF '## PR の状態を書く' "$state_skill"
state_section=$(awk '/^## PR の状態を書く$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$state_skill")
grep -qF 'コンフリクト:' <<<"$state_section"
echo 'PASS templates: 参照は状態の確認と規則の入れ直しを分け、squad-handoff は PR の状態の節を持つ'

# 読む側: リーダーが leader-pr-link.md の手順どおりに、common/monitor/squad-pr-watch link-check を呼ぶ。
# 紐付けの確認の節が持つ link-check の呼び方と、展開後のリーダーがこの手順へ向く語。
link_section=$(awk '/^## PR の紐付けの確認$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$pr_link_ref")
grep -qF 'squad-pr-watch link-check <タスク>' <<<"$link_section"
! grep -qF 'multica issue pull-requests' <<<"$link_section"
for dir in "$test_dir/"*/; do
	[[ -f $dir/orchestrator ]] || continue
	grep -qF 'link-check' "$dir/orchestrator"
done
echo 'PASS templates: 紐付けの確認の節に link-check の呼び方を残し、全構成のリーダーがこの手順へ向く'

# 読む側: リーダーが返事を待つ回の前と、ほかの理由で人間を呼ぶ前に、その場面の参照から link-check を流す。
# 分ける前の表が link-check を指した 2 つの時機を、分けたあとの参照が持つ。
review_request_section=$(awk '/^## レビューと E2E の依頼$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$root/common/skills/squad-handoff/references/leader-review-request.md")
grep -qF 'squad-pr-watch link-check <タスク>' <<<"$review_request_section"
grep -qF 'leader-pr-link.md' <<<"$review_request_section"
human_call_section=$(awk '/^## 人間を呼ぶコメントに添える行$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$root/common/skills/squad-handoff/references/leader-pr-merge.md")
grep -qF 'squad-pr-watch link-check <タスク>' <<<"$human_call_section"
grep -qF 'leader-pr-link.md' <<<"$human_call_section"
echo 'PASS templates: 返事を待つ回の前と人間を呼ぶ前の参照が、link-check を流す文と食い違いの場面への移り先を持つ'

# 読む側: リーダーの始めの確認は squad-task-read、人間を呼んで止まる所と結果を書く所は squad-task-post を使う。
# 指示は読み取りを 1 回の呼び出しにし、参照は止まる所の状態の変更を squad-task-post に向ける。
for dir in "$test_dir/"*/; do
	[[ -f $dir/orchestrator ]] || continue
	grep -qF 'squad-task-read <タスク>' "$dir/orchestrator"
	grep -qF 'squad-task-post <タスク> --status in_review --content-file <ファイル>' "$dir/orchestrator"
	# 始めの確認の読み取りは 1 回の呼び出しにまとめ、タスクとコメントの個別の読み取りは指示に残さない。
	! grep -qE 'multica issue (get|comment list)' "$dir/orchestrator"
done
leader_refs=$root/common/skills/squad-handoff/references
for ref in leader-run-stop.md leader-pr-link.md leader-pr-ci.md leader-dispatch.md; do
	grep -qF 'squad-task-post' "$leader_refs/$ref"
done
grep -qF 'squad-task-read <タスク>' "$leader_refs/leader-run-wake.md"
echo 'PASS templates: リーダーの指示と参照が、始めの確認に squad-task-read、人間を呼んで止まる所に squad-task-post を使う'

# 人間を呼ぶ場面の置き換え: PR の紐付け・CI・マージの前の確認は、食い違いを PR を作った役へ戻し、直らないときは続く失敗の扱いに従い、止まるのは致命的な問題だけにする。
for removed in '両方を示して人間を呼び' '作業先を示して人間を呼ぶ' '理由の行だけを添えて人間を呼び' '3 回目は頼まず、行を添えて人間を呼ぶ'; do
	for ref in leader-pr-link.md leader-pr-ci.md leader-pr-merge.md; do
		! grep -qF -- "$removed" "$leader_refs/$ref"
	done
done
for phrase in 'PR を作った役へ戻し' '`squad-pr-link` で直してもらう' '`leader-repeat.md` の「続く失敗の扱い」に従う' '致命的な問題（進められない）で止まり'; do
	grep -qF -- "$phrase" "$pr_link_ref"
done
grep -qF '`leader-repeat.md` の「続く失敗の扱い」に従う' "$pr_ci_ref"
grep -qF '`leader-repeat.md` の「続く失敗の扱い」に従う' "$pr_merge_ref"
# 手で書くマージの依頼の 3 の項目は、指摘の一覧を review-reply.md の書き方と照らし、合わなければ依頼を書かず「直さない扱いを照らせない」の行に従う。
merge_item3='3. ⚠️ の `指摘の一覧:` は `- <役> <番号>. <重大度>: <場所>。扱い: <扱い>。影響: <影響>` で 1 件ずつ写す。写す前に `review-reply.md` の書き方と照らす。合わなければ依頼を書かず、[理由の表](leader-review-stuck.md#decide-が決められないときの理由)の `直さない扱いを照らせない` の行に従う'
grep -qxF -- "$merge_item3" "$pr_merge_ref"
# 人間を呼ぶ行は、致命的な問題かマージの依頼のどちらかの語を持つ（フェーズ 14 の検査と同じ条件）。
for ref in leader-pr-link.md leader-pr-ci.md; do
	while IFS= read -r line; do
		grep -qE '致命的な問題|fatal\.md|要件の合意|マージの依頼|マージを頼む' <<<"$line"
	done < <(grep -F '人間を呼' "$leader_refs/$ref")
done
# 取り消した実行は戻せないので、実行の停止は人間が決める。
grep -qF '取り消した実行は戻せないので、致命的な問題（外へ出る変更）と同じに、人間が決める。' "$leader_refs/leader-run-stop.md"
echo 'PASS templates: PR の紐付け・CI・マージの前の確認が、食い違いを PR を作った役へ戻し、直らないときは続く失敗の扱いに従い、手で書くマージの依頼の 3 の項目と実行の停止が設計のとおりである'

# 読む側: リーダーが leader-pr-ci.md の手順どおりに、common/monitor/squad-pr-watch の ci-now・conflicts-check と、common/monitor/squad-pr-link の `紐付け:` の判定を読む。
now_section=$(awk '/^## 紐付いていない PR のその場の確認$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$pr_ci_ref")
for phrase in 'squad-pr-watch ci-now <タスク> <リーダーの ID> <きっかけのコメント> [<見張り役の ID>]' 'squad-pr-watch conflicts-check <タスク>' '`紐付け:`'; do
	grep -qF "$phrase" <<<"$now_section"
done
ci_section=$(awk '/^## CI$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$pr_ci_ref")
grep -qF 'squad-pr-watch ci-held <タスク>' <<<"$ci_section"
grep -qF 'squad-pr-watch unlinked <タスク> <きっかけのコメント> [<見張り役の ID>]' <<<"$rearm_section"

# 「マージ待ちの定期確認で起きたとき」は、規則で起きたリーダーが読む場面に合わせ、leader-run-wake.md にある。
periodic_section=$(awk '/^## マージ待ちの定期確認で起きたとき$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$root/common/skills/squad-handoff/references/leader-run-wake.md")
for phrase in 'squad-pr-watch unlinked-check <タスク> <リーダーの ID>' 'CI <SHA>: 失敗あり'; do
	grep -qF "$phrase" <<<"$periodic_section"
done
# 読む側: 書くのは common/monitor/squad-pr-watch の unlinked。読むのは common/monitor/squad-review-next の decide と、行をコメントに写すリーダー。
# `見張り:` の名前は、同じ語がほかの節にもあるので、行を写す 3 つの節に絞って探す。1 つ目は ### の見出しなので、次の # の行で区切る。
decide_section=$(awk '/^### decide が流すマージの前の確認$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$pr_merge_ref")
comment_section=$(awk '/^## 人間を呼ぶコメントに添える行$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$pr_merge_ref")
for section in "$decide_section" "$rearm_section" "$comment_section"; do
	grep -qF '`見張り:`' <<<"$section"
done
echo 'PASS templates: 見張り役なしの確認・保留の取得・定期確認に、squad-pr-watch の呼び方と記録の行を残し、見張り: の行を写す 3 つの節が名前を持つ'

for role in code-reviewer security-reviewer performance-reviewer ux-reviewer; do
	grep -qx 'model: claude-sonnet-5-5' "$test_dir/claude-only/$role"
	grep -qx 'model: gpt-6.2-sol' "$test_dir/all/$role"
	grep -qx 'model: gpt-6.2-sol' "$test_dir/codex-only/$role"
	[[ $(grep -c '^model:' "$test_dir/claude-only/$role") == 1 ]]
done
echo 'PASS templates: Codex を外したときだけレビュー 4 役を Claude へ替える'

for role in ci-monitor usage-monitor dependabot-merger; do
	if grep -q '^role:' "$test_dir/all/$role"; then exit 1; fi
	grep -qx 'max_concurrent_tasks: 1' "$test_dir/all/$role"
done
# 見張りの役の指示とオートパイロットが、ホストのスクリプトへ渡す引数と値（squad-pr-watch・squad-dependabot-merge・squad-usage-check）と、setup が登録するオートパイロットの名前。
grep -qF 'squad-pr-watch ci-check <タスク> agent-orchestrator agent-ci-monitor' "$test_dir/all/ci-monitor"
grep -qF 'squad-dependabot-merge example/project project-a list' "$test_dir/all/autopilots"
for token in USAGE_CHECK_PROJECT project-a USAGE_CHECK_MEMBER member-a; do
	grep -qF "$token" "$test_dir/all/autopilots"
done
grep -qF '使用上限の見張り demo-member-a' "$test_dir/all/autopilots"
grep -qF '依存ライブラリの脆弱性チェック demo' "$test_dir/all/autopilots"
if grep -q '^## ' "$test_dir/minimum/autopilots"; then exit 1; fi
echo 'PASS templates: 見張りはスクワッド外でホストの引数を使い、省略時はオートパイロットも消える'

# 非ゼロ終了の報告で、ホストの 2 つの出力を同じ返信に渡す契約を確認する。
(
	reply_step=$(awk '/^## 結果の出し方$/ {inside=1; next}
		inside && /^## / {exit}
		inside && /`--parent`/ {print}' "$test_dir/all/ci-monitor")
	cd "$root"
	source "$root/tests/pr-watch-test-lib.sh"
	reset_fixture
	jq '.status = "in_review" | del(.metadata.ci_watch_thread)' "$test_dir/task.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/task.json"
	jq 'map(if .id == "monitor" then .owner_id = "other" else . end)' "$test_dir/agents.json" >"$test_dir/updated.json"
	mv "$test_dir/updated.json" "$test_dir/agents.json"
	printf '{"pull_requests":[]}' >"$test_dir/pulls.json"
	status=0
	(cd "$test_dir" && MULTICA_AGENT_ID=monitor bash "$script" unlinked-check test-issue orchestrator monitor) \
		>"$test_dir/output" 2>"$test_dir/error" || status=$?
	reason=$(<"$test_dir/output")
	[[ $status == 1 && $reason == 'CI の見張り役を決められない（所有者が合わない）' ]]
	grep -qxF 'metadata に ci_watch_thread がありません。マージ待ちの見張りを登録し直してください。' "$test_dir/error"
	[[ ! -s $test_dir/posted.jsonl ]]
	for token in '終了コード' '標準出力' '標準エラー' "${reason%%（*}" 'CI の見張り役を読めない' --content-file; do
		grep -qF -- "$token" <<<"$reply_step"
	done
)
echo 'PASS templates: 所有者不一致と返信先欠落の両方を見張り役の非ゼロ終了の報告に渡す'

# 読む側: セットアップ（setup.sh と lib/workspace.sh）が common/labels を読み、lib/host.sh が common/codex/config.toml のマークの行を読む。
awk -F'|' '!/^#/ && NF {if(NF!=3 || $2 !~ /^#[0-9a-f]+$/ || length($2)!=7 || seen[$1]++) exit 1; count++} END {if(count!=5) exit 1}' "$root/common/labels"
for label in 開発 運用 検証 指示の改善 重要; do grep -q "^$label|" "$root/common/labels"; done
grep -qx '# multica-squad-kit-managed' "$root/common/codex/config.toml"
grep -qx 'allow_login_shell = false' "$root/common/codex/config.toml"
if grep -Eq 'mcp_config:|max_concurrent_tasks: [2-9]|^skills:.*e2e-test|github-link' "$root/common/agents/"*.md "$root/common/autopilots.md"; then exit 1; fi
echo 'PASS templates: 5 ラベルとマーク付き Codex 設定を持ち、固有の接続やメモリの上限を含めない'

# 最上位の役は、系統ごとに決まったモデルと推論の強さを持ち、読んで指摘するだけにする。
principal_model() { awk -F': ' -v key="$2" '$1==key {print $2}' "$root/common/agents/$1.md"; }
test "$(principal_model claude-principal model)" = claude-fable-5-2
test "$(principal_model codex-principal model)" = gpt-6.2-astra
for role in claude-principal codex-principal; do
	test "$(principal_model "$role" thinking_level)" = xhigh
	test "$(principal_model "$role" skills)" = 'squad-handoff, verify'
	[[ $(principal_model "$role" role) == 最上位のレビュー* ]]
	grep -qF 'squad-review-wait report <タスク> <きっかけのコメント> <ファイル>' "$root/common/agents/$role.md"
	if grep -E '<!-- IF' "$root/common/agents/$role.md" | grep -vqE 'orchestrator|planner|security-reviewer|designer'; then exit 1; fi
	grep -qF '`重要`' "$root/common/agents/$role.md"
	grep -qF '診断:' "$root/common/agents/$role.md"
	grep -qF '直す役:' "$root/common/agents/$role.md"
	grep -qF '  - 診断:' "$root/common/agents/$role.md"
	absent -qF 'ラベル `重要` があるタスクだけで呼ばれます' "$root/common/agents/$role.md"
	# 最終レビューの範囲は、短い道のタスクを除く。説明・役・本文の始めが同じ範囲を書く。始めの文は、要件を決める役の文書が名前で指すので、変えずにあとへ足す。
	[[ $(principal_model "$role" description) == 短い道を除くすべてのタスクの最終レビューと* ]]
	[[ $(principal_model "$role" role) == "最上位のレビュー。短い道を除くすべてのタスクの PR の最終レビュー"* ]]
	grep -qF '最終レビューは、文書だけのものも含むすべてのタスクで行います。人間が同意した小さいタスク（短い道）では行いません。' "$root/common/agents/$role.md"
	absent -qF 'description: すべてのタスクの最終レビュー' "$root/common/agents/$role.md"
	absent -qF 'role: 最上位のレビュー。すべてのタスクの' "$root/common/agents/$role.md"
done
grep -qF '最終レビューは、マークによらず短い道のタスクを除くすべてのタスクで人間のマージの前に頼む' "$root/manual.md"
absent -qF '最終レビューは、マークによらずすべてのタスクで' "$root/manual.md"
echo 'PASS templates: 最上位の役の説明・役・本文の始めと manual.md が、最終レビューを短い道のタスクを除くと書く'
for scenario in all no-planner no-designer no-planning claude-only codex-only no-reviews runtime-claude-only runtime-codex-only; do
	[[ ! -f $test_dir/$scenario/claude-principal ]] || grep -qx 'model: claude-fable-5-2' "$test_dir/$scenario/claude-principal"
	[[ ! -f $test_dir/$scenario/codex-principal ]] || grep -qx 'model: gpt-6.2-astra' "$test_dir/$scenario/codex-principal"
	for role in claude-principal codex-principal; do
		file="$test_dir/$scenario/$role"
		[[ -f $file ]] || continue
		grep -qx 'thinking_level: xhigh' "$file"
		grep -q '^description:.*診断' "$file"
		grep -q '^role:.*診断' "$file"
		grep -qxF '診断: <直せる | 人間の判断が要る>' "$file"
		grep -qxF '直す役: <修正の役 | 設計の役 | なし>' "$file"
		# 診断の要約の行の順は、返すものの行の順と同じで、診断の行は設計への指摘の行のあとにある。
		diag_line=$(grep -nxF '診断: <直せる | 人間の判断が要る>' "$file" | head -1 | cut -d: -f1)
		sed -n "$((diag_line - 4)),$((diag_line + 1))p" "$file" >"$test_dir/diag-lines"
		printf '%s\n' '```text' '確認したコミット: <完全な SHA>' '<マーク> <自分のエージェントの名前>: <根本の原因を 1 文で>' '設計への指摘: <あり | なし>' '診断: <直せる | 人間の判断が要る>' '直す役: <修正の役 | 設計の役 | なし>' >"$test_dir/diag-want"
		cmp "$test_dir/diag-lines" "$test_dir/diag-want" || { echo "診断の行の順が違う: $role" >&2; exit 1; }
		# 読む差分を決めるのは、節「受け取ったら最初に確認すること」の文。担当の節にも `見る範囲:` があるので、この節だけを取り出して探す。読む側は最上位の役、書く側は common/monitor/squad-review-next。
		range_section=$(awk '/^## 受け取ったら最初に確認すること$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file")
		for phrase in '`見る範囲:`' '`PR の差分全体`' '`<前の SHA>..<今の SHA>`'; do
			grep -qF -- "$phrase" <<<"$range_section"
		done
		# 担当の節の最終レビューの文も、再確認で見る差分を `見る範囲:` で示す。同じ名前がほかの節にもあるので、この節を取り出して探す。
		duty_section=$(awk '/^## 担当すること・しないこと$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file")
		grep -qF -- '`見る範囲:`' <<<"$duty_section"
	done
done
[[ ! -f $test_dir/runtime-claude-only/codex-principal && ! -f $test_dir/runtime-codex-only/claude-principal ]]
[[ -f $test_dir/runtime-claude-only/claude-principal && -f $test_dir/runtime-codex-only/codex-principal && -f $test_dir/all/claude-principal && -f $test_dir/all/codex-principal ]]
echo 'PASS templates: 最上位の役は、系統ごとに決まったモデルと xhigh を持ち、診断の記録の行を返し、見る範囲: の行で読む差分を決め（担当の節と確認の節の両方）、使わない系統には置かない'

# 要件を決める役がない構成の最上位の役が、見直さないときに返す 3 行。squad-review-wait report がこの順で読む。
for scenario in no-planner no-planning; do
	for role in claude-principal codex-principal; do
		file="$test_dir/$scenario/$role"
		[[ -f $file ]] || continue
		awk '/^確認したコミット: なし（/ {print; getline; print; getline; print}' "$file" >"$test_dir/not-reviewed"
		printf '%s\n' '確認したコミット: なし（<見直さなかった理由>）' '❌ <自分のエージェントの名前>: 要件を見直していない' '設計への指摘: なし' >"$test_dir/not-reviewed-expected"
		cmp "$test_dir/not-reviewed-expected" "$test_dir/not-reviewed"
	done
done
echo 'PASS templates: 要件を決める役がない構成の最上位の役は、見直さないときの 3 行を report が読む順で持つ'

# 読む側: 役の指示（orchestrator と最上位の役）と common/monitor/squad-review-next が、leader-principal.md・leader-principal-pick.md・leader-dispatch.md の見出しを名前で指す。
# 最上位の役の参照の見出しと、リーダーの重要の基準の見出し。
refs="$root/common/skills/squad-handoff/references"
for heading in 判断する時機 重要のマークの記録 修正の依頼の数え方; do
	grep -qxF "## $heading" "$refs/leader-principal.md"
done
for heading in 最上位の役を呼ぶところ 返事の待ち方 最上位の役の選び方; do
	grep -qxF "## $heading" "$refs/leader-principal-pick.md"
done
for scenario in all no-planner no-designer no-planning claude-only codex-only no-reviews runtime-claude-only runtime-codex-only; do
	grep -qxF '## 重要の基準' "$test_dir/$scenario/orchestrator"
done
for role in claude-principal codex-principal; do
	grep -qF -- "- \`$role\`:" "$test_dir/all/orchestrator"
done
for role in orchestrator designer squad; do
	[[ -f $test_dir/runtime-claude-only/$role ]] || continue
	if grep -qF 'codex-principal' "$test_dir/runtime-claude-only/$role"; then exit 1; fi
	if grep -qF 'claude-principal' "$test_dir/runtime-codex-only/$role"; then exit 1; fi
done
grep -qF 'claude-principal' "$test_dir/runtime-claude-only/orchestrator"
grep -qF 'codex-principal' "$test_dir/runtime-codex-only/orchestrator"
grep -qxF '## 重要の基準' "$root/skeleton/project.md"
grep -qF '[記入: このプロジェクトで重要なタスクとみなす条件' "$root/skeleton/project.md"
grep -qxF '## ラベル `重要` のあるタスク' "$root/common/agents/designer.md"
echo 'PASS templates: 重要の基準の見出しと系統ごとの役の有無を保ち、最上位の役の参照の見出しを置く'

for broken in unknown-role missing-value unclosed else-twice; do
	case $broken in
	unknown-role) printf '<!-- IF unknown-role -->\ntext\n<!-- ENDIF -->\n' ;;
	missing-value) printf '%s\n' '{{missing_value}}' ;;
	unclosed) printf '<!-- IF planner -->\ntext\n' ;;
	else-twice) printf '<!-- IF planner -->\n<!-- ELSE -->\n<!-- ELSE -->\n<!-- ENDIF -->\n' ;;
	esac >"$test_dir/broken"
	if render "$roles" "$test_dir/values" "$test_dir/broken" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
	[[ -s $test_dir/err ]]
done
echo 'PASS templates: 未知の役・値の不足・マークの不整合は展開を失敗させる'

# 挿入した文字列に差し込みやマークがあっても、再解釈しない。
printf '%s\n' '{{project_name}}' >"$test_dir/literal"
printf '%s\n' '{"project_name":"literal {{missing_value}} & $HOME \\ <!-- IF planner -->\nnext"}' >"$test_dir/literal.json"
template_apply "$test_dir/literal.json" "$test_dir/literal" >"$test_dir/literal.out"
jq -jr '.project_name+"\n"' "$test_dir/literal.json" >"$test_dir/literal.want"
cmp "$test_dir/literal.out" "$test_dir/literal.want"
echo 'PASS templates: 差し込んだ値のマーク・記法・改行・引用文字を再解釈しない'

# PR を作った直後の紐付けの呼び方と、失敗の記録の行。読む側は、`紐付けの失敗:` の行を読む common/monitor/squad-review-next と、呼び方を実行する設計・実装の役。
skill="$root/common/skills/squad-handoff/SKILL.md"
pr_skill="$root/common/skills/squad-handoff/references/pr.md"
reply_skill="$root/common/skills/squad-handoff/references/review-reply.md"
for scenario in all no-planner no-designer no-planning claude-only codex-only no-reviews minimum runtime-claude-only runtime-codex-only; do
	for role in designer claude-implementer codex-implementer; do
		file="$test_dir/$scenario/$role"
		[[ -f $file ]] || continue
		grep -qF '`squad-pr-link <タスク> <PR の URL> <きっかけのコメントの ID>`' "$file"
	done
done
sed -n '/^## PR を作る・実装を積む$/,/^### PR の本文の置き場所と順序$/p' "$pr_skill" >"$test_dir/pr-link-procedure"
# 手順のバッククォートの語は、種類に分けて見る。種類ごとの見る・見ないと理由は tests/pr-link-procedure-table.tsv にあり、表の行ごとに手順を 1 か所だけ変えた写しを作って、検査が落ちる・通るを照合する。説明文は固定しない。読む側は common/monitor/squad-pr-link・squad-pr-watch・squad-review-next と leader-run-status.md で、鍵の pr_url と branch を読む。
pr_link_check="$root/tests/pr-link-procedure-check.py"
python3 "$pr_link_check" check "$test_dir/pr-link-procedure"
python3 "$pr_link_check" table "$root/tests/pr-link-procedure-table.tsv" "$test_dir/pr-link-procedure" >"$test_dir/pr-link-table.out"
grep -F 'gh pr create --title' "$test_dir/pr-link-procedure" | grep -qF 'タイトルの末尾に、半角の丸括弧でタスクの識別子を入れる'
grep -qF 'gh pr edit --title --body-file' "$test_dir/pr-link-procedure"
grep -qF 'タイトルの末尾のタスクの識別子は残す' "$test_dir/pr-link-procedure"
# 連携なしの知らせの返信先として、きっかけのコメントの ID を渡す。省くのは、きっかけのコメントがない実行だけ。
grep -qF '`squad-pr-link <タスク> <PR の URL> <きっかけのコメントの ID>` を呼ぶ' "$test_dir/pr-link-procedure"
grep -qF 'きっかけのコメントがない実行は、この引数を省く' "$test_dir/pr-link-procedure"
title_exception='タスクの識別子は、Multica が自動で関連付けるため、PR のタイトルに限り末尾に入れる。'
for path in "$pr_skill" "$root/CONTRIBUTING.md" "$root/AGENTS.md"; do
	grep -qF "$title_exception" "$path"
done
grep -qF '../../CONTRIBUTING.md#手順を足す条件' "$root/.agents/rules/docs.md"
absent -qF '先頭、結論の行のすぐ次の行に' "$test_dir/pr-link-procedure"
absent -qF '紐付け済みとして飛ばす' "$test_dir/pr-link-procedure"
absent -qF 'PR とタスクは、タスクの画面で URL を指定して紐付ける' "$test_dir/pr-link-procedure"
echo "PASS templates: 全構成で PR 作成直後に squad-pr-link を呼び、手順のバッククォートの語を種類ごとに見て、紐付けの失敗の記録の行と metadata の鍵（pr_url と branch）を保つ（$(<"$test_dir/pr-link-table.out")）"

for heading in 本文の書き方 引き継ぐとき; do
	grep -qx "#\{2,3\} $heading" "$skill"
done
for heading in 'PR を作る・実装を積む' 'PR の本文の置き場所と順序' 'PR にレビューやテストの結果を書く'; do
	grep -qx "#\{2,3\} $heading" "$pr_skill"
done
grep -qx '## レビューと E2E の返事を返す' "$reply_skill"
grep -qF 'codex exec --sandbox read-only --ephemeral' "$test_dir/all/codex-fixer"
absent -qF 'Agent ツールで' "$test_dir/all/codex-fixer"
echo 'PASS templates: 共通スキルが役の指示の参照する見出しを持ち、Codex の修正の役は codex exec で見直す'

# 設計との照合の引き継ぎの行。読む側は、`設計との差:` の行を読む leader-design-diff.md と leader-dispatch.md、`設計との差の扱い:` の行を読む leader-design-diff.md・leader-dispatch.md・leader-principal-design.md。git の形は、実装・修正の役が実行する。
for dir in "$test_dir/"*/; do
	[[ -f $dir/orchestrator ]] || continue
	for role in claude-implementer codex-implementer claude-fixer codex-fixer; do
		file=$dir/$role
		[[ -f $file ]] || continue
		case $role in
		*-implementer)
			awk '/^## push の前の照合$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file" >"$test_dir/design-check"
			;;
		*-fixer)
			awk '/^## push の前の設計との照合$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file" >"$test_dir/design-check"
			;;
		esac
		for phrase in 'git fetch origin <base>' 'git diff origin/<base>...HEAD'; do
			grep -qF -- "$phrase" "$test_dir/design-check"
		done
		awk '/^## 結果の出し方$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file" >"$test_dir/design-result"
		for line in '設計との差: なし' '設計との差: <ファイル> <一覧にない変更か、決めたことと違う文の要約>' '設計との差: 照らす設計なし'; do
			grep -qxF "  $line" "$test_dir/design-result"
		done
	done
	file=$dir/designer
	[[ -f $file ]] || continue
	awk '/^## 設計との差を受けたとき$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$file" >"$test_dir/design-handling"
		grep -qF -- '設計との差の扱い: <ファイル> <表に載せる | 戻す | 設計を変える>' "$test_dir/design-handling"
done
echo 'PASS templates: 両系統の実装・修正の役が設計との差の行と git の形を保ち、設計の役が設計との差の扱いの行を返す'

# バグの再現のテスト: 実装の役 2 つの節が、見出し・置き場所・記録の行の形・同じバイト列を保ち、対象外の役に無い。節の説明の文は固定の文字列で確認しない。
# 記録の行の頭 `再現のテスト:` は、働いた跡の pattern `(?m)^- 再現のテスト:` が読む側である。
repro_heading='## バグの再現のテスト'
for role in claude-implementer codex-implementer; do
	file=$root/common/agents/$role.md
	[[ $(grep -cx -- "$repro_heading" "$file") == 1 ]]
	LC_ALL=C awk -v h="$repro_heading" '$0 == h {inside=1; print; next} inside && /^## / {exit} inside {print}' "$file" >"$test_dir/repro-$role"
	for line in '再現のテスト: `<コマンド>`。直す前: 落ちた（終了コード <数>、<落ちた出力の要点>）。直した後: 通った（終了コード <数>）' '再現のテスト: 書けない（<理由>）。代わりに確認したこと: <再現手順での確認と結果>'; do
		[[ $(grep -cxF -- "$line" "$test_dir/repro-$role") == 1 ]]
	done
	keep_line=$(grep -nx -- '## 変えてよいもの' "$file" | cut -d: -f1)
	repro_line=$(grep -nx -- "$repro_heading" "$file" | cut -d: -f1)
	review_line=$(grep -nx -- '## push の前の照合' "$file" | cut -d: -f1)
	((keep_line < repro_line && repro_line < review_line))
done
cmp -s "$test_dir/repro-claude-implementer" "$test_dir/repro-codex-implementer"
for role in claude-fixer codex-fixer code-reviewer designer; do
	absent -F -- '再現のテスト:' "$root/common/agents/$role.md"
done
echo 'PASS templates: 実装の役 2 つのバグの再現のテストの節は、置き場所・記録の 2 つの行の形・同じバイト列を保ち、修正・コードレビュー・設計の役には無い'

# 再確認での列挙: 前に ❌ を出した部品と依頼の行の部品を列挙し、結果に範囲の行を置く。展開後も 12KB 以内に収める。
for role in code-reviewer ux-reviewer performance-reviewer; do
	for dir in "$test_dir/"*/; do
		[[ -f $dir/$role ]] || continue
		[[ $(wc -c <"$dir/$role") -le 12288 ]]
	done
done
echo 'PASS templates: code・ux・performance のレビューの指示は全構成で 12KB 以内に収まる'

# security-reviewer は 12KB 以内に収める。
for role in security-reviewer; do
	for dir in "$test_dir/"*/; do
		[[ -f $dir/$role ]] || continue
		[[ $(wc -c <"$dir/$role") -le 12288 ]]
	done
done
# 最上位の役と設計の役は 16384 にする。最上位の役は診断の種類と行の形を指示に置くため、測った最大 14645 に余裕を見た。設計の役は出す前の確認の節（前提・規則の当たる範囲・食い違いの照合と前提の表）を指示に置くため、測った最大 13798 に余裕を見た。ほかの役は 12288 のまま。
for role in claude-principal codex-principal designer; do
	for dir in "$test_dir/"*/; do
		[[ -f $dir/$role ]] || continue
		[[ $(wc -c <"$dir/$role") -le 16384 ]]
	done
done
echo 'PASS templates: security-reviewer は 12KB 以内、最上位の役と設計の役は 16KB 以内に収まる'

# 区切りの行: Claude の実装・修正の役はすべての構成で、設計の役は Claude の構成で持ち、Codex の実装・修正の役は持たない。
cut_ref='references/run-cut.md'
for dir in "$test_dir/"*/; do
	for role in claude-implementer claude-fixer; do
		[[ -f $dir/$role ]] || continue
		grep -qF -- "$cut_ref" "$dir/$role"
	done
	for role in codex-implementer codex-fixer; do
		[[ -f $dir/$role ]] || continue
		absent -F -- "$cut_ref" "$dir/$role"
	done
done
grep -qF -- "$cut_ref" "$test_dir/all/designer"
[[ ! -f $test_dir/runtime-codex-only/designer ]] || absent -F -- "$cut_ref" "$test_dir/runtime-codex-only/designer"
echo 'PASS templates: 区切りの行は、Claude の実装・修正・設計の役にあり、Codex の実装・修正の役にない'

# 区切りの手順の終了コード 1: check は区切らずに続け、post は通常の引き継ぎで返す。
run_cut="$root/common/skills/squad-handoff/references/run-cut.md"
grep -qF '`check` が終了コード 1 で終わったときは、値を読めていない。区切らずに作業を続け、最後の引き継ぎに `check` の出力と終了コードを書く。' "$run_cut"
post_exit1=$(awk -F'|' '/^\| 1 \| 値のファイルの誤り/ {print $4}' "$run_cut")
[[ $post_exit1 == *'通常の引き継ぎでリーダーへ返し'* ]]
[[ $post_exit1 == *'区切れなかったことを書く'* ]]
echo 'PASS templates: 区切りの手順は、check の終了コード 1 では区切らずに続け、post の終了コード 1 では通常の引き継ぎで返す'

# リーダーの場面の表に、区切りの続きの確認の行があり、その参照が読む参照にある。
grep -qF '| 区切りの続きの確認で起きた |' "$test_dir/all/orchestrator"
[[ -f $refs/leader-run-cut.md ]]
echo 'PASS templates: リーダーの場面の表に区切りの続きの確認の行があり、leader-run-cut.md がある'

# リーダーの区切りの続きの確認の参照: state が終了コード 0 以外なら頼み直さず人間を呼ぶ。頼み直しは修正の依頼の数に足さない。
grep -qF '`state` が終了コード 0 以外で終わったときは、頼み直さず、標準エラーの要約を添えて人間を呼ぶ。' "$refs/leader-run-cut.md"
grep -qF '頼み直しは、修正の依頼の数に足さない' "$refs/leader-run-cut.md"
echo 'PASS templates: 区切りの続きの確認の参照が、state の終了コード 0 以外の人間の呼び出しと、頼み直しを修正の依頼の数に足さない文を持つ'

# 小さいタスクの短い道: 読む側は、common/monitor/squad-review-next の decide（最も新しい `道:` の行）と、手順を読むリーダー。
short_path=$(awk '/^## 小さいタスクの短い道$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$refs/leader-request.md")
[[ -n $short_path ]]
# 短い道の実装の依頼は、設計の役と最上位の役を呼ばず、レビューと E2E、人間のマージの判断の順に進める。
short_request=$(awk '/^### 短い道の実装の依頼$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$refs/leader-request.md")
grep -qF '設計の役と最上位の役を呼ばずに、実装の役へ頼む' <<<"$short_request"
grep -qF 'レビューと E2E、人間のマージの判断の順に進める。最終レビューは頼まない' <<<"$short_request"
grep -qF '`道: 短い` の行を置き' <<<"$short_request"
echo 'PASS templates: 短い道の実装の依頼は、設計の役と最上位の役を呼ばず、実装、レビューと E2E、人間のマージの判断の順に進める'

# head の照合の表（leader-pr-merge.md の「マージの前の確認」）: 軸の値の組み合わせをすべて並べ、ちょうど 1 行に当たることを表駆動で確認する。
# 軸は、道・重要のマーク・レビューと E2E の役・最上位の役。経路と head が変わった理由は、行も行き先も変えないので組に入れない。
merge_check=$(awk '/^## マージの前の確認$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$refs/leader-pr-merge.md")
head_rows=$(grep -E '^\| [1-5] \|' <<<"$merge_check")
header_row=$(grep -E '^\| 行 \|' <<<"$merge_check")
grep -qF '| 照合先 | 一致・base の取り込みだけ | 一致しない・照合先を読めない |' <<<"$header_row"
[[ $(grep -c . <<<"$head_rows") == 5 ]]
expected_row() { # 道 重要のマーク レビューと E2E の役 最上位の役 → 当たるはずの行
	if [[ $1 == 短い ]]; then
		if [[ $2 == ある ]]; then echo 1; elif [[ $3 == ない ]]; then echo 2; else echo 3; fi
	elif [[ $4 == ある ]]; then echo 4; else echo 5; fi
}
combos=0
for road in 通常 短い; do for mark in ある ない; do for roles in ある ない; do for principal in ある ない; do
	hits=''
	while IFS='|' read -r _ row c_road c_mark c_roles c_principal _ _ _ _; do
		matched=1
		for pair in "$road:$c_road" "$mark:$c_mark" "$roles:$c_roles" "$principal:$c_principal"; do
			value=${pair%%:*} cell=${pair#*:}
			cell=${cell// /}
			[[ $cell == 問わない || $cell == "$value" ]] || matched=0
		done
		if ((matched)); then hits="$hits${row// /} "; fi
	done <<<"$head_rows"
	want=$(expected_row "$road" "$mark" "$roles" "$principal")
	[[ ${hits% } == "$want" ]] || { echo "表の当たり方が違う: $road $mark $roles $principal → ${hits:-なし}（期待 $want）" >&2; exit 1; }
	# head の値は、一致か base の取り込みだけなら「一致・base の取り込みだけ」の列、一致しない・読めないなら「一致しない・照合先を読めない」の列に進む。どちらの列も空にしない。
	row_text=$(grep -E "^\| $want \|" <<<"$head_rows")
	IFS='|' read -r _ _ _ _ _ _ _ c_match c_mismatch _ <<<"$row_text"
	[[ -n ${c_match// /} && -n ${c_mismatch// /} ]]
	combos=$((combos + 1))
done; done; done; done
((combos == 16))
row_cells() { grep -E "^\| $1 \|" <<<"$head_rows"; }
grep -qF '通常の道へ戻す' <<<"$(row_cells 1)"
grep -qF '`道: 通常` を書き' <<<"$(row_cells 2)"
grep -qF '短い道にしない' <<<"$(row_cells 2)"
grep -qF '組の `確認するコミット:`' <<<"$(row_cells 3)"
grep -qF '前の組と同じ役にレビューと E2E を頼み直す。最終レビューは頼まない' <<<"$(row_cells 3)"
absent -qF '最終レビューをもう一度頼' <<<"$(row_cells 3)"
grep -qF '最終レビューの `確認したコミット:`' <<<"$(row_cells 4)"
grep -qF '今の head で最終レビューをもう一度頼み' <<<"$(row_cells 4)"
grep -qF '照合しない' <<<"$(row_cells 5)"
# 手動の入口: 確認の 2 は、最上位の役の有無によらず通る。条件に最上位の役を置かず、最上位の役の参照の表を指さない。
merge_step2=$(grep -E '^2\. ' <<<"$merge_check")
grep -qF '最上位の役の有無によらず' <<<"$merge_step2"
absent -qF '最上位の役があれば' <<<"$merge_step2"
absent -qF 'leader-principal-final.md' <<<"$merge_step2"
# 最上位の役の参照は、表を持たず、確認の 2 の表を指す 1 文だけを持つ。
absent -qE '^\| (通常|短い|[1-5]) \|' "$refs/leader-principal-final.md"
grep -qF '`leader-pr-merge.md` の「マージの前の確認」の 2 の表のとおりにする' "$refs/leader-principal-final.md"
# 役がない構成は短い道にしない。道の記録の確認の 5 つ目が、表の 2 の行を指す。
road_record=$(awk '/^### 道の記録$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$refs/leader-request.md")
road_item5=$(grep -E '^5\. ' <<<"$road_record")
grep -qF '有効なレビューと E2E の役が 1 つ以上ある' <<<"$road_item5"
grep -qF '表の 2 の行' <<<"$road_item5"
grep -qF '短い道にしない' <<<"$road_item5"
# 最終レビューをもう一度頼む文・head の頼み直す文・レビューを回し直さない文は、表を指すか、通常の道だけの文（表の 4・5 の行）にする。
# 通常の道だけの文は、最上位の役を主語にするか、設計をやり直す場面（短い道に設計の確認はない）にある。表そのものの行は上で照合した。
sentence_files=("$refs"/leader-*.md)
for f in "${sentence_files[@]}"; do
	awk -v file="$f" '
		/^\| (承認し直したあと|設計の確認が通ったあと) \|/ {ctx = 1; next_ctx = 1}
		!/^\|/ {ctx = 0}
		{
			hit = ($0 ~ /最終レビューをもう一度頼/ || $0 ~ /レビューを回し直さず/)
			if (!hit && $0 ~ /頼み直す/ && $0 ~ /(^|[^_A-Za-z])head([^_A-Za-z]|$)/) hit = 1
			if (!hit) next
			if ($0 ~ /^\| [1-5] \|/ && file ~ /leader-pr-merge\.md$/) next
			if ($0 ~ /head の照合の表/ || $0 ~ /の 2 の表/ || $0 ~ /表の [345]/) next
			if ($0 ~ /最上位の役/ || $0 ~ /承認し直し/ || $0 ~ /設計の確認が通った/ || $0 ~ /設計をやり直/ || ctx) next
			printf "表を指さず、通常の行だけにも当たらない文: %s:%d\n", file, NR
			bad = 1
		}
		END {exit bad}
	' "$f" >&2
done
echo 'PASS templates: head の照合の表が、軸の値の組み合わせごとにちょうど 1 行に当たり、入口に最上位の役の条件がなく、再依頼の文が表を指すか通常の行だけに当たる'

# 理由の表に、短い道に重要のマークが付いたときの行があり、通常の道へ戻す手順を指す。decide が出す理由の文字列と同じ語で探す。
stuck_ref="$root/common/skills/squad-handoff/references/leader-review-stuck.md"
stuck_row=$(grep -F '| `短い道に重要のマークがある` |' "$stuck_ref")
[[ $(grep -c . <<<"$stuck_row") == 1 ]] || { echo 'FAIL templates: leader-review-stuck.md の理由の表に「短い道に重要のマークがある」の行が 1 つでない' >&2; exit 1; }
[[ $stuck_row == *'[leader-request.md](leader-request.md) の「通常の道へ戻す」'* && $stuck_row == *'`道: 通常` を書いて設計を頼む'* ]] || { echo "FAIL templates: 「短い道に重要のマークがある」の行が通常の道へ戻す手順を指していない: $stuck_row" >&2; exit 1; }
[[ $stuck_row != *最終レビューを頼む* ]] || { echo "FAIL templates: 「短い道に重要のマークがある」の行が最終レビューを頼む文になっている: $stuck_row" >&2; exit 1; }
grep -qF '短い道に重要のマークがある' "$root/common/monitor/squad-review-next" || { echo 'FAIL templates: decide が出す理由と、理由の表の行の文字列が合わない' >&2; exit 1; }
echo 'PASS templates: 短い道に重要のマークがあるときの理由の行が、通常の道へ戻す手順を指す'

# 読む側: decide が理由を出し、リーダーが理由の表を上から当てる。
awk '
	/^## `decide` が決められないときの理由$/ {inside = 1; next}
	inside && /^#/ {exit}
	inside && /^\| `CI の見張り役を決められない`・`CI の見張り役を読めない` \|/ {count++; monitor_line = NR}
	inside && /^\| `紐付け:`、CI、`コンフリクト:`、`取り込み:`/ {ci_line = NR}
	END {if (count != 1 || !ci_line || monitor_line >= ci_line) exit 1}
' "$stuck_ref" || {
	echo 'FAIL templates: CI の見張り役を決められない理由と読めない理由は、CI の行より上の同じ行に置く' >&2
	exit 1
}
for ref in leader-pr-ci.md leader-pr-merge.md; do
	grep -qF '(leader-pr-link.md#ci-の見張り役の復旧)' "$(dirname "$stuck_ref")/$ref"
done
echo 'PASS templates: CI の見張り役を決められない理由と読めない理由は、CI の行より上の専用の行で扱う'

# 要件を決める役があるときは、同意の行がなければ `道: 短い` を書かない。ないときは、リーダーが 4 つの基準で決める。
consent=$(awk '/^### 同意の記録$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$refs/leader-request.md")
grep -qF '道: 短い（人間の同意を得た）' <<<"$consent"
grep -qF 'この行がないタスクは、通常の道にする' <<<"$consent"
write_path=$(awk '/^### 道の記録$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$refs/leader-request.md")
grep -qF '本文に `道: 短い（人間の同意を得た）` の行がある' <<<"$write_path"
grep -qF 'どれかが当たらなければ、通常の道にする' <<<"$write_path"
grep -qF '`道: 短い` を書く前に、次のすべてを読む' <<<"$write_path"
grep -qF '道: 短い（人間の同意を得た）' "$root/common/agents/planner.md"
grep -qF '受け入れ条件」の節の末尾' "$root/common/agents/planner.md"
echo 'PASS templates: 要件を決める役があるとき、同意の行がなければリーダーは `道: 短い` を書かず、同意の行は要件を決める役が置く'
criteria=$(awk '/^### 小さいタスクの基準$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$refs/leader-request.md")
grep -qF '1 つでも当たらないか、当たるかを決められなければ、通常の道にする' <<<"$criteria"
for n in 1 2 3 4; do
	grep -qE "^$n\. " <<<"$criteria"
done
grep -qF '要件を決める役がないときは、リーダーが同じ基準で決める' <<<"$consent"
echo 'PASS templates: 要件を決める役がないとき、リーダーが 4 つの基準で道を決める'

# 実装の役が `設計の判断: 要る` を返したら、リーダーは `道: 通常` を書いて設計の役へ戻す。
back=$(awk '/^### 通常の道へ戻す$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$refs/leader-request.md")
grep -qF '`道: 通常` の行を置き、設計の役に設計を頼む' <<<"$back"
grep -qF '`設計の判断: 要る（<判断が要る点>）` の行を返した' <<<"$back"
grep -qF '`設計への指摘: あり` がある' <<<"$back"
grep -qF 'ラベル `重要` を付けた' <<<"$back"
for dir in "$test_dir/"*/; do
	for role in claude-implementer codex-implementer; do
		[[ -f $dir/$role ]] || continue
		grep -qF '設計の判断: 要る（<判断が要る点>）' "$dir/$role"
		grep -qF '短い道の実装' "$dir/$role"
	done
done
echo 'PASS templates: 実装の役の `設計の判断: 要る` を、リーダーは `道: 通常` と設計の役への依頼で受ける'

# 人間を待つところは、人間を呼んで止まるどの場面も squad-task-post で結果を書く文にする。
for dir in "$test_dir/"*/; do
	[[ -f $dir/orchestrator ]] || continue
	wait_section=$(awk '/^## 人間を待つところ$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$dir/orchestrator")
	grep -qF '人間を呼んで止まるどの場面も、`squad-task-post <タスク> --status in_review --content-file <ファイル>` で結果を書き' <<<"$wait_section"
done
echo 'PASS templates: 人間を待つところが、人間を呼んで止まるどの場面も squad-task-post で結果を書く文を持つ'

# 致命的な問題の参照（fatal.md）。3 つの種類、外へ出る変更の範囲の 5 つの対象、止まる 3 つの時機、止まるときの行を持ち、共通スキルの索引から読める。
fatal_ref="$root/common/skills/squad-handoff/references/fatal.md"
handoff_skill="$root/common/skills/squad-handoff/SKILL.md"
fatal_section() { awk -v h="## $1" '$0 == h {inside=1; next} inside && /^## / {exit} inside {print}' "$fatal_ref"; }
fatal_section '3 つの種類' >"$test_dir/fatal-kinds"
for kind in ① ② ③; do
	[[ $(grep -c "^| $kind | " "$test_dir/fatal-kinds") -eq 1 ]]
done
[[ $(grep -cE '^\| [①②③] \| ' "$test_dir/fatal-kinds") -eq 3 ]]
for name in 要件 外へ出る変更 進められない; do
	grep -q "^| [①②③] | $name | " "$test_dir/fatal-kinds"
done
fatal_section '外へ出る変更の範囲' >"$test_dir/fatal-scope"
[[ $(grep -cE '^\| ' "$test_dir/fatal-scope") -eq 7 ]]
for target in '外部のサービス・本番のデータ・外部の利用者の I/F' 秘密 'GitHub・Multica・クラウドの権限' 'リポジトリの中の権限とガードの定義' 'プロジェクトのルールが人間の承認を求める操作'; do
	grep -qF "| $target | " "$test_dir/fatal-scope"
done
[[ $(grep -cE '^\| .+ \| .+ \| .+ \|$' "$test_dir/fatal-scope") -eq 7 ]]
fatal_section '止まる時機' >"$test_dir/fatal-timing"
[[ $(grep -c '^- ' "$test_dir/fatal-timing") -eq 3 ]]
grep -q '^- 要件か設計に ② の変更があるとき.*設計の確認が通ったあと.*リーダーが止まる' "$test_dir/fatal-timing"
grep -q '^- 実装やレビューの途中で見つけた役は.*`致命的な問題:` の行' "$test_dir/fatal-timing"
grep -q '^- .*外への害がすでに起きているとき.*見つけた役がすぐに人間を呼んで止まる' "$test_dir/fatal-timing"
fatal_section '止まり方' >"$test_dir/fatal-stop"
grep -qxF '致命的な問題: <要件 | 外へ出る変更 | 進められない>。<止まった理由を 1 文>' "$test_dir/fatal-stop"
grep -qF '`in_review`' "$test_dir/fatal-stop"
grep -qF '| 致命的な問題で止まるかを決める | `fatal.md` |' "$handoff_skill"
absent -qxF '## 呼ぶ人間' "$handoff_skill"
grep -qxF '## 呼ぶ人間' "$root/common/skills/squad-handoff/references/human-ops.md"
echo 'PASS templates: fatal.md が 3 つの種類・② の範囲の 5 つの対象・3 つの時機・止まるときの行を持ち、共通スキルの索引が指す'

# squad.md の「人間を待つところ」は、要件の合意・マージ・致命的な問題だけを人間を待つところにする（Dependabot の別扱いは該当する構成だけ）。
for dir in "$test_dir/"*/; do
	[[ -f $dir/squad ]] || continue
	awk '/^## 人間を待つところ$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$dir/squad" >"$test_dir/squad-wait"
	grep -qxF -- '- 要件の合意' "$test_dir/squad-wait"
	grep -q '^- マージ' "$test_dir/squad-wait"
	grep -q '^- 致命的な問題.*references/fatal.md' "$test_dir/squad-wait"
	absent -qE '設計の承認|同じ指摘が 2 回続けて|修正の依頼' "$test_dir/squad-wait"
	if [[ $dir == "$test_dir/all/" ]]; then
		grep -q '^- 上に記した .* の週次の条件を満たすマージだけは別扱いとする' "$test_dir/squad-wait"
	fi
done
echo 'PASS templates: squad.md の人間を待つところが、要件の合意・マージ・致命的な問題を挙げる'

# 人間を待つところの 4 か所の一覧（squad.md、リーダーの原則、manual.md、セットアップの質問の説明）が、要件の合意・マージ・致命的な問題で一致する。
awk '/^### 人間を待つところ$/ {inside=1; next} inside && /^### / {exit} inside {print}' "$root/manual.md" >"$test_dir/wait-manual"
grep -m1 '^1\. \*\*人間が決めるところとガードを越えない\*\*' "$root/common/agents/orchestrator.md" >"$test_dir/wait-principle"
sed -n "s/.*question_begin 'スクワッドに入れる人間' '\([^']*\)'.*/\1/p" "$root/lib/questions.sh" >"$test_dir/wait-question"
[[ -s $test_dir/wait-manual && -s $test_dir/wait-principle && $(wc -l <"$test_dir/wait-question") -eq 1 ]]
for list in wait-manual wait-principle wait-question; do
	grep -q '要件の合意' "$test_dir/$list"
	grep -q 'マージ' "$test_dir/$list"
	grep -q '致命的な問題' "$test_dir/$list"
	absent -qE '設計の承認|設計とフェーズの承認を人間' "$test_dir/$list"
done
awk '/^## 人間を待つところ$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$test_dir/all/squad" >"$test_dir/wait-squad"
grep -m1 '^1\. \*\*人間が決めるところとガードを越えない\*\*' "$test_dir/all/orchestrator" >"$test_dir/wait-orch"
grep -m1 '^7\. \*\*再発は最上位の役が診断する\*\*' "$test_dir/all/orchestrator" >>"$test_dir/wait-orch"
[[ -s $test_dir/wait-squad && $(wc -l <"$test_dir/wait-orch") -eq 2 ]]
for list in wait-squad wait-orch; do
	grep -q '要件の合意' "$test_dir/$list"
	grep -q 'マージ' "$test_dir/$list"
	grep -q '致命的な問題' "$test_dir/$list"
	absent -qE '設計の承認|設計とフェーズの承認を人間' "$test_dir/$list"
done
grep -qxF "> $(cat "$test_dir/wait-question")" "$root/manual.md"
echo 'PASS templates: 人間を待つところの 4 か所の一覧が、要件の合意・マージ・致命的な問題で一致する'

# 設計の役が返す記録の行。読む側は、`直したあとの返し先:` と `重要のマーク:` を読む leader-principal.md の手順。
grep -qF '重要のマーク:' "$test_dir/all/designer"
echo 'PASS templates: 設計の役の指示が、重要のマークの記録の行を読む'

# セットアップが起票した記入のタスクの metadata（squad_kit_task）を、役が探すマークにする。
sed -n '/^## 記入が足りずに止まるとき$/,$p' "$root/common/skills/squad-handoff/references/missing-fill.md" >"$test_dir/unfilled-stop"
grep -qx '## 記入が足りずに止まるとき' "$test_dir/unfilled-stop"
for phrase in 'squad_kit_task=project-instructions' 'squad_kit_task=repository-change'; do
	grep -qF "$phrase" "$test_dir/unfilled-stop"
done
echo 'PASS templates: 共通スキルの未記入の案内が、記入のタスクのマークを持つ'

verify_skill="$root/skeleton/.agents/skills/verify/SKILL.md"
for phrase in 推測して実行せず '未記入や未実行は成功にしません' 'squad-handoff の「記入が足りずに止まるとき」'; do
	grep -qF "$phrase" "$verify_skill"
done
echo 'PASS templates: 検証スキルのひな形は推測と成功扱いを禁じ、共通スキルの返し方へ案内する'

# 読む側: リーダーと実装の役が下書きの参照を開き、scripts/metrics.py traces が結果の行を数える。
draft_ref="$root/common/skills/squad-handoff/references/verify-draft.md"
for phrase in '検証の下書き:' '検証の下書きなし:' '検証の下書きは不要:'; do
	grep -q -- "^$phrase" "$draft_ref"
done
grep -qF '`references/verify-draft.md`' "$refs/leader-request.md"
for file in "$root/lib/setup-issues.sh" "$draft_ref" "$refs/leader-request.md"; do
	grep -qF '検証の下書きの許可:' "$file"
done
for role in claude-implementer codex-implementer; do
	[[ $(grep -cF '`references/verify-draft.md`' "$test_dir/all/$role") == 1 ]]
done
for role in claude-fixer codex-fixer designer code-reviewer qa; do
	absent -qF 'references/verify-draft.md' "$test_dir/all/$role"
done
echo 'PASS templates: 下書きの参照が結果の 3 つの始まりを持ち、リーダーと実装の役の 2 つのひな形が参照を指す'

# 読む側: 実装の役が下書きのコマンドを流す前後に実行する Git の作業ツリー確認。
draft_status_commands=$(awk -F '`' '{for (i = 2; i <= NF; i += 2) if ($i ~ /^git status /) print $i}' "$draft_ref")
[[ $(printf '%s\n' "$draft_status_commands" | wc -l) -eq 2 ]]
draft_repo="$test_dir/draft-repo"
git init -q "$draft_repo"
git -C "$draft_repo" config --local status.showUntrackedFiles no
mkdir -p "$draft_repo/created"
while IFS= read -r command; do
	read -r -a status_args <<<"${command#git }"
	status_output=$(git -C "$draft_repo" "${status_args[@]}")
	[[ -z $status_output ]]
	printf 'new\n' >"$draft_repo/created/untracked"
	status_output=$(git -C "$draft_repo" "${status_args[@]}")
	if [[ $status_output != '?? created/untracked' ]]; then
		printf '未追跡のファイルが出力にありません: %s\n' "$command" >&2
		exit 1
	fi
	rm -- "$draft_repo/created/untracked"
done <<<"$draft_status_commands"
echo 'PASS templates: 下書きの実行前後の作業ツリー確認は、Git の設定で隠れた未追跡のファイルを表示する'

# 指示にはリポジトリの一覧が必要である。
awk -F '\t' '$1!="repositories"' "$test_dir/values" >"$test_dir/without-list"
if render 'orchestrator codex-implementer codex-fixer' "$test_dir/without-list" "$root/common/agents/orchestrator.md" >"$test_dir/out" 2>"$test_dir/err"; then exit 1; fi
grep -q '値が足りない: repositories' "$test_dir/err"
echo 'PASS templates: 全構成でリポジトリの一覧を渡し、単一の値だけでは一覧の欠落を補わない'

# リーダーの手順は、スキルの参照のファイルに置く。スキルは展開しないので、マークも差し込みも持たない。
refs="$root/common/skills/squad-handoff/references"
for name in request design-diff fix-request repeat dispatch principal principal-design principal-diagnose principal-final principal-pick principal-reshow review-request review-reply review-stuck pr-link pr-ci pr-merge run-status run-stop run-wake; do
	[[ -s $refs/leader-$name.md ]]
	if grep -qE '<!-- IF|\{\{' "$refs/leader-$name.md"; then exit 1; fi
done
echo 'PASS templates: リーダーの手順の参照 20 件がスキルにあり、展開のマークも差し込みも持たない'

# 読む側: common/monitor/squad-review-wait が `返事を待つ役:` の行を読み、リーダーが leader-review-request.md・leader-review-reply.md の手順で squad-review-wait を呼ぶ。
# 返事を待つ役の手順が持つ squad-review-wait の呼び方と依頼の行。
for phrase in 'squad-review-wait watch' 'squad-review-wait status' '返事を待つ役:' '確認するコミット:'; do
	grep -qF "$phrase" "$refs/leader-review-request.md"
done
for phrase in 'squad-review-wait proceed' '返事の待ち: 次に進む'; do
	grep -qF "$phrase" "$refs/leader-review-reply.md"
done
echo 'PASS templates: 返事の手順の参照が、squad-review-wait の呼び方と依頼の行を持つ'

# 読む側: squad-review-next が diagnose と check の引数を読み、squad-review-wait が知らせと保存結果の固定の行を書く。
python3 - "$refs" "$root/common/agents/orchestrator.md" <<'PY_REVIEW_CHECK'
import sys
from pathlib import Path

refs = Path(sys.argv[1])
check = "squad-review-next check <本文のファイル>"

def section(name, start, end=None):
    text = (refs / (name + ".md")).read_text()
    tail = text.split(start, 1)[1]
    return tail.split(end, 1)[0] if end else tail

# 7 種類のうち、構成や頼み直しで別の節を読むものは、その節も確認する。
for name, start, end, count in (
    ("leader-principal-design", "**要件の見直し**", "**設計の見直し**", 1),
    ("leader-principal-design", "**設計の見直し**", "**手戻りの見直しと重なるとき**", 2),
    ("leader-principal-final", "## security-reviewer への依頼", "## 2 つの役の結果の扱い", 1),
    ("leader-principal-final", "## 見る範囲", None, 1),
    ("leader-principal-reshow", "## 見せ直し", None, 2),
    ("leader-review-request", "## 確認したコミットの照合", "## 手で書く依頼の確認", 1),
    ("leader-principal-pick", "## 返事の待ち方", "## 最上位の役の選び方", 2),
):
    assert section(name, start, end).count(check) == count, (name, start)

# 共通の確認手順へ寄せた依頼は、確認がある節への参照を持つ。
dispatch = section("leader-dispatch", "`principal` では、依頼に `前の回:", "頼む前に、人間を呼ぶコメント")
assert "(leader-principal-final.md#見る範囲)" in dispatch
manual = section("leader-review-request", "## 手で書く依頼の確認", "## 他のきっかけで起きたとき")
assert manual.count(check) == 1
zip_request = section("leader-review-request", "ZIP では本文を手で書く", "## 確認したコミットの照合")
assert zip_request.index("(#手で書く依頼の確認)") < zip_request.index("squad-review-wait watch")

assert "squad-review-next diagnose" in section("leader-principal-diagnose", "## 診断を頼む")
combined = section("leader-principal-design", "**手戻りの見直しと重なるとき**", "**設計の役がない構成の設計の直し**")
for arg in ("squad-review-next diagnose", "--with-design-review rework", "--with-design-review mark"):
    assert arg in combined, arg
notice = section("leader-review-reply", "## 返事で起きたとき")
notice_command = "squad-review-wait notice <タスク> <きっかけのコメント>"
assert 0 <= notice.find(notice_command) < notice.index("squad-review-wait proceed")
notice_entry = next(line for line in notice.splitlines() if notice_command in line)
assert "列 0 に `数えない行:` か `読めない制御記録:` の行があれば" in notice_entry
leader = Path(sys.argv[2]).read_text()
scenes = leader.split("## 場面と手順", 1)[1].split("\n## ", 1)[0]
wake = next(line for line in scenes.splitlines() if line.startswith("| レビュー・E2E の返事で起きた |"))
assert "`数えない行があります`" in wake and notice_command.split(" <")[0] in wake and "`leader-review-reply.md`" in wake
assert "`leader-review-stuck.md`" not in wake, "返事の場面は stuck を読まず、確認した知らせは決められない場面へ移る"
for marker in ("数えない行:", "場面「`decide` が決められない」", "leader-review-stuck.md"):
    assert 0 <= notice.find(marker) < notice.index("squad-review-wait proceed"), marker
confirmed = next(line for line in notice.splitlines() if "知らせ: 確認した" in line)
assert "`proceed` を流さず" in confirmed, "確認した知らせで proceed を流さない指示"
stuck = section("leader-review-stuck", "## `decide` が決められないときの理由")
assert "| `数えない行`、`書く本文の行を数えられない` |" in stuck and "| `制御記録を読めない` |" not in stuck
# 知らせで起きたリーダーの手順: 確認した・解消済み・確認できない・失敗の分かれ方。
for phrase in ("`知らせ: 解消済み`", "`知らせ: 確認できない`", "終了 3", "終了 1 または 2", "出力を添えて人間へ返す"):
    assert phrase in notice, phrase
assert "[leader-hand-check.md](leader-hand-check.md)" in stuck and "check --record" not in stuck, "確認の手順は leader-hand-check.md を指す"
reply = section("review-reply", "## レビューと E2E の返事を返す")
assert "返事の回: 未定" not in reply, "読めない依頼に未定で保存する段落はなくした"
earlier = next(paragraph for paragraph in reply.split("\n\n") if "この結果は前の回（<P>）に付けて保存しました" in paragraph)
assert "終了 0" in earlier and "次の依頼を自分で書かず" in earlier, "前の回に付けて終了 0 のときの案内"
failed = next(paragraph for paragraph in reply.split("\n\n") if "数えない行の知らせを書けませんでした（結果は保存済み: <ID>）" in paragraph)
assert "流し直さず" in failed and "スクワッドをメンション" in failed, "知らせを書けないときの案内"
unwritten = reply.split("何も書かずに終了 1 になる", 1)[1].split("\n\n", 1)[0] + reply.split("何も書かずに終了 1 になる", 1)[1].split("\n\n", 2)[1]
assert "数えない位置" in unwritten and "結果を付ける回に当たらない" in unwritten and "結果を投稿できなかった" in unwritten, "書かずに終える場合の案内"

# 固定の行を持つコメントを手で書く手順は leader-hand-check.md の 1 か所にあり、ほかの参照はそれを指す 1 文だけを持つ。
record = "squad-review-next check --record <本文のファイル>"
hand = (refs / "leader-hand-check.md").read_text()
assert hand.count(record) == 1 and check in hand and "本文: 読める" in hand and "| `道:` |" in hand
pointer = "[leader-hand-check.md](leader-hand-check.md)"
for name in ("fix-request", "principal", "design-diff", "pr-merge", "request", "dispatch", "pr-ci"):
    text = (refs / ("leader-" + name + ".md")).read_text()
    assert pointer in text and "check --record" not in text, name
assert "## 手で書く修正の依頼の確認" not in (refs / "leader-fix-request.md").read_text()
assert pointer in section("leader-request", "### 道の記録", "\n### ")
assert "読めない記録として止まる" not in (refs / "leader-pr-merge.md").read_text()
hand_row = next(line for line in scenes.splitlines() if line.startswith("| 固定の行を持つコメントを手で書く |"))
assert "`check --record`" in hand_row and "`check`" in hand_row and hand_row.rstrip().endswith("| `leader-hand-check.md` |")
PY_REVIEW_CHECK
echo 'PASS templates: 診断・手で書く依頼の確認・数えない行の知らせと check --record の手順を持つ'

# 読む範囲の行: 定数は squad-cli-lib にだけある。リーダーが手で書く依頼の手順は、定数の文を持たず、check が出す行を置くと書く。返事の役の手順は、定数の文を写して持つ。
python3 - "$refs" "$root/common/monitor/squad-cli-lib" "$root/common/monitor/squad-review-next" <<'PY_READ_RANGE'
import re
import sys
from pathlib import Path

refs = Path(sys.argv[1])
lib = Path(sys.argv[2]).read_text()
script = Path(sys.argv[3]).read_text()
const = {}
for name, value in re.findall(r"^SQUAD_READ_RANGE_([A-Z_]+)='(.+)'$", lib, re.M):
    const[name] = value
assert set(const) == {"REVIEW", "REREVIEW", "FINAL", "DESIGN", "REQUIREMENTS", "DIAGNOSE", "DIAGNOSE_DESIGN"}, sorted(const)
for sentence in const.values():
    assert sentence.startswith("読む範囲: ") and "\n" not in sentence
# 定数は squad-review-next に置かない。
assert not re.search(r"^READ_RANGE_[A-Z_]+\s*=", script, re.M), "squad-review-next に定数がある"
assert not any(sentence in script for sentence in const.values()), "squad-review-next に定数の文がある"

request_file = (refs / "leader-review-request.md").read_text()
request = request_file.split("## 手で書く依頼の確認\n", 1)[1].split("\n## ", 1)[0]
assert "`読む範囲:` の行" in request and "squad-review-next check" in request, "check が出す読む範囲の行を置く指示"
assert not any(sentence in request_file for sentence in const.values()), "リーダーの手順に定数の文がある"
assert not any(line.startswith("| ") and "`読む範囲:" in line for line in request_file.splitlines()), "リーダーの手順に読む範囲の表がある"

reply = (refs / "review-reply.md").read_text().split("## レビューと E2E の返事を返す\n", 1)[1].split("\n## ", 1)[0]
# 説明の文は固定の句で確認しない（役が従うかは tests/leader-eval の範囲）。ここは形だけを確認する。
# 読む側は、返事の役が review-reply.md の手順で squad-review-wait scope を流し、終了 0 のときだけ行に従う。
# 条件・定数の文・リーダーでない作者の確認の表は、scope が持つので、ここには写さない。
assert "`squad-review-wait scope <タスク> <依頼のコメント>`" in reply, "scope を流す手順がない"
assert reply.index("`squad-review-wait scope") < reply.index("読む範囲の行を使わなかった"), "scope の前に従わない場合の書き方がある"
follow = reply.split("`squad-review-wait scope <タスク> <依頼のコメント>`", 1)[1].split("\n\n", 1)[0]
assert "終了コードが 0 のときだけ" in follow and "2 も含めて従わない" in follow, follow
assert "`読む範囲の行を使わなかった`" in follow and "確認したこと" in follow, follow
assert "読み始める前に `squad-review-wait scope" in reply, "scope を読み始める前に流す手順でない"
assert not any(re.match(r"\d\. ", line) for line in reply.splitlines()), "返事の手順に条件の列がある"
assert not any(line.startswith("| ") for line in reply.splitlines()), "返事の手順に確認の表がある"
assert not any(sentence in reply for sentence in const.values()), "返事の手順に定数の文がある"
assert "リーダーの ID" not in reply and "決める記録" not in reply, "返事の手順に scope の条件がある"
PY_READ_RANGE
echo 'PASS templates: 読む範囲の定数は squad-cli-lib にだけあり、リーダーの手順は定数の文を持たず check の出す行を置くと書き、返事の手順は squad-review-wait scope を流して終了 0 のときだけ従うと書き、定数の文と条件を持たない'

# 読む側: リーダーが leader-run-status.md の手順で、multica CLI の runs・run-messages を流す。
# 実行の状態を読むコマンドの形。
for phrase in 'runs <タスク> --active' '--siblings' 'run-messages' '--help'; do
	grep -qF -- "$phrase" "$refs/leader-run-status.md"
done
grep -qF -- 'squad-pr-watch link-check <タスク> <きっかけのコメント>' "$refs/leader-run-stop.md"
echo 'PASS templates: 進捗と停止の参照が、実行の状態を読むコマンドの形を持つ'
grep -qF -- 'squad-pr-watch conflicts-check' "$refs/leader-pr-merge.md"
echo 'PASS templates: PR の状態の参照が、conflicts-check の呼び方を持つ'
for phrase in 'squad-pr-watch link-check <タスク>' '紐付けていません:'; do
	grep -qF -- "$phrase" "$refs/leader-pr-link.md"
done
echo 'PASS templates: PR の紐付けの参照が、link-check の呼び方と「紐付けていません:」の行を持つ'

# 使用率の待ちの呼び方。リーダーが squad-usage-wait へ渡す形。
for phrase in 'squad-usage-wait pick <タスク> <implement | fix>' 'squad-usage-wait answer <タスク> <工程>'; do
	grep -qF -- "$phrase" "$refs/leader-dispatch.md"
done
if grep -qF -- '使用率の待ちの延長: <工程>。決めた人: <名前>' "$refs/leader-dispatch.md"; then
	echo 'FAIL templates: leader-dispatch.md が、使用率の待ちの延長の行を書く指示を持つ' >&2
	exit 1
fi
if grep -qF -- '質問だけでは待ち始めの時刻は新しくならない' "$refs/leader-dispatch.md"; then
	echo 'FAIL templates: leader-dispatch.md が、延長の行の指示の文を持つ' >&2
	exit 1
fi
echo 'PASS templates: 振り分けの参照が squad-usage-wait の呼び方を持ち、延長の行を書く指示を持たない'
for phrase in '見直しの種類:' '重要のマーク:' '修正の依頼: <N> 回目' '設計の変更: 実装を始めたあと'; do
	grep -qF -- "$phrase" "$refs/leader-principal.md"
done
grep -qF -- 'squad-usage-wait pick <タスク> principal' "$refs/leader-principal-pick.md"
for phrase in 'ci-wait <タスク>' 'ci-wait-clear <タスク>'; do
	grep -qF -- "$phrase" "$refs/leader-pr-ci.md"
done
grep -qF -- 'マージの依頼: <head の完全な SHA>' "$refs/leader-pr-merge.md"
grep -qF '| 要件定義 | Fable 5.2 | Fable 5.2 | GPT-6.2 Astra |' "$root/manual.md"
grep -qF '最上位の役が、人間の用意した要件を次の役へ回す前に見直す' "$root/manual.md"
# 手引きの「片方だけのランタイムで動かす」の表の設計の行は Opus 5.5・Opus 5.5・GPT-6.2 Sol で、最上位のモデルで動かす役に設計の役を挙げない。
[[ $(grep -c '^| 設計 | Opus 5.5 | Opus 5.5 | GPT-6.2 Sol |$' "$root/manual.md") -eq 1 ]]
[[ $(grep -c '^| 要件定義 | Fable 5.2 | Fable 5.2 | GPT-6.2 Astra |$' "$root/manual.md") -eq 1 ]]
[[ $(grep -c '要件定義の役と設計の役' "$root/manual.md") -eq 0 ]]
echo 'PASS templates: 手引きの表の設計の行が Opus 5.5・Opus 5.5・GPT-6.2 Sol で、最上位のモデルで動かす役は要件定義の役だけ'

# 共通 4 は指示から外した。リーダーの指示に残さない。
for dir in "$test_dir/"*/; do
	file=$dir/orchestrator
	[[ -f $file ]] || continue
	absent -qF '共通 4' "$file"
	absent -qF '手戻りが設計と要件の食い違いを表すリスク' "$file"
done
# 最上位の役の参照が持つ記録の行。読む側は、leader-principal.md と leader-fix-request.md の手順で、`見直しの種類:` と `手戻りの見直し:` は common/monitor/squad-review-next と squad-cli-lib も読む。
for phrase in '見直しの種類:' '重要のマーク:' '手戻りの見直し:' '修正の依頼:'; do
	grep -qF -- "$phrase" "$refs/leader-principal.md"
done
for ref in leader-principal-design leader-principal-final leader-principal-reshow; do
	grep -qF -- '設計を用意した人:' "$refs/$ref.md"
done
grep -qF 'leader-repeat.md` の「続く失敗の扱い」' "$refs/leader-fix-request.md"
# 自動の依頼の回した指摘を読めない回は、止まらず数えずに修正を頼み、次に読めた回から数える。
grep -qF '次に回した指摘を読めた回から数える' "$refs/leader-fix-request.md"
absent -qF '設計の文書の定めがない' "$refs/leader-fix-request.md"
# 続く失敗の扱いは人間を呼ばない。外した語は、参照にも役の指示にも戻さない。
for f in "$refs"/leader-*.md "$root"/common/agents/orchestrator.md; do
	absent -qF '修正の続行の確認:' "$f"
	absent -qF '同じ部品の確認:' "$f"
	absent -qF '最上位の役に頼み直さず、人間を呼ぶ' "$f"
	absent -qF '設計の承認し直し' "$f"
done
for h in '### 続く失敗の扱い' '診断' '手戻りの見直し' '設計のやり直し' '致命的な問題'; do
	grep -qF -- "$h" "$refs/leader-repeat.md"
done
# 品質を先にする 1 文（成功の条件 6-1）は、リーダーの指示と「手戻りの見直し」にある。
quality_sentence='推奨の扱いと手戻りは、コストや時間より品質を先にして、pr.md の基準で決める'
grep -qF -- "$quality_sentence" "$refs/leader-principal.md"
for dir in "$test_dir/"*/; do
	[[ -f $dir/orchestrator ]] || continue
	grep -qF -- "$quality_sentence" "$dir/orchestrator"
done
# 直さない扱いを照らせない回は、同じコミットでその役に結果を頼み直す行が理由の表にある。
grep -qF '`直さない扱いを照らせない`' "$refs/leader-review-stuck.md"
grep -qF '同じコミットでその役に結果を頼み直す' "$refs/leader-review-stuck.md"
# 最上位の役は、直さない理由が 3 つの種類に合うかを最終レビューで確認する。
grep -qF '要件の外' "$refs/leader-principal-final.md"
grep -qF '直すと悪くなる' "$refs/leader-principal-final.md"
# `見る範囲:` の行は、common/monitor/squad-review-next が最終レビューの依頼に書いて頼み直しのときに読み、最上位の役が読む差分を決める。名前も値の形も 1 行で守る。
grep -qxF '見る範囲: <PR の差分全体 | <前の SHA>..<今の SHA>>' "$refs/leader-principal-final.md"
# 流れと振り分けの参照は、共通 4 を使わない。
for ref in leader-request leader-design-diff leader-fix-request leader-repeat leader-dispatch; do
	absent -qF '共通 4' "$refs/$ref.md"
done
absent -qF '共通 4' "$test_dir/all/designer"
for ref in leader-request leader-design-diff leader-fix-request leader-repeat; do
	absent -qF 'マークの判断と重なるとき' "$refs/$ref.md"
done
echo 'PASS templates: 最上位の役・流れの参照が、スクリプトの呼び方と記録の行（見る範囲: の行を含む）を持ち、使わない共通 4 の語を持たない'

# 読む側: リーダーと最上位の役が leader-principal-final.md・leader-principal-reshow.md の見出しを名前で指し、common/monitor/squad-review-next が依頼の行を読む。
# security-reviewer への依頼: 見出し、判断の行、表の確認の行、2 つの役の待ち、見せ直し、基準を全部並べる記録の行。
for heading in 'security-reviewer への依頼' '2 つの役の結果の扱い'; do
	grep -qxF "## $heading" "$refs/leader-principal-final.md"
done
grep -qxF '## 見せ直し' "$refs/leader-principal-reshow.md"
for phrase in '共通 2 の判断: <当たる | 当たらない>。理由: <1 文>' '入力と信頼の表の確認: 頼む' '直したあとの返し先: スクワッド'; do
	grep -qF -- "$phrase" "$refs/leader-principal-final.md"
done
grep -qF -- '見せ直し: 1 回目' "$refs/leader-principal-reshow.md"
echo 'PASS templates: 最上位の役の参照が、security-reviewer への依頼の見出しと記録の行を持つ'

# 作業先を決める指示は、metadata を読む古い言い方に戻さない。
for scenario in all no-planner no-designer no-planning claude-only codex-only no-reviews runtime-claude-only runtime-codex-only; do
	absent -qF '振り分け前に metadata' "$test_dir/$scenario/orchestrator"
done
echo 'PASS templates: リーダーは振り分け前に metadata を読む古い指示を持たない'

# レビューと E2E の返事: 返事を書く役は report で返し、設計への指摘の行を持つ。次の依頼は common/monitor/squad-review-next の decide が書き、リーダーは決められないときだけ起きる。
handoff_skill="$root/common/skills/squad-handoff/SKILL.md"
refs_skill="$root/common/skills/squad-handoff/references"
grep -qF -- '設計への指摘: <あり | なし>' "$refs_skill/review-reply.md"
for role in code-reviewer ux-reviewer security-reviewer performance-reviewer qa claude-principal codex-principal; do
	grep -qF 'squad-review-wait report <タスク> <きっかけのコメント> <ファイル>' "$test_dir/all/$role"
done
for role in code-reviewer ux-reviewer security-reviewer performance-reviewer qa claude-principal codex-principal; do
	grep -qF '`設計への指摘: あり`' "$test_dir/all/$role"
	grep -qF '`設計への指摘: なし`' "$test_dir/all/$role"
done
grep -qF -- '`squad-review-next decide`' "$refs/leader-review-reply.md"
grep -qF '`--leader <ID>`' "$refs/leader-pr-merge.md"
grep -qF 'squad-usage-wait pick <タスク> planner' "$refs/leader-request.md"
grep -qF 'squad-usage-wait pick <タスク> designer' "$refs/leader-request.md"
grep -qF '`squad-review-next request`' "$test_dir/all/orchestrator"
echo 'PASS templates: 返事の役は report と設計への指摘の行で返し、リーダーは decide と squad-usage-wait の呼び方を持つ'

# manual.md の「共通 2 の設計の見直し」: 設計の役がない構成で、人間が直す・security-reviewer だけが 1 回見直す・返事の書き方・
# 人間の設計にも入力と信頼の表が要る、の 4 つを同じ項目の中で検査する。文全体ではなく、意味を担う短い句を見る。
# 意味を削れば落ち、言い回しや助詞の手直しでは落ちない。人間が直す・security-reviewer だけに見せ直すは、設計の役がある構成の
# 同じ句と区別するため、「設計の役を置かない構成」の文の中だけで見る。表の句は、ほかの文にもあるため、「人間の設計にも」の文の中だけで見る。
manual_line=$(grep -F -- '- 共通 2 の設計の見直し（設計の役を置かない構成）:' "$root/manual.md")
[[ $(grep -cF -- '- 共通 2 の設計の見直し（設計の役を置かない構成）:' "$root/manual.md") -eq 1 ]]
# 設計の役を置く構成の行は、見せ直しの ❌ を設計の役へ回すと書く。
grep -F -- '- 共通 2 の設計の見直し（設計の役を置く構成）:' "$root/manual.md" | grep -qF '設計の役に直しを頼む'
# manual_sentence <行> <始まりの句>: 始まりの句から最初の「。」までを出す。始まりの句がなければ何も出さない。
manual_sentence() {
	local rest=${1#*"$2"}
	[[ $rest != "$1" ]] || return 0
	printf '%s%s\n' "$2" "${rest%%。*}"
}
manual_no_designer=$(manual_sentence "$manual_line" 'security の ❌')
manual_human_design=$(manual_sentence "$manual_line" '人間の設計にも')
manual_check() { # $1=見る範囲の名前 $2=範囲の本文 $3..=意味を担う句
	local scope=$1 text=$2 phrase
	shift 2
	[[ -n $text ]] || { echo "FAIL: manual.md の「共通 2 の設計の見直し」に、${scope}がない" >&2; exit 1; }
	for phrase in "$@"; do
		[[ $text == *"$phrase"* ]] || {
			echo "FAIL: manual.md の「共通 2 の設計の見直し」の${scope}に、次の句がない: $phrase" >&2
			exit 1
		}
	done
}
manual_check '「設計の役を置かない構成」の文' "$manual_no_designer" 'security の ❌' '人間が直' 'security-reviewer だけ' '1 回'
manual_check '返事の書き方' "$manual_line" 'PR に push' 'タスクに「直した」と返す'
absent -F -- '直さずに進める' <<<"$manual_line"
manual_check '「人間の設計にも」の文' "$manual_human_design" '入力と信頼の表'
echo 'PASS templates: manual.md の「共通 2 の設計の見直し」に、設計の役がない構成で人間が直して security-reviewer だけに 1 回見せ直す句、返事の書き方、人間の設計にも入力と信頼の表が要る句がある'

# squad-review-next がマークを読み、squad-cli-lib が前の回: と結果の行の並びを読む。
# 説明文は固定せず、記録の鍵・プレースホルダーと、その並びだけを確認する。
python3 - "$refs_skill/pr.md" "$refs_skill/review-reply.md" "$refs/leader-principal-final.md" "$test_dir/all" <<'PY_RESULT'
import re
import sys
from pathlib import Path

pr_ref, reply_ref, principal, agents = map(Path, sys.argv[1:])
mark = '<マーク> <自分のエージェントの名前>: <結論>'
commit = '確認したコミット:'
design = '設計への指摘:'
section = pr_ref.read_text().split('## PR にレビューやテストの結果を書く\n', 1)[1].split('\n## ', 1)[0]
assert mark in section
for symbol in ('❌', '⚠️', '✅'):
    assert re.search(r'^\| ' + symbol + r' \|', section, re.M), symbol
reply = reply_ref.read_text().split('## レビューと E2E の返事を返す\n', 1)[1].split('\n## ', 1)[0]
assert any(commit in p and mark in p and p.index(commit) < p.index(mark)
           for p in reply.split('\n\n')), '共通スキル: コミット・マークの順'
for role in ('code-reviewer', 'ux-reviewer', 'security-reviewer', 'performance-reviewer',
             'qa', 'claude-principal', 'codex-principal'):
    text = (agents / role).read_text()
    assert mark in text, role
    assert re.search(r'`確認したコミット:`[^\n]*マーク[^\n]*`設計への指摘:`', text), role
    assert '`返事の回:`' in text and '`report`' in text, role
assert '`前の回: <レビューと E2E の回のコメントの ID>`' in principal.read_text()
PY_RESULT
echo 'PASS templates: 通常の結果のマーク・記録の並びと最終レビューの前の回の形を保つ'

# 読む側: レビューの 4 役と最上位の 2 役、および review-reply.md が同じ節を参照する。
# PR の結果を読む人間が、必須の指摘の害と道筋を行ごとに確認する。
criteria_section=$(awk '/^#### 必須の指摘の根拠$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$pr_skill")
grep -qE '^害: <.+>。<.+>$' <<<"$criteria_section"
grep -qE '^道筋: <.+>$' <<<"$criteria_section"
grep -qF '[必須と推奨の基準](pr.md#必須と推奨の基準)' "$reply_skill"
for role in code-reviewer ux-reviewer security-reviewer performance-reviewer claude-principal codex-principal; do
	grep -qE '`references/pr\.md`.*「必須と推奨の基準」' "$test_dir/all/$role"
done
echo 'PASS templates: 必須の指摘の 2 行と、6 つの役・返事の手順からの参照がある'

# 設計の役: 出す前に確認する 3 つと、前提の表の列を、役の指示が持つ。
for scenario in all no-planner; do
	confirm_section=$(awk '/^## 出す前の確認$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$test_dir/$scenario/designer")
	grep -qF '| 前提 |' <<<"$confirm_section"
	grep -qF '| 規則の当たる範囲 |' <<<"$confirm_section"
	grep -qF '| 食い違いの照合 |' <<<"$confirm_section"
	grep -qxF '| 前提 | 確認した方法 | 結果 |' <<<"$confirm_section"
	grep -qF '`確認していない`' <<<"$confirm_section"
done
echo 'PASS templates: 設計の役の指示に、出す前の確認の 3 つと前提の表の列がある'

# 重要のタスクの設計の見直し: コードレビューと UX レビューの役の指示が節を持ち、リーダーの手順が画面や文言の判断の行を行頭の形で持つ。
for role in code-reviewer ux-reviewer; do
	grep -qxF '## 設計の見直しを頼まれたとき' "$test_dir/all/$role"
done
grep -qxF '画面や文言の判断: <当たる | 当たらない>。理由: <1 文>' "$refs/leader-principal-design.md"
echo 'PASS templates: コードレビューと UX レビューの指示に設計の見直しの節があり、リーダーの手順に画面や文言の判断の行がある'

# ⚠️ の設計への指摘のまとめ: リーダーの手順が依頼と済みの行を、設計の役の指示と手順が扱いの行を、行頭の形で持つ。decide はこの行を読む。
for scenario in all no-planner; do
	grep -qxF '設計への指摘の扱い: <番号> <設計を変える | 変えない>' "$test_dir/$scenario/designer"
done
grep -qxF '設計への指摘のまとめ: 依頼 <件数> 件' "$refs/leader-design-diff.md"
grep -qxF '設計への指摘のまとめ: 済み <件数> 件' "$refs/leader-design-diff.md"
grep -qxF '設計への指摘の扱い: <番号> <設計を変える | 変えない>' "$refs/leader-design-diff.md"
echo 'PASS templates: リーダーの手順に設計への指摘のまとめの依頼と済みの行があり、設計の役の指示に設計への指摘の扱いの行がある'

# 検証が未実行の結果の行。共通スキルの節が置き、common/monitor/squad-review-next の decide が読む。役のひな形は写さない。
sed -n '/^### 未記入の報告を返す$/,/^### リーダーが報告を受けたとき$/p' "$refs_skill/missing-fill.md" >"$test_dir/unfilled-report"
grep -qxF '未実行: 検証スキルが未記入' "$test_dir/unfilled-report"
for role in code-reviewer ux-reviewer security-reviewer performance-reviewer qa claude-principal codex-principal; do
	if grep -qF '未実行: 検証スキルが未記入' "$test_dir/all/$role"; then
		echo "FAIL templates: $role のひな形に、共通スキルが持つ未実行の行を写している" >&2
		exit 1
	fi
done
echo 'PASS templates: 未記入の報告を返す節が未実行の行を持ち、役のひな形は写さない'

# 成功の条件の表の見出しと、確認の結果の記録の行。表は設計の役が置き、読む側は、表を読む実装・修正の役とレビューの役の指示（claude-implementer・codex-implementer・claude-fixer・codex-fixer・各レビューの役）と leader-principal.md。確認の結果の行は、リーダーが SKILL.md の「成功の条件の表」の手順で読む。
for scenario in all no-planner no-designer no-planning claude-only codex-only no-reviews runtime-claude-only runtime-codex-only; do
	if [[ -f $test_dir/$scenario/designer ]]; then
		file="$test_dir/$scenario/designer"
		for phrase in '### 成功の条件と確認の方法' '| 番号 | 受け入れ条件 | 成功の条件 | 確認の方法 | 確認する人 | フェーズ |'; do
			grep -qF -- "$phrase" "$file"
		done
	fi
	for role in claude-implementer codex-implementer claude-fixer codex-fixer; do
		[[ -f $test_dir/$scenario/$role ]] || continue
		file="$test_dir/$scenario/$role"
		for phrase in '### 成功の条件の確認' '確認したコミット: <完全な SHA>' '結論: <すべて満たす | 満たさない条件がある>' '成功の条件の確認: PR のコメントに置いた（<結論>）' '成功の条件の確認: 表なし'; do
			grep -qF -- "$phrase" "$file"
		done
		case $role in
		*-implementer) grep -qF -- '成功の条件の確認: <フェーズ N>' "$file" ;;
		*-fixer) grep -qF -- '成功の条件の確認: <修正の依頼 N 回目>' "$file" ;;
		esac
	done
done
echo 'PASS templates: 設計の役の成功の条件の表の見出しと、実装・修正の役の確認の結果の記録の行がある'

# 読む側: リーダーと最上位の役が leader-repeat.md・leader-fix-request.md・leader-principal.md の手順と行の形で、同じ誤りと同じ部品の診断を依頼し、数え直す。
# 同じ誤りと同じ部品の診断は、参照のファイルが手順・行の形・止まる先を持つ。数え方は main の同じ誤り・同じ部品の行に重ねる。
refs="$root/common/skills/squad-handoff/references"
diag_flow_phrases=(
	'### 診断に入る条件'
	'### 同じ誤りが続くとき'
	'### 同じ誤りの対象'
	'### 数え方の行'
	'### 診断の検証待ち'
	'`診断の依頼: <N> 回目。失敗: <同じ誤り \| 同じ部品> <対象>`'
	'`数え直し: 同じ誤り <対象>。理由: 直った（<確認したこと>）`'
	'`数え直し: 同じ誤りのすべて。理由: <人間の再開 \| 設計のやり直し>`'
	'`診断の数え直し: 人間の再開`'
	'同じ誤り: <対象> <N> 回目'
)
for phrase in "${diag_flow_phrases[@]}"; do
	grep -qF -- "$phrase" "$refs/leader-repeat.md"
done
grep -qxF '## 修正の依頼の前に確認する順' "$refs/leader-fix-request.md"
# 手当ての行の形: 展開した手順に行の形がある。この行の名前と値は、評価の場面 keep-38・keep-68 の [記録] 4 が読む。
render "$roles" "$test_dir/all-values" "$refs/leader-repeat.md" >"$test_dir/remedy-flow.md"
grep -qF -- '手当ての種類: <禁止 | 機械判定 | 動作確認 | 文>' "$test_dir/remedy-flow.md"
echo 'PASS templates: 展開した手順に手当ての種類の行の形がある'
# 診断に入る条件が、同じ誤りの N の表より先にある。条件を満たさないリーダーは、今の手順のまま数える。
flow_entry_line=$(grep -nxF -- '### 診断に入る条件' "$refs/leader-repeat.md" | cut -d: -f1)
flow_steps_line=$(grep -nxF -- '### 同じ誤りが続くとき' "$refs/leader-repeat.md" | cut -d: -f1)
((flow_entry_line < flow_steps_line))
# 同じ部品の診断の値は common/ の中で leader-repeat.md と leader-fix-request.md にだけ書く。診断の回数や N は、ほかのファイルへ写さない。
[[ $(grep -rlF -- '診断を使うとき' "$root/common" | sort -u) == "$refs/leader-fix-request.md"$'\n'"$refs/leader-repeat.md" ]]
# 同じ部品の 3 回目で診断を頼む値は、この 2 つのほかの common/ のファイルに写さない（修正の依頼の 2 回目からという decide の停止の理由は別の値）。
absent -rE '同じ部品.{0,30}3 回(目|分)' "$root/common" --exclude=leader-repeat.md --exclude=leader-fix-request.md
# 数え方の行は、同じ失敗: と 往復: を使わない。
absent -rqE '^(同じ失敗|往復): ' "$root/common"
absent -rqF -- '同じ失敗: <種類>' "$root/common"
absent -rqF -- '往復: <役の名前>' "$root/common"
diag_principal_phrases=(
	'見直しの種類: <設計の見直し | 設計と PR の見直し | 最終レビュー | 要件の見直し | 診断>'
	'`次の依頼を決められません: 診断の回はリーダーが扱う`'
)
for phrase in "${diag_principal_phrases[@]}"; do
	grep -qF -- "$phrase" "$refs/leader-principal-pick.md"
done
# 診断の回だけ、decide がリーダーに任せる。往復や検証待ちの止まり方は decide に置かない。
grep -qF -- '| `診断の回はリーダーが扱う` |' "$refs/leader-review-stuck.md"
absent -qF -- '往復が続く回はリーダーが扱う' "$refs/leader-review-stuck.md"
absent -qF -- '診断のあとの ❌ はリーダーが扱う' "$refs/leader-review-stuck.md"
grep -qF -- '[leader-principal-diagnose.md](leader-principal-diagnose.md)' "$refs/leader-review-stuck.md"
absent -qE '往復が続く|診断のあとの ❌|往復:' "$root/common/monitor/squad-review-next"
echo 'PASS templates: 診断の参照が、診断の見出し・行の形を持ち、同じ失敗: と 往復: の行を使わない'

# 本文が検証のスキルに従うと書く役と、その役が担当するオートパイロットは、検証スキルを受け取る。
# 本文と割り当てがずれると、役が検証の手順を読めずに人間へ問い返す。
cat >"$test_dir/verify-assignment.py" <<'PY_VERIFY'
import re
import sys
from pathlib import Path

agents_dir, autopilots = Path(sys.argv[1]), Path(sys.argv[2])
words = ("検証のスキル", "検証スキル")


def has_verify(path):
    for line in path.read_text().splitlines():
        if line.startswith("skills:"):
            return "verify" in [name.strip() for name in line[len("skills:"):].split(",")]
    return False


missing = []
for path in sorted(agents_dir.glob("*.md")):
    if path.name == "FORMAT":
        continue
    if any(word in path.read_text() for word in words) and not has_verify(path):
        missing.append(path.stem)
for section in re.split(r"^## ", autopilots.read_text(), flags=re.M)[1:]:
    owner = re.search(r"\{\{agent\.([a-z-]+)\.name\}\}", section)
    role = agents_dir / f"{owner[1]}.md" if owner else None
    if role and role.is_file() and any(word in section for word in words) and not has_verify(role):
        missing.append(role.stem)
if missing:
    print("検証スキルを割り当てていない役: " + " ".join(sorted(set(missing))), file=sys.stderr)
    sys.exit(1)
PY_VERIFY
python3 -I "$test_dir/verify-assignment.py" "$root/common/agents" "$root/common/autopilots.md"
# 外した写しで、この確認が失敗し、役のキーが出ることを残す。
cp -R "$root/common/agents" "$test_dir/agents-without-verify"
for role in claude-fixer qa; do
	sed -i.bak 's/^skills: squad-handoff, verify$/skills: squad-handoff/' "$test_dir/agents-without-verify/$role.md"
done
rm -f "$test_dir/agents-without-verify/"*.bak
if python3 -I "$test_dir/verify-assignment.py" "$test_dir/agents-without-verify" "$root/common/autopilots.md" 2>"$test_dir/verify-err"; then
	echo "verify を外した写しで、割り当ての確認が失敗していません" >&2
	exit 1
fi
grep -qF "claude-fixer qa" "$test_dir/verify-err"
echo 'PASS templates: 本文が検証のスキルに従うと書く役と、そのオートパイロットの担当の役は、skills に verify を持ち、外した写しでは役のキーを出して失敗する'

# 依存の監査の結果を分ける表と、役が返す行の形。読む側は、`監査の結果:` と `補助の確認:` の行を読む common/autopilots.md の週次の手順。
audit_role=$test_dir/all/security-reviewer
awk '/^## 依存の監査を頼まれたとき$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$audit_role" >"$test_dir/audit-section"
[[ -s $test_dir/audit-section ]]
for phrase in \
	'| 検出なし |' '| 検出あり |' '| 取得失敗 |' '| 手順なし |' \
	'監査の結果: <依存の名前> <検出なし | 検出あり | 取得失敗 | 手順なし>' \
	'補助の確認: <したことと結果>'; do
	grep -qF -- "$phrase" "$test_dir/audit-section"
done
audit_pilot=$test_dir/all/autopilots
awk '/^## 週 1 回の依存ライブラリの脆弱性チェック /{inside=1; next} inside && /^## / {exit} inside {print}' "$audit_pilot" >"$test_dir/audit-pilot"
grep -E '^1\. ' "$test_dir/audit-pilot" >"$test_dir/audit-step1"
grep -E '^6\. ' "$test_dir/audit-pilot" >"$test_dir/audit-step6"
for phrase in '監査の結果:' '補助の確認:'; do
	grep -qF -- "$phrase" "$test_dir/audit-step6"
done
# 行の形の正本は役の指示にある。週次の指示は、行の形を写さない。
absent -qF '監査の結果: <依存の名前>' "$test_dir/audit-pilot"
echo 'PASS templates: 監査する役の指示と週次の指示に、4 つの結果と 2 つの行の形があり、行の形は役の指示だけに置く'

# 読む側: Git が読む取得・手元の確認のコマンド、見張りに渡す --base、監査と Dependabot の結果の行。
# 取得失敗の分類と、停止時・空配列時の返答も確認する。
for scenario in all no-planner no-designer no-planning claude-only codex-only no-reviews minimum runtime-claude-only runtime-codex-only; do
	pilots=$test_dir/$scenario/autopilots
	for role in security-reviewer dependabot-merger; do
		[[ -f $test_dir/$scenario/$role ]] || continue
		if [[ $role == security-reviewer ]]; then heading='^## 週 1 回の依存ライブラリの脆弱性チェック '
		else heading='^## Dependabot の PR の週次の確認 '; fi
		awk -v heading="$heading" '$0 ~ heading {inside=1; next} inside && /^## / {exit} inside {print}' "$pilots" >"$test_dir/default-branch-pilot"
		pilot=$test_dir/default-branch-pilot
		[[ -s $pilot ]]
		for command in 'git ls-remote --symref origin HEAD' 'git status --porcelain' 'git branch -r --contains HEAD' \
			'git fetch origin +refs/heads/<ブランチ名>:refs/remotes/origin/<ブランチ名>' \
			'git checkout --detach refs/remotes/origin/<ブランチ名>' 'git rev-parse HEAD'; do
			grep -qF -- "$command" "$pilot"
		done
		for token in 'ref: refs/heads/<ブランチ名><タブ>HEAD' 'コマンドの失敗' 'ref: の行がない' 'ref: の行が 2 行以上'; do
			grep -qF -- "$token" "$pilot"
		done
		absent -qE 'main の最新|--ref main|git fetch origin main|git checkout --detach origin/main|FETCH_HEAD|「なし」とだけ返' "$pilot"
		if [[ $role == security-reviewer ]]; then
			grep -qF '依存を監査せず、チェックを done にしない' "$pilot"
			grep -qF '対象ブランチ: <ブランチ名>' "$pilot"
			grep -qF '確認したコミット: <40 桁の SHA>' "$pilot"
			grep -qF '両方を「なし」にする' "$pilot"
			# 報告を読む人が、監査の結果より前に対象を読める順序を確認する。
			grep -qF '`監査の結果:` より前に `対象ブランチ:' "$pilot"
		else
			grep -qF 'squad-dependabot-merge example/project project-a list --base <対象ブランチ>' "$pilot"
			grep -qF 'advance <PR> --base <対象ブランチ> --reviewed-head' "$pilot"
			grep -qF 'PR の確認・追従・マージ・タスクの作成を始めず' "$pilot"
			grep -qF 'squad-dependabot-merge list の失敗:' "$pilot"
			grep -qF '対象ブランチ: なし' "$pilot"
			grep -qF '「対象ブランチ: <ブランチ名>」と「なし」の 2 行' "$pilot"
			grep -qF '対象外のブランチ向け' "$pilot"
			absent -qF 'main に追いつけない' "$pilot"
			awk '/^## 結果の出し方$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$test_dir/$scenario/$role" >"$test_dir/dependabot-result"
			grep -qF '1 行目を `対象ブランチ:` の行にし' "$test_dir/dependabot-result"
			absent -qF '「なし」とだけ返す' "$test_dir/dependabot-result"
		fi
	done
done
echo 'PASS templates: 週次の 2 つの指示がデフォルトブランチを取得し、失敗で止まり、対象の行を返す'

# 読む側: 役の指示が指す common/skills/squad-handoff/references/human-ops.md の節「更新を知らされたときに照合する」を、全役が更新を知らされたときに読む。
# 照合のために役が流す読み取りのコマンドと、報告の行の形。
awk '/^## 更新を知らされたときに照合する$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$refs_skill/human-ops.md" >"$test_dir/reconcile-section"
[[ -s $test_dir/reconcile-section ]]
for phrase in \
	'| 接続先 | `multica auth status`' \
	'| ワークスペース | `multica workspace get --output json`' \
	'| スキルの一覧と ID | `multica skill list --output json`' \
	'| 本文と追加のファイル | `multica skill get <スキルの ID> --with-content --output json`' \
	'| 役への割り当て | `multica agent skills list <エージェントの ID> --output json`' \
	'| 役の指示の更新の時刻 | `multica agent get <エージェントの ID> --output json`' \
	'照合: <役の指示 | 共通スキル | 検証スキル | 割り当て> <変わった | 変わっていない | 読めなかった | 基準なし>'; do
	grep -qF -- "$phrase" "$test_dir/reconcile-section"
done
echo 'PASS templates: 共通スキルの照合の節に、読むコマンド 6 つと照合の行の形がある'

# 読む側: 役の指示（qa・planner・code-reviewer など）が、common/skills/squad-handoff/references/writing-forms.md のこれらの節の見出しを名前で指す。
# 役の指示が参照する、共通スキルの節の見出し。
type_skill="$root/common/skills/squad-handoff/SKILL.md"
for phrase in '## コメントと本文の型' '### 共通の項目名' '### タスクの本文'; do
	grep -qxF -- "$phrase" "$root/common/skills/squad-handoff/references/writing-forms.md"
done
echo 'PASS templates: 共通スキルに、役の指示が参照するコメントと本文の型の見出しがある'

# 言い回しの決まり: 共通スキルの「本文の書き方」の中にあり、6 つの決まりの行を 1 行ずつ持つ。同じ行が STYLE.md にも 1 行ずつある。読む側は、小節を読む全役と、STYLE.md を読む原本の文書を書く人。
phrasing_style="$root/STYLE.md"
[[ $(awk '/^## / {heading=$0} /^### 言い回し$/ {print heading}' "$type_skill") == '## 本文の書き方' ]]
phrasing_section=$(awk '/^### 言い回し$/ {inside=1; next} inside && /^#/ {exit} inside {print}' "$type_skill")
for name in 事実 足さないもの 確かさ 語 文の分け方 読み直し; do
	rule=$(grep -E -- "^- $name: ." <<<"$phrasing_section")
	[[ $(grep -c . <<<"$rule") == 1 ]]
	[[ $(grep -cxF -- "$rule" "$phrasing_style") == 1 ]]
done
echo 'PASS templates: 共通スキルの小節「言い回し」は本文の書き方に属し、6 つの決まりの行が STYLE.md と同じ文字列で 1 行ずつある'

# 役の指示は、型を写さずに squad-handoff の型を指し、使わない名前を持たない。
for role in claude-implementer codex-implementer claude-fixer codex-fixer code-reviewer performance-reviewer security-reviewer ux-reviewer claude-principal codex-principal qa planner; do
	for phrase in 結果へのリンク 推す答え 確認した内容 '確認の行' '1,000 字以内を目安' '3 行以内' '1 件 5 行ほど'; do
		if grep -qF -- "$phrase" "$test_dir/all/$role"; then
			echo "FAIL templates: $role に使わない名前「$phrase」がある" >&2
			exit 1
		fi
	done
done
echo 'PASS templates: 役の指示は、使わない項目名を持たない'

# 消した語句が戻らないことの確認。構成による出し分けは出し分けの表が確認するので、ここでは構成によらず消した語句だけを見る。
for scenario in all no-designer claude-only codex-only no-reviews runtime-claude-only runtime-codex-only; do
	absent -qF '質問は 1 つずつ' "$test_dir/$scenario/planner"
done
for dir in "$test_dir/"*/; do
	if [[ -f $dir/orchestrator ]]; then
		absent -qF '空なら止まる' "$dir/orchestrator"
	fi
	if [[ -f $dir/security-reviewer ]]; then
		absent -qF 'コードではなく' "$dir/security-reviewer"
	fi
	for role in claude-principal codex-principal; do
		if [[ -f $dir/$role ]]; then
			absent -qF '再確認は前の最終レビューからの差分だけを見る' "$dir/$role"
		fi
	done
done
for role in claude-fixer codex-fixer; do
	absent -qF '{{' "$test_dir/all/$role"
done
for role in code-reviewer ux-reviewer security-reviewer performance-reviewer qa claude-principal codex-principal; do
	absent -qF 'の形と順序にそろえる。`確認したコミット:` の行の形と置き場所は' "$test_dir/all/$role"
done
absent -qF '人間の承認を得てから修正に戻る' "$refs/leader-principal.md"
judgment=$(awk '/^## 判断する時機$/{on=1; next} on && /^## /{exit} on' "$refs/leader-principal.md")
absent -qF '| 修正を振り分けるとき |' <<<"$judgment"
absent -qF '共通 1〜4' <<<"$judgment"
answer_row=$(grep -F -- '| 待つ、進める | `squad-usage-wait answer' "$refs/leader-dispatch.md")
[[ -n $answer_row ]]
absent -qF -- '120 秒以上' <<<"$answer_row"
echo 'PASS templates: 消した語句や指示が、役の指示と参照に戻っていない'

# 機械やほかのファイルが読む、コマンドの名前と引数の形。読む側は、コマンドを実行する役と、引数を読むホストのスクリプトである。
# 読む側: 要件を決める役がない構成の最上位の役が実行する `multica issue children`（sub-issue の metadata を読む）。
for role in claude-principal codex-principal; do
	grep -qF 'multica issue children <タスク>' "$test_dir/no-planner/$role"
	grep -qF 'metadata の `repository`' "$test_dir/no-planner/$role"
done
# 読む側: 修正の役が実行する git。`--diff-filter=U` と `origin/main...HEAD` は解消の範囲を、`--remerge-diff` はマージの確認を読む。
for role in claude-fixer codex-fixer; do
	grep -qF 'git diff --name-only --diff-filter=U' "$test_dir/all/$role"
	grep -qF 'git diff --name-only origin/main...HEAD' "$test_dir/all/$role"
	grep -qF 'git show --remerge-diff <マージのコミット>' "$test_dir/all/$role"
done
# 読む側: 停止の提案でリーダーが実行する gh。leader-run-stop.md の「実行を止める」が、link-check の判定の正規形を渡す。
stop_section=$(awk '/^## 実行を止める$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$refs/leader-run-stop.md")
grep -qF 'gh pr view <正規形> --json headRefOid,headRefName' <<<"$stop_section"
absent -qF 'gh pr view <PR の URL>' <<<"$stop_section"
# 読む側: common/monitor/squad-usage-wait が、工程の引数 implement を読む。leader-principal-design.md の実装の役の選び方が渡す。
grep -qF 'squad-usage-wait pick <タスク> implement' "$refs/leader-principal-design.md"
# 読む側: 週次の依存の監査（common/autopilots.md）が、重複の判定に multica issue search を ID と別名のそれぞれで実行する。
grep -qF 'multica issue search <ID> --include-closed --output json' "$test_dir/all/autopilots"
# 読む側: leader-run-status.md の `multica issue cancel-task` 等は Multica の CLI が、leader-principal.md の `jq -j .description | shasum -a 256` は jq と shasum が読む。
# コマンドの名前（サブコマンド）は、表にないものを綴りの誤りとして落とし、引数やパイプの形は表の形で始まるものを要る。説明文は固定しない。表と理由は tests/command-forms-table.tsv にあり、表の行ごとに参照を 1 か所だけ変えた写しで落ちる・通るを照合する。
command_forms_check="$root/tests/command-forms-check.py"
python3 "$command_forms_check" check "$root/tests/command-forms-table.tsv" "$root" >/dev/null
python3 "$command_forms_check" table "$root/tests/command-forms-table.tsv" "$root" >"$test_dir/command-forms-table.out"
echo "PASS templates: 機械やほかのファイルが読むコマンドの形を、読む側が実行する指示が持つ。参照のコマンドの名前と形は、表の行ごとに 1 か所だけ変えた写しで照合する（$(<"$test_dir/command-forms-table.out")）"

# 読む側: squad-review-next decide が、タスクの要約から `前からある不具合 <N> 件`（マークの行）と `指摘の一覧: <N> 件` を読む。
# 共通スキルの見本と型の行を、decide の同じ正規表現で読めること。正規表現は decide の定数から取るので、読み方が変われば落ちる。
decide_script="$root/common/monitor/squad-review-next"
result_section=$(awk '/^## PR にレビューやテストの結果を書く$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$refs/pr.md")
sample_mark=$(grep -m1 -E '^⚠️ example-code-reviewer: ' <<<"$result_section")
[[ -n $sample_mark ]]
# 見本に、前からある不具合の欄が `前からある不具合:` の行と項目で 1 回ある。
[[ $(grep -cxF -- '前からある不具合:' <<<"$result_section") == 1 ]]
grep -qE -- '^- `[^`]+`: ' <<<"$(grep -xF -A1 -- '前からある不具合:' <<<"$result_section")"
reply_section=$(awk '/^## レビューと E2E の返事を返す$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$refs/review-reply.md")
list_head=$(grep -m1 -oE '`指摘の一覧: <N> 件`' <<<"$reply_section")
[[ -n $list_head ]]
grep -qF -- '`- <番号>. <重大度>: <場所>。扱い: <扱い>。影響: <影響>`' <<<"$reply_section"
absent -qF -- '10 件までにする' <<<"$reply_section"
python3 -I - "$decide_script" "$sample_mark" "$list_head" <<'READPY'
import re
import sys

script, mark, head = sys.argv[1:4]
patterns = {}
for line in open(script, encoding="utf-8"):
    for name in ("PRE_COUNT", "LIST_HEAD"):
        if line.startswith(name + " = re.compile("):
            patterns[name] = eval(line.split("=", 1)[1], {"re": re})
assert set(patterns) == {"PRE_COUNT", "LIST_HEAD"}, patterns
found = patterns["PRE_COUNT"].search(mark)
assert found and found.group(1) == "1", mark
row = head.strip("`").replace("<N>", "2")
found = patterns["LIST_HEAD"].fullmatch(row)
assert found and found.group(1) == "2", row
READPY
echo 'PASS templates: 共通スキルの見本のマークの行と指摘の一覧の行が、decide の件数の読み方で読め、見本に前からある不具合の欄がある'

# 読む側: リーダーが手で書くマージの依頼。leader-pr-merge.md の 4 行の名前が、decide が書く依頼と同じ行頭の形で 1 回ずつあり、指摘を要約の `指摘の一覧:` から写すと書いてある。
manual_section=$(awk '/^### 手で書くマージの依頼の行$/ {inside=1; next} inside && /^#{1,3} / {exit} inside {print}' "$refs/leader-pr-merge.md")
[[ -n $manual_section ]]
for name in '読む深さ: ' 'マージの前に人間がすること: ' '直さずに残した指摘: ' '前からある不具合: '; do
	[[ $(grep -c -- "^$name" <<<"$manual_section") == 1 ]]
	grep -qF -- "$name" "$decide_script"
done
grep -qF -- '指摘の一覧:' <<<"$manual_section"
grep -qF -- '「手で書くマージの依頼の行」' "$refs/leader-pr-merge.md"
echo 'PASS templates: リーダーの手順に、手で書くマージの依頼の 4 行の名前が行頭の形で 1 回ずつあり、指摘を要約の指摘の一覧から写すと書いてある'

# 設計の決まっていないことの節。読む側は、設計の役と、PR の本文を書き直す役。`- マージの前に決めること:` の行は、手順の見直しが働いた跡として数える（kind comment、pattern `マージの前に決めること:`、author_type agent）。
undecided_skill="$root/common/skills/squad-handoff/references/pr.md"
undecided_heading='### 設計の決まっていないこと'
[[ $(grep -cxF -- "$undecided_heading" "$undecided_skill") == 1 ]]
python3 -I - "$undecided_skill" "$undecided_heading" <<'UNDECIDEDPY'
import re
import sys

path, heading = sys.argv[1:3]
text = open(path, encoding="utf-8").read().split("\n")
parent = text.index("## PR を作る・実装を積む")
end = text.index("## PR にレビューやテストの結果を書く")  # 見本のコードの中にも `## ` の行があるので、次の節の見出しを名前で指す
parent_lines = text[parent:end]
assert parent_lines.count(heading) == 1, "見出しが「PR を作る・実装を積む」の中に 1 つでない"
order = parent_lines.index("### PR の本文の置き場所と順序")
start = parent_lines.index(heading)
assert order < start, "節が「PR の本文の置き場所と順序」より前にある"
body = []
for line in parent_lines[start + 1:]:
    if line.startswith("#"):
        break
    body.append(line)
assert body.count("| 決まっていないこと | 今決めない理由 | 決める人 | いつまでに | 決まるまでの扱い |") == 1
assert body.count("- マージの前に決めること: <決まっていないこと>。決まるまでは<決まるまでの扱い>") == 1
for value in ("要件の合意", "マージの前", "マージのあと"):
    assert any(value in line for line in body), value
UNDECIDEDPY
echo 'PASS templates: 共通スキルに、設計の決まっていないことの節が置き場所の位置に 1 つあり、表の列の見出しと期限の 3 つの値と、マージの前に決めること: の行の形を持つ'

# 重大度の基準と推奨の扱い（docs/severity-autonomy.md の「必須と推奨の基準」「踏む人と害を言える指摘だけを挙げる」「推奨の扱いを決める」）。
# 読む側: 重大度を付ける役。成功の条件 1-1（基準の節）・1-2（踏む人と害の節と決める順）・2-1（実績の 6 件と踏む人と害の列）・3-1（扱いの文と、採否を人間に聞く文がないこと）・10-2（決まっていないことの期限）。
# 重大度を付ける役の指示から基準の節を参照する文の検査は、下の SEVERITYROLES で行う。
python3 -I - "$refs/pr.md" <<'SEVERITYPY'
import re
import sys

text = open(sys.argv[1], encoding="utf-8").read().split("\n")


def section(heading):
    assert text.count(heading) == 1, heading
    start = text.index(heading)
    depth = len(heading) - len(heading.lstrip("#"))
    body = []
    for line in text[start + 1:]:
        if re.match(r"#{1,%d} " % depth, line):
            break
        body.append(line)
    return body


def rows(body, header_start):
    for i, line in enumerate(body):
        if line.startswith(header_start):
            out = []
            for row in body[i + 2:]:
                if not row.startswith("|"):
                    break
                out.append([c.strip() for c in row.strip("|").split("|")])
            return out
    raise AssertionError(header_start)


# 1-1: 基準の節が、結果の節の中に 1 つあり、必須と推奨の行と、基準の書き方を持つ。
result = section("## PR にレビューやテストの結果を書く")
assert "### 必須と推奨の基準" in result
basis = section("### 必須と推奨の基準")
joined = "\n".join(basis)
kinds = rows(basis, "| 重大度 | 当てはまるもの |")
assert [k[0] for k in kinds] == ["必須", "必須", "必須", "推奨"], kinds
assert "迷ったら必須に倒す" in joined
assert "照らす基準を名前で示せないものは推奨にする" in joined
assert "`基準: <照らす基準>`" in joined
assert "その前に、踏む人と害を言えない指摘は挙げない" in joined

# 1-2: 踏む人と害の節が、結果の節の中にあり、言うことの表・決める順 3 つ・弱めない 3 つを持つ。
assert "### 踏む人と害を言える指摘だけを挙げる" in result
who = section("### 踏む人と害を言える指摘だけを挙げる")
who_text = "\n".join(who)
assert "指摘は、踏む人と害を言えるものだけを挙げる。言えないものは、必須にも推奨にも挙げない。" in who_text
assert [r[0] for r in rows(who, "| 言うこと | 当てはまるもの |")] == ["踏む人", "害"]
assert "どの利用者も通らない条件でだけ起きるものは、踏む人を言えないものにする" in who_text
assert "踏む人を言い切れず「起きうる」としか書けないものも、挙げない" in who_text
assert "`影響: 空の行のある回答ファイルで導入する人は、登録の名前が空になる`" in who_text
for step in ("1. 踏む人と害を言えるか。言えなければ挙げない",
             "2. 照らす基準を名前で示せれば必須、示せなければ推奨にする。基準に当たるかで迷うときは必須に倒し、害の大きさでは決めない",
             "3. 推奨なら、次の「推奨の扱い」で扱いを決める"):
    assert who.count(step) == 1, step
assert who.index("1. 踏む人と害を言えるか。言えなければ挙げない") < who.index(
    "2. 照らす基準を名前で示せれば必須、示せなければ推奨にする。基準に当たるかで迷うときは必須に倒し、害の大きさでは決めない")
assert "迷ったら必須に倒す決まりは、2 の中だけで使う" in who_text
assert "この決まりで、次のものは挙げないものにしない。致命的な問題の 3 つ、セキュリティの高と中、上の基準の表の必須の 3 つの行に当たる指摘である。" in who_text

# 2-1: 実績の 6 件が、設計の表どおりに必須 4 件と推奨 2 件に分かれ、踏む人と害の列を持つ。
expected = [
    ("文書に従って v1.1.0 を選ぶと失敗する", "文書に従う人。v1.1.0 を選ぶと失敗する", "文書や案内に従うと失敗する", "必須"),
    ("コントラストが 2.98:1", "画面の利用者。文字が背景と見分けにくい", "設計の 3:1", "必須"),
    ("E2E の設計に 4 つの確認がない", "設計に従う QA の役。4 つの確認を飛ばす", "この PR が書いた文書と動作の食い違い", "必須"),
    ("戻し方の段落が誤り、画面の名前が設計と違う", "段落に従って戻す人と、設計の名前で画面を探す人。戻し方を誤る", "文書と動作の食い違いと、設計", "必須"),
    ("毎秒およそ 1,500 回の親の参照", "記録にない", "なし。性能の予算がない", "推奨。踏む人と害を言えなければ挙げない"),
    ("同じ式を最大 8 回照合する", "記録にない", "なし。決まった基準がない", "推奨。踏む人と害を言えなければ挙げない"),
]
actual = [tuple(r) for r in rows(who, "| 指摘 | 踏む人と害 | 照らす基準 | 重大度 |")]
assert actual == expected, actual
assert "| 指摘 | 照らす基準 | 重大度 |" not in "\n".join(text)

# 3-1: 扱いの書き方・3 つの種類・マークの決め方がある。採否を人間に聞く文がない。
disposition = section("### 推奨の扱い")
disposition = disposition[:[i for i, l in enumerate(disposition) if l.startswith("本文の観点や細部は")][0]]  # 節の後ろの承認の操作の文は、推奨の扱いの外
body = "\n".join(disposition)
for needle in ("`扱い: 直す`", "`扱い: 直さない（<種類>: <理由>）`", "`要件の外`", "`基準と食い違う`", "`直すと悪くなる`",
               "コスト・時間・差分の大きさ・あとで直すは、直さない理由にしない",
               "必須か `扱い: 直す` の推奨が 1 件でもあれば ❌ にし"):
    assert needle in body, needle
for line in disposition:
    if "人間" in line:
        assert "置かない" in line, line  # 人間に採否を聞く手順は置かない
assert not re.search(r"(採否|採用|却下)[^。\n]*(聞|確認|頼)", "\n".join(l for l in disposition if "置かない" not in l)), body

# 10-2: 決まっていないことの期限が要件の合意で、書き先が「決めてほしいこと」になる。承認を頼むコメントを書き先にしない。
undecided = section("### 設計の決まっていないこと")
undecided_text = "\n".join(undecided)
deadlines = {r[0]: r for r in rows(undecided, "| いつまでに | 書き先 |")}
assert set(deadlines) == {"要件の合意", "マージの前", "マージのあと"}, set(deadlines)
assert "設計の役がスクワッドへ返すコメントの「決めてほしいこと」" in deadlines["要件の合意"][1]
assert "`要件の合意`・`マージの前`・`マージのあと（<時機>）`" in undecided_text
assert "設計の承認" not in undecided_text and "承認を頼" not in undecided_text
SEVERITYPY
echo 'PASS templates: pr.md に必須と推奨の基準・踏む人と害の節と決める順・実績の 6 件の当てはめ・推奨の扱いの書き方があり、採否を人間に聞く文がなく、決まっていないことの期限が要件の合意で書き先が決めてほしいことになる'

# 重大度を付ける役の指示（成功の条件 1-1・1-2・3-1・6-1 のうちこのフェーズの分）。レビューの役 5 つ・最上位の役 2 つ・修正の役 2 つ。
python3 -I - "$root/common/agents" <<'SEVERITYROLES'
import sys

agents = sys.argv[1]
SENT1 = "指摘は、踏む人と害を言えるものだけを挙げ、言えなければ挙げない。致命的な問題・セキュリティの高と中・pr.md の基準の表の必須は、これで弱めない"
SENT2 = "推奨の扱いと手戻りは、コストや時間より品質を先にして、pr.md の基準で決める"
SCOPE = "`見る範囲: <前の回のコミット>..<確認するコミット>`"
reviewers = ["code-reviewer", "ux-reviewer", "security-reviewer", "performance-reviewer", "qa"]
principals = ["claude-principal", "codex-principal"]
fixers = ["claude-fixer", "codex-fixer"]


def read(role):
    return open("%s/%s.md" % (agents, role), encoding="utf-8").read()


for role in reviewers + principals:
    t = read(role)
    assert t.count("- " + SENT1 + "\n") == 1, (role, "踏む人と害の 1 文")  # 設計の節の 1 文を一字違わず
    assert t.count(SENT2) == 1, (role, "品質を先にする 1 文")
    # セキュリティの役は高 / 中 / 低のままなので、推奨の扱いは参照しない
    assert "「必須と推奨の基準」" in t and "`references/pr.md`" in t, (role, "基準の参照")
    assert role == "security-reviewer" or "「推奨の扱い」" in t, (role, "推奨の扱いの参照")
    assert "squad-review-wait scope" in t or "見る範囲:" in t, (role, "見る範囲")
    assert "`references/fatal.md`" in t, (role, "人間に確認するとき")
for role in reviewers:
    t = read(role)
    assert t.count(SCOPE) == 1 and "`squad-review-wait scope <タスク> <依頼のコメント>` が終了コード 0 を返したときだけ従い" in t, (role, "見る範囲の従い方")
    assert "承認された最新のタスクのコメント" not in t, (role, "表を読む文")
for role in ("code-reviewer", "qa"):
    assert "成功の条件の表を置いた、設計の確認が通った最新の設計の役のコメント" in read(role), (role, "表を読む文")
for role in ("security-reviewer", "claude-principal", "codex-principal"):
    t = read(role)
    assert "必須の指摘にして ❌ で返す。秘密がすでに漏れたなど、外への害がすでに起きているときだけ、すぐに人間を呼んで止まる" in t, (role, "高い指摘")
for role in ("performance-reviewer", "qa"):
    assert "人間を呼ばず、リーダーへ返す。リーダーが要件を決める役へ回す" in read(role), (role, "想定規模・受け入れ条件")
for role in ("ux-reviewer", "qa"):
    assert "`致命的な問題: 進められない。<不足を 1 文>` の行を添えてリーダーへ返す" in read(role), (role, "起動とログイン")
for role in fixers:
    t = read(role)
    assert "必須と `扱い: 直す` の推奨を直す。`扱い: 直さない` の推奨は直さない" in t, (role, "直す扱い")
    assert "承認された最新のタスクのコメントから、成功の条件の表を読む" not in t, (role, "表を読む文")
    assert "設計の確認が通った最新の設計の役のコメントから、成功の条件の表を読む" in t, (role, "表を読む文")
    assert t.replace("## 人間に確認するとき", "").count("人間に確認する") == 0, (role, "人間に確認する")
    assert "`references/fatal.md` の ③" in t, (role, "③")
SEVERITYROLES
echo 'PASS templates: レビューの役 5 つ・最上位の役 2 つの指示に、基準の参照・品質を先にする 1 文・踏む人と害の 1 文・見る範囲・移し先の待ちがあり、修正の役 2 つが必須と扱い: 直すを直し、表を読む文と移し先の待ちが替わっている'

# 設計の確認と方針の選択（成功の条件 10-1・8-1 のうちフェーズ 8 の分）。設計の役・要件を決める役・実装の役 2 つ。
python3 -I - "$test_dir/all" "$root/common/skills/squad-handoff/references/pr.md" <<'DESIGNCONFIRM'
import re
import sys

d, pr = sys.argv[1], sys.argv[2]
REMOVED = ["設計の承認", "設計は必ず人間の承認を得てから", "承認された設計", "承認済みの設計", "承認し直", "設計が承認され", "フェーズの承認", "承認された実装", "承認されたフェーズ", "承認された最新", "人間が設計とフェーズを承認"]


def read(role):
    return open("%s/%s" % (d, role), encoding="utf-8").read()


for role in ("designer", "planner", "claude-implementer", "codex-implementer"):
    t = read(role)
    for w in REMOVED:
        assert w not in t, (role, w)
des = read("designer")
assert "スクワッドへ返して設計の確認を受ける" in des and "利用者に見える選択" in des and "利用者に見えない選択は、設計の役が決め、PR 本文の設計の検討した案に理由を残す" in des
assert "要件の合意のあと、設計の確認を頼む" in des and "案ごとの良い点・悪い点と推す案" in des
for line in des.splitlines():
    if "人間を呼" in line:
        assert any(w in line for w in ("致命的な問題", "fatal.md", "要件の合意", "マージの依頼", "マージを頼む")), line
assert "「呼ぶ人間」" not in des.replace("`references/human-ops.md` の「呼ぶ人間」", "")  # 呼ぶ人間の参照先は human-ops.md
assert "人間を待たない" in des
assert "squad-pr-watch design-version <タスク>" in des and "出力の `設計の版:` の行を返事に" in des
plan = read("planner")
assert "利用者に見える方針の選択は、要件の合意で聞く" in plan and "利用者に見えない選択は聞かない" in plan and "設計の確認の役として" in plan
for role in ("claude-implementer", "codex-implementer"):
    t = read(role)
    assert "設計を前提にするフェーズでは" in t, role
    assert "リーダーが書いた最新の `設計の確認: 通った`" in t, role
    assert "squad-pr-watch design-version <タスク>" in t and "設計との差: PR の本文の設計" in t, role
    assert "の出力と照らす" in t and "行なし・不一致・取得失敗は着手せず" in t, role
    assert "バグは再現手順と期待値" in t and "設計を経ず PR もないバグは、そろえば照合なしで着手する" in t, role
    assert "設計の確認が通った最新の設計の役のコメントから、成功の条件の表を読む" in t, role
    assert t.replace("## 人間に確認するとき", "").count("人間に確認する") == 0, role
    assert "`references/fatal.md` の ③" in t, role
prt = open(pr, encoding="utf-8").read()
assert "設計の役がスクワッドへ返すコメントでも、この段落を残す" in prt and "設計の役が自分で人間に承認を頼む" not in prt
DESIGNCONFIRM
echo 'PASS templates: 設計の役・要件を決める役・実装の役 2 つの指示が、設計の確認・方針の選択・始める条件を持ち、消す語を持たない'

# リーダーの指示と設計の確認の手順（成功の条件 7-1・8-1 のうちフェーズ 9 の分）。人間が決めるのは要件の合意・外部 I/F の合意・マージ・実行の停止・ラベル `重要` を外すこと。
python3 -I - "$test_dir/all/orchestrator" "$root/common/skills/squad-handoff/references" "$root/tests/fixtures/base-size/baseline.tsv" <<'LEADERCONFIRM'
import sys

orch = open(sys.argv[1], encoding="utf-8").read()
refs, baseline = sys.argv[2], sys.argv[3]
principle1 = [l for l in orch.splitlines() if l.startswith("1. ") and "人間が決める" in l]
assert len(principle1) == 1, principle1
p1 = principle1[0]
for w in ("要件の合意", "外部 I/F の合意", "マージ", "実行の停止", "ラベル `重要` を外す"):
    assert w in p1, w
assert "承認" not in p1, p1
assert "設計をやり直した・見せ直す" in orch and "設計を承認し直した・見せ直す" not in orch
assert "設計をやり直した・見せ直す" in open(baseline, encoding="utf-8").read()
def read(name):
    return open("%s/%s" % (refs, name), encoding="utf-8").read()
reshow = read("leader-principal-reshow.md")
for w in ("設計の承認", "承認し直", "承認を頼"):
    assert w not in reshow, ("reshow", w)
assert "設計の確認: 通った" in reshow and "設計の確認が通ったら" in reshow
assert "理由: 設計のやり直し" in reshow and "設計の承認し直し" not in reshow
design = read("leader-principal-design.md")
for w in ("設計の承認", "承認し直", "人間に承認を頼"):
    assert w not in design, ("design", w)
assert "設計の確認: 通った" in design and "理由: 設計のやり直し" in design
req = read("leader-request.md")
assert "### 設計の確認" in req and "設計の確認: 通った <確認した役> <設計の版>" in req
assert "今の設計の版で頼み直す" in req
LEADERCONFIRM
echo 'PASS templates: リーダーの指示の原則 1 が要件の合意・外部 I/F の合意・マージ・実行の停止・ラベルを外すことだけを人間が決めるとし、設計の確認の手順が人間の承認を待たず、見せ直しの場面名が揃っている'
echo 'PASS templates: 共通スキルに、設計の決まっていないことの節が置き場所の位置に 1 つあり、表の列の見出しと期限の 3 つの値と、マージの前に決めること: の行の形を持つ'

# 設計は PR の本文の `## 設計` に書く。設計の役の指示と、共通スキルの設計の置き場所を決める参照に、リポジトリの文書（docs/）を設計の書き先にする語が残らない。
design_files=("$root/common/agents/designer.md" "$root/common/skills/squad-handoff/SKILL.md" "$root/common/skills/squad-handoff/references/pr.md" "$root/common/skills/squad-handoff/references/run-cut.md")
for design_file in "${design_files[@]}"; do
	if grep -nE -- 'docs/|設計文書|設計の文書' "$design_file"; then
		echo "FAIL ${design_file#"$root"/}: docs/ か設計文書の語が残っている" >&2
		exit 1
	fi
done
grep -qF -- '## 設計' "$root/common/agents/designer.md"
grep -qF -- '設計の版:' "$root/common/agents/designer.md"
grep -qF -- 'references/pr.md` の「PR を作る・実装を積む」' "$root/common/agents/designer.md"
grep -qF -- "awk '{sub(/[ \\t\\r]+\$/,\"\")} {s=\$0;sub(/^ +/,\"\",s)" "$root/common/skills/squad-handoff/references/pr.md"
grep -qF -- 'squad-pr-watch design-version' "$root/common/skills/squad-handoff/references/pr.md"
echo 'PASS templates: 設計の役の指示と共通スキルの設計の置き場所の参照に docs/ と設計文書の語がなく、設計は PR の本文の ## 設計 に書くと、設計の版の確認と本文の書き直しの手順がある'

# リーダーの参照も、設計の置き場所に docs/ を指さない。設計の版の照合は `設計の確認: 通った` の行があるタスクだけで、設計の版は design-version で読む。
leader_refs="$root/common/skills/squad-handoff/references"
for leader_name in leader-request leader-principal-design leader-design-diff leader-pr-merge leader-pr-ci leader-fix-request leader-principal-diagnose; do
	if grep -nE -- 'docs/|設計文書|設計の文書' "$leader_refs/$leader_name.md"; then
		echo "FAIL $leader_name.md: docs/ か設計文書の語が残っている" >&2
		exit 1
	fi
done
for leader_name in leader-request leader-principal-design leader-design-diff leader-pr-merge leader-principal-diagnose; do
	grep -qF -- '設計の確認: 通った' "$leader_refs/$leader_name.md" || { echo "FAIL $leader_name.md: 設計の確認: 通った の行がない" >&2; exit 1; }
done
for leader_name in leader-request leader-principal-design leader-design-diff; do
	grep -qF -- 'design-version' "$leader_refs/$leader_name.md" || { echo "FAIL $leader_name.md: design-version がない" >&2; exit 1; }
done
grep -qF -- '設計の確認: 通った` の行があるときだけ' "$leader_refs/leader-design-diff.md"
grep -qxF -- '## 次の依頼を決める道具が決めない条件' "$leader_refs/leader-fix-request.md"
grep -qF -- 'PR の概要と本文の設計まで' "$leader_refs/leader-pr-merge.md"
echo 'PASS templates: リーダーの参照に docs/ と設計文書の語がなく、設計の確認: 通った の行と設計の版の照合（行があるタスクだけ）、読む深さの語、review-next-step の条件の移し先がある'

# 実装・修正・レビュー・最上位の役も、設計を PR の本文の `## 設計` から読み、設計がない PR では差分にある設計を読む。実装と修正の役は、本文を書き直すとき design-version で確認が通った設計の版を照らす。
role_design_files=(claude-implementer codex-implementer claude-fixer codex-fixer claude-principal codex-principal code-reviewer security-reviewer)
for role_name in "${role_design_files[@]}"; do
	role_file="$root/common/agents/$role_name.md"
	if grep -nE -- 'docs/|設計文書|設計の文書' "$role_file"; then
		echo "FAIL $role_name.md: docs/ か設計文書の語が残っている" >&2
		exit 1
	fi
	if [[ $role_name != *-implementer ]]; then
		grep -qF -- 'PR の差分にある設計を読む' "$role_file" || { echo "FAIL $role_name.md: PR の差分にある設計を読む がない" >&2; exit 1; }
	fi
	grep -qF -- '## 設計' "$role_file" || { echo "FAIL $role_name.md: ## 設計 がない" >&2; exit 1; }
done
for role_name in claude-implementer codex-implementer claude-fixer codex-fixer; do
	grep -qF -- 'design-version' "$root/common/agents/$role_name.md" || { echo "FAIL $role_name.md: design-version がない" >&2; exit 1; }
done
echo 'PASS templates: 実装・修正・レビュー・最上位の役の指示に docs/ と設計文書の語がなく、PR の本文の ## 設計 を読み、ない PR では差分にある設計を読む。実装と修正の役は design-version を確認する'


# 読む側: 手で書くマージの依頼にも、decide と同じコマンドを同じ順に流す手順がある（「手で書くマージの依頼」）。
# 確認の 4 が base の取り込み、head が変われば 2 と 3 を流し直して --expect-checks を付ける。base-only の行は一致と読む。2 つの行の置き場所は、decide が書く依頼と同じ。
merge_step4=$(grep -E '^4\. ' <<<"$merge_check" | head -1)
merge_step5=$(grep -E '^5\. ' <<<"$merge_check" | head -1)
grep -qF 'base の取り込み' <<<"$merge_step4"
grep -qF 'squad-pr-watch update-branch <タスク> <pr:> <head>' <<<"$merge_step4"
grep -qF '行の head（`取り込んだ` は前の head）が違うか `やり直す` なら 1 に戻る' <<<"$merge_step4"
grep -qF '`取り込んだ` か head が変わっていれば 2 と 3 を流し直し' <<<"$merge_step4"
grep -qF '`--expect-checks=<head>`' <<<"$merge_step4"
grep -qF 'ほかは head を読み直し、読めなければ止まる' <<<"$merge_step4"
grep -qF '`書かない` は止まり、`失敗` は下の「コンフリクトの状態の確認」の 5 へ' <<<"$merge_step4"
grep -qE '^5\. CI。' <<<"$merge_step5"
grep -qF '`ci-now --full-head`' <<<"$merge_step5"
grep -qF 'CI の SHA が head と違えば 1 に戻る' <<<"$merge_step5"
grep -qE '^6\. マージへ進めるときだけ、「規則の入れ直し」' <<<"$merge_check"
grep -qE '^7\. マージの依頼。' <<<"$merge_check"
# 4 の位置: 3（コンフリクト）のあと、5（CI）の前。
[[ $(grep -E '^[1-7]\. ' <<<"$merge_check" | head -7 | cut -c1 | tr -d '\n') == 1234567 ]]
# 照合の読み方: head が照合先と違えば base-only を流し、base の取り込みだけなら一致と読む。ほかは一致しない側に倒す。
merge_reading=$(grep -E '^2\. head が照合先と違えば' "$refs/leader-pr-merge.md")
[[ $(grep -c . <<<"$merge_reading") == 1 ]]
grep -qF 'squad-pr-watch base-only <タスク> <pr:> <head> <照合先の値>...' <<<"$merge_reading"
grep -qF '一致の行の PR・head が違うか `やり直す` なら 1 に戻る' <<<"$merge_reading"
grep -qF '`head の取り込み: base の取り込みだけ（…）` は一致とし、依頼に写す' <<<"$merge_reading"
grep -qF 'ほかの行や照合先を読めないときは不一致' <<<"$merge_reading"
# 取り込み: 失敗（コンフリクト）は CONFLICTING と同じ。ほかの失敗は流し直し、続けば致命的な問題で止まる。
conflict_section=$(awk '/^## コンフリクトの状態の確認$/ {inside=1; next} inside && /^## / {exit} inside {print}' "$refs/leader-pr-merge.md")
conflict_item3=$(grep -E '^3\. ' <<<"$conflict_section")
grep -qF '取り込みの前は 4、後は 5' <<<"$conflict_item3"
stuck_update=$(grep -F '`取り込み:` の行と、`確認の間に head が変わった`' "$refs/leader-review-stuck.md")
grep -qF '確認を 1 から流し直す' <<<"$stuck_update"
grep -qF '「コンフリクトの状態の確認」の 5 に従う' <<<"$stuck_update"
conflict_item5=$(grep -E '^5\. ' <<<"$conflict_section")
grep -qF '`取り込み: 失敗（コンフリクト）` は `CONFLICTING` と同じに' <<<"$conflict_item5"
grep -qF '`取り込み: 失敗（コンフリクト）` は `CONFLICTING` と同じに 1 と 2 で扱う' <<<"$conflict_item5"
grep -qF 'コンフリクトの解消を頼み' <<<"$conflict_section"
grep -qF '1 回だけ流し直す' <<<"$conflict_item5"
grep -qF '致命的な問題（進められない）で止まる' <<<"$conflict_item5"
# 行の置き場所: head の取り込み: は短い道の行とコンフリクトの行の間、取り込み: は（不要を除いて）コンフリクトの行の直後。
grep -qF '`head の取り込み:` の行は短い道の行とコンフリクトの行の間' <<<"$manual_section"
grep -qF '`取り込み:` の行（`未確認`・`しない（…）`、見張りがなければ `取り込んだ`）はコンフリクトの行の直後' <<<"$manual_section"
echo 'PASS templates: 手で書くマージの依頼にも、base の取り込み（4）、head が変わったときの 2 と 3 の流し直しと --expect-checks、base-only の照合、取り込み: 失敗の扱い、2 つの行の置き場所がある'
