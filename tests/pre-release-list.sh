# run.sh と pre-release.sh が原本のルートから読む。
has_pre_release_file() {
	local file=$1 listed
	shift
	for listed in "$@"; do
		if [[ $file == "$listed" ]]; then return 0; fi
	done
	return 1
}

load_pre_release_tests() {
	local list=tests/pre-release-tests line scope pattern extra file matched
	pre_release_all=() pre_release_macos=()
	if [[ ! -r $list ]]; then
		printf '出す前のテストの一覧を読めません: %s\n' "$list" >&2
		return 2
	fi
	while IFS= read -r line || [[ -n $line ]]; do
		line=${line%%#*}
		read -r scope pattern extra <<<"$line"
		if [[ -z $scope ]]; then continue; fi
		# tests/ の直下のファイルだけ。tests/./・tests//・tests/../tests/ のような別表記は、通常の一覧と照合できないので受け付けない。
		if [[ ( $scope != all && $scope != macos ) || ! $pattern =~ ^tests/[^/]+$ || -n $extra ]]; then
			printf '出す前のテストの一覧の行が正しくありません（all または macos と tests/ 直下のファイルの glob）: %s\n' "$line" >&2
			return 2
		fi
		matched=false
		while IFS= read -r file; do
			[[ -f $file ]] || continue
			matched=true
			if [[ $scope == all ]]; then
				if ! has_pre_release_file "$file" ${pre_release_all[@]+"${pre_release_all[@]}"}; then
					pre_release_all+=("$file")
				fi
			elif ! has_pre_release_file "$file" ${pre_release_macos[@]+"${pre_release_macos[@]}"}; then
				pre_release_macos+=("$file")
			fi
		done < <(compgen -G "$pattern")
		if [[ $matched == false ]]; then
			printf '出す前のテストの一覧の glob に当たるファイルがありません: %s\n' "$pattern" >&2
			return 2
		fi
	done <"$list"
	# 一覧が外してはならないテスト。除外一覧の検査自身と、CI・発行の定義の検査を、一覧で外せないようにする。
	for file in tests/test-runner-test.sh tests/pre-release-test.sh tests/workflow-rules-test.sh tests/release-workflow-test.sh; do
		if has_pre_release_file "$file" ${pre_release_all[@]+"${pre_release_all[@]}"} ${pre_release_macos[@]+"${pre_release_macos[@]}"}; then
			printf '出す前のテストの一覧が、外してはならないテストを外しています: %s\n' "$file" >&2
			return 2
		fi
	done
}
