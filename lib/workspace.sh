# ワークスペース共通のラベルとスキル。プロジェクトや割り当ては扱わない。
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

# 同梱する共通スキルの front matter は一行の name / description を使う。
workspace_skill_field() {
	awk -v key="$2" '
		NR==1 && $0=="---" {inside=1; next}
		inside && $0=="---" {exit}
		inside && index($0,key ": ")==1 {sub(/^[^:]+: */, ""); print; exit}
	' "$1"
}

# 読めて形が合うときだけ成功する。失敗のときは、呼ぶ側が止め方を決める。
workspace_read_skill() {
	remote_skill=$(mc skill get "$1" --with-content --output json) || return 1
	jq -e --arg id "$1" --arg name "$skill_name" '
		.id==$id and .name==$name and (.content|type=="string") and
		(.files|type=="array" and all(.[]; (.id|type=="string" and length>0) and (.path|type=="string" and length>0) and (.content|type=="string")))
	' >/dev/null <<<"$remote_skill" || return 2
}

read_workspace_skill() {
	local status=0
	workspace_read_skill "$1" || status=$?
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

# 本文と補助ファイルを読み、取り込みの欠落も検出する。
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

# 手元のキットのファイルの sha256。skill get の content_hash と files[].content_hash と比べる。末尾の改行も含める。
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

# 本文と補助ファイルのハッシュが、手元のキットのファイルとすべて同じときだけ成功する（squad-preflight と同じ条件）。
workspace_common_same() {
	printf '%s\n%s\n' "$remote_skill" "$kit_file_hashes" | jq -se --arg body "$kit_body_hash" '
		.[0] as $remote | .[1] as $files |
		$remote.content_hash==$body and
		($remote.files|map({path,content_hash})|sort_by(.path))==($files|sort_by(.path))
	' >/dev/null
}

# 本文と補助ファイルのハッシュだけを、更新の前後で同じかを比べる値にする。
workspace_remote_hashes() {
	jq -c '{body:.content_hash, files:(.files|map({path,content_hash})|sort_by(.path))}' <<<"$remote_skill"
}

# 登録された取り込み元がこのスキルの原本のタグの URL のときだけ、そのバージョンを返す。
workspace_remote_version() {
	jq -r --arg name "$skill_name" '
		.config.origin as $origin |
		if ($origin|type)=="object" and $origin.type=="github" and ($origin.source_url|type)=="string"
		then ($origin.source_url | capture("\\Ahttps://github\\.com/drecom/multica-squad-kit/tree/(?<version>v[0-9]+\\.[0-9]+\\.[0-9]+)/common/skills/" + $name + "\\z").version // empty)
		else empty end
	' <<<"$remote_skill" 2>/dev/null || true
}

# 完了の表示に渡す結果を、workspace_result_file（呼ぶ側が決める）に 1 行ずつ足す。
# 形: <結果>\t<スキル>\t<前のバージョン>\t<後のバージョン>\t<更新できる人の名前>。結果は updated / skipped / described / newer / unchanged。
# 名前は skipped と described のときだけ入る。読む側は、空の欄を詰めないよう区切りを \037 に替えて読む（project_version_completion）。
workspace_record() {
	[[ -n ${workspace_result_file:-} ]] || return 0
	printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$skill_name" "${2-}" "${3-}" "${4-}" >>"$workspace_result_file" || die '共通スキルの結果を記録できません。'
}

# 取り直しの失敗か、そのあとの中身の比べの失敗で止める。
# 取り込み元を戻すのは、自分の書いた取り込み元（type と URL）が残っていて、中身のハッシュが更新の前と同じで、中身が手元のキットと同じでないときだけ。
# 戻すときは、確認に読んだ設定の取り込み元だけを更新の前の値にし、ほかの項目は読んだ値のまま残す。
workspace_update_failed() {
	local reason=$1 prev_origin=$2 prev_hashes=$3 url=$4 restore note='取り込み元を戻していません。'
	if remote_skill=$(mc skill get "$id" --with-content --output json 2>/dev/null) && jq -e --arg id "$id" '.id==$id and (.files|type=="array")' >/dev/null 2>&1 <<<"$remote_skill"; then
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

# 読んだ取り込み元と中身から、更新せずに次へ進むかを決める。進むときは結果を記録して成功し、更新するときは失敗する。
# 取り込み元がキットより新しければ newer、取り込み元も中身も説明もキットと同じなら unchanged。remote_version を読んだ値にする。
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
	[[ -z ${workspace_result_file:-} ]] || : >"$workspace_result_file" || die '共通スキルの結果を記録できません。'
	target_version=${kit_version:-$(cat "$root/VERSION")}
	skills=$(mc skill list --output json) || die '共通スキルの一覧を取得できませんでした。'
	jq -e 'type=="array" and all(.[]; (.id|type=="string" and length>0) and (.name|type=="string" and length>0))' >/dev/null <<<"$skills" || die '共通スキル一覧の応答が不正です。'
	for skill_dir in "$root/common/skills/"*/; do
		[[ -d $skill_dir ]] || continue
		skill_dir=${skill_dir%/}; skill_name=$(basename "$skill_dir")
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
			read_workspace_skill "$id"
			workspace_update_decision && continue
			if ! workspace_can_update; then
				# 取り込み元も中身も同じで、説明欄だけが違うときは、役は止まらないので別の結果にする。
				if workspace_common_same && jq -e --arg url "$url" '.config.origin.type=="github" and .config.origin.source_url==$url' >/dev/null <<<"$remote_skill"; then
					workspace_record described "$remote_version" "$target_version" "$workspace_creator_name"
				else
					workspace_record skipped "$remote_version" "$target_version" "$workspace_creator_name"
				fi
				continue
			fi
			# 更新できる人かを確認する間に、別のセットアップが更新を済ませることがある。更新の直前に読み直して、同じ判定をもう一度かける。
			read_workspace_skill "$id"
			workspace_update_decision && continue
			prev_origin=$(jq -c '.config.origin' <<<"$remote_skill")
			prev_hashes=$(workspace_remote_hashes)
			config=$(jq -c --arg url "$url" '(.config // {}) | .origin={type:"github",source_url:$url}' <<<"$remote_skill")
			mc skill update "$id" --config "$config" --output json >/dev/null || die 'スキルの取り込み元を更新できませんでした。'
			mc skill refresh "$id" --output json >/dev/null || workspace_update_failed '共通スキルの再取得に失敗しました。時間を空けて流し直してください。' "$prev_origin" "$prev_hashes" "$url"
			workspace_read_skill "$id" || workspace_update_failed '更新後の共通スキルを読めませんでした。時間を空けて流し直してください。' "$prev_origin" "$prev_hashes" "$url"
			workspace_common_same || workspace_update_failed '取得したスキルが原本と一致しません。取得の上限や対象タグを確認してから流し直してください。' "$prev_origin" "$prev_hashes" "$url"
			workspace_record updated "$remote_version" "$target_version"
			continue
		fi
		read_workspace_skill "$id"
		workspace_common_same || die '取得したスキルが原本と一致しません。取得の上限や対象タグを確認してから流し直してください。'
	done
}

# 拡張のスキルは手元のファイルで更新する。取り込み直さず ID を保つ。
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
