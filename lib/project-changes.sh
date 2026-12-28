project_verify_repositories() {
	jq -c 'reduce (.content|split("\n")[]) as $line ({code:false,repositories:[]};
		if ($line|test("^(```|~~~)")) then .code=(.code|not)
		elif .code then .
		else .repositories += [$line | capture("^## `(?<repository>[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9_.-]+)`\\r?$")? | .repository | ascii_downcase] end)
		| .repositories | unique' <<<"$1"
}

prepare_project_change_issues() {
	local target repo selected changes
	if [[ $(jq length <<<"${setup_removed_targets:-[]}") != 0 ]]; then
		queue_project_issue removed-roles "$setup_removed_targets" "$host_owner_id"
	fi
	if [[ ${project_previous_repositories:-null} != null ]]; then
		selected=$(jq -c '[.[].repository]|unique' <<<"$selected_repositories")
		changes=$(jq -nc --argjson before "$project_previous_repositories" --argjson after "$selected" '
			[($after-$before)[]|"added:"+.] + [($before-$after)[]|"removed:"+.]')
		while IFS= read -r target; do
			repo=${target#*:}
			queue_project_issue repository-change "$(jq -nc --arg target "$target" '[$target]')" "$host_owner_id" "$repo"
		done < <(jq -r '.[]' <<<"$changes")
	fi
}

request_skill_place() {
	local version=$1 profile people actor='' assignee='' rows row error_file
	ui_phase_fail
	profile=$(mc user profile get --output json 2>/dev/null) || profile=''
	actor=$(jq -r '.id // empty' <<<"$profile" 2>/dev/null) || actor=''
	people=$(mc workspace member list --output json 2>/dev/null) || people='[]'
	assignee=$(jq -r '([.[] | select(.role=="owner")] + [.[] | select(.role=="admin")])[0].user_id // empty' <<<"$people" 2>/dev/null) || assignee=''
	[[ -n $assignee ]] || assignee=$actor
	mkdir -p "$root/tmp" || return 0
	error_file=$(mktemp "$root/tmp/skill-place.XXXXXX") || return 0
	if rows=$(ui_color_err=no; ensure_skill_place_issue "$version" "$assignee" 2>"$error_file"); then
		row=$(jq -c '.[0]' <<<"$rows")
		if [[ $(jq -r '.action' <<<"$row") == created ]]; then
			ui_mark err add "$(jq -r '.identifier' <<<"$row")  $(jq -r '.title' <<<"$row")"
		else
			ui_mark err keep "$(jq -r '.identifier' <<<"$row")  $(jq -r '.title' <<<"$row")"
		fi
	else
		ui_mark err fail "共通スキルのバージョン ${version} を置くタスク" "$(tail -n 1 "$error_file")"
	fi
	rm -f -- "$error_file"
	return 0
}
