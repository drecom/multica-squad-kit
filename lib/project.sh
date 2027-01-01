prepare_project() (
	umask 077
	local project_id=$1
	local project_work enabled role file model thinking name id result current desired skills matches field value runtime max custom_args
	local profile people member_name owner_mention squad_name squad_id records='{}' values
	local selected_repositories selected_repo
	local created_agents=0 created_squads=0 created_autopilots=0
	local agent_total progress agent_action found planner_heir former_key reviewer_heirs renamed_roles=''
	local project_host_recheck=yes
	local setup_issue_rows='[]' setup_issue_failures='[]'
	local setup_removed_targets='[]' project_previous_repositories=null
	local setup_installation_rows='[]'
	local improve_store_id='' improve_lessons_id=''
	local -a allowed_repo_names=()
	local squad_member_count=0 summary_repos
	ui_phase_start 4
	ui_phase_subject "$project_name"
	selected_repositories=$(jq -ce "$repository_filter"'
		if type=="array" and length>0 then . else error("リポジトリがありません") end |
		map(. as $entry | (.url|repository_name) as $name |
			if (.repository|type=="string") and (.repository|ascii_downcase)==$name
			then {url:$entry.url,repository:$name} else error("URL とリポジトリが違います") end) |
		reduce .[] as $entry ([]; if any(.[]; .repository==$entry.repository) then . else .+[$entry] end)
	' <<<"$repositories") || die '選択したリポジトリの一覧が不正です。'
	resolve_link_repositories
	while IFS= read -r selected_repo; do allowed_repo_names[${#allowed_repo_names[@]}]=$selected_repo; done < <(jq -r '.[]' <<<"$allowed_repository_names")
	repository_url=$(jq -r '.[0].url' <<<"$selected_repositories")
	repository=$(jq -r '.[0].repository' <<<"$selected_repositories")
	mkdir -p "$root/tmp"
	project_work=$(mktemp -d "$root/tmp/project.XXXXXX") || die 'プロジェクトの作業場所を作れませんでした。'
	trap 'rm -rf -- "$project_work"' EXIT
	enabled=''
	for role in $template_roles; do
		[[ " ${extension_disabled_roles:-} " != *" $role "* ]] || continue
		case $role in
			claude-planner|claude-implementer|claude-fixer|claude-principal|claude-code-reviewer|claude-ux-reviewer|claude-security-reviewer|claude-performance-reviewer) uses_runtime claude || continue ;;
			codex-planner|codex-implementer|codex-fixer|codex-principal|codex-code-reviewer|codex-ux-reviewer|codex-security-reviewer|codex-performance-reviewer) uses_runtime codex || continue ;;
			codex-designer|codex-qa) uses_runtime claude && uses_runtime codex || continue ;;
		esac
		enabled+=" $role"
	done
	[[ " $enabled " == *' orchestrator '* ]] || die 'リーダーは必須です。'
	for role in claude codex; do
		if [[ " $enabled " == *" $role-implementer "* ]]; then
			[[ " $enabled " == *" $role-fixer "* ]] || die '実装と修正はランタイムごとに選んでください。'
		else
			[[ " $enabled " != *" $role-fixer "* ]] || die '実装と修正はランタイムごとに選んでください。'
		fi
	done
	[[ " $enabled " == *' claude-implementer '* || " $enabled " == *' codex-implementer '* ]] || die '実装のランタイムを一つ以上選んでください。'
	profile=$(mc user profile get --output json) || die '実行する人を取得できませんでした。'
	[[ $(jq -r '.id // empty' <<<"$profile") == "$host_owner_id" && -n $host_owner_id ]] || die '実行する人がホスト準備時と違います。'
	people=$(mc workspace member list --output json) || die 'メンバーを取得できませんでした。'
	member_name=$(jq -er --arg id "$host_owner_id" '[.[] | select(.user_id==$id)] | select(length==1) | .[0].name | select(type=="string" and length>0)' <<<"$people") || die '実行する人の名前を取得できませんでした。'
	owner_mention="[@$member_name](mention://member/$host_owner_id)"
	values=$(jq -n --arg project_name "$project_name" --arg project_key "$project_key" --arg member_key "$member_key" --arg member_name "$member_name" --arg repository "$repository" --arg owner_mention "$owner_mention" '{project_name:$project_name,project_key:$project_key,member_key:$member_key,member_name:$member_name,repository:$repository,owner_mention:$owner_mention}')
	project_repository_values
	printf '%s\n' "$values" >"$project_work/values.json"
	if [[ -z $project_id ]]; then
		recheck_selected_project "$project_id"
		template_apply "$project_work/values.json" "$root/skeleton/project.md" >"$project_work/description" || die 'プロジェクトの説明を展開できませんでした。'
		result=$(mc project create --title "$project_name" --description "$(cat "$project_work/description")" --repo "$repository_url" --output json) || die 'プロジェクトを作れませんでした。'
		project_id=$(project_result_id "$result") || die 'プロジェクト作成の応答が不正です。'
		prepare_project_host "$project_id" "${allowed_repo_names[@]}"
	else
		current=$(mc project get "$project_id" --output json) || die 'プロジェクトを読めませんでした。'
		[[ $(project_result_id "$current") == "$project_id" ]] || die 'プロジェクトの応答が不正です。'
		prepare_project_host "$project_id" "${allowed_repo_names[@]}"
		if [[ -z $(jq -r '.description // empty' <<<"$current") ]]; then
			template_apply "$project_work/values.json" "$root/skeleton/project.md" >"$project_work/description" || die 'プロジェクトの説明を展開できませんでした。'
			mc project update "$project_id" --description "$(cat "$project_work/description")" --output json >/dev/null || die 'プロジェクトの説明を作れませんでした。'
		fi
	fi
	project_resources
	values=$(jq -c --arg id "$project_id" '.+{project_id:$id}' <<<"$values")
	printf '%s\n' "$values" >"$project_work/values.json"
	[[ ${improve_loop:-off} == off ]] || prepare_improve_stores
	values=$(jq -c --arg store "$improve_store_id" --arg lessons "$improve_lessons_id" --arg watcher "$host_owner_id" '.+{improve_store_id:$store,improve_lessons_id:$lessons,improve_watcher_id:$watcher}' <<<"$values")
	printf '%s\n' "$values" >"$project_work/values.json"
	summary_repos=''
	for selected_repo in ${allowed_repo_names[@]+"${allowed_repo_names[@]}"}; do summary_repos+="  $selected_repo"; done
	ui_phase_done "$project_name$summary_repos"
	ui_phase_start 5
	for role in $enabled; do
		ui_phase_subject "$role"
		template_filter "$enabled" "$root/common/agents/$role.md" >"$project_work/$role.filtered" || die "ロールのマークが不正です: $role"
		model=$(template_field "$project_work/$role.filtered" model) || die 'モデルの書式が不正です。'
		thinking=$(template_field "$project_work/$role.filtered" thinking_level) || die '思考の深さの書式が不正です。'
		[[ -n $model && -n $thinking ]] || die 'モデルと考え方が必要です。'
		case $model in
		claude-*)
			uses_runtime claude || die "使うランタイムにないモデルです: $role ($model)。拡張の front matter をランタイムのマークで分けてください。"
			runtime=$claude_runtime_id ;;
		gpt-*)
			uses_runtime codex || die "使うランタイムにないモデルです: $role ($model)。拡張の front matter をランタイムのマークで分けてください。"
			runtime=$codex_runtime_id ;;
		*) die "未知のモデルです: $model" ;;
		esac
		[[ -n $runtime ]] || die 'オンラインのランタイムがありません。'
		name=$(template_field "$project_work/$role.filtered" name) || die '名前の書式が不正です。'
		printf '%s' "$name" >"$project_work/name"
		name=$(template_apply "$project_work/values.json" "$project_work/name") || die '名前を展開できませんでした。'
		ui_phase_subject "$name"
		[[ $name == "$project_key-$role-$member_key" ]] || die 'ロールの名前が規則と違います。'
		max=$(template_field "$project_work/$role.filtered" max_concurrent_tasks)
		max=${max:-6}
		[[ $max =~ ^[0-9]+$ && $max -ge 1 && $max -le 50 ]] || die '同時実行数が不正です。'
		records=$(jq -c --arg role "$role" --arg name "$name" --arg model "$model" --arg thinking "$thinking" --arg runtime "$runtime" --argjson max "$max" '.+{($role):{name:$name,model:$model,thinking_level:$thinking,runtime_id:$runtime,max_concurrent_tasks:$max}}' <<<"$records")
	done
	result=$(mc agent list --output json) || die 'エージェントを取得できませんでした。'
	agent_total=$(jq length <<<"$records")
	ui_phase_progress 0 "$agent_total"
	ui_phase_active || printf 'エージェント %s 件の既存設定を確認しています。\n' "$agent_total" >&2
	planner_heir=codex-planner
	[[ " $enabled " != *' claude-planner '* ]] || planner_heir=claude-planner
	reviewer_heirs=$(reviewer_heir_roles "$enabled" | tr '\n' ' ')
	for role in $enabled; do
		IFS=$'\t' read -r name model <<<"$(jq -r --arg role "$role" '.[$role] | [.name,.model] | @tsv' <<<"$records")"
		found=$name
		project_named "$result" name "$found"
		id=$(jq -r '.[0].id // empty' <<<"$matches")
		former_key=$(role_former_key "$role" "$planner_heir" "$reviewer_heirs")
		if [[ -z $id && -n $former_key ]]; then
			found=$project_key-$former_key-$member_key
			project_named "$result" name "$found"
			id=$(jq -r '.[0].id // empty' <<<"$matches")
			[[ -z $id ]] || renamed_roles+=" $role"
		fi
		if [[ -n $id ]]; then
			current=$(mc agent get "$id" --output json) || die "エージェントを読めませんでした: $found"
			[[ $(jq -r '.owner_id // empty' <<<"$current") == "$host_owner_id" ]] || die "ほかの人のエージェントです。メンバーの区別を変えてください: $found"
			project_desired_args "$model" <<<"$(jq -c '.custom_args // []' <<<"$current")" >/dev/null || die "追加の引数を確認できませんでした: $found"
			records=$(jq -c --arg role "$role" --arg id "$id" '.[$role].id=$id' <<<"$records")
		fi
	done
	progress=0
	ui_phase_active || printf 'エージェント 0/%s（ID の準備）\n' "$agent_total" >&2
	for role in $enabled; do
		project_role "$role"
		ui_phase_progress "$progress" "$agent_total" "$name"
		project_desired_env "$role" "$model" >"$project_work/$role.env"
		id=$(jq -r --arg role "$role" '.[$role].id // empty' <<<"$records")
		if [[ -z $id ]]; then
			agent_action=新規作成
			custom_args=$(project_desired_args "$model" <<< '[]') || die '追加の引数を作れませんでした。'
			result=$(mc agent create --name "$name" --runtime-id "$runtime" --model "$model" --thinking-level "$thinking" --max-concurrent-tasks "$max" --permission-mode private --instructions '初期化中です。本作業、タスクの状態変更、コメント、他者の呼び出しを行わず、セットアップの完了を待って停止してください。' --custom-env-file "$project_work/$role.env" --custom-args "$custom_args" --output json) || die "初期化用のエージェントを作れませんでした: $name"
			id=$(project_result_id "$result") || die 'エージェント作成の応答が不正です。'
			created_agents=$((created_agents+1))
			records=$(jq -c --arg role "$role" --arg id "$id" '.[$role].id=$id' <<<"$records")
		elif [[ " $renamed_roles " == *" $role "* ]]; then
			mc agent update "$id" --name "$name" --output json >/dev/null || die "エージェントの名前を変えられませんでした: $name"
			agent_action=改名
		else
			agent_action=既存を利用
		fi
		progress=$((progress+1))
		ui_phase_active || printf 'エージェント %s/%s（ID の準備: %s）: %s\n' "$progress" "$agent_total" "$agent_action" "$name" >&2
	done
	ui_phase_done_counted "$agent_total"
	squad_name=$(printf '%s-%s' "$project_key" "$member_key" | LC_ALL=C tr '[:lower:]' '[:upper:]')
	ui_phase_start 6
	ui_phase_subject "$squad_name"
	ui_phase_active || printf 'スクワッドを準備しています: %s\n' "$squad_name" >&2
	result=$(mc squad list --output json) || die 'スクワッドを取得できませんでした。'
	squad_named "$result" "$squad_name"
	squad_id=$(jq -r '.[0].id // empty' <<<"$matches")
	if [[ -z $squad_id ]]; then
		result=$(mc squad create --name "$squad_name" --leader "$(jq -r '.orchestrator.id' <<<"$records")" --output json) || die 'スクワッドの器を作れませんでした。'
		squad_id=$(project_result_id "$result") || die 'スクワッド作成の応答が不正です。'
		created_squads=$((created_squads+1))
	else
		squad_name=$(jq -r '.[0].name' <<<"$matches")
		result=$(mc squad get "$squad_id" --output json) || die 'スクワッドを読めませんでした。'
		[[ $(jq -r '.creator_id // empty' <<<"$result") == "$host_owner_id" ]] || die 'ほかの人のスクワッドです。メンバーの区別を変えてください。'
	fi
	values=$(jq -c --arg id "$squad_id" --arg mention "[@$squad_name](mention://squad/$squad_id)" --argjson records "$records" '
		.+{squad_id:$id,squad_mention:$mention} | reduce ($records|to_entries[]) as $r (.;
		.["agent."+$r.key+".id"]=$r.value.id | .["agent."+$r.key+".name"]=$r.value.name |
		.["agent."+$r.key+".mention"]=("[@"+$r.value.name+"](mention://agent/"+$r.value.id+")"))' <<<"$values")
	ui_phase_done "$squad_name"
	ui_phase_start 7
	ui_phase_progress 0 "$agent_total"
	progress=0
	ui_phase_active || printf 'エージェント %s 件の指示を展開・検証しています。\n' "$agent_total" >&2
	for role in $enabled; do
		project_role "$role"
		ui_phase_progress "$progress" "$agent_total" "$name"
		jq --arg model "$model" --arg thinking "$thinking" '.+{model:$model,thinking_level:$thinking}' <<<"$values" >"$project_work/values.json"
		template_apply "$project_work/values.json" "$project_work/$role.filtered" >"$project_work/$role.rendered" || die "指示を展開できませんでした: $role"
		template_body "$project_work/$role.rendered" >"$project_work/$role.body"
		if [[ $(jq length <<<"$link_repositories") != 0 ]]; then
			printf '\n### 紐付け専用のリポジトリ\n\n%s\n\n既存の GitHub の issue の紐付けコメントと Assignees の同期だけを許可する。コード作業、PR、定期処理の対象にはしない。\n' "$(jq -r '.link_repositories' <<<"$values")" >>"$project_work/$role.body"
		fi
		if [[ -n $improve_lessons_id && " ci-monitor usage-monitor dependabot-merger " != *" $role "* ]]; then
			printf '\nタスクのある実行では、コメントだけを書く実行も含め、最初に `squad-lessons <タスク> --role %s --squad %s --store %s` を実行し、出た教訓に従う。\n' "$role" "${lesson_squad_id:-$squad_id}" "$improve_lessons_id" >>"$project_work/$role.body"
		fi
		[[ -s $project_work/$role.body ]] || die '指示の本文がありません。'
		for field in name description model thinking_level skills role max_concurrent_tasks; do
			template_field "$project_work/$role.rendered" "$field" >/dev/null || die "指示の front matter が不正です: $role"
		done
		progress=$((progress+1))
	done
	printf '%s\n' "$values" >"$project_work/values.json"
	ui_phase_progress "$progress" "$agent_total"
	project_skills
	ui_phase_done_counted "$agent_total"
	progress=0
	ui_phase_start 8
	ui_phase_progress 0 "$agent_total"
	ui_phase_active || printf 'エージェントの設定 0/%s\n' "$agent_total" >&2
	for role in $enabled; do
		project_role "$role"
		ui_phase_progress "$progress" "$agent_total" "$name"
		current=$(mc agent get "$id" --output json) || die 'エージェントを読めませんでした。'
		custom_args=$(project_desired_args "$model" <<<"$(jq -c '.custom_args // []' <<<"$current")") || die "追加の引数を確認できませんでした: $name"
		result=$(mc agent env get "$id" --output json) || die '環境変数を読めませんでした。'
		jq -e '(.custom_env // {}) | type=="object" and all(.[]; type=="string")' >/dev/null <<<"$result" || die '環境変数の応答が不正です。'
		jq --slurpfile desired "$project_work/$role.env" '
			(.custom_env // {}) as $cur | $desired[0] as $d |
			($cur | del(.SQUAD_KIT_GH_DEPENDABOT_MERGE,.CLAUDE_CONFIG_DIR,.ENABLE_CLAUDEAI_MCP_SERVERS,
				.CLAUDE_CODE_SHELL,.CLAUDE_CODE_AUTO_COMPACT_WINDOW,.CLAUDE_ENV_FILE,.CLAUDE_CODE_DISABLE_BACKGROUND_TASKS,
				.CLAUDE_CODE_DISABLE_CRON,.DISABLE_AUTOUPDATER,.CLAUDE_CODE_MAX_TURNS,.BASH_DEFAULT_TIMEOUT_MS,
				.CLAUDE_CODE_ENABLE_TODO_TOOLS,.CLAUDE_CODE_ENABLE_EXPERIMENTAL_ADVISOR_TOOL)) + $d +
			(reduce ("CLAUDE_CODE_MAX_TURNS","BASH_DEFAULT_TIMEOUT_MS","CLAUDE_CODE_AUTO_COMPACT_WINDOW") as $k ({};
				if $d[$k] != null and ($cur[$k] | type=="string" and test("^[0-9]+$") and (tonumber > ($d[$k] | tonumber)))
				then .+{($k): $cur[$k]} else . end))' <<<"$result" >"$project_work/env.json"
		if [[ $(jq -Sc '.custom_env // {}' <<<"$result") != "$(jq -Sc . "$project_work/env.json")" ]]; then
			mc agent env set "$id" --custom-env-file "$project_work/env.json" --output json >/dev/null || die '環境変数を反映できませんでした。'
		fi
		value=$(template_field "$project_work/$role.rendered" description)
		desired=$(jq -c --arg role "$role" --arg description "$value" --argjson mcp "$(project_mcp "$role" "$model")" --argjson args "$custom_args" --rawfile instructions "$project_work/$role.body" '.[$role] | del(.id,.name) | .+{description:$description,instructions:($instructions|sub("\n+$";"")),mcp_config:$mcp,custom_args:$args}' <<<"$records")
		if ! printf '%s\n%s\n' "$desired" "$current" | jq -se '.[0] as $desired | .[1] | .custom_args=(.custom_args // []) | . as $current | all($desired|to_entries[]; $current[.key]==.value)' >/dev/null; then
			mc agent update "$id" --runtime-id "$runtime" --model "$model" --thinking-level "$thinking" --max-concurrent-tasks "$max" --description "$value" --instructions "$(cat "$project_work/$role.body")" --mcp-config "$(project_mcp "$role" "$model")" --custom-args "$custom_args" --output json >/dev/null || die "本指示を反映できませんでした: $name"
		fi
		desired=$(cat "$project_work/$role.skills")
		if [[ $(jq -r '[.skills[]?.id] | sort | join(",")' <<<"$current") != "$desired" ]]; then
			mc agent skills set "$id" --skill-ids "$desired" --output json >/dev/null || die "スキルを割り当てられませんでした: $name"
		fi
		progress=$((progress+1))
		ui_phase_active || printf 'エージェントの設定 %s/%s: %s\n' "$progress" "$agent_total" "$name" >&2
	done
	if uses_runtime claude; then host_claude_settings write; fi
	ui_phase_done_counted "$agent_total"
	progress=0
	ui_phase_start 9
	ui_phase_progress 0 "$agent_total"
	ui_phase_active || printf 'エージェントの公開 0/%s\n' "$agent_total" >&2
	for role in $enabled; do
		project_role "$role"
		ui_phase_progress "$progress" "$agent_total" "$name"
		current=$(mc agent get "$id" --output json) || die '公開前の状態を読めませんでした。'
		if ! jq -e '.permission_mode=="public_to" and ([.invocation_targets[]?.target_type]|sort)==["workspace"]' >/dev/null <<<"$current"; then
			mc agent update "$id" --permission-mode public_to --public-to-workspace --output json >/dev/null || die "公開設定を反映できませんでした: $name"
		fi
		progress=$((progress+1))
		ui_phase_active || printf 'エージェントの公開 %s/%s: %s\n' "$progress" "$agent_total" "$name" >&2
	done
	ui_phase_done_counted "$agent_total"
	ui_phase_start 10
	complete_project
	sync_improve_schedule
	ui_phase_start 12
	verify_project_installation
	ui_phase_done "$(jq length <<<"$setup_installation_rows")"
	ui_phase_start 13
	prepare_project_issues
	if [[ $(jq length <<<"$setup_issue_failures") == 0 ]]; then
		ui_phase_done "+$(jq '[.[]|select(.action=="created")]|length' <<<"$setup_issue_rows")"
	else
		ui_phase_fail "$(jq length <<<"$setup_issue_failures") 件は起票できませんでした"
	fi
	project_completion
	[[ $(jq length <<<"$setup_issue_failures") == 0 ]]
)

project_completion() {
	local summary=${workspace_name:-$workspace_id} command step
	[[ $created_agents == 0 ]] || summary+="  +${created_agents} エージェント"
	[[ $created_squads == 0 ]] || summary+="  +${created_squads} スクワッド"
	[[ $created_autopilots == 0 ]] || summary+="  +${created_autopilots} オートパイロット"
	printf '\n'
	ui_paint out done "✔ ${project_name}"
	printf '  '
	ui_paint out default "$summary"
	printf '\n'
	project_installation_completion
	project_version_completion
	project_issue_completion
	printf '\n'
	while IFS= read -r step; do
		[[ -z $step ]] || project_next_step "$step"
	done <<<"$project_version_steps"
	project_next_step '表示したタスクを対象のプロジェクトで開き、担当と本文に沿って作業してください。'
	project_next_step 'ひな形の記入は skeleton/ の案内を参照してください。'
	project_next_step 'エージェント用のログインが切れた場合は、次を実行してから bash setup.sh を再実行してください。'
	if uses_runtime claude; then printf -v command 'CLAUDE_CONFIG_DIR=%q claude' "$agent_home/claude"; printf '      '; ui_paint out strong "$command"; printf '\n'; fi
	if uses_runtime codex; then printf -v command 'CODEX_HOME=%q codex login' "$agent_home/codex"; printf '      '; ui_paint out strong "$command"; printf '\n'; fi
}

project_version_steps=
project_version_completion() {
	local result skill from to creator name text step lines='' steps=''
	project_version_steps=
	if [[ -n ${workspace_result_file:-} && -s $workspace_result_file ]]; then
		while IFS=$'\037' read -r result skill from to creator; do
			case $result in
			updated)
				text="${from:+$from から }$to に更新しました"
				step="ほかのホストの担当に、動いているタスクがないときに $to でセットアップを再実行するよう知らせてください。再実行するまで、そのホストのロールは実行の始めで止まります。" ;;
			skipped)
				text="更新できる人でないので${from:+ $from のままです}"
				[[ -n $from ]] || text='更新できる人でないので更新していません'
				step="共通スキルを更新できる人（ワークスペースのオーナー・管理者、${creator:-最初に取り込んだ人}）に、$to でセットアップを実行するよう頼んでください。それまで、このホストのロールは実行の始めで止まります。" ;;
			described)
				text="説明欄だけが違うので更新していません（${to}、中身は同じです）"
				step="ロールは止まりません。説明欄をそろえるには、共通スキルを更新できる人（ワークスペースのオーナー・管理者、${creator:-最初に取り込んだ人}）が $to でセットアップを実行します。待たずに進めて構いません。" ;;
			newer)
				text="このキットより新しい $from のままにしました"
				step="このホストで、$from のキットでセットアップを再実行してください。それまで、このホストのロールは実行の始めで止まります。" ;;
			*) continue ;;
			esac
			lines+="${skill}"$'\037'"${text}"$'\n'
			steps+="${step}"$'\n'
		done < <(tr '\t' '\037' <"$workspace_result_file")
	fi
	if [[ ${host_version_record_kept:-no} == yes ]]; then
		lines+="__record__"$'\037'"セットアップが書いたものではないので置き換えていません"$'\n'
		steps+="ガードのディレクトリの kit-version の中身を確認し、要らなければ別の名前に移してから再実行してください。それまで、このホストのロールは実行の始めで止まります。"$'\n'
	fi
	for name in ${host_kept_watchers:-}; do
		lines+="__watcher__ ${name}"$'\037'"セットアップが置いたものではない ${name} を置き換えていません"$'\n'
		steps+="ガードのディレクトリの ${name} の中身を確認し、要らなければ別の名前に移してから再実行してください。それまで、このホストのロールは実行の始めで止まります。"$'\n'
	done
	if [[ -n ${pc_role_failures:-} ]]; then
		name=${pc_role_failures%$'\n'}
		lines+="__roles__"$'\037'"${name//$'\n'/、} を付け替えられませんでした"$'\n'
		steps+="付け替えられなかったロールのプロジェクトを、このホストで再実行してください。それまで、そのロールは実行の始めで止まります。"$'\n'
	fi
	if [[ ${pc_role_changed:-0} != 0 ]]; then
		lines+="__changed__"$'\037'"このホストのロール ${pc_role_changed} 件を $(workspace_version_skill_name "${kit_version:-$(cat "$root/VERSION")}") に付け替えました"$'\n'
	fi
	[[ -n $lines ]] || return 0
	printf '\n'
	while IFS=$'\037' read -r name text; do
		[[ -n $name ]] || continue
		printf '  '
		case $name in
		__record__) ui_mark out warn 'ホストのバージョンの記録' "$text" ;;
		__watcher__\ *) ui_mark out warn 'ホストの監視スクリプト' "$text" ;;
		__roles__) ui_mark out warn 'ロールの付け替え' "$text" ;;
		__changed__) ui_mark out change 'ロールの付け替え' "$text" ;;
		*) ui_mark out warn "共通スキル $name" "$text" ;;
		esac
	done <<<"$lines"
	while IFS= read -r step; do
		[[ -n $step ]] || continue
		[[ $'\n'$project_version_steps == *$'\n'"$step"$'\n'* ]] || project_version_steps+="$step"$'\n'
	done <<<"$steps"
}

