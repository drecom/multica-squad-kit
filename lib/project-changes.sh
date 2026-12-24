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
