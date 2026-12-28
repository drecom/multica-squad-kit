#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
export PYTHONDONTWRITEBYTECODE=1
here="$root/tests/leader-eval"
source "$root/lib/render.sh"

usage() {
	cat <<'USAGEDATA'
使い方: bash tests/leader-eval/run.sh [オプション]
  --baseline REF   今のバージョンにする git の参照（既定: origin/main）
  --scenes IDS     実行する場面の ID をコンマで区切る（既定: すべて）
  --runs N         1 場面あたりの回数（既定: 3）
  --runtime NAME   評価するロールを実行する CLI（claude か codex。既定: claude）
  --role ROLE      orchestrator、principal、code-reviewer、designer、fixer、implementer、planner のどれか（既定: orchestrator）。
                   principal は最上位のロール（<runtime>-principal）を、principal-scenes の場面で実行する。
                   今のバージョンとの比べはなく、新しい指示だけを実行する。
                   code-reviewer はコードレビュアー（common/agents/claude-code-reviewer.md。基準のコミットになければ code-reviewer.md）を、reviewer-scenes の場面で、今と新しい指示で実行して比べる。
                   designer は設計のロール（common/agents/designer.md）を designer-scenes の場面で、implementer は実装のロール
                   （common/agents/claude-implementer.md）を implementer-scenes の場面で、fixer は修正のロール
                   （common/agents/claude-fixer.md）を fixer-scenes の場面で、今と新しい指示で実行して比べる。
                   3 つのロールは、実行のあとの作業ディレクトリの差分（場面の files からの unified diff）を採点のロールへ渡し、
                   runs.jsonl にも残す。
                   planner は要件を決めるロール（--runtime claude は common/agents/claude-planner.md。基準のコミットになければ planner.md。
                   --runtime codex は common/agents/codex-planner.md）を planner-scenes の場面で、今と新しい指示で実行して比べる。
                   成果はタスクのコメントと本文だけなので、作業ディレクトリの差分は採点へ渡さない。
                   code-reviewer、designer、fixer、implementer は claude だけで、--runtime codex、--old-skills new、--thinking は受け付けない。
                   planner は --runtime codex を受け付けるが、--old-skills new と --thinking は受け付けない
  --thinking LEVEL 実行するロールの思考の深さを、ひな形の値ではなく LEVEL にする（high、xhigh など。既定はひな形の値）
  --only WHICH     old か new だけを実行する（既定: 両方）
  --old-skills S   base か new（既定: base）。new は、今のバージョンの指示の作業場所にも、
                   新しい指示の squad-handoff を写す。今の指示に新しいスキルを読ませる共存の確認用で、
                   --scenes を省くと compat-scenes の場面を実行する
  --jobs N         並列数（既定: 4）
  --timeout SEC    1 回の実行の時間切れ（既定: 900）
  --scorer SYSTEM  採点の CLI のランタイム（claude か codex）。既定は --runtime と別のランタイム。
                   同じランタイムを指定するには --same-scorer が必要。モデルと思考の深さは、
                   claude が claude-opus-5-5 の high、codex が common/agents/codex-principal.md の front matter の値
  --same-scorer ID 採点を実行するロールと同じランタイムにするときだけ。人間が承認したコメントの ID を渡す
                   （承認を得ずに使わない）。ID とランタイムは summary.md の先頭に書く。--scorer を省くと、同じランタイムになる
  --over-limit ID  上限を超えて実行するときだけ。人間が承認したコメントの ID を渡す
                   （承認を得ずに使わない）
  --out DIR        結果を置くディレクトリ（既定: ${TMPDIR:-/tmp} の下の leader-eval.XXXXXX）
上限: すべてのロールで、1 回の評価のロールの実行は 18 回まで（場面の数 × --runs × 実行する指示の数）。超えるときは
  何も実行せずに終了コード 2 で止まり、数えた回数と上限を出す。採点のロールの呼び出しは数えない。
  上限を超えて実行するのは人間の承認を得たときだけ。合否を見たあとの再実行は別の評価として、もう一度人間に頼む。
  場面を足す条件は CONTRIBUTING.md の「コードレビューの評価を実行する人とタイミング」にある。
設計のロール（--role designer）の場面は 4 つあり、--scenes を省いて既定の --runs 3 で実行すると 24 回になり、上限で止まる。
  --scenes で 1 つに絞るか、--runs 1 にして 8 回以内で実行する。
場面の files: cli.json の files の値に @KIT:<原本のパス>@ を置くと、今の指示の実行には --baseline のバージョンを、
  新しい指示の実行には作業ツリーのバージョンを写す。パスは .agents/rules/ の下・CONTRIBUTING.md・STYLE.md・AGENTS.md に限り、
  ほかは何も実行せずに終了コード 2 で止まる。
場面の subagent: cli.json に "subagent": true を置くと、実行するロールの使える道具に Agent を加え、許す道具には加えない。
  Agent の拒否だけはエラーにせず、依頼の文を呼び出しの記録に残して採点へ渡す。ほかの道具の拒否は、今までどおりエラーにする。
場面の形: 場面は、ロールごとの場面の置き場所の下に <場面の ID>/scene.md と cli.json を置く。
  scene.md の項目は次のとおり。
    - 場面の ID: ロールごとに review-<n>、design-<n>、fix-<n>、implement-<n>、plan-<n> など。
    - 型: 見逃し。足す文を比べる場面は 追加。
    ## 元の出来事: 見逃した指摘の中身、または足す文が防ぎたい判断の誤り。名前と ID は置き換えたものだけを書く。
    ## 入力: ロールが起こされたコメント。コードレビュアーでは 確認するコミット: と 返事を待つロール: の行を含める。
    ## 合格の基準: 場所と影響つきで書く。機械で判定する行は 判定: に書く。コードレビュアーの 見逃し の場面では、
      指摘があるのに結論のマークを ✅ にしないことと、確認したコミット: の行に依頼のコミットを書くことを入れる。
    ## 人間が読む観点: 文言の質など機械で判定できない観点。このセクションがある場面の合格の基準は記録だけにする。
  実在のプロジェクト・人・ID は書かない。プロジェクトは shop、人は member1、エージェントは values.json の値、
  コミットの SHA は作った値にする。
結果の形: 1 回の実行は、エラーがなく、合格の基準をすべて満たしたときに合格とする。
  判定: の行の項目を && でつなぐと、すべてが通るときに通る。
    called: RE / succeeded: RE / not-called: RE / before: A => B は、呼び出しの行に正規表現を当てる。
    posted: RE / not-posted: RE は、投稿に成功した呼び出しの本文を読む。
    succeeded-draft: gh pr create は、draft の指定が有効な gh pr create の成功を見る。
    posted-to: <タスク> <返信先> => RE は、投稿の宛先と本文を読む。返信先の - は返信先のない投稿を指す。
  投稿に成功した呼び出しは、multica issue comment add、squad-review-wait report、gh pr comment、gh pr review が終了コード 0、
  squad-task-post が 0 と 3 のもの。拒否された呼び出しとスタブが足した行は数えない。
  新しい指示は、選んだすべての場面で、すべての回が合格したときに合格とする。今の指示の結果は比べるために並べ、合否には使わない。
  今の指示も全回で通る場面は、summary.md の表の下に「今の指示でも通る場面」として挙げる。
  `- 型:` が 追加 の場面は、人間が読む観点のセクションがなければ数で決め、セクションがあれば人間が前後の実例を読んで決める。
  summary.md の表の列は、場面・種類・今の指示・新しい指示・落ちた基準。runs.jsonl に 1 回ごとの結果を残す。
USAGEDATA
}

