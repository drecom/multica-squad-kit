# 登録時の応答を使わず、現在の値を定義と比べる。失敗も対象ごとの要確認にする。
installation_result() {
	local status=要確認 reason=${3:-定義と一致しません。}
	if [[ $2 == yes ]]; then status=一致; reason=''; fi
	setup_installation_rows=$(jq -c --arg name "$1" --arg status "$status" --arg reason "$reason" '.+[{name:$name,status:$status,reason:$reason}]' <<<"$setup_installation_rows")
}

installation_workspace() {
	local skills labels name color description matched reason=''
	skills=$(mc skill list --output json 2>/dev/null | jq -ce 'select(type=="array") | map({id,name})' 2>/dev/null) || { skills='[]'; reason='CLI の読み直しに失敗しました。'; }
	matched=no
	if jq -e '[.[]|select(.name=="squad-handoff" and (.id|type=="string" and length>0))]|length==1' >/dev/null <<<"$skills"; then matched=yes; fi
	installation_result '共通スキル squad-handoff' "$matched" "$reason"
	reason=''
	labels=$(mc label list --resource-type issue --output json 2>/dev/null | jq -ce 'select(type=="array") | map({id,name})' 2>/dev/null) || { labels='[]'; reason='CLI の読み直しに失敗しました。'; }
	while IFS='|' read -r name color description; do
		[[ -n $name && $name != \#* ]] || continue
		matched=no
		if jq -e --arg name "$name" '[.[]|select(.name==$name and (.id|type=="string" and length>0))]|length==1' >/dev/null <<<"$labels"; then matched=yes; fi
		installation_result "ラベル $name" "$matched" "$reason"
	done <"$root/common/labels"
}

installation_agents() {
	local role desired name id current skills matched reason
	installation_agents_read=yes
	installation_agent_list=$(mc agent list --output json 2>/dev/null | jq -ce 'select(type=="array" and all(.[]; (.id|type=="string") and (.name|type=="string"))) | map({id,name,owner_id})' 2>/dev/null) || { installation_agent_list='[]'; installation_agents_read=no; }
	for role in $enabled; do
		reason=''
		[[ $installation_agents_read == yes ]] || reason='CLI の読み直しに失敗しました。'
		desired=$(jq -c --arg role "$role" '.[$role]' <<<"$records")
		name=$(jq -r '.name' <<<"$desired"); id=$(jq -r '.id' <<<"$desired")
		skills=$(cat "$project_work/$role.skills")
		current=$(mc agent get "$id" --output json 2>/dev/null | jq -ce 'select(.id|type=="string" and length>0) | {id,name,owner_id,model,thinking_level,runtime_id,max_concurrent_tasks,permission_mode,invocation_targets,skills}' 2>/dev/null) || { current='{}'; reason='CLI の読み直しに失敗しました。'; }
		matched=no
		if printf '%s\n%s\n' "$installation_agent_list" "$current" | jq -se --argjson desired "$desired" --arg owner "$host_owner_id" --arg skills "$skills" '
			.[0] as $list | .[1] |
			([ $list[] | select(.name==$desired.name) ]|length)==1 and any($list[]; .id==$desired.id and .name==$desired.name) and
			.id==$desired.id and .name==$desired.name and .owner_id==$owner and
			.model==$desired.model and .thinking_level==$desired.thinking_level and .runtime_id==$desired.runtime_id and
			.max_concurrent_tasks==$desired.max_concurrent_tasks and .permission_mode=="public_to" and
			([.invocation_targets[]?.target_type]|sort)==["workspace"] and
			([.skills[]?.id]|sort|join(","))==$skills
		' >/dev/null 2>&1; then matched=yes; fi
		installation_result "エージェント $name" "$matched" "$reason"
	done
}

installation_squad() {
	local current roster expected='[]' role wanted id names known matched=no reason=''
	[[ $installation_agents_read == yes ]] || reason='CLI の読み直しに失敗しました。'
	for role in $enabled; do
		wanted=$(template_field "$project_work/$role.rendered" role)
		[[ -n $wanted ]] || continue
		[[ $role != orchestrator ]] || wanted=leader
		id=$(jq -r --arg role "$role" '.[$role].id' <<<"$records")
		expected=$(jq -c --arg id "$id" --arg role "$wanted" '.+[{id:$id,role:$role}]' <<<"$expected")
	done
	names=$(jq -nc --arg roles "$template_roles" --arg prefix "$project_key-" --arg suffix "-$member_key" '[$roles|split(" ")[]|select(length>0)|$prefix+.+$suffix]')
	known=$(jq -c --argjson names "$names" --argjson records "$records" '[.[]|select(.name as $name|$names|index($name)!=null)|.id]+[$records[].id]|unique' <<<"$installation_agent_list")
	current=$(mc squad get "$squad_id" --output json 2>/dev/null | jq -ce 'select(.id|type=="string" and length>0) | {id,name,creator_id,leader_id,instructions}' 2>/dev/null) || { current='{}'; reason='CLI の読み直しに失敗しました。'; }
	roster=$(mc squad member list "$squad_id" --output json 2>/dev/null | jq -ce 'select(type=="array" and all(.[]; (.member_type=="agent" or .member_type=="member") and (.member_id|type=="string"))) | map({member_id,member_type,role})' 2>/dev/null) || { roster=null; reason='CLI の読み直しに失敗しました。'; }
	if [[ $installation_agents_read == yes ]] && jq -e --arg id "$squad_id" --arg name "$squad_name" --arg owner "$host_owner_id" --arg leader "$(jq -r '.orchestrator.id' <<<"$records")" --rawfile instructions "$project_work/squad.instructions" --argjson roster "$roster" --argjson expected "$expected" --argjson known "$known" --argjson people "$member_ids" '
		.id==$id and .name==$name and .creator_id==$owner and .leader_id==$leader and
		.instructions==($instructions|sub("\n+$";"")) and ($roster|type=="array") and
		all($expected[]; . as $wanted | [$roster[]|select(.member_type=="agent" and .member_id==$wanted.id)] | length==1 and .[0].role==$wanted.role) and
		all($people[]; . as $id | any($roster[]; .member_type=="member" and .member_id==$id)) and
		all($roster[]|select(.member_type=="agent"); .member_id as $id |
			($known|index($id))==null or any($expected[]; .id==$id))
	' >/dev/null 2>&1 <<<"$current"; then matched=yes; fi
	installation_result "スクワッド $squad_name" "$matched" "$reason"
}

# 保持の行を足す。比べず、起票の対象（状態が要確認の行）にも入れない。
installation_kept() {
	setup_installation_rows=$(jq -c --arg name "$1" --arg reason "$2" '.+[{name:$name,status:"保持",reason:$reason}]' <<<"$setup_installation_rows")
}

# スクワッドの一覧は、保持の候補が出たときに 1 回だけ読む。応答の形が合わないときは読めなかった扱いにする。
installation_squads() {
	[[ -z $installation_squad_list ]] || return 0
	installation_squad_list=$(mc squad list --output json 2>/dev/null | jq -ce 'select(type=="array" and all(.[]; (.id|type=="string" and length>0) and (.name|type=="string" and length>0))) | map({id,name})' 2>/dev/null) || installation_squad_list=null
}

# メンバーのキーのスクワッドを作った人の ID を、installation_squad_creator に入れる。確認できないときは空にする。
# 一覧の名前（大文字小文字を除く）が 1 件だけ当たり、詳細を読み直した ID と名前が一覧と同じときだけ、作った人を返す。
# スクワッドごとに 1 回だけ詳細を読み、結果を使い回す。名簿（squad member list）は読まない。
installation_squad_creator_of() {
	local match squad_id_of squad_name_of creator cached
	installation_squad_creator=''
	installation_squads
	[[ $installation_squad_list != null ]] || return 0
	match=$(jq -c --arg name "$(printf '%s-%s' "$project_key" "$1" | LC_ALL=C tr '[:lower:]' '[:upper:]')" '[.[]|select((.name|ascii_downcase)==($name|ascii_downcase))] | select(length==1) | .[0]' <<<"$installation_squad_list")
	[[ -n $match ]] || return 0
	squad_id_of=$(jq -r '.id' <<<"$match"); squad_name_of=$(jq -r '.name' <<<"$match")
	cached=$(jq -r --arg id "$squad_id_of" 'if has($id) then .[$id] else "?" end' <<<"$installation_squad_creators")
	if [[ $cached == '?' ]]; then
		creator=$(mc squad get "$squad_id_of" --output json 2>/dev/null | jq -r --arg id "$squad_id_of" --arg name "$squad_name_of" 'select(.id==$id and .name==$name and (.creator_id|type=="string" and length>0)) | .creator_id' 2>/dev/null) || creator=''
		installation_squad_creators=$(jq -c --arg id "$squad_id_of" --arg creator "$creator" '.+{($id):$creator}' <<<"$installation_squad_creators")
		cached=$creator
	fi
	installation_squad_creator=$cached
}

# 担当のエージェントの ID が、同じプロジェクトに導入された別のメンバーの役なら、その名前を installation_other_name に入れて真を返す。
# 見分け方は docs/installation-held-autopilots.md の「別のメンバーの役の見分け方」。名前の形は役とキーを読むためだけに使い、
# 信頼はエージェントの持ち主（自分か member_ids の人）と、スクワッドを作った人の一致に置く。
# 同じ担当の確認は、1 回の導入の確認の中で 1 回だけにする。
installation_other_member_agent() {
	local entry name owner rest role key known matched_name='' cached
	installation_other_name=''
	[[ $installation_agents_read == yes ]] || return 1
	cached=$(jq -r --arg id "$1" 'if has($id) then .[$id] else "?" end' <<<"$installation_other_cache")
	if [[ $cached != '?' ]]; then
		[[ -n $cached ]] || return 1
		installation_other_name=$cached
		return 0
	fi
	entry=$(jq -c --arg id "$1" --arg owner "$host_owner_id" --argjson people "$member_ids" '
		map(select(.id==$id)) | select(length==1) | .[0] |
		select((.name|test("[[:cntrl:]]")|not) and (.owner_id|type=="string" and length>0)) |
		select(.owner_id as $actual | $actual==$owner or ($people|index($actual))!=null)
	' <<<"$installation_agent_list")
	# シェルに渡す前に制御文字を除外し、名前の末尾まで照合する。
	name=$(jq -r '.name' <<<"$entry")
	if [[ $name == "$project_key-"?*-?* ]]; then
		owner=$(jq -r '.owner_id' <<<"$entry")
		rest=${name#"$project_key-"}
		key=${rest##*-}
		role=${rest%-*}
		if valid_key "$key" && [[ $key != "$member_key" ]]; then
			# 役は、原本と拡張の役の 1 つと完全に同じものだけにする。
			for known in $template_roles; do
				[[ $known == "$role" ]] || continue
				installation_squad_creator_of "$key"
				if [[ $installation_squad_creator == "$owner" ]]; then
					matched_name=$name
				fi
				break
			done
		fi
	fi
	installation_other_cache=$(jq -c --arg id "$1" --arg name "$matched_name" '.+{($id):$name}' <<<"$installation_other_cache")
	[[ -n $matched_name ]] || return 1
	installation_other_name=$matched_name
}

installation_autopilots() {
	local list desired title id assignee current matched reason list_reason='' held shared installation_other_name
	list=$(mc autopilot list --output json 2>/dev/null | jq -ce '.autopilots | select(type=="array") | map({id,title})' 2>/dev/null) || { list='[]'; list_reason='CLI の読み直しに失敗しました。'; }
	while IFS= read -r desired; do
		reason=$list_reason
		IFS=$'\037' read -r title shared <<<"$(jq -r '[.title, (.shared_title // false | tostring)] | join("\u001f")' <<<"$desired")"
		id=$(jq -r --arg title "$title" '[.[]|select(.title==$title)] | if length==1 then .[0].id else empty end' <<<"$list")
		matched=no
		if [[ -n $id ]]; then
			# Webhook の認証情報は通常の取得結果からも除いてから受け取る。
			current=$(mc autopilot get "$id" --output json 2>/dev/null | jq -ce 'select(.autopilot.id|type=="string" and length>0) | {autopilot:(.autopilot|{id,title,status,project_id,assignee_type,assignee_id,execution_mode,description}),triggers:[.triggers[]|{kind,enabled,cron_expression,timezone}]}' 2>/dev/null) || { current='{}'; reason='CLI の読み直しに失敗しました。'; }
			# 別のメンバーの役が担当する、題がメンバーの間で共通の定義は、こちらからは直せないので比べずに保持とする。
			# 読み直した ID と題が、一覧と定義と同じことも確認する。
			held=$(printf '%s\n' "$current" | jq -r --arg id "$id" --arg title "$title" --arg project "$project_id" --arg shared "$shared" 'select(.autopilot.id==$id and .autopilot.title==$title and .autopilot.project_id==$project and .autopilot.assignee_type=="agent" and $shared=="true") | .autopilot.assignee_id' 2>/dev/null) || held=''
			if [[ -n $held ]] && installation_other_member_agent "$held"; then
				installation_kept "オートパイロット $title" "保持（別の担当: ${installation_other_name}）"
				continue
			fi
			assignee=$(jq -r --arg name "$(jq -r '.agent' <<<"$desired")" '[.[]|select(.name==$name)|.id] | if length==1 then .[0] else empty end' <<<"$records")
			if printf '%s\n%s\n' "$desired" "$current" | jq -se --arg id "$id" --arg project "$project_id" --arg assignee "$assignee" '
				.[0] as $desired | .[1] | .autopilot as $current | $current.id==$id and $current.title==$desired.title and ($current.status=="active" or $current.status=="paused") and
				$current.project_id==$project and $current.assignee_type=="agent" and $current.assignee_id==$assignee and
				$current.execution_mode==$desired.mode and $current.description==($desired.instructions|sub("\n+$";"")) and
				(if $desired.trigger=="webhook" then any(.triggers[]; .kind=="webhook" and .enabled==true) and all(.triggers[]; .kind!="schedule")
				else [.triggers[]|select(.kind=="schedule")][0] | .enabled==true and .cron_expression==$desired.cron and .timezone==$desired.timezone end)
			' >/dev/null 2>&1; then
				if [[ $(jq -r '.autopilot.status' <<<"$current") == active ]]; then matched=yes
				else reason='一時停止しています。止めたままでよいか確認し、動かすなら画面で再開してください。'; fi
			fi
		fi
		installation_result "オートパイロット $title" "$matched" "$reason"
	done < <(jq -c '.[]' "$project_work/autopilots.json")
}

installation_runtimes() {
	local list provider id matched reason=''
	list=$(mc runtime list --output json 2>/dev/null | jq -ce 'select(type=="array") | map({id,provider,status})' 2>/dev/null) || { list='[]'; reason='CLI の読み直しに失敗しました。'; }
	for provider in claude codex; do
		uses_runtime "$provider" || continue
		case $provider in claude) id=${claude_runtime_id:-} ;; codex) id=${codex_runtime_id:-} ;; esac
		matched=no
		if jq -e --arg id "$id" --arg provider "$provider" '[.[]|select(.id==$id and .provider==$provider and .status=="online")]|length==1' >/dev/null <<<"$list"; then matched=yes; fi
		installation_result "ランタイム $provider" "$matched" "$reason"
	done
}

verify_project_installation() {
	local installation_agent_list='[]' installation_agents_read=no installation_squad_list='' installation_squad_creators='{}' installation_other_cache='{}' installation_squad_creator targets
	setup_installation_rows='[]'
	installation_workspace
	installation_agents
	installation_squad
	installation_autopilots
	installation_runtimes
	targets=$(jq -c '[.[]|select(.status=="要確認")|.name]|unique' <<<"$setup_installation_rows")
	if [[ $(jq length <<<"$targets") != 0 ]]; then queue_project_issue installation-check "$targets" "$host_owner_id"; fi
}

project_installation_completion() {
	local name status reason
	[[ $(jq length <<<"${setup_installation_rows:-[]}") != 0 ]] || return 0
	printf '\n'
	while IFS=$'\t' read -r name status reason; do
		printf '  '
		case $status in
			要確認) ui_mark out warn "$name" "$reason" ;;
			保持) ui_mark out keep "$name" "$reason" ;;
			*) ui_mark out ok "$name" ;;
		esac
	done < <(jq -r '.[] | [.name,.status,.reason] | @tsv' <<<"$setup_installation_rows")
}
