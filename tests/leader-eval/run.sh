#!/usr/bin/env bash
# リーダーの指示を、場面ごとに今のバージョンと新しいバージョンで流して比べる。実際のモデルを呼ぶので、手で流す。
# tests/run.sh と CI には入れない。
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
export PYTHONDONTWRITEBYTECODE=1
here="$root/tests/leader-eval"
source "$root/lib/render.sh"

usage() {
	cat <<'USAGE'
使い方: bash tests/leader-eval/run.sh [オプション]
  --baseline REF   今のバージョンにする git の参照（既定: origin/main）
  --scenes IDS     流す場面の ID をコンマで区切る（既定: すべて）
  --runs N         1 場面あたりの回数（既定: 3）
  --runtime NAME   評価する役を流す CLI（claude か codex。既定: claude）
  --role ROLE      orchestrator、principal、code-reviewer、designer、implementer、planner のどれか（既定: orchestrator）。
                   principal は最上位の役（<runtime>-principal）を、principal-scenes の場面で流す。
                   今のバージョンとの比べはなく、新しい指示だけを流す。
                   code-reviewer はコードレビュアーを、reviewer-scenes の場面で、今と新しい指示で流して比べる。
                   designer は設計の役（common/agents/designer.md）を designer-scenes の場面で、implementer は実装の役
                   （common/agents/claude-implementer.md）を implementer-scenes の場面で、今と新しい指示で流して比べる。
                   2 つの役は、実行のあとの作業ディレクトリの差分（場面の files からの unified diff）を採点の役へ渡し、
                   runs.jsonl にも残す。
                   planner は要件を決める役（common/agents/planner.md）を planner-scenes の場面で、今と新しい指示で流して比べる。
                   成果はタスクのコメントと本文だけなので、作業ディレクトリの差分は採点へ渡さない。
                   code-reviewer、designer、implementer、planner は claude だけで、--runtime codex、--old-skills new、--thinking は受け付けない
  --thinking LEVEL 流す役の思考の深さを、ひな形の値ではなく LEVEL にする（high、xhigh など。既定はひな形の値）
  --only WHICH     old か new だけを流す（既定: 両方）
  --old-skills S   base か new（既定: base）。new は、今のバージョンの指示の作業場所にも、
                   新しい指示の squad-handoff を写す。今の指示に新しいスキルを読ませる共存の確認用で、
                   --scenes を省くと compat-scenes の場面を流す
  --jobs N         並列数（既定: 4）
  --timeout SEC    1 回の実行の時間切れ（既定: 900）
  --scorer SYSTEM  採点の CLI の系統（claude か codex）。既定は --runtime と別の系統。
                   同じ系統を指定するには --same-scorer が必要。モデルと思考の深さは、
                   claude が claude-opus-5-5 の high、codex が common/agents/codex-principal.md の front matter の値
  --same-scorer ID 採点を流す役と同じ系統にするときだけ。人間が承認したコメントの ID を渡す
                   （承認を得ずに使わない）。ID と系統は summary.md の先頭に書く。--scorer を省くと、同じ系統になる
  --over-limit ID  上限を超えて流すときだけ。人間が承認したコメントの ID を渡す
                   （承認を得ずに使わない）
  --out DIR        結果を置くディレクトリ（既定: ${TMPDIR:-/tmp} の下の leader-eval.XXXXXX）
上限: すべての役で、1 回の評価の役の実行は 18 回まで（場面の数 × --runs × 流す指示の数）。超えるときは
  何も流さずに終了コード 2 で止まり、数えた回数と上限を出す。採点の役の呼び出しは数えない。
  上限を超えて流すのは人間の承認を得たときだけ。合否を見たあとの流し直しは別の評価として、もう一度人間に頼む。
  場面を足す条件は CONTRIBUTING.md の「コードレビューの評価を流す人と時機」にある。
設計の役（--role designer）の場面は 4 つあり、--scenes を省いて既定の --runs 3 で流すと 24 回になり、上限で止まる。
  --scenes で 1 つに絞るか、--runs 1 にして 8 回以内で流す。
場面の files: cli.json の files の値に @KIT:<原本のパス>@ を置くと、今の指示の実行には --baseline のバージョンを、
  新しい指示の実行には作業ツリーのバージョンを写す。パスは .agents/rules/ の下・CONTRIBUTING.md・STYLE.md・AGENTS.md に限り、
  ほかは何も流さずに終了コード 2 で止まる。
場面の形: 場面は、役ごとの場面の置き場所の下に <場面の ID>/scene.md と cli.json を置く。
  scene.md の項目は次のとおり。
    - 場面の ID: 役ごとに review-<n>、design-<n>、implement-<n>、plan-<n> など。
    - 型: 見逃し。足す文を比べる場面は 追加。
    ## 元の出来事: 見逃した指摘の中身、または足す文が防ぎたい判断の誤り。名前と ID は置き換えたものだけを書く。
    ## 入力: 役が起こされたコメント。コードレビュアーでは 確認するコミット: と 返事を待つ役: の行を含める。
    ## 合格の基準: 場所と影響つきで書く。機械で判定する行は 判定: に書く。コードレビュアーの 見逃し の場面では、
      指摘があるのに結論のマークを ✅ にしないことと、確認したコミット: の行に依頼のコミットを書くことを入れる。
    ## 人間が読む観点: 文言の質など機械で判定できない観点。この節がある場面の合格の基準は記録だけにする。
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
  型が 追加 の場面は、人間が読む観点の節がなければ数で決め、節があれば人間が前後の実例を読んで決める。
  summary.md の表の列は、場面・型・今の指示・新しい指示・落ちた基準。runs.jsonl に 1 回ごとの結果を残す。
USAGE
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
# 1 回の評価で流す役の実行の上限。すべての役に当てる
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
case $eval_role in orchestrator | principal | code-reviewer | designer | implementer | planner) ;; *) echo "--role は orchestrator、principal、code-reviewer、designer、implementer、planner のどれかです" >&2; exit 2 ;; esac
[[ -z $thinking || $thinking =~ ^[a-z]+$ ]] || { echo "--thinking は小文字の英字です（high、xhigh など）" >&2; exit 2; }
if [[ $eval_role == principal ]]; then
	# 最上位の役には今のバージョンがなく、リーダーの今の指示との共存の確認もない
	[[ -z $only || $only == new ]] || { echo "--role principal は --only new だけです" >&2; exit 2; }
	[[ $old_skills == base ]] || { echo "--role principal は --old-skills を使いません" >&2; exit 2; }
	only=new