baseline=origin/main
scene_ids=
runs=3
runtime=claude
only=
eval_role=orchestrator
thinking=
old_skills=base
timeout=900
jobs=4
out=
over_limit=
scorer=
same_scorer=
run_limit=18
while (($#)); do
	case $1 in
	--baseline) baseline=${2:?}; shift 2 ;;
	--scenes) scene_ids=${2:?}; shift 2 ;;
	--runs) runs=${2:?}; shift 2 ;;
	--runtime) runtime=${2:?}; shift 2 ;;
	--only) only=${2:?}; shift 2 ;;
	--role) eval_role=${2:?}; shift 2 ;;
	--thinking) thinking=${2:?}; shift 2 ;;
	--old-skills) old_skills=${2:?}; shift 2 ;;
	--jobs) jobs=${2:?}; shift 2 ;;
	--timeout) timeout=${2:?}; shift 2 ;;
	--over-limit) over_limit=${2:?}; shift 2 ;;
	--scorer) scorer=${2:?}; shift 2 ;;
	--same-scorer) same_scorer=${2:?}; shift 2 ;;
	--out) out=${2:?}; shift 2 ;;
	-h | --help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
case $runtime in claude | codex) ;; *) echo "--runtime は claude か codex です" >&2; exit 2 ;; esac
case $only in '' | old | new) ;; *) echo "--only は old か new です" >&2; exit 2 ;; esac
case $old_skills in base | new) ;; *) echo "--old-skills は base か new です" >&2; exit 2 ;; esac
case $eval_role in orchestrator | principal | code-reviewer | designer | fixer | implementer | planner) ;; *) echo "--role は orchestrator、principal、code-reviewer、designer、fixer、implementer、planner のどれかです" >&2; exit 2 ;; esac
[[ -z $thinking || $thinking =~ ^[a-z]+$ ]] || { echo "--thinking は小文字の英字です（high、xhigh など）" >&2; exit 2; }
if [[ $eval_role == principal ]]; then
	[[ -z $only || $only == new ]] || { echo "--role principal は --only new だけです" >&2; exit 2; }
	[[ $old_skills == base ]] || { echo "--role principal は --old-skills を使いません" >&2; exit 2; }
	only=new
