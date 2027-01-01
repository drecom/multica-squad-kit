#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")" && pwd)
die() { printf 'エラー: %s\n' "$*" >&2; exit 1; }
usage='使い方: bash setup.sh [--extension <拡張のディレクトリ>] [--no-checkout] [--skill-only]、または bash setup.sh --update [--no-checkout]（--update は保存済みの答えを使う。引数なしは全項目を答え直す。ほかの値は質問に答えて入力する）'
extension_option=''
checkout_option=yes
skill_only=no
saved_option=no
while [[ $# -gt 0 ]]; do
	case $1 in
	--extension) [[ $# -ge 2 && -n $2 && -z $extension_option ]] || die "$usage"; extension_option=$2; shift 2 ;;
	--extension=*) [[ -n ${1#--extension=} && -z $extension_option ]] || die "$usage"; extension_option=${1#--extension=}; shift ;;
	--no-checkout) [[ $checkout_option == yes ]] || die "$usage"; checkout_option=no; shift ;;
	--skill-only) [[ $skill_only == no ]] || die "$usage"; skill_only=yes; shift ;;
	--update) [[ $saved_option == no ]] || die "$usage"; saved_option=yes; shift ;;
	*) die "$usage" ;;
	esac
done
[[ $skill_only == no || -z $extension_option ]] || die "$usage"
[[ $saved_option == no || -z $extension_option ]] || die "$usage"
[[ $skill_only == no || $saved_option == no ]] || die "$usage"
[[ -z $extension_option || $extension_option == /* ]] || extension_option=$PWD/$extension_option
case $(uname -s) in
Darwin | Linux) ;;
*) die '対応する OS は macOS と Linux です。この OS は対象外です。何も変更していません。' ;;
esac
for tool in find sort shasum; do
	command -v "$tool" >/dev/null || die "$tool がありません。manual.md の「受け取る人の準備」に従って導入してください。Ubuntu では sudo apt-get install coreutils findutils libdigest-sha-perl、macOS では標準の道具と PATH を確認してください。何も変更していません。"
done
use_latest_tag() {
	local checked=${SQUAD_KIT_TAG_CHECKED_OUT:-} tag target pass=()
	unset SQUAD_KIT_TAG_CHECKED_OUT
	[[ $checkout_option == yes && -e $root/.git && -z $checked ]] || return 0
	command -v git >/dev/null || die 'git がありません。manual.md の「受け取る人の準備」に従って導入してください。何も変更していません。'
	git -C "$root" fetch --quiet --tags origin || die 'origin からタグを取れません。ネットワークと git remote -v の origin を確認して、再実行してください。何も変更していません。'
	tag=$(git -C "$root" tag --list 'v*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -n 1) || true
	[[ -n $tag ]] || die 'origin にリリースのタグがありません。何も変更していません。'
	target=$(git -C "$root" rev-parse --verify --quiet "refs/tags/$tag^{commit}") || die "タグ $tag を読めません。何も変更していません。"
	[[ $(git -C "$root" rev-parse HEAD) != "$target" ]] || return 0
	[[ -z $(git -C "$root" status --porcelain --untracked-files=no) ]] || die "原本に未コミットの変更があるので、最新のタグ $tag を取り出せません。変更を退避するか捨てて再実行するか、今のバージョンのまま実行するなら --no-checkout を付けてください。何も変更していません。"
	git -C "$root" -c advice.detachedHead=false checkout --quiet --detach "$target" || die "タグ $tag を取り出せません。git status で原本の状態を確認してください。"
	printf '最新のタグ %s を取り出しました。そのバージョンで再実行します。\n' "$tag" >&2
	export SQUAD_KIT_TAG_CHECKED_OUT=$tag
	if [[ -n $extension_option ]]; then pass+=(--extension "$extension_option"); fi
	if [[ $saved_option == yes ]]; then pass+=(--update); fi
	if [[ $skill_only == yes ]]; then pass+=(--skill-only); fi
	exec "$BASH" "$root/setup.sh" ${pass[@]+"${pass[@]}"}
}
use_latest_tag
cd "$root"
damaged() { die "原本のファイルが不足しているか改変されています。$* 原本を取り直して、実行してください。"; }
[[ -f MANIFEST && ! -L MANIFEST ]] || damaged 'MANIFEST がありません。'
listed=''
while IFS= read -r line || [[ -n $line ]]; do
	[[ ${line:0:64} =~ ^[0-9a-f]{64}$ && ${line:64:2} == '  ' ]] || damaged 'MANIFEST の書式が不正です。'
	file=${line:66}
	[[ $file == ./* && $file != *$'\r'* && $file != ./MANIFEST && $file != ./tmp/* ]] || damaged 'MANIFEST のファイル名が不正です。'
	case /${file#./}/ in */../*|*/./*) damaged 'MANIFEST に範囲外のパスがあります。' ;; esac
	[[ -f $file && ! -L $file ]] || damaged "ファイルがありません: $file"
	listed+="$file"$'\n'
done <MANIFEST
[[ -n $listed ]] || damaged 'MANIFEST が空です。'
[[ -z $(find . \( -path ./.git -o -path ./tmp \) -prune -o -type l -print) ]] || damaged 'シンボリックリンクがあります。'
actual=$(find . \( -path ./.git -o -path ./tmp \) -prune -o -type f ! -path ./MANIFEST -print | LC_ALL=C sort)
expected=$(printf '%s' "$listed" | LC_ALL=C sort)
[[ $actual == "$expected" ]] || damaged 'MANIFEST とファイルの一覧が違います。'
shasum -a 256 -c MANIFEST >/dev/null || damaged 'ファイルの内容が違います。'
source "$root/lib/ui.sh"
source "$root/lib/check.sh"
source "$root/lib/questions.sh"
source "$root/lib/answers.sh"
source "$root/lib/saved-answers.sh"
source "$root/lib/host.sh"
source "$root/lib/workspace.sh"
source "$root/lib/render.sh"
source "$root/lib/project.sh"
source "$root/lib/setup-issues.sh"
source "$root/lib/project-changes.sh"
source "$root/lib/installation.sh"
source "$root/lib/squad.sh"
source "$root/lib/autopilots.sh"
source "$root/lib/extensions.sh"
source "$root/lib/autopilot-targets.sh"
source "$root/lib/version.sh"
setup_cleanup_enabled=yes
setup_cleanup() {
	local result=$?
	ui_steps_cleanup
	[[ -z ${extension_work:-} ]] || rm -rf -- "$extension_work"
	[[ -z ${workspace_result_file:-} ]] || rm -f -- "$workspace_result_file"
	return "$result"
}
trap setup_cleanup EXIT
ui_init
die() { ui_phase_fail; ui_error "$*"; exit 1; }
place_version_skill() {
	local mode=$1 version=${kit_version:-$(cat "$root/VERSION")} place_status=0
	workspace_place_skill "$version" || place_status=$?
	case $place_status in
	0) ;;
	10) die '共通スキルのバージョンを置けませんでした。同じ名前のスキルの中身か取り込み元が原本と違い、別の人が作ったものです。何も変更していません。作った人かワークスペースの管理者に確認してください。' ;;
	11)
		if [[ $mode == skill-only ]]; then
			die '共通スキルのバージョンを作る権限がありません。何も変更していません。ワークスペースのオーナーか管理者の権限で実行してください。'
		fi
		request_skill_place "$version"
		die '共通スキルのバージョンを作る権限がありません。何も変更していません。ワークスペースのオーナーか管理者にバージョンを置いてもらい、置かれたあとにセットアップを再実行してください。'
		;;
	12) die '共通スキルのバージョンが原本と一致しませんでした。何も変更していません。時間を空けて再実行してください。' ;;
	*) exit 1 ;;
	esac
}
run_skill_only() {
	local skill_name
	question_titles=ワークスペース
	if [[ ${question_offset:-0} == 1 ]]; then question_titles=$(printf 'サーバーの URL\nワークスペース'); fi
	question_total=$(grep -c "" <<<"$question_titles")
	choose_workspace
	printf '\n' >&2
	ui_steps_begin err 2 '共通スキルのバージョン'
	mkdir -p "$root/tmp" || die '作業用の置き場を作れませんでした。'
	ui_steps_notice_file=$(mktemp "$root/tmp/notices.XXXXXX") || die '作業用の置き場を作れませんでした。'
	workspace_result_file=$(mktemp "$root/tmp/workspace-result.XXXXXX") || die '作業用の置き場を作れませんでした。'
	ui_phase_start 1
	place_version_skill skill-only
	skill_name=$(workspace_version_skill_name "$kit_version")
	ui_phase_done "$skill_name"
	ui_complete err '共通スキルのバージョンを置きました' "$skill_name"
	ui_line err description '止まっているメンバーに、セットアップを再実行するよう伝えてください。このバージョンのスキルのほかには何も書いていません。'
}
check_tools
if [[ $saved_option == yes ]]; then
	saved_answers_choose
	saved_answers_extension
	check_login
	check_update
	saved_answers_resolve
else
	choose_extension
	choose_server
	check_login
	if [[ $skill_only == yes ]]; then
		run_skill_only
		exit 0
	fi
	check_update
	ask_questions
fi
readonly selected_project_id=$project_id
resolve_link_repositories
check_autopilot_targets
if [[ ${improve_loop:-off} == local && -n $selected_project_id ]]; then check_old_sweeps "$selected_project_id"; fi
load_extension_inventory
if [[ $saved_option == yes ]]; then saved_answers_show; fi
resolve_lesson_squad "$selected_project_id"
confirm_answers
printf '\n' >&2
ui_steps_begin err 2 '共通スキルのバージョン' 'ホストを準備' '共通のラベルとスキル' 'プロジェクトとリポジトリ' 'エージェントの ID' 'スクワッド' '指示とスキル' 'エージェントを設定' 'エージェントを公開' 'スクワッドのメンバー' 'オートパイロット' '導入の確認' 'タスクの起票'
mkdir -p "$root/tmp" || die '作業用の置き場を作れませんでした。'
ui_steps_notice_file=$(mktemp "$root/tmp/notices.XXXXXX") || die '作業用の置き場を作れませんでした。'
workspace_result_file=$(mktemp "$root/tmp/workspace-result.XXXXXX") || die '作業用の置き場を作れませんでした。'
ui_phase_start 1
if [[ -n $selected_project_id ]]; then
	recheck_selected_project "$selected_project_id"
	host_check_project_targets "$selected_project_id"
	recheck_selected_project "$selected_project_id"
fi
recheck_lesson_squad "$selected_project_id"
save_answers
place_version_skill normal
ui_phase_done "$(workspace_version_skill_name "${kit_version:-$(cat "$root/VERSION")}")"
ui_phase_start 2
prepare_host
ui_phase_done "$(host_gate_summary)"
project_replace_pc_roles
ui_phase_start 3
prepare_workspace
ui_phase_done
prepare_project "$selected_project_id"
save_extension_inventory
record_installed_version
workspace_cleanup_skills "${kit_version:-$(cat "$root/VERSION")}" || :
