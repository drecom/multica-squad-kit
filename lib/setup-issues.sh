setup_issue_error() { printf '%s\n' "$*" >&2; return 1; }

setup_issue_description() {
	jq -r --arg repository "$2" --arg manual_url "$3" --argjson targets "$4" --arg version "${5:-}" '
		.body | split("{{repository}}") | join($repository) | split("{{version}}") | join($version) | split("{{manual_url}}") | join($manual_url) |
		split("{{targets}}") | join($targets|map("- "+.)|join("\n"))
	' <<<"$1"
}

setup_issue_list() {
	local kind=$1
	setup_issue_read "${kind:+squad_kit_task=$kind}" --project "$project_id"
}

setup_issue_read() {
	local metadata=$1 page count offset=0 issues='[]'
	local -a filter=()
	shift
	[[ -z $metadata ]] || filter=(--metadata "$metadata")
	while :; do
		page=$(mc issue list ${@+"$@"} ${filter[@]+"${filter[@]}"} --limit 100 --offset "$offset" --output json) || { setup_issue_error '起票済みのタスクを読めませんでした。'; return 1; }
		jq -e '(.issues|type=="array") and all(.issues[];
			(.id|type=="string" and length>0) and (.identifier|type=="string" and length>0) and
			(.title|type=="string") and (.status|type=="string") and
			((.metadata // {})|type=="object") and ((.labels // [])|type=="array"))
		' >/dev/null <<<"$page" || { setup_issue_error 'タスク一覧の応答が不正です。'; return 1; }
		count=$(jq '.issues|length' <<<"$page")
		[[ $count != 0 ]] || break
		issues=$(printf '%s\n%s\n' "$issues" "$page" | jq -sce '.[0]+.[1].issues | if (map(.id)|unique|length)==length then . else error("重複したページ") end') || { setup_issue_error 'タスク一覧のページが重複しています。'; return 1; }
		offset=$((offset+count))
	done
	printf '%s\n' "$issues"
}

setup_issue_finish() {
	local issue=$1 label_id=$2 final_status=$3 repository=$4 id status
	id=$(jq -r '.id' <<<"$issue")
	status=$(jq -r '.status_category // .status' <<<"$issue")
	if [[ -n $repository && $(jq -r '.metadata.repository // empty' <<<"$issue") != "$repository" ]]; then
		mc issue metadata set "$id" --key repository --value "$repository" --type string >/dev/null || return 1
	fi
	if ! jq -e --arg id "$label_id" 'any(.labels[]?; .id==$id)' >/dev/null <<<"$issue"; then
		mc issue label add "$id" "$label_id" >/dev/null || return 1
	fi
	case $status in done|cancelled) return 0 ;; esac
	if [[ $(jq -r '.status' <<<"$issue") == backlog && $final_status != backlog ]]; then
		mc issue status "$id" "$final_status" >/dev/null || return 1
	fi
}

setup_issue_permission_found() {
	local id comments
	case $(jq -r '.status_category // .status' <<<"$1") in
		done|cancelled) printf '%s\n' true; return ;;
	esac
	id=$(jq -r '.id' <<<"$1")
	if ! comments=$(mc issue comment list "$id" --roots-only --compact --output json 2>/dev/null); then
		printf '%s\n' '"unread"'
		return
	fi
	jq -cs --arg line "検証の下書きの許可: タスク $id 作業先 $2 プロジェクト $project_id" '
		if length!=1 or (.[0]|type)!="array" then "unread"
		else .[0] | any(.[] | objects | .content | strings; split("\n") | .[0]=="/note" and .[1]==$line)
		end
	' 2>/dev/null <<<"$comments" || printf '%s\n' '"unread"'
}