project_next_step() {
	printf '  '
	ui_paint out active '›'
	printf ' %s\n' "$1"
}

improve_store_humans() {
	local result name squad_id roster='[]' sweep_roster='[]' sweep_creator=''
	name=$(printf '%s-%s' "$project_key" "$member_key" | LC_ALL=C tr '[:lower:]' '[:upper:]')
	result=$(mc squad list --output json) || die 'スクワッドを取得できませんでした。'
	squad_named "$result" "$name"
	squad_id=$(jq -r '.[0].id // empty' <<<"$matches")
	if [[ -n $squad_id ]]; then
		roster=$(mc squad member list "$squad_id" --output json) || die 'スクワッドのメンバーを取得できませんでした。'
	fi
	if [[ -n ${lesson_squad_id:-} ]]; then
		sweep_roster=$(mc squad member list "$lesson_squad_id" --output json) || die "スクワッド $lesson_squad_name のメンバーを取得できませんでした。"
		result=$(mc squad get "$lesson_squad_id" --output json) || die "スクワッド $lesson_squad_name を読めませんでした。"
		sweep_creator=$(jq -r '.creator_id // empty' <<<"$result")
	fi
	humans=$(printf '%s\n%s\n' "$roster" "$sweep_roster" | jq -sce --arg actor "$host_owner_id" --argjson selected "${member_ids:-[]}" --arg creator "$sweep_creator" \
		'[$actor, ($creator|select(length>0))]+$selected+[.[][] | select(.member_type=="member") | .member_id] | unique') || die 'スクワッドのメンバーの応答が不正です。'
}

