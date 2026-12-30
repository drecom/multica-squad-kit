saved_answers_stop() {
	local line
	ui_phase_fail
	ui_error "$1"
	shift
	for line; do ui_line err default "  $line"; done
	exit 1
}
saved_answers_stop_unrecorded() {
	saved_answers_stop 'この導入先は、拡張を使うかの記録がありません。' \
		'このバージョンで一度、引数なしで実行してください。拡張を使う導入先は `--extension <拡張のディレクトリ>` を付けます。次からは `--update` で使えます。'
}
saved_answers_scan() {
	local file loaded server entries='[]' entry
	saved_skipped=0
	for file in "$state_root"/*/*.json; do
		[[ -e $file || -L $file ]] || continue
		[[ $file != *.extensions.json ]] || continue
		if [[ ! -f $file || -L $file || ! -O $file ]] || ! loaded=$(load_answers "$file" 2>/dev/null); then
			saved_skipped=$((saved_skipped + 1))
			continue
		fi
		if [[ ${file%/*} != "$state_root/$(jq -r '.workspace_id' <<<"$loaded")" || ${file##*/} != "$(jq -r '.project_key' <<<"$loaded").json" ]]; then
			saved_skipped=$((saved_skipped + 1))
			continue
		fi
		server=$(jq -r '.server_url' <<<"$loaded")
		server=${server%/}
		if [[ $1 == filtered && -n $server_url ]]; then
			[[ $server == "$server_url" ]] || continue
		else
			valid_server "$server" || continue
		fi
		entry=$(jq -c --arg file "$file" --arg server "$server" '{file:$file,server_url:$server,workspace_id,workspace_name,project_name,project_key,member_key}' <<<"$loaded")
		entries=$(jq -c --argjson entry "$entry" '. + [$entry]' <<<"$entries")
	done
	saved_candidates=$(jq -c 'sort_by([.workspace_name,.project_name,.project_key,.member_key])' <<<"$entries")
}
saved_answers_drop_missing() {
	saved_missing=$(jq -c --argjson workspaces "$saved_workspaces" --arg server "$server_url" '
		map(select(.server_url==$server and (.workspace_id as $id | any($workspaces[]; .id==$id) | not)))' <<<"$saved_candidates")
	saved_candidates=$(jq -c --argjson missing "$saved_missing" '. - $missing' <<<"$saved_candidates")
}
saved_answers_candidates() {
	local line
	saved_answers_scan filtered
	if ((saved_skipped > 0)); then
		ui_warning "保存済みの答えのうち ${saved_skipped} 件は、持ち主・形・置き場所が合わないため候補に出していません。"
	fi
	[[ -n $server_url && $saved_candidates != '[]' ]] || return 0
	saved_workspaces=$(read_list ワークスペース workspace list </dev/null 2>/dev/null) || return 0
	saved_answers_drop_missing
	[[ $saved_missing != '[]' ]] || return 0
	ui_warning "保存済みの答えのうち $(jq length <<<"$saved_missing") 件は、ワークスペースが今の一覧にないため候補に出していません。"
	jq -r '.[]|"    \(.project_name)（\(.workspace_name)）  \(.file)"' <<<"$saved_missing" | while IFS= read -r line; do ui_line err default "$line"; done
	ui_line err description '  削除したワークスペースなら、このファイルを消すと警告も出なくなります。'
}
saved_answers_choose() {
	local count index entry version text items='[]' dots=$question_dots
	question_server_checked=no
	read_server_setting
	saved_answers_candidates
	count=$(jq length <<<"$saved_candidates")
	if ((count == 0)); then
		saved_answers_stop '使える保存済みの答えがありません。' \
			'引数なしの実行（`bash setup.sh`、または 1 行のコマンドを引数なしで）で、答えを保存してください。'
	fi
	index=0
	while ((index < count)); do
		entry=$(jq -c --argjson i "$index" '.[$i]' <<<"$saved_candidates")
		index=$((index + 1))
		version=$(target_installed_version "$(jq -r '.file' <<<"$entry")") || version='記録なし'
		text=$(jq -r --arg version "$version" --arg configured "$server_url" '"\(.project_name)（\(.workspace_name)）\n  プロジェクトの区別 \(.project_key)  メンバーの区別 \(.member_key)\n  導入済みのバージョン \($version)" + (if $configured=="" then "\n  サーバー \(.server_url)" else "" end)' <<<"$entry")
		items=$(jq -c --arg text "$text" '. + [$text]' <<<"$items")
	done
	question_number=0; question_offset=0; question_title_width=; question_titles='導入先'; question_total=1; question_dots=0
	question_begin '導入先' '保存済みの答えから、導入し直す先を選びます。' '1（一覧の番号）'
	question_items=$items
	while :; do
		pick_numbers '' no
		if [[ $(jq length <<<"$picked_numbers") == 1 ]]; then break; fi
		question_reject '導入先は一つの番号だけを選んでください。'
	done
	entry=$(jq -c --argjson i "$(jq -r '.[0]' <<<"$picked_numbers")" '.[$i-1]' <<<"$saved_candidates")
	answers_file=$(jq -r '.file' <<<"$entry")
	saved_loaded=$(load_answers "$answers_file")
	question_answer "$(jq -r '"\(.project_name)（\(.workspace_name)）"' <<<"$entry")"
	question_dots=$dots; question_title_width=; question_titles=$question_order; question_total=$(grep -c "" <<<"$question_titles")
	server_url=$(jq -r '.server_url' <<<"$entry")
	workspace_id=$(jq -r '.workspace_id' <<<"$saved_loaded")
	workspace_name=$(jq -r '.workspace_name' <<<"$saved_loaded")
	project_id=$(jq -r '.project_id' <<<"$saved_loaded")
	project_name=$(jq -r '.project_name' <<<"$saved_loaded")
	project_key=$(jq -r '.project_key' <<<"$saved_loaded")
	member_key=$(jq -r '.member_key' <<<"$saved_loaded")
	repositories=$(jq -c '.repositories' <<<"$saved_loaded")
	member_ids=$(jq -c '.member_ids' <<<"$saved_loaded")
	runtimes=$(jq -c '.runtimes' <<<"$saved_loaded")
}
saved_answers_extension() {
	local record=$state_root/$workspace_id/$project_key-$member_key.extensions.json inventory directory
	if [[ ! -e $record && ! -L $record ]]; then saved_answers_stop_unrecorded; fi
	if [[ ! -f $record || -L $record || ! -O $record ]] || ! inventory=$(cat "$record") || ! valid_extension_inventory "$inventory"; then
		saved_answers_stop '拡張の管理対象が不正です。' "記録 ${record} を確認してから、引数なしで実行してください。"
	fi
	if ! jq -e 'has("directory")' >/dev/null <<<"$inventory"; then saved_answers_stop_unrecorded; fi
	directory=$(jq -r '.directory // empty' <<<"$inventory")
	if [[ -z $directory ]]; then
		extension_kit_init
		return 0
	fi
	if [[ ! -d $directory ]]; then
		saved_answers_stop "保存済みの拡張のディレクトリがありません: ${directory}" \
			'拡張をその場所に戻して同じ実行をし直すか、引数なしで `--extension <新しい場所>` を付けて実行してください。'
	fi
	extension_option=$directory
	extension_fix_hint=' 拡張を直してから、同じ --update の実行をし直してください。'
	choose_extension
}
saved_answers_mismatch() {
	saved_answers_stop "保存済みの答えが今の一覧と合いません: $1" \
		'引数なしの実行（`bash setup.sh`、または 1 行のコマンドを引数なしで）で、答えを選び直して保存してください。'
}
saved_answers_verify() {
	local matches repos
	case $1 in
	ワークスペース)
		jq -e --arg id "$workspace_id" 'any(.[]; .id==$id)' >/dev/null <<<"$saved_workspaces" ||
			saved_answers_mismatch "ワークスペース「${workspace_name}」が一覧にありません。"
		;;
	プロジェクト)
		if [[ -n $project_id ]]; then
			jq -e --arg id "$project_id" --arg title "$project_name" 'any(.[]; .id==$id and .title==$title)' >/dev/null <<<"$saved_projects" ||
				saved_answers_mismatch "プロジェクト「${project_name}」が一覧にありません。"
		else
			matches=$(jq -c --arg title "$project_name" '[.[]|select(.title==$title)]' <<<"$saved_projects")
			[[ $(jq length <<<"$matches") == 1 ]] ||
				saved_answers_mismatch "プロジェクト「${project_name}」と同じ名前のものが 1 つではありません。"
			project_id=$(jq -r '.[0].id' <<<"$matches")
		fi
		;;
	プロジェクトの区別) ;;
	リポジトリ)
		repos=$(read_list リポジトリ repo list)
		repository_choices "$repos" "$saved_projects" "$project_id"
		jq -e --argjson eligible "$eligible_repos" 'all(.[]; .repository as $name | any($eligible[]; .repository==$name))' >/dev/null <<<"$repositories" ||
			saved_answers_mismatch '答えのリポジトリが、登録されていないか、ほかのプロジェクトで使われています。'
		;;
	メンバーの区別)
		if squad_owned_by_other "$member_key"; then
			saved_answers_mismatch "「${owned_squad_name}」はほかの人が作ったスクワッドです。"
		fi
		;;
	スクワッドに入れる人間)
		jq -e --arg id "$question_actor_id" 'any(.[]; .user_id==$id)' >/dev/null <<<"$question_people" ||
			saved_answers_mismatch '自分がワークスペースのメンバーの一覧にいません。'
		jq -e --argjson ids "$member_ids" '. as $members | $ids|all(.[]; . as $id | any($members[]; .user_id==$id))' >/dev/null <<<"$question_people" ||
			saved_answers_mismatch '答えの人間が、ワークスペースのメンバーの一覧にいません。'
		;;
	使うランタイム)
		check_runtime_tools || saved_answers_mismatch '答えのランタイムのコマンドが使えません。'
		;;
	*) die "保存済みの答えの「$1」の照合が定義されていません。" ;;
	esac
}
saved_answers_resolve() {
	local raw index row name field saved_projects
	raw=$(cat "$answers_file")
	read_actor
	saved_workspaces=$(read_list ワークスペース workspace list)
	saved_projects=$(read_list プロジェクト project list)
	question_squads=$(question_list スクワッド squad list)
	question_people=$(read_list メンバー workspace member list)
	question_number=0; question_offset=0; question_title_width=; question_titles=$question_order
	index=0
	while ((index < question_dots)); do
		index=$((index + 1))
		row=$(sed -n "${index}p" <<<"$question_fields")
		name=${row%%$'\t'*}
		field=${row#*$'\t'}
		question_number=$((index - 1))
		if jq -e --arg field "$field" 'has($field)' >/dev/null <<<"$raw"; then
			saved_answers_verify "$name"
			continue
		fi
		case $name in
		使うランタイム) pick_runtimes "$saved_loaded" ;;
		*) die "保存済みの答えに「${name}」がありません。" ;;
		esac
	done
	compose_answers
}
saved_answers_show() {
	local humans
	humans=$(jq -r --argjson ids "$member_ids" '[$ids[] as $id | ((.[]|select(.user_id==$id)|.name) // $id)]|join("  ")' <<<"$question_people")
	printf '\n' >&2
	ui_line err strong '  使う答え'
	printf '    ' >&2; ui_mark err keep 'サーバー' "$server_url"
	printf '    ' >&2; ui_mark err keep 'ワークスペース' "$workspace_name"
	printf '    ' >&2; ui_mark err keep 'プロジェクト' "$project_name"
	printf '    ' >&2; ui_mark err keep 'プロジェクトの区別' "$project_key"
	printf '    ' >&2; ui_mark err keep 'リポジトリ' "$(jq -r 'map(.repository)|join("  ")' <<<"$repositories")"
	printf '    ' >&2; ui_mark err keep 'メンバーの区別' "$member_key"
	printf '    ' >&2; ui_mark err keep '人間' "${humans:-なし}"
	printf '    ' >&2; ui_mark err keep 'ランタイム' "$(jq -r 'map(if .=="claude" then "Claude Code" else "Codex" end)|join("  ")' <<<"$runtimes")"
	printf '    ' >&2; ui_mark err keep '拡張のディレクトリ' "${extension_dir:-使わない}"
}
saved_answers_notice() {
	local current entry file version rows='[]' count pairs
	current=$(version_running)
	saved_answers_scan all
	saved_answers_drop_missing
	while IFS= read -r entry; do
		file=$(jq -r '.file' <<<"$entry")
		version=$(target_installed_version "$file") || version='記録なし'
		rows=$(jq -c --argjson entry "$entry" --arg version "$version" --arg selected "$answers_file" '. + [$entry + {version:$version,selected:($entry.file==$selected)}]' <<<"$rows")
	done < <(jq -c '.[]' <<<"$saved_candidates")
	rows=$(jq -c --arg current "$current" 'map(.stale=(.version!=$current))' <<<"$rows")
	count=$(jq '[.[]|select(.stale and (.selected|not))]|length' <<<"$rows")
	((count > 0)) || return 0
	printf '\n' >&2
	ui_mark err warn "更新していない導入先が ${count} 件残ります。"
	jq -r '.[]|select(.stale and (.selected|not))|"    \(.project_name)（\(.workspace_name)）  \(.version)"' <<<"$rows" | while IFS= read -r entry; do ui_line err default "$entry"; done
	ui_mark err warn "このホストの監視スクリプトとガードが、今のバージョン ${current} に変わります。"
	pairs=$(jq -r --arg server "$server_url" --arg workspace "$workspace_id" '
		. as $all
		| [.[]|select(.stale and (.selected|not))]
		| map({server_url,workspace_id,workspace_name})
		| unique
		| map(select(.workspace_id!=$workspace or .server_url!=$server))
		| map(. as $pair | select([$all[]|select(.server_url==$pair.server_url and .workspace_id==$pair.workspace_id and (.stale|not))]|length==0))
		| map(.workspace_name)
		| join("  ")' <<<"$rows")
	if [[ -n $pairs ]]; then
		ui_mark err warn "止まるワークスペース: ${pairs}" 'そのワークスペースのロールは、更新するまで実行の始めの確認で止まります。'
	fi
}