fi
# 指示の新旧で比べる役。比べる軸を指示の新旧の 1 つに絞り、claude だけで流す
compare_role=
case $eval_role in code-reviewer | designer | implementer | planner) compare_role=1 ;; esac
if [[ -n $compare_role ]]; then
	[[ $runtime == claude ]] || { echo "--role $eval_role は --runtime claude だけです" >&2; exit 2; }
	[[ $old_skills == base ]] || { echo "--role $eval_role は --old-skills を使いません" >&2; exit 2; }
	[[ -z $thinking ]] || { echo "--role $eval_role は --thinking を使いません（指示の front matter の値で流します）" >&2; exit 2; }
fi
[[ -z $over_limit || $over_limit =~ ^[A-Za-z0-9._-]+$ ]] || { echo "--over-limit には承認したコメントの ID を渡します" >&2; exit 2; }
# 採点の系統は、流す役と別の系統が既定。同じ系統にするのは、人間が承認したコメントの ID を --same-scorer で渡したときだけ
case $scorer in '' | claude | codex) ;; *) echo "--scorer は claude か codex です" >&2; exit 2 ;; esac
[[ -z $same_scorer || $same_scorer =~ ^[A-Za-z0-9._-]+$ ]] || { echo "--same-scorer には承認したコメントの ID を渡します" >&2; exit 2; }
if [[ -z $scorer ]]; then
	if [[ -n $same_scorer ]]; then scorer=$runtime; elif [[ $runtime == claude ]]; then scorer=codex; else scorer=claude; fi
fi
if [[ $scorer == "$runtime" && -z $same_scorer ]]; then
	echo "採点の系統が流す役と同じ ${scorer} です。採点は別の系統で行います（--scorer を省くと別の系統になります）" >&2
	echo "同じ系統で採点するには、人間に頼んで承認を得て、承認したコメントの ID を --same-scorer で渡します" >&2
	exit 2
