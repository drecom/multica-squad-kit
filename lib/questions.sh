question_fields='ワークスペース	workspace_id
プロジェクト	project_name
プロジェクトの区別	project_key
リポジトリ	repositories
メンバーの区別	member_key
スクワッドに入れる人間	member_ids
使うランタイム	runtimes
改善のループ	improve_loop'
question_order=''
question_dots=0
while IFS=$'	' read -r question_name _; do
	question_order+=${question_order:+$'\n'}$question_name
	question_dots=$((question_dots+1))
done <<<"$question_fields"
question_offset=0
question_begin() {
	question_number=$((${question_number:-0}+1))
	question_title=$1; question_description=$2; question_example=$3
	if [[ -n ${question_titles:-} && $(sed -n "${question_number}p" <<<"$question_titles") != "$question_title" ]]; then
		die "質問の順の定義と違います: $question_title"
	fi
	question_items='[]'; question_zero=''; question_notice=''; question_notice_kind=description
	question_opened=no; question_rows=0; question_size=''
	if [[ $ui_live_err == yes ]] && ui_tty in; then question_live=yes; else question_live=no; fi
}
question_count() {
	local rows
	[[ $question_live == yes ]] || return 0
	rows=$(ui_rows "$1")
	((rows > 0)) || rows=1
	question_rows=$((question_rows + rows))
}
question_text() {
	printf '%s\n' "$1" >&2
	question_count "$1"
}
question_notice_show() {
	local line
	[[ -n $question_notice ]] || return 0
	while IFS= read -r line; do
		if [[ $question_notice_kind == warning ]]; then
			printf '  ' >&2
			ui_mark err warn "$line"
			question_count "  ! $line"
		else
			question_text "  $line"
		fi
	done <<<"$question_notice"
}
question_reject() {
	local line
	ui_mark err fail "$1"
	question_count "✖ $1"
	shift
	for line; do question_text "  $line"; done
}
question_pad_title() {
	local line width=0 size
	if [[ -z ${question_title_width:-} ]]; then
		while IFS= read -r line; do
			size=$(ui_width "$line")
			((size <= width)) || width=$size
		done <<<"${question_titles:-$question_order}"
		question_title_width=$width
	fi
	ui_pad "$question_title_width" "$1"
}
question_answer() {
	if [[ $question_live == yes && $question_opened == yes ]]; then
		ui_size err
		if [[ "$ui_lines $ui_columns" == "$question_size" ]] && ((question_rows <= ui_lines - 1)); then
			ui_rewind err "$question_rows"
		fi
	fi
	{
		ui_paint err success '✔'
		printf ' %s  %s' "$(question_pad_title "$question_title")" "$1"
		if [[ -n ${2-} ]]; then printf '  '; ui_paint err default "$2"; fi
		printf '\n'
	} >&2
	question_opened=no
}
question_open() {
	local filled=$((question_number - question_offset)) index plain line number count
	question_opened=yes; question_rows=0
	if [[ $question_live == yes ]]; then ui_size err; question_size="$ui_lines $ui_columns"; fi
	((filled >= 0)) || filled=0
	printf '\n' >&2
	question_count ''
	{
		ui_paint err question "? $question_title"
		printf '  '
		plain="? $question_title  "
		for ((index = 1; index <= question_dots; index++)); do
			if ((index <= filled)); then ui_paint err active '●'; else ui_paint err default '○'; fi
			plain+='●'
		done
		printf '\n'
	} >&2
	question_count "$plain"
	if [[ -n $question_description ]]; then
		{ ui_paint err default "  $question_description"; printf '\n'; } >&2
		question_count "  $question_description"
	fi
	if [[ -n $question_example ]]; then
		{ ui_paint err default "  $question_example"; printf '\n'; } >&2
		question_count "  $question_example"
	fi
	question_notice_show
	count=$(jq length <<<"$question_items")
	for ((number = 1; number <= count; number++)); do question_choice "$number" "$(jq -r --argjson i "$number" '.[$i-1]' <<<"$question_items")"; done
	[[ -z $question_zero ]] || question_choice 0 "$question_zero"
}
question_choice() {
	local number=$1 text=$2 line first=yes pad
	pad=$(printf '%*s' $((${#number} + 2)) '')
	if ui_tty err; then ui_size err; text=$(question_choice_wrap "$text" "$((ui_columns - 4 - ${#number} - 2))"); fi
	while IFS= read -r line; do
		if [[ $first == yes ]]; then
			{ printf '    '; ui_paint err choice "$number"; printf '  %s\n' "$line"; } >&2
			question_count "    $number  $line"
			first=no
		else
			printf '    %s%s\n' "$pad" "$line" >&2
			question_count "    $pad$line"
		fi
	done <<<"$text"
}
question_choice_wrap() {
	local LC_ALL=C
	local text=$1 limit=$2 line indent body chunk offset width budget
	while IFS= read -r line; do
		indent=${line%%[! ]*}; body=${line#"$indent"}
		budget=$((limit - ${#indent}))
		if ((budget < 2)); then printf '%s\n' "$line"; continue; fi
		chunk=$indent; offset=0; width=0
		while ((offset < ${#body})); do
			_ui_character "$body" "$offset"
			if ((width + ui_character_width > budget)); then
				printf '%s\n' "$chunk"
				chunk=$indent; width=0
			fi
			chunk+=${body:offset:ui_character_bytes}
			width=$((width + ui_character_width))
			offset=$((offset + ui_character_bytes))
		done
		printf '%s\n' "$chunk"
	done <<<"$text"
}
question_input_show() {
	local default=$1
	{
		ui_paint err active '›'
		printf ' '
		if [[ -n $default ]]; then ui_paint err default "$default"; printf ' '; fi
	} >&2
}
question_input() {
	local default=$1
	question_input_show "$default"
	IFS= ui_tty_read -r answer || { printf '\n' >&2; die '入力が終わりました。答えは保存していません。'; }
	ui_tty in || printf '\n' >&2
	question_count "› ${default:+$default }$answer"
	question_typed=$answer
	[[ -n $answer ]] || answer=$default
}
question_prompt() {
	[[ $question_opened == yes ]] || question_open
	question_input "$1"
}
valid_key() { [[ $1 =~ ^[a-z][a-z0-9]{1,11}$ ]]; }
key_default() {
	local value
	value=$(printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C tr -cd 'a-z0-9' | sed 's/^[0-9]*//' | cut -c1-12)
	if valid_key "$value"; then printf '%s' "$value"; fi
	return 0
}
squad_owned_by_other() {
	local matches existing
	owned_squad_name=$(printf '%s-%s' "$project_key" "$1" | LC_ALL=C tr '[:lower:]' '[:upper:]')
	squad_named "$question_squads" "$owned_squad_name"
	[[ $(jq length <<<"$matches") == 1 ]] || return 1
	existing=$(mc squad get "$(jq -r '.[0].id' <<<"$matches")" --output json) || die 'スクワッドの所有者を取得できませんでした。'
	jq -e '(.creator_id|type=="string" and length>0)' >/dev/null <<<"$existing" || die 'スクワッドの所有者の応答が不正です。'
	[[ $(jq -r '.creator_id' <<<"$existing") != "$question_actor_id" ]]
}
ask_key() {
	local default=$1 previous=$2 kind=$3
	if [[ -n $previous ]] && valid_key "$previous"; then default=$previous
	elif [[ -n $previous ]]; then
		question_notice="前回の目印「${previous}」は今の形に合いません。既存の一式は残し、今回の新しい名前を確認します。"; question_notice_kind=warning
	fi
	while :; do
		question_prompt "$default"
		if ! valid_key "$answer"; then
			question_reject '英小文字で始まる英小文字と数字の2〜12文字にしてください。大文字・ハイフン・記号は使えません。'
			continue
		fi
		if [[ $kind == member ]] && squad_owned_by_other "$answer"; then
			question_reject "「${owned_squad_name}」はほかの人が作ったスクワッドです。別のメンバーの目印を入力してください。"
			continue
		fi
		break
	done
}
valid_server() { [[ $1 =~ ^https://[^/?#[:space:]@]+(:[0-9]+)?(/[^?#[:space:]]*)?$ ]]; }
read_server_setting() {
	local config configured
	config=$(multica config show) || die 'CLI の設定を読めませんでした。'
	configured=$(printf '%s\n' "$config" | awk '$1=="server_url:" && $2!="(not" {print $2}')
	server_url=${MULTICA_SERVER_URL:-$configured}
	if [[ -n $server_url ]]; then
		valid_server "$server_url" || die 'CLI のサーバー設定を確認し、https:// で始まる URL に直してください。'
		server_url=${server_url%/}
	fi
}
choose_server() {
	question_number=0; question_offset=0; question_title_width=; question_titles=$question_order; question_total=$(grep -c "" <<<"$question_titles"); question_server_checked=no
	read_server_setting
	if [[ -n $server_url ]]; then
		printf '設定済みのサーバーを使います: %s\n' "$server_url" >&2
		return
	fi
	question_titles=$(printf 'サーバーの URL\n%s' "$question_order"); question_total=$(grep -c "" <<<"$question_titles"); question_offset=1
	question_begin 'サーバーの URL' 'このホストのデーモンが接続する Multica サーバーです。管理者から案内された URL を入力します。' 'https://multica.example.test（例ではなく、案内された実際の URL を入力）'
	while :; do
		question_prompt ''
		if ! valid_server "$answer"; then question_reject 'https:// で始まるサーバーの URL を入力してください。'; continue; fi
		server_url=${answer%/}
		if mc auth status >/dev/null 2>&1; then question_server_checked=yes; break; fi
		question_reject 'サーバーに接続できないか、ログインしていません。URL と接続を確認してください。' \
			"$(printf '未ログインなら別のターミナルで multica --server-url %q login を済ませ、同じ質問へ入力してください。' "$server_url")"
	done
	question_answer "$server_url"
}
check_login() {
	[[ ${question_server_checked:-no} != yes ]] || return 0
	if ! mc auth status >/dev/null 2>&1; then
		ui_error 'Multica の接続とログインを確認してください。'
		printf 'multica --server-url %q login\n' "$server_url" >&2
		die 'ログイン後に再実行してください。ここではログインや設定の変更を行いません。'
	fi
}
question_list() {
	local label=$1 raw
	shift
	raw=$(mc "$@" --output json) || die "$label を取得できませんでした。"
	jq -e 'type=="array" and all(.[]; (.id|type=="string" and length>0) and (.name|type=="string" and length>0))' >/dev/null <<<"$raw" || die "$label の応答が不正です。"
	printf '%s\n' "$raw"
}
pick_numbers() {
	local default=$1 allow_zero=$2 raw token index choices
	while :; do
		question_prompt "$default"
		raw=${answer//,/ }; read -r -a choices <<<"$raw"
		picked_numbers='[]'
		for token in "${choices[@]-}"; do
			if [[ ! $token =~ ^[0-9]+$ || ${#token} -gt 6 ]]; then picked_numbers=''; break; fi
			index=$((10#$token))
			if [[ $index == 0 && $allow_zero == yes && ${#choices[@]} == 1 ]]; then picked_numbers='[]'; break; fi
			if (( index < 1 || index > $(jq length <<<"$question_items") )); then picked_numbers=''; break; fi
			picked_numbers=$(jq -c --argjson i "$index" 'if index($i)==null then .+[$i] else . end' <<<"$picked_numbers")
		done
		[[ -z $picked_numbers ]] || break
		if [[ $allow_zero == yes ]]; then question_reject '一覧の番号を半角数字で、空白かカンマで区切ってください。0 は単独で入力します。'
		else question_reject '1つ以上の番号を、表示された候補から半角数字で選んでください。空のままでは進めません。'; fi
	done
}
pick_project() {
	local projects=$1 previous=$2 default matches index
	default=$(jq -r '.project_name // empty' <<<"$previous")
	question_begin 'プロジェクト' 'タスクを入れる場所です。今あるものを番号で選ぶか、新しい名前を入力すると作ります。' '1、または Demo Project のような新しい名前'
	question_items=$(jq '[.[].title]' <<<"$projects")
	if [[ $(jq length <<<"$projects") == 0 ]]; then question_notice='まだプロジェクトがありません。新しい名前を入れると作ります。'; question_example='Demo Project のような新しい名前'; fi
	while :; do
		question_prompt "$default"
		if [[ -z ${answer//[[:space:]]/} || $answer == *$'\r'* ]]; then question_reject 'プロジェクトの名前が空です。名前か、一覧の番号を入力してください。'; continue; fi
		if [[ $answer =~ ^[0-9]+$ ]]; then
			if [[ ${#answer} -le 6 ]]; then
				index=$((10#$answer))
				if ((index>=1 && index<=$(jq length <<<"$projects"))); then
					project_id=$(jq -r --argjson i "$index" '.[$i-1].id' <<<"$projects")
					project_name=$(jq -r --argjson i "$index" '.[$i-1].title' <<<"$projects"); break
				fi
			fi
			question_reject '一覧にない番号です。新しい名前は数字だけにせず、文字を含めて入力してください。'; continue
		fi
		project_name=$answer
		matches=$(jq -c --arg name "$project_name" '[.[]|select(.title==$name)]' <<<"$projects")
		if [[ $(jq length <<<"$matches") -gt 1 ]]; then question_reject '同名のプロジェクトが複数あります。一覧の番号で選んでください。'; continue; fi
		project_id=$(jq -r '.[0].id // empty' <<<"$matches"); break
	done
}
recheck_selected_project() {
	local selected_id=$1 projects
	if [[ $# -ge 2 ]]; then
		projects=$2
	else
		projects=$(read_list プロジェクト project list) || exit 1
	fi
	jq -e --arg title "$project_name" --arg id "$selected_id" '[.[] | select(.title==$title) | .id] == (if $id=="" then [] else [$id] end)' >/dev/null <<<"$projects" ||
		die "選んだプロジェクトが変わりました: ${project_name}。セットアップを再実行して選び直してください。"
}
autopilot_title() {
	case $1 in
	*-security-reviewer) printf '週 1 回の依存ライブラリの脆弱性チェック %s %s' "$project_key" "$2" ;;
	dependabot-merger) printf 'Dependabot の PR の週次の確認 %s %s' "$project_key" "$2" ;;
	usage-monitor) printf '使用上限の監視 %s-%s' "$project_key" "$member_key" ;;
	improve-sweep) printf '改善のループの掃除 %s' "$project_key" ;;
	esac
}
autopilot_repository_targeted() {
	local title name
	[[ -n ${root:-} && -f $root/extension-autopilot-targets.json ]] || return 0
	title=$(autopilot_title "$1" "$2")
	name=${title%" $project_key $2"}
	jq -e --arg name "$name" --arg repo "$2" 'if has($name) then .[$name]|has($repo) else true end' "$root/extension-autopilot-targets.json" >/dev/null
}
pick_runtimes() {
	local previous=$1 default=1 claude_status='コマンドが見つかりません' codex_status='コマンドが見つかりません'
	command -v claude >/dev/null && claude_status='コマンドが見つかりました'
	command -v codex >/dev/null && codex_status='コマンドが見つかりました'
	if jq -e 'has("runtimes")' >/dev/null <<<"$previous"; then
		default=$(jq -r 'if (.runtimes|length)==2 then 1 elif .runtimes==["claude"] then 2 else 3 end' <<<"$previous")
	elif [[ $claude_status == 'コマンドが見つかりません' ]]; then default=3
	elif [[ $codex_status == 'コマンドが見つかりません' ]]; then default=2
	fi
	question_begin '使うランタイム' 'エージェントを動かすランタイムです。このホストに入っていて、エージェント用にログインするものを選びます。' '1（両方）、2（Claude Code だけ）、3（Codex だけ）'
	question_items=$(jq -nc --arg claude "$claude_status" --arg codex "$codex_status" '["両方（claude: \($claude)、codex: \($codex)）","Claude Code だけ（claude: \($claude)）","Codex だけ（codex: \($codex)）"]')
	while :; do
		pick_numbers "$default" no
		if [[ $(jq length <<<"$picked_numbers") != 1 ]]; then
			question_reject '使うランタイムは一つの番号だけを選んでください。'; continue
		fi
		case $(jq -r '.[0]' <<<"$picked_numbers") in
		1) runtimes='["claude","codex"]' ;; 2) runtimes='["claude"]' ;; 3) runtimes='["codex"]' ;;
		esac
		if check_runtime_tools; then break; fi
		question_reject 'コマンドが見つかるランタイムを選ぶか、導入して同じ質問に答えてください。'
	done
	question_answer "$(jq -r 'map(if .=="claude" then "Claude Code" else "Codex" end)|join("  ")' <<<"$runtimes")"
}
choose_workspace() {
	local workspaces index
	workspace_id=''
	workspaces=$(read_list ワークスペース workspace list)
	question_begin 'ワークスペース' 'エージェントのチームを作る置き場です。自分が入っているものから選びます。' '1（一覧の番号）'
	if [[ $(jq length <<<"$workspaces") == 0 ]]; then
		question_notice='ワークスペースを作るか、管理者に招待してもらってください。'; question_prompt_no_input
		die '所属するワークスペースがありません。'
	fi
	question_items=$(jq '[.[].name]' <<<"$workspaces")
	while :; do
		pick_numbers '' no
		if [[ $(jq length <<<"$picked_numbers") == 1 ]]; then break; fi
		question_reject 'ワークスペースは一つの番号だけを選んでください。'
	done
	index=$(jq -r '.[0]' <<<"$picked_numbers")
	workspace_id=$(jq -r --argjson i "$index" '.[$i-1].id' <<<"$workspaces")
	workspace_name=$(jq -r --argjson i "$index" '.[$i-1].name' <<<"$workspaces")
	question_answer "$workspace_name"
}
read_actor() {
	local profile
	profile=$(mc user profile get --output json) || die '導入する人の情報を取得できませんでした。'
	question_actor_id=$(jq -er '.id|select(type=="string" and length>0)' <<<"$profile") || die '導入する人の ID が不正です。'
	question_email=$(jq -r '.email // empty' <<<"$profile")
}
ask_questions() {
	local projects repos members cached='{}' raw files=0 candidate default index token previous_key selected i choice
	choose_workspace
	read_actor
	projects=$(read_list プロジェクト project list)
	cached=$(latest_answers "$server_url" "$workspace_id" '')
	pick_project "$projects" "$cached"
	if [[ -n $project_id ]]; then question_answer "$project_name" '今あるものを使う'; else question_answer "$project_name" '新しく作る'; fi
	cached=$(latest_answers "$server_url" "$workspace_id" "$project_name")
	question_begin 'プロジェクトの区別' 'プロジェクトの短い名前です。一式の名前の先頭に付き、同じプロジェクトなら全員が同じ値を使います。人の目印とは別です。' 'demo、shop（英小文字で始まる英小文字と数字の2〜12文字）'
	while :; do
		ask_key "$(key_default "$project_name")" "$(jq -r '.project_key // empty' <<<"$cached")" project
		project_key=$answer; answers_file="$state_root/$workspace_id/$project_key.json"; saved='{}'
		if [[ -e $answers_file ]]; then
			[[ ! -L $answers_file ]] && valid_answers "$answers_file" || die '保存済みの答えが不正です。内容を確認してください。'
			saved=$(load_answers "$answers_file")
			if ! jq -e --arg ws "$workspace_id" --arg url "$server_url" --arg name "$project_name" --arg key "$project_key" '.workspace_id==$ws and .server_url==$url and .project_name==$name and .project_key==$key' >/dev/null <<<"$saved"; then
				question_reject 'そのプロジェクトの区別は別の答えに使われています。別の目印を入力してください。'; continue
			fi
		fi
		break
	done
	question_answer "$project_key"
	repos=$(read_list リポジトリ repo list)
	repository_choices "$repos" "$projects" "$project_id"
	question_begin 'リポジトリ' 'このプロジェクトのエージェントが作業し、書き込める場所です。選んだものだけに push と PR ができ、複数選べます。' '1 3、または 1,3（1つ以上）'
	question_items=$(jq '[.[].repository]' <<<"$eligible_repos")
	case $(jq length <<<"$eligible_repos") in 1) question_example='1（候補は一つです）' ;; 2) question_example='1 2、または 1,2（1つ以上）' ;; esac
	question_notice=$(jq -r '.[]|"選べないリポジトリ: \(.repository)（別プロジェクト: \(.projects|join("、"))）"' <<<"$blocked_repos"); question_notice_kind=warning
	if [[ $(jq length <<<"$eligible_repos") == 0 ]]; then
		question_prompt_no_input
		printf '%s\n' 'ワークスペースのオーナーか管理者に、次のどちらかでリポジトリの登録を依頼してください。' \
			'A. GitHub 連携で許可する: ワークスペースの設定 → コードで GitHub 連携を設定し、このプロジェクトで使うリポジトリを許可します。自前サーバーで GitHub App が未設定なら、先にサーバーの管理者に準備を依頼します。' \
			'B. 連携を使わずに登録する: 管理者が multica repo add <リポジトリの URL> で登録すれば、候補に出ます。' \
			'どちらの場合も、導入先のサーバー・ワークスペースで multica repo list --output json を実行し、候補に出ることを確認してから、セットアップを再実行します。' >&2
		die '選べるリポジトリがありません。手順書の「GitHub 連携とリポジトリの紐付け」に従い、ワークスペースに登録してください。'
	fi
	default=$(jq -nr --argjson items "$eligible_repos" --argjson previous "$saved" '[($previous.repositories // [])[] as $repo | $items|to_entries[]|select(.value.repository==$repo.repository)|(.key+1|tostring)]|join(" ")')
	if [[ -z $default && $(jq length <<<"$eligible_repos") == 1 ]]; then default=1; fi
	pick_numbers "$default" no
	repositories=$(jq -nc --argjson items "$eligible_repos" --argjson numbers "$picked_numbers" '[$numbers[] as $i | $items[$i-1]]')
	question_answer "$(jq -r 'map(.repository)|join("  ")' <<<"$repositories")"
	question_squads=$(question_list スクワッド squad list)
	question_begin 'メンバーの区別' '導入する人の短い目印です。一式の名前の末尾に付き、その人のホストと AI の利用枠で動く一式を見分けます。1人でも必要です。' 'member1（名字の頭と番号など。英小文字で始まる英小文字と数字の2〜12文字）'
	ask_key "$(key_default "${question_email%%@*}")" "$(jq -r '.member_key // empty' <<<"$saved")" member
	member_key=$answer
	question_answer "$member_key"
	members=$(read_list メンバー workspace member list)
	jq -e --arg id "$question_actor_id" 'any(.[]; .user_id==$id)' >/dev/null <<<"$members" || die 'ワークスペースの一覧で自分を確認できません。メンバーを確認してください。'
	question_begin 'スクワッドに入れる人間' '要件の合意・マージ・致命的な問題で呼ばれる人です。ワークスペースのメンバーから複数選べます。' '1 2、または 1,2（0なら人間を入れない）'
	question_items=$(jq '[.[].name]' <<<"$members"); if [[ $(jq length <<<"$members") == 1 ]]; then question_example='1（自分）、または0（入れない）'; fi; question_zero='人間のメンバーを入れない'
	selected=$(jq -c --arg id "$question_actor_id" '.member_ids // [$id]' <<<"$saved")
	default=$(printf '%s\n%s\n' "$members" "$selected" | jq -sr '. as [$members,$selected] | [$members|to_entries[]|select(.value.user_id as $id|$selected|index($id))|(.key+1|tostring)]|join(" ")'); default=${default:-0}
	pick_numbers "$default" yes
	member_ids=$(printf '%s\n%s\n' "$members" "$picked_numbers" | jq -sc '. as [$members,$numbers] | [$numbers[] as $i | $members[$i-1].user_id]|unique')
	question_answer "$(jq -r --argjson numbers "$picked_numbers" '[$numbers[] as $i | .[$i-1].name]|join("  ")' <<<"$members" | sed 's/^$/なし/')"
	pick_runtimes "$saved"
	pick_improve_loop "$saved"
	pick_improve_state_dir "$saved"
	compose_answers
	question_people=$members
}
improve_loop_label() {
	jq -r --arg mode "$improve_loop" '.[] | select(.value==$mode) | .label' <<<"$improve_loop_options"
}
improve_state_dir_applies() {
	[[ $improve_loop == local ]] && jq -e 'any(.[]; .repository == "drecom/multica-squad-kit")' >/dev/null <<<"$repositories"
}
ask_improve_state_dir() {
	question_number=$(grep -c "" <<<"$question_titles")
	question_titles=$(printf '%s\n監視の状態の置き場' "$question_titles"); question_total=$(grep -c "" <<<"$question_titles")
	question_begin '監視の状態の置き場' '`squad-improve` で作った状態のディレクトリだけを引き継げます。`scripts/improve.py` の状態は引き継げません。手で登録した監視は、先に止めてください。' '絶対パス。引き継ぐものがなければ、空のまま進むと ~/.multica-agent/improve の下に作ります'
	while :; do
		question_prompt "${improve_state_dir-}"
		[[ $answer != '~/'* ]] || answer=$HOME/${answer#??}
		if [[ -z $answer || $answer == /* ]]; then break; fi
		question_reject '状態のディレクトリは絶対パスで入力してください。'
	done
	improve_state_dir=${answer%/}
	question_answer "${improve_state_dir:-新しく作る}"
}
pick_improve_loop() {
	local previous default unavailable
	previous=$(jq -r '.improve_loop // "off"' <<<"$1")
	default=$(jq -r --arg mode "$previous" 'to_entries[] | select(.value.value==$mode) | .key+1' <<<"$improve_loop_options")
	unavailable=$(host_schedule_unavailable)
	[[ -z $unavailable || $default != 2 ]] || default=''
	question_begin '改善のループ' '監視と週次の掃除で、プロジェクトの手戻りや失敗を記録し、教訓を次の実行で使うかを選びます。' '1、2、3 のいずれか'
	question_items=$(jq '[.[].label]' <<<"$improve_loop_options")
	question_notice='「使う」を選ぶと、ループがプロジェクトにタスクを作ります。
作るのは改善のタスク、記録の写し、掃除の記録と報告、教訓の候補のタスクです。
このホストで監視する場合は、定期実行と週次の掃除を登録します。
掃除にはトークンを使います。使わないホストのロールには教訓が届きません。
2 台目からも教訓を使うなら「使う（監視は別のホスト）」を選びます。
このホストでの利用をやめるときは、引数なしでセットアップを再実行し、「使わない」を選びます。'
	[[ -z $unavailable ]] || question_notice+=$'\n'$unavailable
	while :; do
		question_prompt "$default"
		case $answer in
		1|3) break ;;
		2) [[ -n $unavailable ]] || break; question_reject "$unavailable" ;;
		*) question_reject '改善のループは表示された一つの番号を選んでください。' ;;
		esac
	done
	improve_loop=$(jq -r --argjson number "$answer" '.[$number-1].value' <<<"$improve_loop_options")
	question_answer "$(improve_loop_label)"
}
pick_improve_state_dir() {
	unset improve_state_dir
	if jq -e 'has("improve_state_dir")' >/dev/null <<<"$1"; then improve_state_dir=$(jq -r '.improve_state_dir' <<<"$1"); fi
	improve_state_dir_applies || return 0
	ask_improve_state_dir
}
compose_answers() {
	excluded_roles='[]'
	answers=$(jq -n --arg server_url "$server_url" --arg workspace_id "$workspace_id" --arg workspace_name "$workspace_name" --arg project_id "$project_id" --arg project_name "$project_name" --arg project_key "$project_key" --argjson repositories "$repositories" --arg member_key "$member_key" --argjson member_ids "$member_ids" --argjson runtimes "$runtimes" --arg improve_loop "$improve_loop" --argjson excluded_roles "$excluded_roles" '{schema:1,server_url:$server_url,workspace_id:$workspace_id,workspace_name:$workspace_name,project_id:$project_id,project_name:$project_name,project_key:$project_key,repositories:$repositories,member_key:$member_key,member_ids:$member_ids,runtimes:$runtimes,improve_loop:$improve_loop,excluded_roles:$excluded_roles}')
	[[ -z ${improve_state_dir+set} ]] || answers=$(jq --arg dir "$improve_state_dir" '.improve_state_dir=$dir' <<<"$answers")
}
question_prompt_no_input() {
	question_open
}
plan_action() {
	local items=$1 field=$2 name=$3 existing=$4 matches
	matches=$(jq -c --arg field "$field" --arg name "$name" '[.[]|select(.[$field]==$name)]' <<<"$items")
	[[ $(jq length <<<"$matches") -le 1 ]] || die "同じ名前が複数あります: $name"
	if [[ $(jq length <<<"$matches") == 0 ]]; then printf '新しく作る'; else printf '%s' "$existing"; fi
}
plan_autopilot_action() {
	local pilots=$1 agents=$2 title=$3 current count former
	current=$(jq -c --arg title "$title" '[.[]|select(.title==$title)]' <<<"$pilots")
	count=$(jq length <<<"$current")
	[[ $count -le 1 ]] || die "同じ名前のオートパイロットが複数あります: $title"
	if [[ $count == 0 ]]; then
		former=$(jq -r --arg title "$title" 'to_entries[] | .key as $new | select($title|startswith($new)) | .value + ($title|ltrimstr($new))' "${BASH_SOURCE[0]%/*}/renamed-titles.json") || die '前の名前の一覧を読めませんでした。'
		current=$(jq -c --arg title "$former" '[.[]|select(.title==$title)]' <<<"$pilots")
		count=$(jq length <<<"$current")
		[[ $count -le 1 ]] || die "同じ名前のオートパイロットが複数あります: $former"
		if [[ $count == 1 ]] && plan_autopilot_managed "$current" "$agents"; then printf '前の名前のものの名前を変えて直す'
		else printf '新しく作る'; fi
		return
	fi
	if plan_autopilot_managed "$current" "$agents"; then printf '今あるものを直す'
	else printf '今あるものを保持（別の担当またはプロジェクト）'; fi
}
plan_autopilot_managed() {
	printf '%s\n%s\n' "$1" "$2" | jq -se --arg owner "$question_actor_id" --arg prefix "$project_key-" --arg suffix "-$member_key" --arg project "$project_id" '
		.[1] as $agents | .[0][0] | .assignee_id as $id | .assignee_type=="agent" and .project_id==$project and
		any($agents[]; .id==$id and .owner_id==$owner and (.name|startswith($prefix) and endswith($suffix)))
	' >/dev/null
}
plan_item() {
	plan_rows=$(jq -c --arg group "$1" --arg mark "$2" --arg name "$3" --arg value "${4-}" '.+[{group:$group,mark:$mark,name:$name,value:$value}]' <<<"$plan_rows")
}

plan_paused_autopilots() {
	local name=$1 agents=$2 autopilots=$3 filtered section role agent_id title prefix
	[[ -n $project_id ]] || return 0
	filtered=$(template_filter "$template_roles" "${autopilots_known_source:-$root/common/autopilots.md}" "${autopilots_known_source:+inactive}") || die '元のオートパイロットのマークが不正です。'
	section=$(autopilot_sections <(printf '%s\n' "$filtered")) || die '元のオートパイロットの定義を読めませんでした。'
	section=$(jq -c --arg name "$name" '[.[]|select(.scope=="repository" and (.title|endswith(" {{repository}}")) and (.title|split(" {{")[0])==$name)][0] // empty' <<<"$section")
	[[ -n $section ]] || return 0
	role=$(jq -r '.agent|capture("^\\{\\{agent\\.(?<role>[a-z-]+)\\.name\\}\\}$").role // empty' <<<"$section")
	[[ -n $role ]] || return 0
	prefix=$(jq -r --arg project_key "$project_key" --arg member_key "$member_key" --arg project_id "$project_id" '.title|rtrimstr("{{repository}}")|gsub("\\{\\{project_key\\}\\}";$project_key)|gsub("\\{\\{member_key\\}\\}";$member_key)|gsub("\\{\\{project_id\\}\\}";$project_id)' <<<"$section")
	[[ $prefix != *'{{'* && $prefix != *'}}'* ]] || return 0
	agent_id=$(jq -r --arg owner "$question_actor_id" --arg name "$project_key-$role-$member_key" '[.[]|select(.name==$name and .owner_id==$owner)][0].id // empty' <<<"$agents")
	[[ -n $agent_id ]] || return 0
	while IFS= read -r title; do
		plan_item オートパイロット drop "$title" '一時停止する（履歴は残す）' || return 1
	done < <(jq -r --arg prefix "$prefix" --arg project "$project_id" --arg agent "$agent_id" '[.[]|select(.status=="active" and .project_id==$project and .assignee_type=="agent" and .assignee_id==$agent and (.title|startswith($prefix)) and (.title|ltrimstr($prefix)|test("^[a-z0-9][a-z0-9_.-]*/[a-z0-9_.-]+$")))|.title]|sort|.[]' <<<"$autopilots")
}

improve_sweep_record() {
	printf '%s\n' "$state_root/$workspace_id/$1.improve-loop"
}

plan_improve_sweep() {
	local agents=$1 autopilots=$2 title record matched
	title=$(autopilot_title improve-sweep)
	if [[ ${improve_loop:-off} == local ]]; then
		plan_autopilot_action "$autopilots" "$agents" "$title"
		return
	fi
	[[ ${improve_loop:-off} == off && -n $project_id && -n ${state_root:-} ]] || return 0
	record=$(improve_sweep_record "$project_id")
	[[ -f $record ]] && jq -e '.mode=="local"' "$record" >/dev/null 2>&1 || return 0
	matched=$(jq -c --arg title "$title" --arg project "$project_id" '[.[]|select(.title==$title and .project_id==$project and .status=="active")]' <<<"$autopilots") || return 1
	[[ $(jq length <<<"$matched") != 0 ]] || return 0
	[[ $(plan_autopilot_action "$matched" "$agents" "$title") != 別の担当 ]] || return 0
	printf '一時停止する\n'
}

plan_improve_schedule() {
	local name='改善のループの監視' installed=no
	[[ -z $project_id ]] || ! host_schedule_installed "$project_id" || installed=yes
	if [[ ${improve_loop:-off} != local ]]; then
		[[ $installed == no ]] || plan_item 外す登録 drop "$name" 'このホストの定期実行を外す（記録と状態は残す）'
	elif [[ $installed == yes ]]; then
		plan_item 足す登録 change "$name" '定期実行を登録し直す（10 分ごと）'
	else
		plan_item 足す登録 add "$name" '定期実行（10 分ごと）'
	fi
}

confirmation_plan() {
	local agents skills autopilots squad_name squad_id role name action skill_dir repo title resources bound='[]' roster='[]'
	local auto_plan='[]' kind id
	local plan_rows='[]'
	local excluded_roles value planner_heir=codex-planner former former_key reviewer_heirs='' planned_roles='' security_role=claude-security-reviewer
	excluded_roles=$(jq -nc --argjson runtimes "$runtimes" '["claude","codex" | . as $runtime | select($runtimes|index($runtime)==null) | "\($runtime)-planner","\($runtime)-implementer","\($runtime)-fixer","\($runtime)-principal","\($runtime)-code-reviewer","\($runtime)-ux-reviewer","\($runtime)-security-reviewer","\($runtime)-performance-reviewer"] | unique + (if (["claude","codex"] - $runtimes) == [] then [] else ["codex-designer","codex-qa"] end)')
	agents=$(question_list エージェント agent list)
	skills=$(question_list スキル skill list)
	autopilots=$(mc autopilot list --output json) || die 'オートパイロットを取得できませんでした。'
	autopilots=$(jq -ec '.autopilots|select(type=="array" and all(.[]; (.id|type=="string") and (.title|type=="string")))' <<<"$autopilots") || die 'オートパイロット一覧の応答が不正です。'
	if [[ -n $project_id ]]; then
		resources=$(mc project resource list "$project_id" --output json) || die '既存のプロジェクトの紐付けを取得できませんでした。'
		jq -e 'type=="array" and all(.[]; (.resource_type|type=="string"))' >/dev/null <<<"$resources" || die '既存の紐付けの応答が不正です。'
		bound=$(jq -c "$repository_filter"'[.[]|select(.resource_type=="github_repo")|.resource_ref.url|repository_name]' <<<"$resources") || die '既存の紐付けの URL が不正です。'
	fi
	if jq -e 'index("claude")!=null' >/dev/null <<<"$runtimes" && [[ " ${extension_disabled_roles:-} " != *' claude-planner '* ]]; then planner_heir=claude-planner; fi
	if jq -e 'index("codex")!=null' >/dev/null <<<"$runtimes"; then security_role=codex-security-reviewer; fi
	for role in $template_roles; do
		[[ " ${extension_disabled_roles:-} " != *" $role "* ]] || continue
		jq -e --arg role "$role" 'index($role)!=null' >/dev/null <<<"$excluded_roles" && continue
		planned_roles+=" $role"
	done
	reviewer_heirs=$(reviewer_heir_roles "$planned_roles" | tr '\n' ' ')
	for role in $template_roles; do
		[[ " ${extension_disabled_roles:-} " != *" $role "* ]] || continue
		jq -e --arg role "$role" 'index($role)!=null' >/dev/null <<<"$excluded_roles" && continue
		name=$project_key-$role-$member_key
		action=$(plan_action "$agents" name "$name" change) || return 1
		value=''
		if [[ $action == 新しく作る ]]; then
			action=add
			former_key=$(role_former_key "$role" "$planner_heir" "$reviewer_heirs")
			if [[ -n $former_key ]]; then
				former=$project_key-$former_key-$member_key
				if jq -e --arg name "$former" --arg owner "$question_actor_id" '[.[]|select(.name==$name)] | length==1 and .[0].owner_id==$owner' >/dev/null <<<"$agents"; then
					action=change value=前の名前のものの名前を変えて直す
				fi
			fi
		fi
		plan_item エージェント "$action" "$name" "$value" || return 1
	done
	squad_name=$(printf '%s-%s' "$project_key" "$member_key" | LC_ALL=C tr '[:lower:]' '[:upper:]')
	squad_named "$question_squads" "$squad_name"
	squad_id=$(jq -r '.[0].id // empty' <<<"$matches")
	if [[ -n $squad_id ]]; then action=change; squad_name=$(jq -r '.[0].name' <<<"$matches"); else action=add; fi
	plan_item スクワッド "$action" "$squad_name" || return 1
	for skill_dir in "$root/skeleton/.agents/skills/"*/; do
		[[ -d $skill_dir ]] || continue
		name=$project_key-$(basename "$skill_dir")
		action=$(plan_action "$skills" name "$name" keep) || return 1
		[[ $action != 新しく作る ]] || action=add
		plan_item スキル "$action" "$name" || return 1
	done
	while IFS= read -r repo; do
		if jq -e --arg repo "$repo" 'index($repo)!=null' >/dev/null <<<"$bound"; then action=keep; else action=add; fi
		plan_item リポジトリ "$action" "$repo" || return 1
		for role in "$security_role" dependabot-merger; do
			jq -e --arg role "$role" 'index($role)!=null' >/dev/null <<<"$excluded_roles" && continue
			autopilot_repository_targeted "$role" "$repo" || continue
			title=$(autopilot_title "$role" "$repo")
			action=$(plan_autopilot_action "$autopilots" "$agents" "$title") || return 1
			auto_plan=$(jq -c --arg title "$title" --arg action "$action" '.+[{title:$title,action:$action}]' <<<"$auto_plan") || return 1
		done
	done < <(jq -r '.[].repository' <<<"$repositories")
	while IFS= read -r repo; do
		[[ -n $repo ]] || continue
		if jq -e --arg repo "$repo" 'index($repo)!=null' >/dev/null <<<"$bound"; then action=keep; else action=add; fi
		plan_item リポジトリ "$action" "$repo" 紐付けだけ || return 1
	done < <(jq -r '.[]' <<<"${link_repositories:-[]}")
	if ! jq -e 'index("usage-monitor")!=null' >/dev/null <<<"$excluded_roles"; then
		title=$(autopilot_title usage-monitor)
		action=$(plan_autopilot_action "$autopilots" "$agents" "$title") || return 1
		auto_plan=$(jq -c --arg title "$title" --arg action "$action" '.+[{title:$title,action:$action}]' <<<"$auto_plan") || return 1
	fi
	action=$(plan_improve_sweep "$agents" "$autopilots") || return 1
	if [[ -n $action ]]; then
		auto_plan=$(jq -c --arg title "$(autopilot_title improve-sweep)" --arg action "$action" '.+[{title:$title,action:$action}]' <<<"$auto_plan") || return 1
	fi
	while IFS= read -r choice; do
		title=$(jq -r .title <<<"$choice"); action=$(jq -r .action <<<"$choice"); value=''
		case $action in
		新しく作る) action=add ;;
		今あるものを直す) action=change ;;
		前の名前のものの名前を変えて直す) value=$action; action=change ;;
		一時停止する) action=drop; value='一時停止する（履歴は残す）' ;;
		*) action=warn; value=別の担当 ;;
		esac
		plan_item オートパイロット "$action" "$title" "$value" || return 1
	done < <(jq -c '.[]' <<<"$auto_plan")
	if [[ -n ${root:-} && -f $root/extension-autopilot-targets.json ]]; then
		while IFS= read -r name; do
			value='対象が空なので作らない'
			plan_item オートパイロット drop "$name" "$value" || return 1
			plan_paused_autopilots "$name" "$agents" "$autopilots" || return 1
		done < <(jq -r 'to_entries[]|select(.value|length==0)|.key' "$root/extension-autopilot-targets.json")
	fi
	if [[ -n $squad_id && $(jq length <<<"$member_ids") != 0 ]]; then
		roster=$(mc squad member list "$squad_id" --output json) || die 'スクワッドのメンバーを読めませんでした。'
		jq -e 'type=="array" and all(.[]; (.member_type=="agent" or .member_type=="member") and (.member_id|type=="string" and length>0))' >/dev/null <<<"$roster" || die 'スクワッドのメンバーの応答が不正です。'
	fi
	while IFS= read -r id; do
		name=$(jq -r --arg id "$id" '.[]|select(.user_id==$id)|.name' <<<"$question_people")
		if jq -e --arg id "$id" 'any(.[]; .member_type=="member" and .member_id==$id)' >/dev/null <<<"$roster"; then action=keep; else action=add; fi
		plan_item 人間 "$action" "$name" || return 1
	done < <(jq -r '.[]' <<<"$member_ids")
	for role in ${extension_disabled_roles:-}; do plan_item ロール drop "$role" エージェントは残す || return 1; done
	plan_improve_schedule || return 1
	printf '%s\n' "$plan_rows"
}
confirmation_show() {
	local plan=$1 group row mark name value count text separator=''
	printf '\n' >&2
	for group in エージェント スクワッド スキル リポジトリ オートパイロット 足す登録 外す登録 人間 ロール; do
		[[ $(jq --arg group "$group" '[.[]|select(.group==$group)]|length' <<<"$plan") != 0 ]] || continue
		ui_line err strong "  $group"
		while IFS= read -r row; do
			mark=$(jq -r .mark <<<"$row"); name=$(jq -r .name <<<"$row"); value=$(jq -r .value <<<"$row")
			printf '    ' >&2; ui_mark err "$mark" "$name" "$value"
		done < <(jq -c --arg group "$group" '.[]|select(.group==$group)' <<<"$plan")
	done
	printf '\n  ' >&2
	for mark in add change keep warn drop; do
		count=$(jq --arg mark "$mark" '[.[]|select(.mark==$mark)]|length' <<<"$plan")
		((count != 0)) || continue
		text=$(ui_mark err "$mark" "$count" 2>&1)
		printf '%s%s' "$separator" "${text/ /}" >&2
		separator='  '
	done
	printf '\n' >&2
}
resolve_lesson_squad() {
	local project_id=$1 result title sweeps='[]' sweeper agent member name squad_id roster reason=''
	lesson_squad_id='' lesson_squad_name='' lesson_squad_notice=''
	[[ ${improve_loop:-off} != off ]] || return 0
	if [[ -n $project_id ]]; then
		title=$(autopilot_title improve-sweep)
		result=$(mc autopilot list --output json) || die 'オートパイロットを取得できませんでした。'
		sweeps=$(jq -ec --arg project "$project_id" --arg title "$title" \
			'.autopilots | if type=="array" then [.[]|select(.project_id==$project and .title==$title)] else error("配列ではありません") end' <<<"$result") || die 'オートパイロット一覧の応答が不正です。'
		[[ $(jq length <<<"$sweeps") -le 1 ]] || die "改善のループの掃除が 2 つ以上あります: ${title}。1 つを残して削除し、再実行してください。"
	fi
	if [[ $(jq length <<<"$sweeps") == 0 ]]; then
		[[ $improve_loop != remote ]] || lesson_squad_notice='改善のループの掃除がまだないため、教訓の確認には自分のスクワッドを使います。監視するホストのセットアップのあとに再実行するまで、教訓は出ません。'
		return 0
	fi
	sweeper=$(jq -r '.[0] | if .assignee_type=="agent" then .assignee_id // "" else "" end' <<<"$sweeps")
	if [[ -z $sweeper ]]; then
		reason='担当がエージェントではありません'
	elif ! agent=$(mc agent get "$sweeper" --output json 2>/dev/null) ||
		! name=$(jq -er 'select(.archived_at==null) | .name | select(type=="string")' <<<"$agent" 2>/dev/null); then
		reason='担当のエージェントを読めないか、アーカイブされています'
	else
		member=''
		case $name in
			"$project_key-claude-planner-"*) member=${name#"$project_key-claude-planner-"} ;;
			"$project_key-codex-planner-"*) member=${name#"$project_key-codex-planner-"} ;;
		esac
		if ! valid_key "$member"; then
			reason="担当の名前が要件を決めるロールの形ではありません: $name"
		else
			name=$(printf '%s-%s' "$project_key" "$member" | LC_ALL=C tr '[:lower:]' '[:upper:]')
			squad_id=''
			if result=$(mc squad list --output json 2>/dev/null) && (squad_named "$result" "$name") >/dev/null 2>&1; then
				squad_named "$result" "$name"
				squad_id=$(jq -r '.[0].id // empty' <<<"$matches")
			else
				reason="スクワッドの一覧から $name を 1 つに決められません"
			fi
			if [[ -n $reason ]]; then
				:
			elif [[ -z $squad_id ]]; then
				reason="スクワッド $name がありません"
			elif ! roster=$(mc squad member list "$squad_id" --output json 2>/dev/null) ||
				! jq -e --arg id "$sweeper" 'any(.[]; .member_type=="agent" and .member_id==$id)' >/dev/null 2>&1 <<<"$roster"; then
				reason="担当がスクワッド $name のメンバーであることを確認できません"
			elif [[ $member != "$member_key" ]]; then
				lesson_squad_id=$squad_id
				lesson_squad_name=$(jq -r '.[0].name' <<<"$matches")
			fi
		fi
	fi
	[[ -n $reason ]] || return 0
	lesson_squad_notice="改善のループの掃除を持つスクワッドを確認できないため、教訓の確認には自分のスクワッドを使います（${reason}）。"
	[[ $improve_loop != remote ]] || lesson_squad_notice+='監視するホストのセットアップのあとに再実行するまで、教訓は出ません。'
}
recheck_lesson_squad() {
	local shown=$lesson_squad_id
	resolve_lesson_squad "$1"
	[[ $lesson_squad_id == "$shown" ]] || die '教訓を読むスクワッドが、確認の画面を出したあとに変わりました。何も変更していません。セットアップを再実行してください。'
}
confirm_answers() {
	local plan question_live=no question_rows=0 question_size='' question_typed='' accepted=no retried=no
	plan=$(confirmation_plan) || die '答えの一覧を作れませんでした。答えは保存していません。'
	confirmation_show "$plan"
	ui_line err default "  改善のループ  $(improve_loop_label)"
	[[ -z ${lesson_squad_id:-} ]] || ui_line err default "  教訓を読むスクワッド  $lesson_squad_name"
	[[ -z ${lesson_squad_notice:-} ]] || ui_mark err warn "$lesson_squad_notice"
	if [[ ${saved_option:-no} == yes ]]; then saved_answers_notice; fi
	{ ui_paint err question '? 保存して作りますか'; printf '  '; ui_paint err default 'yes/no'; printf '\n'; } >&2
	if [[ $ui_live_err == yes ]] && ui_tty in; then question_live=yes; ui_size err; question_size="$ui_lines $ui_columns"; fi
	while :; do
		question_input no
		case $answer in yes|no) accepted=yes ;; esac
		if [[ $accepted == yes ]]; then
			if [[ $question_live == yes && $retried == yes ]]; then
				ui_size err
				if [[ "$ui_lines $ui_columns" == "$question_size" ]] && ((question_rows <= ui_lines - 1)); then
					ui_rewind err "$question_rows"
					question_input_show no; printf '%s\n' "$question_typed" >&2
				fi
			fi
			[[ $answer != yes ]] || return 0
			die '中止しました。答えは保存していません。'
		fi
		retried=yes
		question_reject 'yes で続けるか、no で中止してください。答えはまだ保存していません。'
	done
}