prepare_improve_stores() {
	local key title found rows='[]' humans='' wrong issue result id identifier action store
	local -a stores=(improve_store:改善のループの記録 improve_lessons:改善のループの教訓)
	for store in "${stores[@]}"; do
		key=${store%%:*} title=${store#*:}
		found=$(setup_issue_read "$key=true" --project "$project_id") || die "「${title}」のタスクを探せませんでした。"
		[[ $(jq length <<<"$found") -le 1 ]] || die "「${title}」のタスクが 2 つ以上あります: $(jq -r '[.[].identifier] | join(" ")' <<<"$found")。1 つを残し、ほかは metadata の $key を外して再実行してください。"
		issue=$(jq -c '.[0] // empty' <<<"$found")
		if [[ -n $issue ]]; then
			[[ -n $humans ]] || improve_store_humans
			wrong=$(jq -r --arg title "$title" --arg project "$project_id" --arg key "$key" --argjson humans "$humans" '
				[if .title!=$title then "タイトル" else empty end,
				if .project_id!=$project then "プロジェクト" else empty end,
				if .metadata[$key]!=true then "metadata" else empty end,
				if .creator_type!="member" or (.creator_id as $id | $humans | index($id))==null then "作り手" else empty end] | join("、")
			' <<<"$issue") || die "「${title}」のタスクを確認できませんでした。"
			[[ -z $wrong ]] || die "「${title}」のタスク $(jq -r '.identifier' <<<"$issue") の $wrong が合いません。直すか、metadata の $key を外して再実行してください。"
		fi
		rows=$(jq -c --arg key "$key" --arg title "$title" --argjson found "$found" \
			'.+[{key:$key,title:$title,id:($found[0].id // ""),identifier:($found[0].identifier // "")}]' <<<"$rows")
	done
	while IFS= read -r issue; do
		key=$(jq -r '.key' <<<"$issue") title=$(jq -r '.title' <<<"$issue")
		id=$(jq -r '.id' <<<"$issue") identifier=$(jq -r '.identifier' <<<"$issue") action=existing
		if [[ -z $id ]]; then
			result=$(mc issue create --title "$title" --project "$project_id" --status backlog --allow-duplicate --output json) || die "「${title}」のタスクを作れませんでした。"
			jq -e '(.id|type=="string" and length>0) and (.identifier|type=="string" and length>0)' >/dev/null <<<"$result" || die "「${title}」のタスクを作る応答が不正です。"
			id=$(jq -r '.id' <<<"$result") identifier=$(jq -r '.identifier' <<<"$result") action=created
			mc issue metadata set "$id" --key "$key" --value true --type bool >/dev/null || die "「${title}」のタスク $identifier に metadata を付けられませんでした。$key=true を付けて再実行してください。"
		fi
		case $key in
			improve_store) improve_store_id=$id ;;
			improve_lessons) improve_lessons_id=$id ;;
		esac
		setup_issue_rows=$(jq -c --arg id "$id" --arg identifier "$identifier" --arg title "$title" --arg action "$action" \
			'.+[{id:$id,identifier:$identifier,title:$title,action:$action}]' <<<"$setup_issue_rows")
	done < <(jq -c '.[]' <<<"$rows")
}

