check_autopilot_targets() {
	local targets=$root/extension-autopilot-targets.json problems
	[[ -f $targets ]] || return 0
	problems=$(jq -r --argjson repos "$repositories" '
		($repos | map(.repository | ascii_downcase)) as $selected |
		to_entries[] | .key as $name | (.value | keys_unsorted[]) as $repo |
		select($selected | index($repo) == null) |
		"autopilot-targets.json: \($name) \($repo): セットアップで選んでいないリポジトリです"
	' "$targets") || die 'autopilot-targets.json を読めません。何も登録していません。'
	[[ -z $problems ]] || { printf '%s\n' "$problems" >&2; die '拡張の確認に失敗しました。何も登録していません。'; }
}