ensure_setup_issue() (
	umask 077
	local kind=$1 targets=$2 assignee=$3 repository=${4:-} definition title final_status label_id
	local issues covered missing issue id result rows='[]' work manual_url stored_targets additional permission former
	[[ -n $assignee ]] || { setup_issue_error 'タスクの担当 ID がありません。'; return 1; }
	targets=$(jq -ce 'select(type=="array" and length>0 and all(.[]; type=="string" and length>0)) | unique' <<<"$targets") || { setup_issue_error 'タスクの対象が不正です。'; return 1; }
	definition=$(jq -ce --arg kind "$kind" '.[$kind] | select(type=="object")' "$root/common/setup-issues.json") || { setup_issue_error 'タスクの種類が定義にありません。'; return 1; }
	if [[ -z $repository ]] && jq -e '.title|contains("{{repository}}")' >/dev/null <<<"$definition"; then
		setup_issue_error 'タスクのリポジトリがありません。'; return 1
	fi
	case $(jq -r '.assignee' <<<"$definition") in squad) final_status=backlog ;; actor) final_status=todo ;; *) setup_issue_error 'タスクの担当の定義が不正です。'; return 1 ;; esac
	manual_url="https://github.com/drecom/multica-squad-kit/blob/${kit_version:-$(cat "$root/VERSION")}/manual.md"
	title=$(jq -r --arg repository "$repository" '.title | split("{{repository}}") | join($repository)' <<<"$definition") || return 1
	issues=$(setup_issue_list "$kind") || return 1
	issues=$(jq -ce --arg kind "$kind" 'map(select(.metadata.squad_kit_task==$kind) |
		.metadata.squad_kit_targets as $raw |
		(if ($raw|type)=="string" then ($raw|fromjson) else error("対象のマークが不正") end) as $targets |
		if ($targets|type=="array" and length>0 and all(.[]; type=="string" and length>0))
		then .+{kit_targets:$targets} else error("対象のマークが不正") end)
	' <<<"$issues") || { setup_issue_error '起票済みのタスクの対象のマークが不正です。'; return 1; }
	covered=$(jq -c '[.[].kit_targets[]]|unique' <<<"$issues")
	missing=$(jq -c --argjson covered "$covered" '.-$covered' <<<"$targets")
	result=$(mc label list --resource-type issue --output json) || { setup_issue_error 'タスクのラベルを読めませんでした。'; return 1; }
	label_id=$(jq -er --arg name "$(jq -r '.label' <<<"$definition")" '[.[] | select(.name==$name)] | select(length==1) | .[0].id | select(type=="string" and length>0)' <<<"$result") || { setup_issue_error 'タスクのラベルを一つに決められません。'; return 1; }
	while IFS= read -r issue; do
		setup_issue_finish "$issue" "$label_id" "$final_status" "$repository" || { setup_issue_error '既存のタスクの起票を仕上げられませんでした。'; return 1; }
		permission=true
		if jq -e '.permission_record == true' >/dev/null <<<"$definition"; then
			permission=$(setup_issue_permission_found "$issue" "$repository")
		fi
		rows=$(printf '%s\n%s\n%s\n' "$rows" "$issue" "$targets" | jq -sc --argjson permission "$permission" '. as [$rows,$issue,$targets] | $rows+[$issue | {id,identifier,title,action:"existing",permission:$permission,targets:(.kit_targets- (.kit_targets-$targets))}]') || return 1
	done < <(jq -c --argjson targets "$targets" '.[] | select((.kit_targets- (.kit_targets-$targets))|length>0)' <<<"$issues")
	if [[ $(jq length <<<"$missing") == 0 ]]; then printf '%s\n' "$rows"; return 0; fi
	issues=$(setup_issue_list '') || return 1
	former=$(jq -r --arg title "$title" '.[$title] // empty' "${BASH_SOURCE[0]%/*}/renamed-titles.json") || { setup_issue_error '前の名前の一覧を読めませんでした。'; return 1; }
	result=$(jq -c --arg title "$title" --arg former "$former" '[.[] | select((.title==$title or .title==$former) and .metadata.squad_kit_task==null)]' <<<"$issues")
	[[ $(jq length <<<"$result") -le 1 ]] || { setup_issue_error 'マークのない同じタイトルのタスクが複数あります。'; return 1; }
	issue=$(jq -c '.[0] // empty' <<<"$result")
	local action=existing
	mkdir -p "$root/tmp" || return 1
	work=$(mktemp -d "$root/tmp/setup-issue.XXXXXX") || return 1
	trap 'rm -rf -- "$work"' EXIT
	if [[ -z $issue ]]; then
		setup_issue_description "$definition" "$repository" "$manual_url" "$missing" >"$work/description" || return 1
		issue=$(mc issue create --title "$title" --description-file "$work/description" --project "$project_id" --assignee-id "$assignee" --status backlog --allow-duplicate --output json) || { setup_issue_error 'タスクを作れませんでした。'; return 1; }
		action=created
	fi
	id=$(jq -er 'select((.identifier|type=="string" and length>0) and (.status|type=="string")) | .id | select(type=="string" and length>0)' <<<"$issue") || { setup_issue_error 'タスク作成・採用の応答が不正です。'; return 1; }
	stored_targets=$(jq -ce --argjson missing "$missing" '
		(.metadata.squad_kit_targets // "[]" | fromjson) as $stored |
		if ($stored|type=="array" and all(.[]; type=="string" and length>0)) then ($stored+$missing|unique) else error("対象のマークが不正") end
	' <<<"$issue") || { setup_issue_error '採用するタスクの対象のマークが不正です。'; return 1; }
	additional=$(jq -c --argjson missing "$missing" '$missing-(.metadata.squad_kit_targets // "[]" | fromjson)' <<<"$issue") || return 1
	if [[ $action == existing && $(jq length <<<"$additional") != 0 ]] && jq -e '.body|contains("{{targets}}")' >/dev/null <<<"$definition"; then
		result=$(mc issue get "$id" --output json) || { setup_issue_error '採用するタスクの本文を読めませんでした。'; return 1; }
		jq -e --arg id "$id" '.id==$id and (.description==null or (.description|type=="string"))' >/dev/null <<<"$result" || { setup_issue_error '採用するタスクの本文の応答が不正です。'; return 1; }
		setup_issue_description "$definition" "$repository" "$manual_url" "$additional" >"$work/addition" || return 1
		if ! jq -e --rawfile addition "$work/addition" '(.description // "") | contains($addition|rtrimstr("\n"))' >/dev/null <<<"$result"; then
			jq -r --rawfile addition "$work/addition" '(.description // "") + "\n\n" + ($addition|rtrimstr("\n"))' <<<"$result" >"$work/description" || return 1
			mc issue update "$id" --description-file "$work/description" >/dev/null || { setup_issue_error '採用するタスクに対象の作業を追記できませんでした。'; return 1; }
		fi
	fi
	mc issue metadata set "$id" --key squad_kit_targets --value "$stored_targets" --type string >/dev/null || { setup_issue_error 'タスクの対象のマークを書けませんでした。'; return 1; }
	if [[ -n $repository ]]; then
		mc issue metadata set "$id" --key repository --value "$repository" --type string >/dev/null || { setup_issue_error 'タスクのリポジトリのマークを書けませんでした。'; return 1; }
	fi
	mc issue metadata set "$id" --key squad_kit_task --value "$kind" --type string >/dev/null || { setup_issue_error 'タスクの種類のマークを書けませんでした。'; return 1; }
	issue=$(jq -c --arg repository "$repository" '.metadata.repository=$repository' <<<"$issue") || return 1
	setup_issue_finish "$issue" "$label_id" "$final_status" "$repository" || { setup_issue_error 'タスクのラベル・状態を書けませんでした。'; return 1; }
	if [[ $action == created ]] && jq -e '.permission_record == true' >/dev/null <<<"$definition"; then
		if ! printf '/note\n検証の下書きの許可: タスク %s 作業先 %s プロジェクト %s\n' "$id" "$repository" "$project_id" >"$work/permission" ||
			! mc issue comment add "$id" --content-file "$work/permission" --output json >/dev/null; then
			setup_issue_error '検証の下書きの許可を記録できませんでした。'
			return 1
		fi
	fi
	permission=true
	if [[ $action == existing ]] && jq -e '.permission_record == true' >/dev/null <<<"$definition"; then
		permission=$(setup_issue_permission_found "$issue" "$repository")
	fi
	printf '%s\n%s\n%s\n' "$rows" "$issue" "$stored_targets" | jq -sc --arg action "$action" --argjson permission "$permission" '. as [$rows,$issue,$targets] | $rows+[$issue | {id,identifier,title,action:$action,permission:$permission,targets:$targets}]'
)

ensure_skill_place_issue() (
	umask 077
	local version=$1 assignee=$2 definition title label_id result issue id work action
	local -a scope=()
	[[ -n $assignee ]] || { setup_issue_error 'タスクの担当 ID がありません。'; return 1; }
	definition=$(jq -ce '.["handoff-skill-place"] | select(type=="object")' "$root/common/setup-issues.json") || { setup_issue_error 'タスクの種類が定義にありません。'; return 1; }
	title=$(jq -r --arg version "$version" '.title | split("{{version}}") | join($version)' <<<"$definition") || return 1
	result=$(setup_issue_read "squad_skill_place=$version") || return 1
	issue=$(jq -c --arg version "$version" '[.[] | select(.metadata.squad_skill_place==$version)][0] // empty' <<<"$result") || return 1
	if [[ -n $issue && $(jq -r '.status' <<<"$issue") != backlog ]]; then
		jq -c '[{id,identifier,title,action:"existing"}]' <<<"$issue"
		return 0
	fi
	if [[ -z $issue ]]; then
		result=$(setup_issue_read '') || return 1
		result=$(jq -c --arg title "$title" '[.[] | select(.title==$title and .metadata.squad_kit_task==null and .metadata.squad_skill_place==null)]' <<<"$result") || return 1
		[[ $(jq length <<<"$result") -le 1 ]] || { setup_issue_error 'マークのない同じタイトルのタスクが複数あります。'; return 1; }
		issue=$(jq -c '.[0] // empty' <<<"$result")
	fi
	result=$(mc label list --resource-type issue --output json) || { setup_issue_error 'タスクのラベルを読めませんでした。'; return 1; }
	label_id=$(jq -er --arg name "$(jq -r '.label' <<<"$definition")" '[.[] | select(.name==$name)] | select(length==1) | .[0].id | select(type=="string" and length>0)' <<<"$result") || { setup_issue_error 'タスクのラベルを一つに決められません。'; return 1; }
	action=existing
	if [[ -z $issue ]]; then
		[[ -z ${project_id:-} ]] || scope=(--project "$project_id")
		mkdir -p "$root/tmp" || return 1
		work=$(mktemp -d "$root/tmp/setup-issue.XXXXXX") || return 1
		trap 'rm -rf -- "$work"' EXIT
		setup_issue_description "$definition" '' '' '[]' "$version" >"$work/description" || return 1
		issue=$(mc issue create --title "$title" --description-file "$work/description" ${scope[@]+"${scope[@]}"} --assignee-id "$assignee" --status backlog --allow-duplicate --output json) || { setup_issue_error 'タスクを作れませんでした。'; return 1; }
		action=created
	fi
	id=$(jq -er 'select((.identifier|type=="string" and length>0) and (.status|type=="string")) | .id | select(type=="string" and length>0)' <<<"$issue") || { setup_issue_error 'タスク作成・採用の応答が不正です。'; return 1; }
	mc issue metadata set "$id" --key squad_skill_place --value "$version" --type string >/dev/null || { setup_issue_error 'タスクのバージョンのマークを書けませんでした。'; return 1; }
	mc issue metadata set "$id" --key squad_kit_task --value handoff-skill-place --type string >/dev/null || { setup_issue_error 'タスクの種類のマークを書けませんでした。'; return 1; }
	if ! jq -e --arg id "$label_id" 'any(.labels[]?; .id==$id)' >/dev/null <<<"$issue"; then
		mc issue label add "$id" "$label_id" >/dev/null || { setup_issue_error 'タスクのラベルを書けませんでした。'; return 1; }
	fi
	mc issue status "$id" todo >/dev/null || { setup_issue_error 'タスクの状態を書けませんでした。'; return 1; }
	printf '%s\n' "$issue" | jq -c --arg action "$action" '[{id,identifier,title,action:$action}]'
)