prepare_project_issues() {
	local repo targets
	while IFS= read -r repo; do
		targets=$(jq -nc --arg repo "$repo" '[$repo]')
		queue_project_issue repository-rules "$targets" "$squad_id" "$repo"
		queue_project_issue verify-draft "$targets" "$squad_id" "$repo"
	done < <(jq -r '.[].repository' <<<"$selected_repositories")
	queue_project_issue project-instructions '["project"]' "$host_owner_id"
	queue_project_issue squad-trial '["project"]' "$host_owner_id"
	prepare_project_change_issues
}

queue_project_issue() {
	local kind=$1 targets=$2 assignee=$3 repo=${4:-} result reason
	if result=$(ui_color_err=no; ensure_setup_issue "$kind" "$targets" "$assignee" "$repo" 2>"$project_work/issue-error"); then
		setup_issue_rows=$(jq -c --argjson rows "$result" '.+$rows' <<<"$setup_issue_rows")
	else
		reason=$(tail -n 1 "$project_work/issue-error")
		reason=${reason#エラー: }
		reason=${reason:-起票の処理に失敗しました。同じ答えで再実行してください。}
		record_project_issue_failure "$kind" "$repo" "$reason"
	fi
}

record_project_issue_failure() {
	local title
	title=$(jq -r --arg kind "$1" --arg repo "$2" '.[$kind].title | split("{{repository}}") | join($repo)' "$root/common/setup-issues.json")
	setup_issue_failures=$(jq -c --arg title "$title" --arg reason "$3" '.+[{title:$title,reason:$reason}]' <<<"$setup_issue_failures")
}

project_issue_completion() {
	local row task
	[[ $(jq length <<<"${setup_issue_rows:-[]}") != 0 || $(jq length <<<"${setup_issue_failures:-[]}") != 0 ]] || return 0
	printf '\n'
	while IFS= read -r row; do
		printf '  '
		task="$(jq -r '.identifier' <<<"$row")  $(jq -r '.title' <<<"$row")"
		if [[ $(jq -r '.action' <<<"$row") == created ]]; then
			ui_mark out add "$task"
		else
			case $(jq -r '.permission' <<<"$row") in
				false) ui_mark out warn "$task" '下書きを開始できません。許可の記録がありません。todo にせず、取り下げて手順は自分で記入してください（manual.md の「困ったとき」）' ;;
				unread) ui_mark out warn "$task" '許可の記録を読めません。取り下げずに再実行し、続くときは CLI を更新してください（manual.md の「困ったとき」）' ;;
				*) ui_mark out keep "$task" ;;
			esac
		fi
	done < <(jq -c '.[]' <<<"${setup_issue_rows:-[]}")
	while IFS= read -r row; do
		printf '  '
		ui_mark out fail "$(jq -r '.title' <<<"$row")" "$(jq -r '.reason' <<<"$row")"
	done < <(jq -c '.[]' <<<"${setup_issue_failures:-[]}")
}

