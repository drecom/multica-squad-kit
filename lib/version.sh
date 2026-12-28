version_record_file() { printf '%s/template/version' "${TEMPLATE_AGENT_HOME:-$HOME/.multica-agent}"; }
IFS= read -r version_running_value <"$root/VERSION" || true
version_running_value=${version_running_value//[[:space:]]/}
version_running() { printf '%s' "$version_running_value"; }
version_valid() { [[ $1 =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; }
version_part_greater() {
	local x=$1 y=$2
	x=${x#"${x%%[!0]*}"}
	y=${y#"${y%%[!0]*}"}
	if [[ ${#x} != "${#y}" ]]; then [[ ${#x} -gt ${#y} ]]; else [[ $x > $y ]]; fi
}
version_newer() {
	local a b i
	IFS=. read -r -a a <<<"${1#v}"
	IFS=. read -r -a b <<<"${2#v}"
	for i in 0 1 2; do
		if version_part_greater "${a[i]}" "${b[i]}"; then return 0; fi
		if version_part_greater "${b[i]}" "${a[i]}"; then return 1; fi
	done
	return 1
}
version_installed() {
	local record value
	record=$(version_record_file)
	if [[ -f $record ]]; then
		IFS= read -r value <"$record" 2>/dev/null || value=${value:-}
		value=${value//[[:space:]]/}
		if version_valid "$value"; then printf '%s' "$value"; return 0; fi
	fi
	version_running
}
check_update() {
	local running installed latest
	running=$(version_running)
	installed=$(version_installed)
	latest=$(gh api repos/drecom/multica-squad-kit/releases/latest --jq .tag_name 2>/dev/null) || latest=''
	if ! version_valid "$latest" || ! version_valid "$running"; then
		ui_warning '最新のバージョンを確認できませんでした。導入は続けます。'
		return 0
	fi
	version_newer "$latest" "$installed" || return 0
	if version_newer "$latest" "$running"; then
		ui_warning "新しいバージョン $latest があります。今実行しているのは $running です。README の更新の手順で、最新のバージョンを取り直して実行してください。"
	elif [[ $latest == "$running" ]]; then
		printf '導入済みのバージョンは %s です。この実行で最新のバージョン %s に更新します。\n' "$installed" "$latest"
	fi
}
target_version_file() { printf '%s.version' "${1%.json}"; }
target_installed_version() {
	local answers=$1 record value extra
	record=$(target_version_file "$answers")
	[[ -f $record && ! -L $record && -O $record ]] || return 1
	{ IFS= read -r value && ! IFS= read -r extra; } <"$record" 2>/dev/null || return 1
	version_valid "$value" || return 1
	[[ ! $answers -nt $record ]] || return 1
	printf '%s' "$value"
}
write_version_record() {
	local file=$1 tmp
	tmp=$file.tmp.$$
	if ! { (umask 077; mkdir -p "$(dirname "$file")") && printf '%s\n' "$(version_running)" >"$tmp" && mv -f "$tmp" "$file"; }; then
		rm -f -- "$tmp" 2>/dev/null || true
		return 1
	fi
}
record_installed_version() {
	local file
	file=$(version_record_file)
	write_version_record "$file" || ui_warning "導入済みのバージョンを記録できませんでした: ${file}。セットアップ自体は終わっています。"
	[[ -z ${answers_file:-} ]] && return 0
	file=$(target_version_file "$answers_file")
	{ [[ ! -d $file ]] && write_version_record "$file"; } || ui_warning "導入先のバージョンを記録できませんでした: ${file}。セットアップ自体は終わっています。"
	return 0
}
