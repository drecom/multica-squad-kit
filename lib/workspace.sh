prepare_workspace() (
	local workspace_work
	mkdir -p "$root/tmp" || die '作業用の置き場を作れませんでした。'
	workspace_work=$(mktemp -d "$root/tmp/workspace.XXXXXX") || die '作業用の置き場を作れませんでした。'
	trap 'rm -rf -- "$workspace_work"' EXIT
	sync_workspace_labels
	sync_common_skills
)

sync_workspace_labels() {
	local labels name color description matches id result
	awk -F'|' '
		/^[[:space:]]*($|#)/ {next}
		NF!=3 || $1=="" || $3=="" || length($2)!=7 || $2!~/^#[0-9a-fA-F]+$/ || seen[$1]++ {bad=1}
		END {exit bad}
	' "$root/common/labels" || die 'ラベルの定義が不正です。'
	labels=$(mc label list --resource-type issue --output json) || die 'ラベルを取得できませんでした。'
	jq -e 'type=="array" and all(.[]; (.id|type=="string" and length>0) and (.name|type=="string" and length>0))' >/dev/null <<<"$labels" || die 'ラベルの応答が不正です。'
	while IFS='|' read -r name color description; do
		[[ -n $name && $name != \#* ]] || continue
		matches=$(jq -c --arg name "$name" '[.[] | select(.name==$name)]' <<<"$labels")
		[[ $(jq length <<<"$matches") -le 1 ]] || die "同名のラベルが複数あります: $name"
		id=$(jq -r '.[0].id // empty' <<<"$matches")
		if [[ -z $id ]]; then
			result=$(mc label create --resource-type issue --name "$name" --color "$color" --description "$description" --output json) || die "ラベルを作れませんでした: $name"
			jq -e '(.id|type=="string" and length>0)' >/dev/null <<<"$result" || die 'ラベル作成の応答が不正です。'
		elif ! jq -e --arg color "$color" --arg description "$description" '.[0].color==$color and (.[0].description // "")==$description' >/dev/null <<<"$matches"; then
			mc label update "$id" --color "$color" --description "$description" --output json >/dev/null || die "ラベルを更新できませんでした: $name"
		fi
	done < <(awk '!/^[[:space:]]*($|#)/' "$root/common/labels")
}

workspace_skill_field() {
	awk -v key="$2" '
		NR==1 && $0=="---" {inside=1; next}
		inside && $0=="---" {exit}
		inside && index($0,key ": ")==1 {sub(/^[^:]+: */, ""); print; exit}
	' "$1"
}

workspace_read_skill() {
	remote_skill=$(mc skill get "$1" --with-content --output json) || return 1
	jq -e --arg id "$1" --arg name "$skill_name" '
		.id==$id and .name==$name and (.content|type=="string") and
		(.files|type=="array" and all(.[]; (.id|type=="string" and length>0) and (.path|type=="string" and length>0) and (.content|type=="string")))
	' >/dev/null <<<"$remote_skill" || return 2
}

workspace_read_common_skill() {
	remote_skill=$(mc skill get "$1" --output json) || return 1
	jq -e --arg id "$1" --arg name "$skill_name" '
		def sha256: type=="string" and test("\\A[0-9a-f]{64}\\z");
		.id==$id and .name==$name and (.content_hash|sha256) and
		(.files|type=="array" and all(.[]; (.id|type=="string" and length>0) and (.path|type=="string" and length>0) and (.content_hash|sha256)))
	' >/dev/null <<<"$remote_skill" || return 2
}

read_workspace_skill() {
	local status=0
	"${2:-workspace_read_skill}" "$1" || status=$?
	[[ $status -ne 1 ]] || die "共通スキルを読めませんでした: $skill_name"
	[[ $status -eq 0 ]] || die "共通スキルの応答が不正です: $skill_name"
}

workspace_skill_same() {
	printf '%s\n%s\n' "$remote_skill" "$skill_files" | jq -se --rawfile content "$skill_dir/SKILL.md" --arg description "$skill_description" '
		.[0] as $remote | .[1] as $files |
		($remote.content|sub("\n+$";""))==($content|sub("\n+$";"")) and ($remote.description // "")==$description and
		($remote.files|map({path,content})|sort_by(.path))==($files|sort_by(.path))
	' >/dev/null
}

workspace_actor() {
	local profile
	[[ -z ${workspace_actor_id:-} ]] || return 0
	profile=$(mc user profile get --output json) || die '実行する人を取得できませんでした。'
	workspace_actor_id=$(jq -er '.id | select(type=="string" and length>0)' <<<"$profile") || die '実行する人の ID が不正です。'
	workspace_people=$(mc workspace member list --output json) || die 'ワークスペースのメンバーを取得できませんでした。'
	jq -e 'type=="array" and all(.[]; (.user_id|type=="string") and (.role|type=="string") and (.name|type=="string"))' >/dev/null <<<"$workspace_people" || die 'ワークスペースのメンバーの応答が不正です。'
}

workspace_local_files() {
	skill_description=$(workspace_skill_field "$skill_dir/SKILL.md" description)
	skill_files='[]'
	local file path
	while IFS= read -r -d '' file; do
		[[ $file != "$skill_dir/SKILL.md" ]] || continue
		path=${file#"$skill_dir"/}
		skill_files=$(jq -c --arg path "$path" --rawfile content "$file" '.+[{path:$path,content:$content}]' <<<"$skill_files") || die 'スキルの補助ファイルを読めません。'
	done < <(find "$skill_dir" -type f -print0)
}

workspace_can_update() {
	workspace_actor
	local creator
	creator=$(jq -r '.created_by // empty' <<<"$remote_skill")
	if [[ $creator == "$workspace_actor_id" ]] || jq -e --arg id "$workspace_actor_id" 'any(.[]; .user_id==$id and (.role=="owner" or .role=="admin"))' >/dev/null <<<"$workspace_people"; then return 0; fi
	workspace_creator_name=$(jq -r --arg id "$creator" '[.[] | select(.user_id==$id) | .name][0] // "最初に取り込んだ人"' <<<"$workspace_people")
	ui_notice warn "$skill_name" "更新を飛ばしました。更新できる人: ワークスペースのオーナー・管理者、${workspace_creator_name}" || ui_warning "更新を飛ばしました: ${skill_name}。更新できる人: ワークスペースのオーナー・管理者、${workspace_creator_name}。"
	return 1
}

workspace_file_hash() { shasum -a 256 <"$1" | awk '{print $1}'; }

workspace_local_description() {
	skill_description=$(workspace_skill_field "$skill_dir/SKILL.md" description)
}

workspace_kit_hashes() {
	local file path
	kit_body_hash=$(workspace_file_hash "$skill_dir/SKILL.md") || die 'スキルのハッシュを計算できません。'
	kit_file_hashes='[]'
	while IFS= read -r -d '' file; do
		[[ $file != "$skill_dir/SKILL.md" ]] || continue
		path=${file#"$skill_dir"/}
		kit_file_hashes=$(jq -c --arg path "$path" --arg hash "$(workspace_file_hash "$file")" '.+[{path:$path,content_hash:$hash}]' <<<"$kit_file_hashes") || die 'スキルのハッシュを計算できません。'
	done < <(find "$skill_dir" -type f -print0)
}

workspace_common_same() {
	printf '%s\n%s\n' "$remote_skill" "$kit_file_hashes" | jq -se --arg body "$kit_body_hash" '
		.[0] as $remote | .[1] as $files |
		$remote.content_hash==$body and
		($remote.files|map({path,content_hash})|sort_by(.path))==($files|sort_by(.path))
	' >/dev/null
}

workspace_remote_hashes() {
	jq -c '{body:.content_hash, files:(.files|map({path,content_hash})|sort_by(.path))}' <<<"$remote_skill"
}

workspace_remote_version() {
	jq -r --arg name "$skill_name" '
		.config.origin as $origin |
		if ($origin|type)=="object" and $origin.type=="github" and ($origin.source_url|type)=="string"
		then ($origin.source_url | capture("\\Ahttps://github\\.com/drecom/multica-squad-kit/tree/(?<version>v[0-9]+\\.[0-9]+\\.[0-9]+)/common/skills/" + $name + "\\z").version // empty)
		else empty end
	' <<<"$remote_skill" 2>/dev/null || true
}

workspace_record() {
	[[ -n ${workspace_result_file:-} ]] || return 0
	printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$skill_name" "${2-}" "${3-}" "${4-}" >>"$workspace_result_file" || die '共通スキルの結果を記録できません。'
}

workspace_update_failed() {
	local reason=$1 prev_origin=$2 prev_hashes=$3 url=$4 restore note='取り込み元を戻していません。'
	if workspace_read_common_skill "$id" 2>/dev/null; then
		if jq -e --arg url "$url" '.config.origin.type=="github" and .config.origin.source_url==$url' >/dev/null 2>&1 <<<"$remote_skill" && [[ $(workspace_remote_hashes) == "$prev_hashes" ]] && ! workspace_common_same; then
			restore=$(jq -c --argjson origin "$prev_origin" '(.config // {}) | if $origin==null then del(.origin) else .origin=$origin end' <<<"$remote_skill") || restore=
			if [[ -n $restore ]] && mc skill update "$id" --config "$restore" --output json >/dev/null 2>&1; then
				note='取り込み元を前の値に戻しました。'
			else
				note='取り込み元を戻せませんでした。取り込み元を戻していません。'
			fi
		fi
	fi
	die "$reason $note"
}

workspace_update_decision() {
	remote_version=$(workspace_remote_version)
	if [[ -n $remote_version ]] && version_valid "$remote_version" && version_valid "$target_version" && version_newer "$remote_version" "$target_version"; then
		workspace_record newer "$remote_version" "$target_version"
		return 0
	fi
	if workspace_common_same && [[ $(jq -r '.description // ""' <<<"$remote_skill") == "$skill_description" ]] && jq -e --arg url "$url" '.config.origin.type=="github" and .config.origin.source_url==$url' >/dev/null <<<"$remote_skill"; then
		workspace_record unchanged "$remote_version" "$target_version"
		return 0
	fi
	return 1
}

sync_common_skills() {
	local skills skill_dir skill_name skill_description matches id skill_files remote_skill result url config
	local kit_body_hash kit_file_hashes target_version remote_version prev_origin prev_hashes
	local workspace_actor_id='' workspace_people='[]'
	target_version=${kit_version:-$(cat "$root/VERSION")}
	skills=$(mc skill list --output json) || die '共通スキルの一覧を取得できませんでした。'
	jq -e 'type=="array" and all(.[]; (.id|type=="string" and length>0) and (.name|type=="string" and length>0))' >/dev/null <<<"$skills" || die '共通スキル一覧の応答が不正です。'
	for skill_dir in "$root/common/skills/"*/; do
		[[ -d $skill_dir ]] || continue
		skill_dir=${skill_dir%/}; skill_name=$(basename "$skill_dir")
		[[ $skill_name != squad-handoff ]] || continue
		[[ $skill_name =~ ^squad-[a-z0-9]+(-[a-z0-9]+)*$ && $(workspace_skill_field "$skill_dir/SKILL.md" name) == "$skill_name" ]] || die '共通スキルの名前が不正です。'
		workspace_local_description
		workspace_kit_hashes
		url="https://github.com/drecom/multica-squad-kit/tree/$target_version/common/skills/$skill_name"
		matches=$(jq -c --arg name "$skill_name" '[.[] | select(.name==$name)]' <<<"$skills")
		[[ $(jq length <<<"$matches") -le 1 ]] || die '同名の共通スキルが複数あります。'
		id=$(jq -r '.[0].id // empty' <<<"$matches")
		if [[ -z $id ]]; then
			result=$(mc skill import --url "$url" --on-conflict fail --output json) || die "共通スキルを取り込めませんでした: $skill_name"
			id=$(jq -er --arg name "$skill_name" 'select(.status=="created" and .skill.name==$name) | .skill.id | select(type=="string" and length>0)' <<<"$result") || die '取り込みの応答が不正です。'
		else
			read_workspace_skill "$id" workspace_read_common_skill
			workspace_update_decision && continue
			if ! workspace_can_update; then
				if workspace_common_same && jq -e --arg url "$url" '.config.origin.type=="github" and .config.origin.source_url==$url' >/dev/null <<<"$remote_skill"; then
					workspace_record described "$remote_version" "$target_version" "$workspace_creator_name"
				else
					workspace_record skipped "$remote_version" "$target_version" "$workspace_creator_name"
				fi
				continue
			fi
			read_workspace_skill "$id" workspace_read_common_skill
			workspace_update_decision && continue
			prev_origin=$(jq -c '.config.origin' <<<"$remote_skill")
			prev_hashes=$(workspace_remote_hashes)
			config=$(jq -c --arg url "$url" '(.config // {}) | .origin={type:"github",source_url:$url}' <<<"$remote_skill")
			mc skill update "$id" --config "$config" --output json >/dev/null || die 'スキルの取り込み元を更新できませんでした。'
			mc skill refresh "$id" --output json >/dev/null || workspace_update_failed '共通スキルの再取得に失敗しました。時間を空けて再実行してください。' "$prev_origin" "$prev_hashes" "$url"
			workspace_read_common_skill "$id" || workspace_update_failed '更新後の共通スキルを読めませんでした。時間を空けて再実行してください。' "$prev_origin" "$prev_hashes" "$url"
			workspace_common_same || workspace_update_failed '取得したスキルが原本と一致しません。取得の上限や対象タグを確認してから再実行してください。' "$prev_origin" "$prev_hashes" "$url"
			workspace_record updated "$remote_version" "$target_version"
			continue
		fi
		read_workspace_skill "$id" workspace_read_common_skill
		workspace_common_same || die '取得したスキルが原本と一致しません。取得の上限や対象タグを確認してから再実行してください。'
	done
}

sync_local_project_skill() {
	local skill_dir=$1 skill_name=$2 id=$3 skill_description skill_files remote_skill file path file_id
	local workspace_actor_id='' workspace_people='[]'
	workspace_local_files
	read_workspace_skill "$id"
	workspace_skill_same && return 0
	workspace_can_update || return 0
	mc skill update "$id" --description "$skill_description" --content-file "$skill_dir/SKILL.md" --output json >/dev/null || die 'プロジェクトのスキルを更新できません。'
	while IFS= read -r -d '' file; do
		[[ $file != "$skill_dir/SKILL.md" ]] || continue
		path=${file#"$skill_dir"/}
		mc skill files upsert "$id" --path "$path" --content-file "$file" --output json >/dev/null || die 'プロジェクトの補助ファイルを更新できません。'
	done < <(find "$skill_dir" -type f -print0)
	while IFS= read -r file_id; do
		mc skill files delete "$id" "$file_id" || die 'プロジェクトの古い補助ファイルを削除できません。'
	done < <(printf '%s\n%s\n' "$remote_skill" "$skill_files" | jq -rs '.[1] as $files | .[0].files[] | select(.path as $path | $files | all(.[]; .path!=$path)) | .id')
	read_workspace_skill "$id"
	workspace_skill_same || die '更新したプロジェクトのスキルが手元と一致しません。'
}

workspace_version_skill_name() {
	[[ $1 =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]] || return 1
	printf 'squad-handoff-v%s-%s-%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
}

workspace_place_stage() {
	local source=$root/common/skills/squad-handoff stage=$1
	[[ $(sed -n 2p "$source/SKILL.md") == 'name: squad-handoff' ]] || die '共通スキルの SKILL.md の 2 行目が想定と違います。'
	mkdir -p "$stage" && cp -R "$source/." "$stage/" || die 'バージョンのスキルの作業用の写しを作れませんでした。'
	{ sed -n 1p "$source/SKILL.md"; printf 'name: %s\n' "$skill_name"; sed -n '3,$p' "$source/SKILL.md"; } >"$stage/SKILL.md" || die 'バージョンのスキルの SKILL.md を作れませんでした。'
	skill_dir=$stage
}

workspace_place_same() {
	workspace_common_same && jq -e --arg url "$url" '.config.origin.type=="github" and .config.origin.source_url==$url' >/dev/null <<<"$remote_skill"
}

workspace_place_find() {
	local skills matches
	skills=$(mc skill list --output json) || die '共通スキルの一覧を取得できませんでした。'
	jq -e 'type=="array" and all(.[]; (.id|type=="string" and length>0) and (.name|type=="string" and length>0))' >/dev/null <<<"$skills" || die '共通スキル一覧の応答が不正です。'
	matches=$(jq -c --arg name "$skill_name" '[.[] | select(.name==$name)]' <<<"$skills")
	[[ $(jq length <<<"$matches") -le 1 ]] || die '同名の共通スキルが複数あります。'
	id=$(jq -r '.[0].id // empty' <<<"$matches")
}

workspace_place_files() {
	local file path config
	[[ $(jq -r '.content_hash // ""' <<<"$remote_skill") == "$kit_body_hash" ]] ||
		mc skill update "$id" --content-file "$skill_dir/SKILL.md" --output json >/dev/null || die "バージョンのスキルの SKILL.md を置けませんでした: $skill_name"
	while IFS= read -r -d '' file; do
		[[ $file != "$skill_dir/SKILL.md" ]] || continue
		path=${file#"$skill_dir"/}
		jq -e --arg path "$path" --arg hash "$(workspace_file_hash "$file")" 'any(.files[]; .path==$path and .content_hash==$hash)' >/dev/null <<<"$remote_skill" && continue
		mc skill files upsert "$id" --path "$path" --content-file "$file" --output json >/dev/null || die "バージョンのスキルの補助ファイルを置けませんでした: $path"
	done < <(find "$skill_dir" -type f -print0)
	if ! jq -e --arg url "$url" '.config.origin.type=="github" and .config.origin.source_url==$url' >/dev/null <<<"$remote_skill"; then
		config=$(jq -c --arg url "$url" '(.config // {}) | .origin={type:"github",source_url:$url}' <<<"$remote_skill") || die 'バージョンのスキルの取り込み元を作れませんでした。'
		mc skill update "$id" --config "$config" --output json >/dev/null || die "バージョンのスキルの取り込み元を置けませんでした: $skill_name"
	fi
	read_workspace_skill "$id" workspace_read_common_skill
	workspace_place_same || die "置いたバージョンのスキルが原本と一致しません。時間を空けて再実行してください: $skill_name"
}

workspace_place_create() {
	local err_file=$place_work/create.err result
	if result=$(mc skill create --name "$skill_name" --description "$skill_description" --output json 2>"$err_file"); then
		id=$(jq -er --arg name "$skill_name" 'select(.name==$name) | .id | select(type=="string" and length>0)' <<<"$result") || die 'バージョンのスキル作成の応答が不正です。'
		return 0
	fi
	if grep -qiE 'conflict|already exists' "$err_file"; then return 20; fi
	if grep -qiE 'forbidden|permission|not allowed|unauthorized|403' "$err_file"; then return 11; fi
	cat "$err_file" >&2
	die "バージョンのスキルを作れませんでした: $skill_name"
}

workspace_place_wait_match() {
	local attempt=0
	while ((attempt < ${workspace_place_attempts:-5})); do
		attempt=$((attempt+1))
		sleep "${workspace_place_interval:-2}"
		workspace_place_find
		[[ -n $id ]] || continue
		read_workspace_skill "$id" workspace_read_common_skill
		if workspace_place_same; then return 0; fi
	done
	return 1
}

workspace_place_main() {
	local id status=0 creator_name
	workspace_place_stage "$place_work/stage"
	workspace_local_description
	workspace_kit_hashes
	workspace_place_find
	if [[ -z $id ]]; then
		workspace_place_create || status=$?
		case $status in
		0)
			read_workspace_skill "$id" workspace_read_common_skill
			workspace_place_files
			workspace_record created "$target_version" "$target_version"
			return 0 ;;
		11)
			ui_warning "共通スキルを作る権限がありません。何も変えずに止まります: ${skill_name}"
			workspace_record denied "$target_version" "$target_version"
			return 11 ;;
		20)
			if workspace_place_wait_match; then
				workspace_record used "$target_version" "$target_version"
				return 0
			fi
			ui_warning "ほかのメンバーが置いているバージョンのスキルが原本と一致するまで待ちましたが、合いませんでした。時間を空けて再実行してください: ${skill_name}"
			workspace_record conflict "$target_version" "$target_version"
			return 12 ;;
		*) return "$status" ;;
		esac
	fi
	read_workspace_skill "$id" workspace_read_common_skill
	if workspace_place_same; then
		workspace_record used "$target_version" "$target_version"
		return 0
	fi
	workspace_actor
	if [[ $(jq -r '.created_by // empty' <<<"$remote_skill") != "$workspace_actor_id" ]]; then
		creator_name=$(jq -r --arg id "$(jq -r '.created_by // empty' <<<"$remote_skill")" '[.[] | select(.user_id==$id) | .name][0] // "作った人"' <<<"$workspace_people")
		ui_warning "バージョンのスキルの中身か取り込み元が原本と一致せず、作った人が自分ではないため、何も変えずに止まります: ${skill_name}。作った人（${creator_name}）かワークスペースの管理者に確認してもらってください。"
		workspace_record foreign "$target_version" "$target_version" "$creator_name"
		return 10
	fi
	workspace_place_files
	workspace_record resumed "$target_version" "$target_version"
}

workspace_place_skill() (
	local version=$1 skill_name url skill_dir skill_description remote_skill target_version place_work
	local kit_body_hash kit_file_hashes workspace_actor_id='' workspace_people='[]'
	skill_name=$(workspace_version_skill_name "$version") || die "バージョンの形が不正です: $version"
	target_version=$version
	url="https://github.com/drecom/multica-squad-kit/tree/$version/common/skills/squad-handoff"
	mkdir -p "$root/tmp" || die '作業用の置き場を作れませんでした。'
	place_work=$(mktemp -d "$root/tmp/place.XXXXXX") || die '作業用の置き場を作れませんでした。'
	trap 'rm -rf -- "$place_work"' EXIT
	workspace_place_main
)

workspace_cleanup_candidates() {
	local current=$1 skills agents
	skills=$(mc skill list --output json) || return 1
	agents=$(mc agent list --output json) || return 1
	printf '%s\n%s\n' "$skills" "$agents" | jq -rs --arg current "$current" '
		def parts: capture("^squad-handoff-v(?<a>[0-9]+)-(?<b>[0-9]+)-(?<c>[0-9]+)$") | [.a, .b, .c | tonumber];
		if length == 2 and all(.[]; type == "array") then . else error("応答が不正です") end |
		. as [$skills, $agents] |
		($current | parts) as $now |
		[$agents[] | select((.archived_at // null) == null) | .skills[]? | .id] as $used |
		[$skills[] | select((.id | type) == "string" and (.id | length) > 0 and (.name | type) == "string") |
			select(.name == "squad-handoff" or ((.name | parts) < $now)) |
			select(.id as $id | $used | index($id) | not)] |
		sort_by(.name) | .[] | [.id, .name] | @tsv'
}

workspace_skill_attached() {
	local agents
	agents=$(mc agent list --output json </dev/null) || return 2
	jq -e --arg id "$1" 'if type == "array" then [.[] | select((.archived_at // null) == null) | .skills[]? | .id] | index($id) != null else error("応答が不正です") end' <<<"$agents" >/dev/null 2>&1
}

workspace_cleanup_skills() {
	local current candidates id name answer='' status deleted='' attached='' kept=''
	current=$(workspace_version_skill_name "$1") || return 0
	if ! candidates=$(workspace_cleanup_candidates "$current"); then
		ui_warning '使われていないバージョンのスキルを調べられませんでした。片付けは行っていません。'
		return 0
	fi
	[[ -n $candidates ]] || return 0
	{
		printf '\n'
		ui_paint err default 'どのエージェントにも付いていない、古い共通スキルがあります。'; printf '\n'
		while IFS=$'\t' read -r id name; do printf '  %s\n' "$name"; done <<<"$candidates"
		ui_paint err question '? 消しますか'; printf '  '; ui_paint err default 'yes/no'; printf '\n'
		ui_paint err active '›'; printf ' '
	} >&2
	IFS= ui_tty_read -r answer || { printf '\n' >&2; answer=no; }
	ui_tty in || printf '\n' >&2
	if [[ $answer != yes ]]; then
		ui_mark err warn '共通スキルの片付け' '消していません。次のセットアップでもう一度聞きます'
		return 0
	fi
	while IFS=$'\t' read -r id name; do
		[[ -n $id ]] || continue
		status=0
		workspace_skill_attached "$id" || status=$?
		case $status in
		0) attached+="${name}"$'\n'; continue ;;
		1) ;;
		*) kept+="${name}"$'\n'; continue ;;
		esac
		if mc skill delete "$id" --yes </dev/null >/dev/null 2>&1; then deleted+="${name}"$'\n'; else kept+="${name}"$'\n'; fi
	done <<<"$candidates"
	if [[ -n $deleted ]]; then
		deleted=${deleted%$'\n'}
		ui_mark err change '共通スキルの片付け' "${deleted//$'\n'/、} を消しました"
	fi
	if [[ -n $attached ]]; then
		attached=${attached%$'\n'}
		ui_mark err warn '共通スキルの片付け' "${attached//$'\n'/、} は、消す直前にエージェントに付いていたので消していません"
	fi
	if [[ -n $kept ]]; then
		kept=${kept%$'\n'}
		ui_mark err warn '共通スキルの片付け' "${kept//$'\n'/、} は消せませんでした"
		ui_line err description 'スキルを作った人か、ワークスペースのオーナー・管理者に消してもらってください。'
	fi
	return 0
}