project_repositories_recheck() {
	local latest_projects eligible_repos blocked_repos line
	resolve_link_repositories
	latest_projects=$(read_list プロジェクト project list) || die '許可先の再確認に必要なプロジェクトを取得できませんでした。'
	recheck_selected_project "$project_id" "$latest_projects"
	repository_choices "$selected_repositories" "$latest_projects" "$project_id"
	if [[ $(jq length <<<"$blocked_repos") != 0 ]]; then
		while IFS= read -r line; do ui_error "$line"; done < <(jq -r '.[] | "別プロジェクトに紐付いたため許可できません: \(.repository)（\(.projects|join("、"))）"' <<<"$blocked_repos")
		die 'リポジトリの紐付けが選択時から変わりました。従来の許可を保って停止します。最初から選び直してください。'
	fi
}

project_repository_values() {
	local repo
	: >"$project_work/repository-checks"
	while IFS= read -r repo; do
		jq -n --arg repository "$repo" '{repository:$repository}' >"$project_work/repository-value.json"
		template_apply "$project_work/repository-value.json" "$root/skeleton/verify-repository.md" >"$project_work/repository-check" || die 'リポジトリごとの検証のひな形を展開できませんでした。'
		sed 's/^#/##/' "$project_work/repository-check" >>"$project_work/repository-checks"
		printf '\n' >>"$project_work/repository-checks"
	done < <(jq -r '.[].repository' <<<"$selected_repositories")
	values=$(jq --argjson repos "$selected_repositories" --argjson links "$link_repositories" --rawfile checks "$project_work/repository-checks" '.+{
		repositories:($repos|map("`"+.repository+"`")|join("、")),
		link_repositories:($links|map("`"+.+"`")|join("、")),
		repository_roles:("| リポジトリ | 入っているもの・役割 | ここで受けるタスク |\n| --- | --- | --- |\n"+($repos|map("| `"+.repository+"` | [記入: 入っているもの・役割] | [記入: ここで受けるタスク] |")|join("\n"))),
		repository_checks:($checks|sub("\n+$";""))}' <<<"$values") || die 'リポジトリの一覧を指示の値にできませんでした。'
}