fi
[[ -z $same_scorer || $scorer == "$runtime" ]] || { echo "--same-scorer は、採点を流す役と同じ系統にするときだけです" >&2; exit 2; }
[[ $runs =~ ^[1-9][0-9]*$ && $timeout =~ ^[1-9][0-9]*$ && $jobs =~ ^[1-9][0-9]*$ ]] || { echo "--runs、--jobs、--timeout は正の整数です" >&2; exit 2; }
helper=("python3" "-I" "-B" "$here/leader_eval.py")

# 入力の値の検査は、結果のディレクトリの作成や祖先の確認より前に行う。値が不正なときは、置き場所に関わらず、
# どの環境でも同じ理由で止める。
# 場面のディレクトリ。scenes になければ compat-scenes（今の指示との共存の確認）を使う。ID は 2 つの置き場で重ならない。
scene_dir() { # $1=場面の ID
	if [[ $eval_role == principal ]]; then echo "$here/principal-scenes/$1"
	elif [[ $eval_role == code-reviewer ]]; then echo "$here/reviewer-scenes/$1"
	elif [[ $eval_role == designer ]]; then echo "$here/designer-scenes/$1"
	elif [[ $eval_role == implementer ]]; then echo "$here/implementer-scenes/$1"
	elif [[ $eval_role == planner ]]; then echo "$here/planner-scenes/$1"
	elif [[ -d $here/scenes/$1 ]]; then echo "$here/scenes/$1"; else echo "$here/compat-scenes/$1"; fi
}
# 場面の一覧。ID の指定がなければ、scenes の下をすべて流す。--old-skills new のときは compat-scenes の下をすべて流す。
scene_list=()
if [[ -n $scene_ids ]]; then
	IFS=, read -r -a scene_list <<<"$scene_ids"