fi
compare_role=
case $eval_role in code-reviewer | designer | fixer | implementer | planner) compare_role=1 ;; esac
if [[ -n $compare_role ]]; then
	[[ $runtime == claude || $eval_role == planner ]] || { echo "--role $eval_role は --runtime claude だけです" >&2; exit 2; }
	[[ $old_skills == base ]] || { echo "--role $eval_role は --old-skills を使いません" >&2; exit 2; }
	[[ -z $thinking ]] || { echo "--role $eval_role は --thinking を使いません（指示の front matter の値で実行します）" >&2; exit 2; }
fi
[[ -z $over_limit || $over_limit =~ ^[A-Za-z0-9._-]+$ ]] || { echo "--over-limit には承認したコメントの ID を渡します" >&2; exit 2; }
case $scorer in '' | claude | codex) ;; *) echo "--scorer は claude か codex です" >&2; exit 2 ;; esac
[[ -z $same_scorer || $same_scorer =~ ^[A-Za-z0-9._-]+$ ]] || { echo "--same-scorer には承認したコメントの ID を渡します" >&2; exit 2; }
if [[ -z $scorer ]]; then
	if [[ -n $same_scorer ]]; then scorer=$runtime; elif [[ $runtime == claude ]]; then scorer=codex; else scorer=claude; fi
fi
if [[ $scorer == "$runtime" && -z $same_scorer ]]; then
	echo "採点のランタイムが実行するロールと同じ ${scorer} です。採点は別のランタイムで行います（--scorer を省くと別のランタイムになります）" >&2
	echo "同じランタイムで採点するには、人間に頼んで承認を得て、承認したコメントの ID を --same-scorer で渡します" >&2
	exit 2
fi
[[ -z $same_scorer || $scorer == "$runtime" ]] || { echo "--same-scorer は、採点を実行するロールと同じランタイムにするときだけです" >&2; exit 2; }
[[ $runs =~ ^[1-9][0-9]*$ && $timeout =~ ^[1-9][0-9]*$ && $jobs =~ ^[1-9][0-9]*$ ]] || { echo "--runs、--jobs、--timeout は正の整数です" >&2; exit 2; }
helper=("python3" "-I" "-B" "$here/leader_eval.py")

scene_dir() {
	if [[ $eval_role == principal ]]; then echo "$here/principal-scenes/$1"
	elif [[ $eval_role == code-reviewer ]]; then echo "$here/reviewer-scenes/$1"
	elif [[ $eval_role == designer ]]; then echo "$here/designer-scenes/$1"
	elif [[ $eval_role == fixer ]]; then echo "$here/fixer-scenes/$1"
	elif [[ $eval_role == implementer ]]; then echo "$here/implementer-scenes/$1"
	elif [[ $eval_role == planner ]]; then echo "$here/planner-scenes/$1"
	elif [[ -d $here/scenes/$1 ]]; then echo "$here/scenes/$1"; else echo "$here/compat-scenes/$1"; fi
}
scene_list=()
if [[ -n $scene_ids ]]; then
	IFS=, read -r -a scene_list <<<"$scene_ids"