project_resources() {
	local resources bound entry url repo
	resources=$(mc project resource list "$project_id" --output json) || die 'プロジェクトのリポジトリを読めませんでした。'
	jq -e 'type=="array" and all(.[]; (.resource_type|type=="string") and (if .resource_type=="github_repo" then (.resource_ref.url|type=="string" and length>0) else true end))' >/dev/null <<<"$resources" || die 'プロジェクトのリソースの応答が不正です。'
	bound=$(jq -c "$repository_filter"'
		reduce (.[] | select(.resource_type=="github_repo") | .resource_ref.url) as $url
			({}; ($url | repository_name) as $repo | .[$repo] //= $url)' <<<"$resources") || die 'プロジェクトのリポジトリの URL が不正です。'
	while IFS= read -r entry; do
		url=$(jq -r '.url' <<<"$entry")
		repo=$(jq -r '.repository' <<<"$entry")
		if ! jq -e --arg repo "$repo" 'has($repo)' >/dev/null <<<"$bound"; then
			mc project resource add "$project_id" --type github_repo --url "$url" --output json >/dev/null || die "リポジトリを紐付けられませんでした: $repo"
		fi
	done < <(jq -c '.[]' <<<"$selected_repositories")
	selected_repositories=$(jq -c --argjson bound "$bound" 'map(.url = ($bound[.repository] // .url))' <<<"$selected_repositories") || die 'チェックアウト URL を取得できませんでした。'
}

project_result_id() { jq -er '.id | select(type=="string" and length>0)' <<<"$1"; }
project_named() {
	jq -e 'type=="array" and all(.[]; (.id|type=="string" and length>0))' >/dev/null <<<"$1" || die '一覧の応答が不正です。'
	matches=$(jq -c --arg field "$2" --arg value "$3" '[.[] | select(.[$field]==$value)]' <<<"$1")
	[[ $(jq length <<<"$matches") -le 1 ]] || die "同名のものが複数あります: $3"
}
project_role() {
	name=$(jq -r --arg role "$1" '.[$role].name' <<<"$records")
	id=$(jq -r --arg role "$1" '.[$role].id // empty' <<<"$records")
	model=$(jq -r --arg role "$1" '.[$role].model' <<<"$records")
	thinking=$(jq -r --arg role "$1" '.[$role].thinking_level' <<<"$records")
	runtime=$(jq -r --arg role "$1" '.[$role].runtime_id' <<<"$records")
	max=$(jq -r --arg role "$1" '.[$role].max_concurrent_tasks' <<<"$records")
}
project_desired_args() {
	jq -ce --arg model "$1" --arg g "$agent_home/guard" '
		def sq: "\u0027" + gsub("\u0027"; "\u0027\\\u0027\u0027") + "\u0027";
		def managed: test("^(allow_login_shell|features[.]shell_snapshot|project_doc_max_bytes|hooks[.]PreToolUse|hooks[.]Stop)[[:space:]]*=");
		def kit_agents: (try fromjson catch null) | type=="object" and (keys == ["squad-explorer","squad-researcher"]);
		def kit_text: "あなたはサブエージェントです。Multica のタスクにコメントもメンションもせず、タスクの状態も変えないでください。結果は、最後の返答として親のエージェントに返してください。";
		def human_text: gsub("\n*" + kit_text; "") | sub("^\n+"; "");
		if type=="array" and all(.[]; type=="string") then . else error("引数は文字列の配列が必要です") end |
		. as $args |
		reduce range(0; length) as $i ({args:[],skip:false,notes:[]};
			$args[$i] as $arg | ($arg | split("=")[0]) as $flag | ($args[$i+1] // "") as $next |
			if .skip then .skip=false
			elif $flag=="--agents" then
				if (if $arg==$flag then $next else $arg | ltrimstr("--agents=") end | kit_agents) then .skip=($arg==$flag)
				elif $arg==$flag and ($next | length>0 and (startswith("-") | not)) then
					.args+=[$arg,$next] | .skip=true
				else .args+=[$arg] end
			elif $flag=="--advisor" then
				(if $arg==$flag then $next else $arg | ltrimstr("--advisor=") end) as $value |
				if $value=="claude-opus-5-5" then .skip=($arg==$flag)
				elif $arg==$flag and ($next | length>0 and (startswith("-") | not)) then .args+=[$arg,$next] | .skip=true
				else .args+=[$arg] end
			elif $flag=="--append-subagent-system-prompt" then
				if $arg==$flag then .notes+=[$next | human_text] | .skip=true
				else .notes+=[$arg | ltrimstr("--append-subagent-system-prompt=") | human_text] end
			elif (($args[$i]=="-c" or $args[$i]=="--config") and (($args[$i+1] // "") | managed)) then .skip=true
			elif ($args[$i] | startswith("--config=") and (ltrimstr("--config=") | managed)) then .
			elif ($args[$i]=="--enable" and $args[$i+1]=="shell_snapshot") then .skip=true
			elif $args[$i]=="--enable=shell_snapshot" then .
			else .args+=[$args[$i]] end) |
		(.notes | map(select(length>0)) | join("\n")) as $human |
		.args + (if $human=="" then [] elif ($model|startswith("claude-")) then [] else ["--append-subagent-system-prompt",$human] end) +
		(if ($model|startswith("gpt-")) then ["-c","allow_login_shell=false","-c","features.shell_snapshot=false","-c","project_doc_max_bytes=65536","-c",("hooks.PreToolUse=[{matcher=\"^(Bash|shell|exec_command|local_shell)$\",hooks=[{type=\"command\",command="+((($g+"/pre-tool-use")|sq)|tojson|gsub("\u007f";"\\u007f"))+"}]}]"),"-c",("hooks.Stop=[{hooks=[{type=\"command\",command="+((($g+"/stop")|sq)|tojson|gsub("\u007f";"\\u007f"))+"}]}]")]
		elif ($model|startswith("claude-")) then
			["--append-subagent-system-prompt",(if $human=="" then kit_text else $human + "\n" + kit_text end)]
		else [] end)'
}

project_desired_env() {
	local use_claude=false human_gh
	if uses_runtime claude; then use_claude=true; fi
	human_gh=$(host_human_gh_dir) || die '人の gh の置き場を決められませんでした。'
	jq -n --arg a "$allowed_repos_file" --arg z "$project_shell_dir" --arg h "$agent_home/git-hooks" --arg g "$agent_home/guard" --arg human_gh "$human_gh" --arg c "$agent_home/claude" --arg role "$1" --arg model "$2" --argjson use_claude "$use_claude" '
		def sq: "\u0027" + gsub("\u0027"; "\u0027\\\u0027\u0027") + "\u0027";
		{SQUAD_KIT_ALLOWED_REPOS:$a,ZDOTDIR:$z,BASH_ENV:($z+"/env.sh"),GH_CONFIG_DIR:($g+"/gh-empty"),SQUAD_KIT_GH_CONFIG_DIR:$human_gh,GIT_CONFIG_COUNT:"6",GIT_CONFIG_KEY_0:"core.hooksPath",GIT_CONFIG_VALUE_0:$h,GIT_CONFIG_KEY_1:"credential.helper",GIT_CONFIG_VALUE_1:"",GIT_CONFIG_KEY_2:"credential.https://github.com.helper",GIT_CONFIG_VALUE_2:"",GIT_CONFIG_KEY_3:"credential.https://github.com.helper",GIT_CONFIG_VALUE_3:("!"+(($g+"/git-credential")|sq)),GIT_CONFIG_KEY_4:"credential.https://github.com.useHttpPath",GIT_CONFIG_VALUE_4:"true",GIT_CONFIG_KEY_5:"core.sshCommand",GIT_CONFIG_VALUE_5:(($g+"/git-ssh")|sq)} |
		if ($model|startswith("claude-")) then .+{CLAUDE_CONFIG_DIR:$c,ENABLE_CLAUDEAI_MCP_SERVERS:"false",CLAUDE_CODE_SHELL:"/bin/zsh",CLAUDE_CODE_AUTO_COMPACT_WINDOW:"150000",CLAUDE_ENV_FILE:($z+"/env.sh"),CLAUDE_CODE_DISABLE_BACKGROUND_TASKS:"1",CLAUDE_CODE_DISABLE_CRON:"1",DISABLE_AUTOUPDATER:"1",CLAUDE_CODE_MAX_TURNS:(if ($role|IN("ci-monitor","usage-monitor","dependabot-merger")) then "300" else "2500" end),BASH_DEFAULT_TIMEOUT_MS:"600000"} else . end |
		if $role=="usage-monitor" and $use_claude then .+{CLAUDE_CONFIG_DIR:$c,DISABLE_AUTOUPDATER:"1"} else . end |
		if $role=="dependabot-merger" then .+{SQUAD_KIT_GH_DEPENDABOT_MERGE:"1"} else . end'
}

project_replace_pc_roles() {
	local target target_id skills runtimes agents id name current desired targets
	pc_role_changed=0
	pc_role_failures=''
	[[ -n ${daemon_id:-} ]] || return 0
	target=$(workspace_version_skill_name "${kit_version:-$(cat "$root/VERSION")}") || die 'バージョンのスキルの名前を作れません。'
	skills=$(mc skill list --output json) || die 'スキルを取得できませんでした。'
	target_id=$(jq -er --arg name "$target" '[.[] | select(.name==$name)] | select(length==1) | .[0].id | strings | select(length>0)' <<<"$skills") || die "バージョンのスキルを読めませんでした: $target"
	runtimes=$(mc runtime list --output json) || die 'ランタイムを取得できませんでした。'
	agents=$(mc agent list --output json) || die 'エージェントを取得できませんでした。'
	targets=$(jq -r --arg owner "$host_owner_id" --arg daemon "$daemon_id" --argjson runtimes "$runtimes" '
		[$runtimes[] | select(.owner_id==$owner and .daemon_id==$daemon) | .id] as $mine |
		.[] | select((.archived_at // null) == null and (.runtime_id as $runtime | $mine | index($runtime) != null)) | [.id, .name] | @tsv' <<<"$agents") || die 'この PC のロールを選べませんでした。'
	while IFS=$'\t' read -r id name; do
		[[ -n $id ]] || continue
		if ! current=$(mc agent get "$id" --output json 2>/dev/null); then
			pc_role_failures+="${name}"$'\n'
			continue
		fi
		if ! desired=$(jq -r --arg target "$target_id" --argjson skills "$skills" '
			[.skills[]?.id] as $ids |
			($skills | map(select(.name | strings | test("\\Asquad-handoff(-v[0-9]+-[0-9]+-[0-9]+)?\\z")) | .id)) as $handoff |
			if any($ids[]; . as $id | $handoff | index($id) != null)
			then ([$ids[] | select(. as $id | $handoff | index($id) == null)] + [$target] | unique | join(","))
			else empty end' <<<"$current"); then
			pc_role_failures+="${name}"$'\n'
			continue
		fi
		[[ -n $desired ]] || continue
		[[ $(jq -r '[.skills[]?.id] | sort | join(",")' <<<"$current") != "$desired" ]] || continue
		if mc agent skills set "$id" --skill-ids "$desired" --output json >/dev/null 2>&1; then
			pc_role_changed=$((pc_role_changed+1))
		else
			pc_role_failures+="${name}"$'\n'
		fi
	done <<<"$targets"
}

project_skills() {
	local skills dir skill_name skill_base result skill_id wanted key target skill_source
	skills=$(mc skill list --output json) || die 'スキルを取得できませんでした。'
	for role in $enabled; do
		wanted='[]'
		while IFS= read -r key; do
			[[ -n $key ]] || continue
			case $key in
			squad-handoff) target=$(workspace_version_skill_name "${kit_version:-$(cat "$root/VERSION")}") || die 'バージョンのスキルの名前を作れません。' ;;
			squad-*) target=$key ;;
			*) target=$project_key-$key ;;
			esac
			project_named "$skills" name "$target"
			if [[ $(jq length <<<"$matches") == 0 ]]; then
				[[ $key != squad-* && -f $root/skeleton/.agents/skills/$key/SKILL.md ]] || die "必要なスキルがありません: $target"
			fi
			wanted=$(jq -c --arg name "$target" '.+[$name]' <<<"$wanted")
		done < <(template_field "$project_work/$role.rendered" skills | tr ',' '\n' | sed 's/^ *//;s/ *$//')
		printf '%s\n' "$wanted" >"$project_work/$role.skill-names"
	done
	for dir in "$root/skeleton/.agents/skills/"*/; do
		[[ -d $dir ]] || continue
		skill_base=$(basename "$dir")
		skill_name=$project_key-$skill_base
		[[ $(template_field "$dir/SKILL.md" name) == "$skill_base" ]] || die 'プロジェクトのスキル名が不正です。'
		project_named "$skills" name "$skill_name"
		skill_id=$(jq -r '.[0].id // empty' <<<"$matches")
		if [[ $skill_base == verify && -n $skill_id ]]; then
			result=$(mc skill get "$skill_id" --with-content --output json) || die '既存の検証スキルを読めませんでした。'
			jq -e --arg id "$skill_id" --arg name "$skill_name" '.id==$id and .name==$name and (.content|type=="string")' >/dev/null <<<"$result" || die '既存の検証スキルの応答が不正です。'
			project_previous_repositories=$(project_verify_repositories "$result") || die '既存の検証スキルのリポジトリを読めませんでした。'
		fi
		if [[ -n $skill_id ]] && { [[ ! -f $root/extension-skills ]] || ! grep -qx "$skill_base" "$root/extension-skills"; }; then continue; fi
		mkdir -p "$project_work/skills/$skill_name"
		cp -R "$dir". "$project_work/skills/$skill_name/" || die 'スキルを準備できませんでした。'
		skill_source="$dir/SKILL.md"
		if [[ $skill_base == verify ]]; then
			template_apply "$project_work/values.json" "$skill_source" >"$project_work/verify.rendered" || die '検証のスキルを展開できませんでした。'
			skill_source="$project_work/verify.rendered"
		fi
		awk -v name="$skill_name" 'NR==1 {inside=1; print; next} inside && /^---$/ {inside=0} inside && /^name: / {$0="name: " name} {print}' "$skill_source" >"$project_work/skills/$skill_name/SKILL.md"
		if [[ -n $skill_id ]]; then
			sync_local_project_skill "$project_work/skills/$skill_name" "$skill_name" "$skill_id"
			continue
		fi
		(cd "$project_work/skills/$skill_name" && zip -qr "$project_work/$skill_name.zip" .) || die 'スキルを ZIP にできませんでした。'
		result=$(mc skill import --file "$project_work/$skill_name.zip" --on-conflict fail --output json) || die 'プロジェクトのスキルを取り込めませんでした。'
		skill_id=$(jq -er --arg name "$skill_name" 'select(.status=="created" and .skill.name==$name) | .skill.id | select(type=="string" and length>0)' <<<"$result") || die 'スキル取り込みの応答が不正です。'
		skills=$(jq -c --arg id "$skill_id" --arg name "$skill_name" '.+[{id:$id,name:$name}]' <<<"$skills")
	done
	project_named "$skills" name "$project_key-verify"
	values=$(jq -c --arg id "$(jq -r '.[0].id // empty' <<<"$matches")" '.+{improve_verify_skill_id:$id}' <<<"$values")
	printf '%s\n' "$values" >"$project_work/values.json"
	for role in $enabled; do
		jq -r --slurpfile names "$project_work/$role.skill-names" '[$names[0][] as $name | .[] | select(.name==$name) | .id] | unique | sort | join(",")' <<<"$skills" >"$project_work/$role.skills"
	done
}

project_mcp() {
	local fallback=null
	[[ $2 == claude-* ]] && fallback='{}'
	if [[ -f $root/extension-mcp.json ]]; then jq -c --arg role "$1" --argjson fallback "$fallback" '.[$role] // $fallback' "$root/extension-mcp.json"; else printf '%s\n' "$fallback"; fi
}
