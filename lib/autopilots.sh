autopilot_sections() {
	jq -Rs '
		reduce (split("\n")[]) as $line ({sections:[],current:null,code:false};
			if .code then
				if $line=="```" then .code=false else .current.instructions+=($line+"\n") end
			elif ($line|startswith("## ")) then
				if .current!=null then .sections+=[.current] else . end |
				.current={title:($line|ltrimstr("## ")),instructions:""}
			elif .current==null then .
			elif $line=="```text" then .code=true
			elif ($line|startswith("- 範囲: ")) then .current.scope=($line|capture("^- 範囲: `(?<scope>[^`]+)`$").scope)
			elif ($line|startswith("- 担当: ")) then .current.agent=($line|ltrimstr("- 担当: "))
			elif ($line|startswith("- 実行: ")) then .current.mode=($line|capture("^- 実行: `(?<mode>[^`]+)`$").mode)
			elif ($line|startswith("- トリガー: ")) then .current.trigger=($line|(capture("^- トリガー: `(?<kind>[^`]+)`$") // error("オートパイロットの定義が不正: トリガー行の書式")).kind)
			elif ($line|startswith("- スケジュール: ")) then
				($line|capture("^- スケジュール: `(?<cron>[^`]+)`（(?<timezone>[^）]+)）$")) as $schedule |
				.current.cron=$schedule.cron | .current.timezone=$schedule.timezone
			else . end) |
		if .code then error("閉じていない指示のコードブロック") else
			.sections + (if .current==null then [] else [.current] end)
		end | if all(.[]; (.title|type=="string" and length>0) and (.agent|type=="string" and length>0) and
			(.scope=="repository" or .scope=="member") and
			(.mode=="create_issue" or .mode=="run_only") and (.instructions|length>0) and
			(if .trigger=="webhook" then (has("cron")|not) and (has("timezone")|not)
			else (has("trigger")|not) and (.cron|type=="string" and length>0) and (.timezone|type=="string" and length>0) end))
		then . else error("オートパイロットの定義が不正") end' "$1"
}

autopilot_templates() {
	jq -Rs '
		reduce (split("\n")[]) as $line ({sections:[],current:null,code:false};
			if .code then
				.current.lines+=[$line] | if $line=="```" then .code=false else . end
			elif ($line|startswith("## ")) then
				if .current!=null then .sections+=[.current] else . end |
				.current={name:($line|ltrimstr("## ")|split(" {{")[0]),lines:[$line]}
			elif .current==null then .
			else .current.lines+=[$line] |
				if $line=="```text" then .code=true
				elif ($line|startswith("- 範囲: ")) then .current.scope=($line|capture("^- 範囲: `(?<scope>[^`]+)`$").scope)
				else . end
			end) |
		if .code then error("閉じていない指示のコードブロック") else
			.sections + (if .current==null then [] else [.current] end) |
			map(.+{text:(.lines|join("\n"))}|.+{shared:((.scope // "") == "repository" and ([.lines[0] | scan("\\{\\{(?<key>[A-Za-z0-9_.-]+)\\}\\}") | .[0]] | all(.[]; . == "project_key" or . == "project_name" or . == "project_id" or . == "repository")))}|del(.lines))
		end' "$1"
}

autopilot_schedule_mark() {
	awk '
		code { if ($0 == "```") code = 0; print; next }
		$0 == "```text" { code = 1; print; next }
		index($0, "- スケジュール: ") == 1 { gsub(/\{\{schedule_minute\}\}/, "SCHEDULE_MINUTE") }
		{ print }
	'
}

autopilot_schedule_minute() {
	local hash
	hash=$(printf '%s\n%s' "$1" "$2" | shasum -a 256) || return 1
	hash=${hash:0:8}
	[[ $hash =~ ^[0-9a-f]{8}$ ]] || return 1
	printf '%s\n' "$((16#$hash % 59 + 1))"
}

autopilot_schedule_minutes() {
	local file=$1 title minute minutes='{}'
	while IFS= read -r title; do
		[[ -n ${workspace_id:-} ]] || die 'オートパイロットのスケジュールの分を決めるワークスペースがありません。'
		minute=$(autopilot_schedule_minute "$workspace_id" "$title") || die 'オートパイロットのスケジュールの分を決められませんでした。'
		minutes=$(jq -c --arg title "$title" --arg minute "$minute" '.+{($title):$minute}' <<<"$minutes")
	done < <(jq -r '.[] | select(.cron // "" | contains("SCHEDULE_MINUTE")) | .title' "$file")
	jq --argjson minutes "$minutes" 'map(if (.cron // "" | contains("SCHEDULE_MINUTE")) then .title as $title | .cron |= gsub("SCHEDULE_MINUTE"; $minutes[$title]) else . end)' "$file" >"$file.new" || die 'オートパイロットのスケジュールの分を書けませんでした。'
	jq -e 'all(.[]; .cron // "" | test("SCHEDULE_MINUTE|\\{|\\}") | not)' "$file.new" >/dev/null || die 'オートパイロットのスケジュールに差し込みが残っています。'
	mv "$file.new" "$file"
}

prepare_autopilots() {
	local definitions section role title entry repo repo_url name scope shared_list targets='{}' first=yes
	jq -e 'type=="array" and length>0 and all(.[]; .repository|type=="string" and test("^[a-z0-9][a-z0-9_.-]*/[a-z0-9_.-]+$")) and ([.[].repository]|length==(unique|length))' >/dev/null <<<"$selected_repositories" || die 'オートパイロットのリポジトリの一覧が不正です。'
	template_filter "$enabled" "$root/common/autopilots.md" >"$project_work/autopilots.filtered" || die 'オートパイロットのロールのマークが不正です。'
	autopilot_templates "$project_work/autopilots.filtered" >"$project_work/autopilots.templates" || die 'オートパイロットのセクションを読めませんでした。'
	if [[ -f $root/extension-autopilot-targets.json ]]; then
		targets=$(cat "$root/extension-autopilot-targets.json") || die 'autopilot-targets.json を読めません。'
	fi
	printf '[]\n' >"$project_work/autopilots.json"
	while IFS= read -r entry; do
		repo=$(jq -r '.repository' <<<"$entry")
		repo_url=$(jq -er '.url | select(type=="string" and length>0)' <<<"$entry") || die 'オートパイロットのチェックアウト URL が不正です。'
		: >"$project_work/autopilots.rendered"
		shared_list=''
		while IFS= read -r section; do
			if [[ $(jq -r '.scope' <<<"$section") == member && $first != yes ]]; then continue; fi
			name=$(jq -r '.name' <<<"$section")
			scope=$(jq -r '.scope // ""' <<<"$section")
			[[ $scope == repository ]] || name=''
			if [[ -n $name ]] && jq -e --arg name "$name" --arg repo "$repo" 'has($name) and (.[$name]|has($repo)|not)' >/dev/null <<<"$targets"; then continue; fi
			shared_list+="${shared_list:+,}$(jq -r '.shared' <<<"$section")"
			jq --arg repo "$repo" --arg repo_url "$repo_url" --arg name "$name" --argjson targets "$targets" '.+{repository:$repo,repository_url:$repo_url}+(if $name=="" then {} else ($targets[$name][$repo] // {}) end)' "$project_work/values.json" >"$project_work/autopilot.values" || die 'オートパイロットの値を読めませんでした。'
			jq -jr '.text' <<<"$section" | autopilot_schedule_mark >"$project_work/autopilot.template" || die 'オートパイロットのスケジュールを読めませんでした。'
			template_apply "$project_work/autopilot.values" "$project_work/autopilot.template" >>"$project_work/autopilots.rendered" || die 'オートパイロットを展開できませんでした。'
			printf '\n' >>"$project_work/autopilots.rendered"
		done < <(jq -c '.[]' "$project_work/autopilots.templates")
		printf '[%s]\n' "$shared_list" >"$project_work/autopilots.shared"
		autopilot_sections "$project_work/autopilots.rendered" >"$project_work/autopilots.sections" || die 'オートパイロットの定義を読めませんでした。'
		jq -e --slurpfile sections "$project_work/autopilots.sections" --slurpfile shared "$project_work/autopilots.shared" '($sections[0]|length)==($shared[0]|length)' >/dev/null <<<'null' || die 'オートパイロットの定義の数が合いません。'
		jq --arg repo "$repo" --arg first "$first" --slurpfile sections "$project_work/autopilots.sections" --slurpfile shared "$project_work/autopilots.shared" '.+[$sections[0] | to_entries[] | .value+{shared_title:$shared[0][.key]} | select(.scope=="repository" or $first=="yes") | .+{repository:(if .scope=="repository" then $repo else null end)}]' "$project_work/autopilots.json" >"$project_work/autopilots.new"
		mv "$project_work/autopilots.new" "$project_work/autopilots.json"
		first=no
	done < <(jq -c '.[]' <<<"$selected_repositories")
	jq -e --argjson records "$records" 'all(.[]; .agent as $name | any($records[]; .name==$name and (.id|length>0)))' "$project_work/autopilots.json" >/dev/null || die 'オートパイロットの担当が有効なロールではありません。'
	jq -e '[.[].title] | length==(unique|length)' "$project_work/autopilots.json" >/dev/null || die 'オートパイロットの名前が重複しています。'
	autopilot_schedule_minutes "$project_work/autopilots.json"
	template_filter "$template_roles" "${autopilots_known_source:-$root/common/autopilots.md}" "${autopilots_known_source:+inactive}" >"$project_work/autopilots.all" || die '元のオートパイロットのマークが不正です。'
	: >"$project_work/autopilots.notified"
	autopilot_known_entries "$project_work/autopilots.all" "$project_work/autopilots.known" notify
	if [[ -n ${autopilots_known_source:-} ]]; then
		template_filter "$template_roles" "$autopilots_known_source" active >"$project_work/autopilots.marked" || die '元のオートパイロットのマークが不正です。'
		autopilot_known_entries "$project_work/autopilots.marked" "$project_work/autopilots.marked.known" quiet
		jq -c --slurpfile known "$project_work/autopilots.known" --slurpfile current "$project_work/autopilots.json" --rawfile notified "$project_work/autopilots.notified" '.[] | . as $entry | select(($notified|split("\n")|index($entry.raw))==null) | select(($known[0]|any(.[]; .title==$entry.title))|not) | select(($current[0]|any(.[]; if $entry.scope=="repository" then (.title|startswith($entry.title)) else .title==$entry.title end))|not)' "$project_work/autopilots.marked.known" >"$project_work/autopilots.dropped"
		autopilot_report_dropped "$project_work/autopilots.dropped"
	fi
}

autopilot_report_dropped() {
	local section title
	while IFS= read -r section; do
		title=$(jq -r '.title' <<<"$section")
		ui_notice warn "$title" '以前の拡張の記録の条件のマークに今は無いロールのキーがあるため対象から外しました。登録済みの同じ名前のものは更新も一時停止もされません。不要なら手で止めてください' || printf '以前の拡張の記録の条件のマークに今は無いロールのキーがあるため、オートパイロット「%s」を対象から外しました。登録済みの同じ名前のものは更新も一時停止もされません。不要なら手で止めてください（%s）\n' "$title" "${extension_inventory:-$autopilots_known_source}" >&2
	done <"$1"
}

autopilot_known_entries() {
	local source=$1 out=$2 mode=$3 definitions section role title
	definitions=$(autopilot_sections "$source") || die '元のオートパイロットの定義を読めませんでした。'
	printf '[]\n' >"$out"
	while IFS= read -r section; do
		role=$(jq -er '.agent | capture("^\\{\\{agent\\.(?<role>[a-z-]+)\\.name\\}\\}$").role' <<<"$section") || die '元のオートパイロットの担当が不正です。'
		if [[ " $template_roles " != *" $role "* ]]; then
			[[ -n ${autopilots_known_source:-} ]] || die '未知のロールがオートパイロットの担当です。'
			if [[ $mode == notify ]]; then
			title=$(jq -r '.title' <<<"$section")
			printf '%s\n' "$title" >>"$project_work/autopilots.notified"
			ui_notice warn "$title" "以前の拡張の記録のロール ${role} は今は無いため対象から外しました。登録済みの同じ名前のものは更新も一時停止もされません" || printf '以前の拡張の記録のロール %s は今は無いため、オートパイロット「%s」を対象から外しました。登録済みの同じ名前のものは更新も一時停止もされません（%s）\n' "$role" "$title" "${extension_inventory:-$autopilots_known_source}" >&2
			continue
			fi
		fi
		if [[ $(jq -r '.scope' <<<"$section") == repository ]]; then
			jq -er '.title|select(endswith(" {{repository}}"))|rtrimstr("{{repository}}")' <<<"$section" >"$project_work/autopilot.title" || die 'リポジトリごとの名前は repository で終えてください。'
		else
			jq -jr '.title' <<<"$section" >"$project_work/autopilot.title"
		fi
		title=$(template_apply "$project_work/values.json" "$project_work/autopilot.title") || {
			[[ -n ${autopilots_known_source:-} ]] || die 'オートパイロットの名前を展開できませんでした。'
			title=$(cat "$project_work/autopilot.title")
		}
		jq --arg role "$role" --arg title "$title" --arg raw "$(jq -r '.title' <<<"$section")" --arg scope "$(jq -r '.scope' <<<"$section")" '.+[{role:$role,title:$title,raw:$raw,scope:$scope}]' "$out" >"$project_work/known.new"
		mv "$project_work/known.new" "$out"
	done < <(jq -c 'reduce .[] as $item ([]; if any(.[]; .title==$item.title) then . else .+[$item] end) | .[]' <<<"$definitions")
}

sync_project_autopilots() {
	local managed=$1 list current record title id role assignee mode instructions cron timezone triggers schedule result known prefix former wanted repo action
	local auto_total progress=0
	ui_phase_start 10
	auto_total=$(jq length "$project_work/autopilots.json") || die 'オートパイロットの件数を読めませんでした。'
	ui_phase_progress 0 "$auto_total"
	ui_phase_active || printf 'オートパイロット 0/%s（既存の設定を確認中）\n' "$auto_total" >&2
	list=$(mc autopilot list --output json) || die 'オートパイロットを取得できませんでした。'
	jq -e '.autopilots|type=="array" and all(.[]; (.id|type=="string" and length>0) and (.title|type=="string") and (.assignee_id|type=="string"))' >/dev/null <<<"$list" || die 'オートパイロット一覧の応答が不正です。'
	list=$(jq -c '.autopilots' <<<"$list")
	while IFS= read -r record; do
		title=$(jq -r '.title' <<<"$record")
		progress=$((progress+1))
		ui_phase_progress "$((progress-1))" "$auto_total" "$title"
		ui_phase_active || printf 'オートパイロット %s/%s を設定中: %s\n' "$progress" "$auto_total" "$title" >&2
		assignee=$(jq -er --arg name "$(jq -r '.agent' <<<"$record")" '[.[]|select(.name==$name)] | select(length==1) | .[0].id' <<<"$records") || die '担当の実 ID がありません。'
		project_named "$list" title "$title"
		current=$(jq -c '.[0] // empty' <<<"$matches")
		former=''
		if [[ -z $current ]]; then
			former=$(autopilot_former_title "$title") || die '前の名前の一覧を読めませんでした。'
			if [[ -n $former ]]; then
				project_named "$list" title "$former"
				current=$(jq -c '.[0] // empty' <<<"$matches")
				if [[ -n $current ]] && ! autopilot_owned "$current" "$managed"; then current=''; fi
				[[ -n $current ]] || former=''
			fi
		fi
		if [[ -n $current ]]; then
			if ! autopilot_owned "$current" "$managed"; then
				ui_notice warn "$title" '保持しました（別の担当またはプロジェクト）' || printf 'オートパイロットを保持しました（別の担当またはプロジェクト）: %s\n' "$title" >&2
				continue
			fi
			id=$(jq -r '.id' <<<"$current")
			result=$(mc autopilot get "$id" --output json) || die 'オートパイロットを読めませんでした。'
			current=$(jq -ec --arg id "$id" '.autopilot | select(.id==$id)' <<<"$result") || die 'オートパイロットの応答が不正です。'
			autopilot_owned "$current" "$managed" || die 'オートパイロットの担当かプロジェクトが変わりました。'
			if [[ -n $former ]]; then
				mc autopilot update "$id" --title "$title" --output json >/dev/null || die "オートパイロットの名前を変えられませんでした: $title"
			fi
		else
			id=''
		fi
		mode=$(jq -r '.mode' <<<"$record"); instructions=$(jq -r '.instructions|sub("\n+$";"")' <<<"$record")
		cron=$(jq -r '.cron' <<<"$record"); timezone=$(jq -r '.timezone' <<<"$record")
		if [[ -z $id ]]; then
			result=$(mc autopilot create --title "$title" --description "$instructions" --mode "$mode" --project "$project_id" --agent "$assignee" --output json) || die "オートパイロットを作れませんでした: $title"
			id=$(jq -er '(.id // .autopilot.id) | select(type=="string" and length>0)' <<<"$result") || die 'オートパイロット作成の応答が不正です。'
			created_autopilots=$((${created_autopilots:-0}+1))
		elif ! { printf '%s\n' "$current"; printf '%s' "$instructions" | jq -Rs .; } | jq -se --arg mode "$mode" --arg assignee "$assignee" '.[0] as $current | .[1] as $instructions | $current | .description==$instructions and .execution_mode==$mode and .assignee_id==$assignee' >/dev/null; then
			mc autopilot update "$id" --description "$instructions" --mode "$mode" --project "$project_id" --agent "$assignee" --output json >/dev/null || die "オートパイロットを更新できませんでした: $title"
		fi
		if [[ $(jq -r '.trigger // "schedule"' <<<"$record") == webhook ]]; then
			triggers=$(mc autopilot trigger-list "$id" --output json) || die 'オートパイロットのトリガーを読めませんでした。'
			jq -e '.triggers | type=="array" and all(.[]; (.id|type=="string" and length>0) and (.kind|type=="string"))' >/dev/null <<<"$triggers" || die 'トリガーの応答が不正です。'
			if jq -e 'any(.triggers[]; .kind=="schedule")' >/dev/null <<<"$triggers"; then
				die "Webhook だけの定義に既存のスケジュールがあります。人間が確認して外してから再実行してください: $title"
			fi
			if ! jq -e 'any(.triggers[]; .kind=="webhook")' >/dev/null <<<"$triggers"; then
				mc autopilot trigger-add "$id" --kind webhook --label 'プロジェクトの拡張' --output json >/dev/null || die 'Webhook のトリガーを追加できませんでした。'
			fi
			continue
		fi
		triggers=$(mc autopilot trigger-list "$id" --output json) || die 'オートパイロットのスケジュールを読めませんでした。'
		schedule=$(jq -ec '.triggers | select(type=="array" and all(.[]; (.id|type=="string" and length>0))) | map(select(.kind=="schedule"))' <<<"$triggers") || die 'スケジュールの応答が不正です。'
		if [[ $(jq length <<<"$schedule") == 0 ]]; then
			mc autopilot trigger-add "$id" --kind schedule --cron "$cron" --timezone "$timezone" --output json >/dev/null || die 'スケジュールを追加できませんでした。'
		elif ! jq -e --arg cron "$cron" --arg timezone "$timezone" '.[0].cron_expression==$cron and .[0].timezone==$timezone' >/dev/null <<<"$schedule"; then
			mc autopilot trigger-update "$id" "$(jq -r '.[0].id' <<<"$schedule")" --cron "$cron" --timezone "$timezone" --output json >/dev/null || die 'スケジュールを更新できませんでした。'
		fi
	done < <(jq -c '.[]' "$project_work/autopilots.json")
	while IFS= read -r known; do
		role=$(jq -r '.role' <<<"$known"); prefix=$(jq -r '.title' <<<"$known")
		former=$(autopilot_former_title "$prefix") || die '前の名前の一覧を読めませんでした。'
		while IFS= read -r current; do
			title=$(jq -r '.title' <<<"$current"); action=''
			if [[ $(jq -r '.scope' <<<"$known") == repository ]]; then
				[[ $title == "$prefix"* ]] || continue
				repo=${title#"$prefix"}
				[[ $repo =~ ^[a-z0-9][a-z0-9_.-]*/[a-z0-9_.-]+$ ]] || continue
				if ! jq -e --arg repo "$repo" 'any(.[]; .repository==$repo)' >/dev/null <<<"$selected_repositories"; then action=pause; fi
			else
				[[ $title == "$prefix" || ( -n $former && $title == "$former" ) ]] || continue
			fi
			if [[ -z $action ]]; then
				wanted=$title
				[[ $title != "$former" ]] || wanted=$prefix
				if [[ " $enabled " == *" $role "* ]] && jq -e --arg title "$wanted" 'any(.[]; .title==$title)' "$project_work/autopilots.json" >/dev/null; then continue; fi
				assignee=$(jq -r --arg role "$role" '.[$role].id // empty' <<<"$managed")
				[[ -n $assignee && $(jq -r '.assignee_id' <<<"$current") == "$assignee" ]] || continue
				action=pause
			fi
			jq -e --arg project "$project_id" '.project_id==$project' >/dev/null <<<"$current" || continue
			if ! autopilot_owned "$current" "$managed"; then
				ui_notice warn "$title" '保持しました（別の担当）' || printf 'オートパイロットを保持しました（別の担当）: %s\n' "$title" >&2
				continue
			fi
			id=$(jq -r '.id' <<<"$current")
			result=$(mc autopilot get "$id" --output json) || die '整理するオートパイロットを読めませんでした。'
			current=$(jq -ec --arg id "$id" --arg title "$title" '.autopilot | select(.id==$id and .title==$title)' <<<"$result") || die '整理するオートパイロットの応答が不正です。'
			autopilot_owned "$current" "$managed" || die '整理するオートパイロットの担当かプロジェクトが変わりました。'
			jq -e '.status=="active" or .status=="paused"' >/dev/null <<<"$current" || die '一時停止するオートパイロットの状態が不正です。'
			if [[ $(jq -r '.status' <<<"$current") != paused ]]; then
				mc autopilot update "$id" --status paused --output json >/dev/null || die "外した定義のオートパイロットを一時停止できませんでした: $title"
			fi
			ui_notice drop "$title" '一時停止しました（外したリポジトリ・ロール・定義。履歴は保持）' || printf '外したリポジトリ・ロール・定義のオートパイロットを一時停止しています（履歴は保持）: %s\n' "$title" >&2
			setup_removed_targets=$(jq -c --arg name "$title" '.+[$name]|unique' <<<"${setup_removed_targets:-[]}")
		done < <(jq -c '.[]' <<<"$list")
	done < <(jq -c '.[]' "$project_work/autopilots.known")
	ui_phase_done_counted "$auto_total"
}

autopilot_former_title() {
	jq -r --arg title "$1" 'to_entries[] | .key as $new | select($title|startswith($new)) | .value + ($title|ltrimstr($new))' "${BASH_SOURCE[0]%/*}/renamed-titles.json"
}

autopilot_owned() {
	printf '%s\n%s\n' "$2" "$1" | jq -se --arg project "$project_id" '. as [$managed,$current] | $current | .project_id==$project and .assignee_type=="agent" and (.assignee_id as $id | any($managed[]; .id==$id))' >/dev/null
}
