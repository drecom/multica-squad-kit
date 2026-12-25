extension_kit_init() {
	kit_root=$root
	kit_version=$(cat "$kit_root/VERSION") || die 'VERSION を読めません。'
	[[ $kit_version =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die 'VERSION が不正です。'
}
valid_extension_inventory() {
	jq -e '(.roles|type=="array" and all(.[]; type=="string" and test("^[a-z]+(-[a-z]+)*$"))) and (.autopilots|type=="string") and ((has("directory")|not) or .directory==null or (.directory|type=="string" and startswith("/")))' >/dev/null <<<"$1"
}
choose_extension() {
	extension_kit_init
	[[ ${skill_only:-no} != yes ]] || return 0
	if [[ -n ${extension_option:-} ]]; then
		extension_dir=$extension_option
		ui_mark err keep '拡張のディレクトリ' "$extension_dir"
	else
		ui_line err question '? 拡張のディレクトリ'
		ui_line err default '  使わない場合は Enter'
		question_input_show ''
		IFS= ui_tty_read -r extension_dir || { printf '\n' >&2; die '入力が終わりました。'; }
		ui_tty in || printf '\n' >&2
		[[ -n $extension_dir ]] || return 0
	fi
	[[ -d $extension_dir ]] || die '拡張のディレクトリがありません。'
	extension_dir=$(cd "$extension_dir" && pwd)
	mkdir -p "$kit_root/tmp"
	extension_work=$(mktemp -d "$kit_root/tmp/extension.XXXXXX") || die '拡張の作業場所を作れません。'
	[[ ${setup_cleanup_enabled:-no} == yes ]] || trap 'rm -rf -- "$extension_work"' EXIT
	python3 "$kit_root/lib/extensions.py" "$kit_root" "$extension_dir" "$extension_work" || die "拡張の確認に失敗しました。何も登録していません。${extension_fix_hint:-}"
	root=$extension_work
	extension_current_roles=$(cat "$root/extension-roles")
	template_roles+=" $extension_current_roles"
}

load_extension_inventory() {
	local previous role
	extension_inventory="$state_root/$workspace_id/$project_key-$member_key.extensions.json"
	extension_disabled_roles=''
	previous='{"roles":[],"autopilots":""}'
	if [[ -f $extension_inventory ]]; then
		previous=$(cat "$extension_inventory") || die '拡張の管理対象を読めません。'
		valid_extension_inventory "$previous" || die '拡張の管理対象が不正です。'
	fi
	if [[ -z ${extension_work:-} && $(jq '.roles|length' <<<"$previous") != 0 || -z ${extension_work:-} && $(jq -r '.autopilots' <<<"$previous") != '' ]]; then
		mkdir -p "$kit_root/tmp"
		extension_work=$(mktemp -d "$kit_root/tmp/extension.XXXXXX") || die '拡張の作業場所を作れません。'
		[[ ${setup_cleanup_enabled:-no} == yes ]] || trap 'rm -rf -- "$extension_work"' EXIT
		cp -R "$kit_root/common" "$kit_root/skeleton" "$extension_work/"
		root=$extension_work
	fi
	for role in $(jq -r '.roles[]' <<<"$previous"); do
		if [[ " ${extension_current_roles:-} " != *" $role "* ]]; then
			[[ " $template_roles " != *" $role "* ]] || die "以前の拡張のロールのキー「${role}」が原本のロールと同じです。更新を止めました。何も登録していません。以前の拡張のロールを別のキーに改めるか、保存済みの拡張の記録を確認してから再実行してください。"
			template_roles+=" $role"
			extension_disabled_roles+=" $role"
		fi
	done
	if [[ -n ${extension_work:-} ]]; then
		cat "$root/common/autopilots.md" >"$root/common/autopilots.known.md"
		jq -r '.autopilots' <<<"$previous" >>"$root/common/autopilots.known.md"
		autopilots_known_source=$root/common/autopilots.known.md
	fi
}

save_extension_inventory() {
	[[ -n ${extension_inventory:-} ]] || return 0
	local definitions=''
	[[ -z ${extension_dir:-} || ! -f $extension_dir/autopilots.md ]] || definitions=$(cat "$extension_dir/autopilots.md")
	mkdir -p "${extension_inventory%/*}"
	printf '%s' "$definitions" | jq -Rs --arg roles "${extension_current_roles:-}" --arg directory "${extension_dir:-}" '{roles:($roles|split(" ")|map(select(length>0))),autopilots:.,directory:(if $directory=="" then null else $directory end)}' >"$extension_inventory.new"
	mv "$extension_inventory.new" "$extension_inventory"
}