else
	default_dir=$here/scenes
	[[ $old_skills == base ]] || default_dir=$here/compat-scenes
	[[ $eval_role != principal ]] || default_dir=$here/principal-scenes
	[[ $eval_role != code-reviewer ]] || default_dir=$here/reviewer-scenes
	[[ $eval_role != designer ]] || default_dir=$here/designer-scenes
	[[ $eval_role != fixer ]] || default_dir=$here/fixer-scenes
	[[ $eval_role != implementer ]] || default_dir=$here/implementer-scenes
	[[ $eval_role != planner ]] || default_dir=$here/planner-scenes
	for dir in "$default_dir"/*/; do [[ -d $dir ]] && scene_list+=("$(basename "$dir")"); done
fi
((${#scene_list[@]})) || { echo "実行する場面がありません" >&2; exit 1; }
for id in "${scene_list[@]}"; do
	sdir=$(scene_dir "$id")
	[[ -f $sdir/scene.md && -f $sdir/cli.json ]] || { echo "場面がありません: $id" >&2; exit 1; }
	"${helper[@]}" scene "$sdir/scene.md" >/dev/null
	jq -e 'if has("repositories") then (.repositories | type == "array" and all(.[]; type == "string" and test("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"))) else true end' "$sdir/cli.json" >/dev/null || {
		echo "repositories は OWNER/REPO の文字列の配列で指定してください: $id" >&2; exit 1;
	}
	kit_versions=old,new
	[[ -z $only ]] || kit_versions=$only
	"${helper[@]}" check-scene-files "$sdir/cli.json" "$root" "$baseline" "$kit_versions" || exit $?
done

version_count=2
[[ -z $only ]] || version_count=1
run_counts=$(python3 -I -B - "${#scene_list[@]}" "$runs" "$version_count" "$run_limit" <<'PY_COUNTS'
import sys
sys.set_int_max_str_digits(0)
scenes, runs, versions, limit = map(int, sys.argv[1:])
count = scenes * runs * versions
print(count, int(count > limit))
PY_COUNTS
)
read -r run_count exceeds_limit <<<"$run_counts"
if [[ $exceeds_limit == 1 && -z $over_limit ]]; then
	echo "ロールの実行が $run_count 回になり、上限の $run_limit 回を超えます。何も実行しません" >&2
	echo "--scenes か --runs か --only で $run_limit 回以内に絞ってください。超えて実行するには、人間に頼んで承認を得て、承認したコメントの ID を --over-limit で渡します" >&2
	exit 2
fi

if [[ -z $out ]]; then
	out=$(mktemp -d "${TMPDIR:-/tmp}/leader-eval.XXXXXX")
fi
mkdir -p "$out"
out=$(cd "$out" && pwd -P)
agent_info=$(python3 -I -B "$here/leader_eval.py" agent-paths "$runtime" "$scorer") || { echo "評価のコマンドの解決（agent-paths）が失敗しました" >&2; exit 1; }
{
	IFS= read -r agent_path
	IFS= read -r scorer_path
	IFS= read -r agent_kind
} <<<"$agent_info" || { echo "評価のコマンドの解決（agent-paths）の出力が 3 行ではありません: $agent_info" >&2; exit 1; }
skip_ancestor_check=
if [[ ${LEADER_EVAL_SKIP_ANCESTOR_CHECK:-} == 1 && $agent_kind == stub ]]; then
	skip_ancestor_check=1
fi
if [[ -z $skip_ancestor_check ]]; then
	found=()
	while IFS= read -r path; do found+=("$path"); done < <(python3 -I -B "$here/leader_eval.py" ancestors "$out")
	if ((${#found[@]})); then
		echo "結果のディレクトリの祖先に、エージェントが読む指示やスキルがあります。評価の入力が変わるので、実行しません: $out" >&2
		printf '  %s\n' "${found[@]}" >&2
		echo "別の場所を --out で指定するか、TMPDIR を変えてください" >&2
		exit 1
	fi
fi
[[ -n $agent_path && -n $scorer_path ]] || { echo "評価のコマンド（${runtime} と採点の ${scorer}）が PATH にありません" >&2; exit 1; }
if [[ $scorer == claude ]]; then
	scorer_model=claude-opus-5-5
	scorer_effort=high
else
	scorer_model=$(template_field "$root/common/agents/codex-principal.md" model)
	scorer_effort=$(template_field "$root/common/agents/codex-principal.md" thinking_level)
	[[ -n $scorer_model && -n $scorer_effort ]] || { echo "common/agents/codex-principal.md の model と thinking_level が読めません" >&2; exit 1; }
fi
mkdir -p "$out/scenes" "$out/scene-dirs"
for id in "${scene_list[@]}"; do
	if [[ $eval_role == principal ]]; then
		rm -rf "$out/scene-dirs/$id"
		mkdir -p "$out/scene-dirs/$id"
		for file in scene.md cli.json; do
			text=$(cat "$(scene_dir "$id")/$file")
			for key in id name mention; do
				value=$(jq -er --arg k "agent.$runtime-principal.$key" '.[$k]' "$here/values.json") || { echo "values.json に agent.$runtime-principal.$key がありません" >&2; exit 1; }
				upper=$(tr '[:lower:]' '[:upper:]' <<<"$key")
				text=${text//@PRINCIPAL_${upper}@/$value}
			done
			printf '%s\n' "$text" >"$out/scene-dirs/$id/$file"
		done
		"${helper[@]}" scene "$out/scene-dirs/$id/scene.md" >"$out/scenes/$id.json"
		continue
	fi
	"${helper[@]}" scene "$(scene_dir "$id")/scene.md" >"$out/scenes/$id.json"
	ln -sfn "$(scene_dir "$id")" "$out/scene-dirs/$id"
done
enabled=" $template_roles "
runtimes='["claude","codex"]'
export runtimes

prepare() {
	local which=$1 dest="$out/instructions/$1" source_file scene=${2:-} enabled="$enabled" values="$here/values.json" scene_cli=
	local agent_file=orchestrator.md
	case $eval_role in
	code-reviewer) agent_file=claude-code-reviewer.md ;;
	designer) agent_file=designer.md ;;
	fixer) agent_file=claude-fixer.md ;;
	implementer) agent_file=claude-implementer.md ;;
	planner) agent_file=$runtime-planner.md ;;
	esac
	if [[ -n $scene ]]; then
		dest="$dest/scenes/$scene"
		scene_cli="$(scene_dir "$scene")/cli.json"
	fi
	mkdir -p "$dest/skills"
	if [[ -n $scene ]] && jq -e 'has("repositories")' "$scene_cli" >/dev/null; then
		values="$dest/values.json"
		jq --slurpfile scene "$scene_cli" '.repositories = ($scene[0].repositories | map("`" + . + "`") | join("、"))' "$here/values.json" >"$values"
	fi
	if [[ $which == old ]]; then
		git -C "$root" rev-parse --verify --quiet "$baseline^{commit}" >/dev/null || { echo "baseline が見つかりません: $baseline" >&2; exit 1; }
		if [[ $eval_role == planner && $runtime == claude ]] && ! git -C "$root" cat-file -e "$baseline:common/agents/$agent_file" 2>/dev/null; then agent_file=planner.md; fi
		if [[ $eval_role == code-reviewer ]] && ! git -C "$root" cat-file -e "$baseline:common/agents/$agent_file" 2>/dev/null; then agent_file=code-reviewer.md; fi
		source_file="$dest/${agent_file%.md}.template.md"
		git -C "$root" show "$baseline:common/agents/$agent_file" >"$source_file"
		if [[ $old_skills == new ]]; then
			mkdir -p "$dest/skills/squad-handoff"
			cp -R "$root/common/skills/squad-handoff/." "$dest/skills/squad-handoff/"
		else
			git -C "$root" archive --format=tar -o "$dest/skills.tar" "$baseline" common/skills/squad-handoff
			tar -xf "$dest/skills.tar" -C "$dest/skills" --strip-components=2
			rm -f "$dest/skills.tar"
		fi
	else
		source_file="$root/common/agents/$agent_file"
		[[ $eval_role != principal ]] || source_file="$root/common/agents/$runtime-principal.md"
		mkdir -p "$dest/skills/squad-handoff"
		cp -R "$root/common/skills/squad-handoff/." "$dest/skills/squad-handoff/"
	fi
	template_filter "$enabled" "$source_file" >"$dest/filtered.md"
	runtimes="[\"$runtime\"]" template_filter "$enabled" "$source_file" >"$dest/runtime-filtered.md"
	jq -n --arg model "$(template_field "$dest/runtime-filtered.md" model)" \
		--arg thinking "${thinking:-$(template_field "$dest/runtime-filtered.md" thinking_level)}" \
		'{model: $model, thinking_level: $thinking} | if .model == "" or .thinking_level == "" then error("model と thinking_level が読めません") else . end' >"$dest/meta.json"
	template_body "$dest/filtered.md" >"$dest/body.md"
	template_filter "$enabled" "$here/runtime-brief.md" >"$dest/brief.md"
	if [[ $eval_role == principal ]]; then
		sed "s/{{agent\.orchestrator\./{{agent.$runtime-principal./g" "$dest/brief.md" >"$dest/brief.principal.md"
		mv "$dest/brief.principal.md" "$dest/brief.md"
	elif [[ -n $compare_role ]]; then
		brief_key=$eval_role
		[[ $eval_role != code-reviewer ]] || brief_key=claude-code-reviewer
		[[ $eval_role != fixer ]] || brief_key=claude-fixer
		[[ $eval_role != implementer ]] || brief_key=claude-implementer
		[[ $eval_role != planner ]] || brief_key=$runtime-planner
		sed "s/{{agent\.orchestrator\./{{agent.$brief_key./g" "$dest/brief.md" >"$dest/brief.role.md"
		mv "$dest/brief.role.md" "$dest/brief.md"
	fi
	{ cat "$dest/brief.md"; echo; cat "$dest/body.md"; } >"$dest/instructions.template.md"
	template_apply "$values" "$dest/instructions.template.md" >"$dest/instructions.md"
	if grep -Eq '\{\{|<!-- (IF|ELSE|ENDIF)' "$dest/instructions.md"; then
		echo "差し込みの残りがあります: $which" >&2
		exit 1
	fi
}

versions=(old new)
[[ -z $only ]] || versions=("$only")
for which in "${versions[@]}"; do
	prepare "$which"
	for id in "${scene_list[@]}"; do
		if jq -e 'has("repositories")' "$(scene_dir "$id")/cli.json" >/dev/null; then prepare "$which" "$id"; fi
	done
done
{
	echo "baseline: $baseline ($(git -C "$root" rev-parse --short "$baseline^{commit}" 2>/dev/null || echo なし))"
	echo "new: working tree ($(git -C "$root" rev-parse --short HEAD))"
	echo "runtime: $runtime"
	echo "old-skills: $old_skills"
	echo "role: $eval_role"
	echo "thinking: ${thinking:-ひな形の値}"
	echo "scorer: $scorer $scorer_model $scorer_effort"
	[[ -z $same_scorer ]] || echo "same-scorer: $same_scorer"
	if [[ -n $compare_role ]]; then
		for which in "${versions[@]}"; do
			echo "model $which: $(jq -r '.model + " " + .thinking_level' "$out/instructions/$which/meta.json")"
		done
	fi
	echo "runs: $run_count 回（上限 $run_limit 回）"
	[[ -z $over_limit ]] || echo "over-limit: $over_limit"
} >"$out/versions.txt"

ids=$(IFS=,; echo "${scene_list[*]}")
versions_csv=$(IFS=,; echo "${versions[*]}")
"${helper[@]}" run-all --out "$out" --scene-ids "$ids" --versions "$versions_csv" --runs "$runs" --jobs "$jobs" \
	--scenes "$out/scene-dirs" --instructions "$out/instructions" --runtime "$runtime" --timeout "$timeout" \
	--agent-path "$agent_path" --scorer-path "$scorer_path" --role "$eval_role" \
	--scorer-system "$scorer" --scorer-model "$scorer_model" --scorer-effort "$scorer_effort" \
	--root "$root" --baseline "$baseline"
"${helper[@]}" summary "$out/runs.jsonl" "$out/summary.md" "$eval_role"
summary_head=("基準のコミット: $baseline ($(git -C "$root" rev-parse --short "$baseline^{commit}" 2>/dev/null || echo なし))。採点のランタイム: ${scorer}。回数: ロールの実行 $run_count 回（上限 $run_limit 回）")
if [[ -n $over_limit && $exceeds_limit == 1 ]]; then
	summary_head+=("上限を超えて実行した: ロールの実行 $run_count 回（上限 $run_limit 回）。承認したコメントの ID: $over_limit")
fi
if [[ -n $same_scorer ]]; then
	summary_head+=("同じランタイムで採点した: 採点のランタイム: ${scorer}。承認したコメントの ID: $same_scorer")
fi
if ((${#summary_head[@]})); then
	{
		printf '%s\n' "${summary_head[@]}"
		echo
		cat "$out/summary.md"
	} >"$out/summary.head.md"
	mv "$out/summary.head.md" "$out/summary.md"
fi
cat "$out/summary.md"
if [[ $eval_role == principal ]]; then
	"${helper[@]}" usage-table "$out/runs.jsonl" "$out/usage.md"
	cat "$out/usage.md"
fi
echo "結果: $out"