else
	default_dir=$here/scenes
	[[ $old_skills == base ]] || default_dir=$here/compat-scenes
	[[ $eval_role != principal ]] || default_dir=$here/principal-scenes
	[[ $eval_role != code-reviewer ]] || default_dir=$here/reviewer-scenes
	[[ $eval_role != designer ]] || default_dir=$here/designer-scenes
	[[ $eval_role != implementer ]] || default_dir=$here/implementer-scenes
	[[ $eval_role != planner ]] || default_dir=$here/planner-scenes
	for dir in "$default_dir"/*/; do [[ -d $dir ]] && scene_list+=("$(basename "$dir")"); done
fi
((${#scene_list[@]})) || { echo "流す場面がありません" >&2; exit 1; }
for id in "${scene_list[@]}"; do
	sdir=$(scene_dir "$id")
	[[ -f $sdir/scene.md && -f $sdir/cli.json ]] || { echo "場面がありません: $id" >&2; exit 1; }
	scene_data=$("${helper[@]}" scene "$sdir/scene.md")
	while IFS= read -r role; do
		[[ " $template_roles " == *" $role "* ]] || { echo "未知の役です: $role ($id)" >&2; exit 1; }
	done < <(jq -r '.excluded_roles[]' <<<"$scene_data")
	for key in ci_monitor planner security_reviewer; do
		jq -e --arg key "$key" 'if has($key) then (.[$key] | type == "boolean") else true end' "$sdir/cli.json" >/dev/null || {
			echo "$key は真偽値で指定してください: $id" >&2; exit 1;
		}
	done
	jq -e 'if has("repositories") then (.repositories | type == "array" and all(.[]; type == "string" and test("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"))) else true end' "$sdir/cli.json" >/dev/null || {
		echo "repositories は OWNER/REPO の文字列の配列で指定してください: $id" >&2; exit 1;
	}
	# 原本の写し元と、場面が必要とする検証コマンドの見本を流す前に確認する
	kit_versions=old,new
	[[ -z $only ]] || kit_versions=$only
	"${helper[@]}" check-scene-files "$sdir/cli.json" "$root" "$baseline" "$kit_versions" || exit $?
done

# 役の実行の回数（場面の数 × --runs × 流す指示の数）。すべての役で、上限を超えるとき、何も流さずに止める。
# 本物のモデルを呼ぶ前、結果のディレクトリを作る前に数える。上限を超えて流すのは、人間が承認したときだけ
version_count=2
[[ -z $only ]] || version_count=1
# シェルの整数の桁あふれで上限をすり抜けないよう、計算と比較は Python の整数で行う。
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
	echo "役の実行が $run_count 回になり、上限の $run_limit 回を超えます。何も流しません" >&2
	echo "--scenes か --runs か --only で $run_limit 回以内に絞ってください。超えて流すには、人間に頼んで承認を得て、承認したコメントの ID を --over-limit で渡します" >&2
	exit 2
fi

# 結果の置き場所は、リポジトリの外の一時ディレクトリにする。リポジトリの根の AGENTS.md や、Multica の作業ディレクトリの
# CLAUDE.md と .claude/skills を、評価のリーダーが祖先として読むと、評価の入力が置き場所で変わるため。
if [[ -z $out ]]; then
	out=$(mktemp -d "${TMPDIR:-/tmp}/leader-eval.XXXXXX")
fi
mkdir -p "$out"
# エージェントが pwd で見るパスと、許可を照らすパスをそろえるため、シンボリックリンクを解く
out=$(cd "$out" && pwd -P)
# 評価で起動するコマンドは、ここで 1 回だけ絶対パスに解決し、同じ値を目印の確認と起動（run-all）の両方に使う。
# 解決は、評価の実行と同じ除外をした PATH で行う（leader_eval.py の resolve_agents）。名前では引き直さない
# プロセス置換を read で読むと、python3 が 3 行を出す前に終わったとき、何も出さずに止まる。いったん変数に受ける
agent_info=$(python3 -I -B "$here/leader_eval.py" agent-paths "$runtime" "$scorer") || { echo "評価のコマンドの解決（agent-paths）が失敗しました" >&2; exit 1; }
{
	IFS= read -r agent_path
	IFS= read -r scorer_path
	IFS= read -r agent_kind
} <<<"$agent_info" || { echo "評価のコマンドの解決（agent-paths）の出力が 3 行ではありません: $agent_info" >&2; exit 1; }
# 祖先に指示やスキルがあれば、どの場面も流さずに終わる。テストのスタブの claude は祖先を読まないので、
# 環境変数 LEADER_EVAL_SKIP_ANCESTOR_CHECK=1 で飛ばせる。ただし、解決した評価のコマンドと採点のコマンドの
# 先頭に目印（LEADER_EVAL_STUB_AGENT）があるスタブのときだけ。呼び出し元から継承しても、本物の CLI では確認を外せない
skip_ancestor_check=
if [[ ${LEADER_EVAL_SKIP_ANCESTOR_CHECK:-} == 1 && $agent_kind == stub ]]; then
	skip_ancestor_check=1
fi
if [[ -z $skip_ancestor_check ]]; then
	found=()
	while IFS= read -r path; do found+=("$path"); done < <(python3 -I -B "$here/leader_eval.py" ancestors "$out")
	if ((${#found[@]})); then
		echo "結果のディレクトリの祖先に、エージェントが読む指示やスキルがあります。評価の入力が変わるので、流しません: $out" >&2
		printf '  %s\n' "${found[@]}" >&2
		echo "別の場所を --out で指定するか、TMPDIR を変えてください" >&2
		exit 1
	fi
fi
[[ -n $agent_path && -n $scorer_path ]] || { echo "評価のコマンド（${runtime} と採点の ${scorer}）が PATH にありません" >&2; exit 1; }
# 採点のモデルと思考の深さ。codex は、作業ツリーの Codex の最上位の役の front matter の値にする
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
		# 最上位の役の場面は、流す系統の役（<runtime>-principal）を指す。場面の @PRINCIPAL_ID@・@PRINCIPAL_NAME@・
		# @PRINCIPAL_MENTION@ を、values.json のその役の値に置き換えた写しを流す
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
	# 流す側（run-all）は場面の置き場を 1 つしか受け取らないので、流す場面だけを 1 か所に並べる
	ln -sfn "$(scene_dir "$id")" "$out/scene-dirs/$id"
done
# 既定ではすべての役が有効。CLI 見本で false の ci_monitor・planner・security_reviewer と、場面の「外す役」を外す。
# repositories がある場面は、その一覧でも場面ごとの指示を描く。
# どの構成も両方のランタイムを使う。
# モデルと思考の深さだけは、評価するランタイムだけで展開した front matter から読む。
enabled=" $template_roles "
runtimes='["claude","codex"]'
export runtimes

# 指示を描き、作業ディレクトリに置く一式を作る。
prepare() { # $1=old|new
	local which=$1 dest="$out/instructions/$1" source_file scene=${2:-} enabled="$enabled" role values="$here/values.json" scene_cli=
	# 流す役の指示のファイル名。リーダーの評価は orchestrator.md、コードレビュアーの評価は code-reviewer.md、
	# 設計は designer.md、実装は claude-implementer.md、要件を決める役は planner.md
	local agent_file=orchestrator.md
	case $eval_role in
	code-reviewer) agent_file=code-reviewer.md ;;
	designer) agent_file=designer.md ;;
	implementer) agent_file=claude-implementer.md ;;
	planner) agent_file=planner.md ;;
	esac
	if [[ -n $scene ]]; then
		dest="$dest/scenes/$scene"
		scene_cli="$(scene_dir "$scene")/cli.json"
		if jq -e '.ci_monitor == false' "$scene_cli" >/dev/null; then enabled=${enabled/ ci-monitor / }; fi
		if jq -e '.planner == false' "$scene_cli" >/dev/null; then enabled=${enabled/ planner / }; fi
		if jq -e '.security_reviewer == false' "$scene_cli" >/dev/null; then enabled=${enabled/ security-reviewer / }; fi
		while IFS= read -r role; do
			enabled=${enabled/ $role / }
		done < <(jq -r '.excluded_roles[]' "$out/scenes/$scene.json")
	fi
	mkdir -p "$dest/skills"
	if [[ -n $scene ]] && jq -e 'has("repositories")' "$scene_cli" >/dev/null; then
		values="$dest/values.json"
		jq --slurpfile scene "$scene_cli" '.repositories = ($scene[0].repositories | map("`" + . + "`") | join("、"))' "$here/values.json" >"$values"
	fi
	if [[ $which == old ]]; then
		git -C "$root" rev-parse --verify --quiet "$baseline^{commit}" >/dev/null || { echo "baseline が見つかりません: $baseline" >&2; exit 1; }
		source_file="$dest/${agent_file%.md}.template.md"
		git -C "$root" show "$baseline:common/agents/$agent_file" >"$source_file"
		if [[ $old_skills == new ]]; then
			# 今の指示のリーダーが、新しい squad-handoff を読む組み合わせ（共存の確認）
			mkdir -p "$dest/skills/squad-handoff"
			cp -R "$root/common/skills/squad-handoff/." "$dest/skills/squad-handoff/"
		else
			# パイプにすると、macOS の tar が先に終わり、git archive が SIGPIPE で落ちることがあるので、ファイルに書いてから展開する。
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
	# 前置きの Agent Identity は、流す役のものにする
	if [[ $eval_role == principal ]]; then
		sed "s/{{agent\.orchestrator\./{{agent.$runtime-principal./g" "$dest/brief.md" >"$dest/brief.principal.md"
		mv "$dest/brief.principal.md" "$dest/brief.md"
	elif [[ -n $compare_role ]]; then
		# 前置きの役のキー。実装は claude-implementer、ほかは役の名前と同じ
		brief_key=$eval_role
		[[ $eval_role != implementer ]] || brief_key=claude-implementer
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
		if jq -e '.ci_monitor == false or .planner == false or .security_reviewer == false or has("repositories")' "$(scene_dir "$id")/cli.json" >/dev/null ||
			jq -e '.excluded_roles | length > 0' "$out/scenes/$id.json" >/dev/null; then prepare "$which" "$id"; fi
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
		# 新旧で front matter のモデルが違うときに、並べて読めるようにする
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
# 基準のコミット・採点の系統・回数を、毎回、結果の先頭に残す。承認を得て上限を超えたことと、同じ系統で採点したことは、その下に足す
summary_head=("基準のコミット: $baseline ($(git -C "$root" rev-parse --short "$baseline^{commit}" 2>/dev/null || echo なし))。採点の系統: ${scorer}。回数: 役の実行 $run_count 回（上限 $run_limit 回）")
if [[ -n $over_limit && $exceeds_limit == 1 ]]; then
	summary_head+=("上限を超えて流した: 役の実行 $run_count 回（上限 $run_limit 回）。承認したコメントの ID: $over_limit")
fi
if [[ -n $same_scorer ]]; then
	summary_head+=("同じ系統で採点した: 採点の系統: ${scorer}。承認したコメントの ID: $same_scorer")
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
