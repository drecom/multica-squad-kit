ui_boundary_dir=${BASH_SOURCE[0]%/*}
[[ $ui_boundary_dir != "${BASH_SOURCE[0]}" ]] || ui_boundary_dir=.
source "$ui_boundary_dir/terminal.sh"
source "$ui_boundary_dir/clock.sh"

ui_color_out=no
ui_color_err=no
ui_live_out=no
ui_live_err=no

ui_kinds='question active strong description choice default success warning error done'
ui_spec() {
	case $1 in
	question) printf '%s\n' '1 32' ;;
	active) printf '%s\n' '0 32' ;;
	strong) printf '%s\n' '1 -' ;;
	description) printf '%s\n' '0 -' ;;
	choice) printf '%s\n' '1 98' ;;
	default) printf '%s\n' '0 244' ;;
	success) printf '%s\n' '0 28' ;;
	warning) printf '%s\n' '1 166' ;;
	error) printf '%s\n' '1 196' ;;
	done) printf '%s\n' '1 30' ;;
	*) return 1 ;;
	esac
}

ui_init() {
	local colors
	ui_color_out=no
	ui_color_err=no
	ui_live_out=no
	ui_live_err=no
	[[ -z ${NO_COLOR+x} ]] || return 0
	case ${TERM:-} in '' | dumb) return 0 ;; esac
	ui_tty_tput colors || return 0
	colors=$ui_tty_value
	[[ $colors =~ ^[0-9]+$ ]] && ((colors >= 256)) || return 0
	if ui_tty out; then ui_color_out=yes; ui_live_out=yes; fi
	if ui_tty err; then ui_color_err=yes; ui_live_err=yes; fi
	return 0
}

ui_paint() {
	local target=$1 kind=$2 text=$3 spec bold color enabled
	spec=$(ui_spec "$kind") || return 1
	bold=${spec% *}
	color=${spec#* }
	case $target in
	out) enabled=$ui_color_out ;;
	err) enabled=$ui_color_err ;;
	*) return 1 ;;
	esac
	if [[ $enabled != yes || ( $color == - && $bold == 0 ) ]]; then
		printf '%s' "$text"
	elif [[ $color == - ]]; then
		printf '\033[1m%s\033[0m' "$text"
	elif [[ $bold == 1 ]]; then
		printf '\033[1;38;5;%sm%s\033[0m' "$color" "$text"
	else
		printf '\033[38;5;%sm%s\033[0m' "$color" "$text"
	fi
}

ui_line() {
	if [[ $1 == err ]]; then ui_paint "$@" >&2; printf '\n' >&2
	else ui_paint "$@"; printf '\n'; fi
}

ui_error() { ui_line err error "エラー: $*"; }
ui_warning() { ui_line err warning "警告: $*"; }

ui_mark() {
	local target=$1 mark=$2 text=$3 value=${4-} symbol kind body=description fd
	case $target in out) fd=1 ;; err) fd=2 ;; *) return 1 ;; esac
	case $mark in
	ok) symbol=✔; kind=success ;;
	fail) symbol=✖; kind=error ;;
	add) symbol=+; kind=success ;;
	change) symbol='~'; kind=description ;;
	keep) symbol=·; kind=default; body=default ;;
	warn) symbol='!'; kind=warning ;;
	drop) symbol=-; kind=default ;;
	todo) symbol=○; kind=default; body=default ;;
	*) return 1 ;;
	esac
	{
		ui_paint "$target" "$kind" "$symbol"
		printf ' '
		ui_paint "$target" "$body" "$text"
		if [[ -n $value ]]; then
			printf '  '
			ui_paint "$target" default "$value"
		fi
		printf '\n'
	} >&$fd
}

ui_complete() {
	local target=$1 text=$2 value=${3-} fd
	case $target in out) fd=1 ;; err) fd=2 ;; *) return 1 ;; esac
	{
		ui_paint "$target" done "✔ $text"
		if [[ -n $value ]]; then printf '  %s' "$value"; fi
		printf '\n'
	} >&$fd
}

_ui_character() {
	local LC_ALL=C
	local text=$1 offset=$2 byte code count=1 minimum=0 next part valid=yes i
	printf -v byte '%d' "'${text:offset:1}"
	byte=$((byte & 255))
	code=$byte
	if ((byte >= 194 && byte <= 223)); then
		count=2 code=$((byte & 31)) minimum=128
	elif ((byte >= 224 && byte <= 239)); then
		count=3 code=$((byte & 15)) minimum=2048
	elif ((byte >= 240 && byte <= 244)); then
		count=4 code=$((byte & 7)) minimum=65536
	fi
	for ((i = 1; i < count; i++)); do
		next=$((offset + i))
		if ((next >= ${#text})); then valid=no; break; fi
		printf -v part '%d' "'${text:next:1}"
		part=$((part & 255))
		if ((part < 128 || part > 191)); then valid=no; break; fi
		code=$(((code << 6) | (part & 63)))
	done
	if [[ $valid == no ]] || ((code < minimum || code > 1114111 || (code >= 55296 && code <= 57343))); then
		count=1
	fi
	ui_character_bytes=$count ui_character_width=1
	if ((count == 4 || (count == 3 && (
		(code >= 0x1100 && code <= 0x115f) ||
		(code >= 0x2e80 && code <= 0xa4cf) ||
		(code >= 0xac00 && code <= 0xd7a3) ||
		(code >= 0xf900 && code <= 0xfaff) ||
		(code >= 0xfe30 && code <= 0xfe4f) ||
		(code >= 0xff00 && code <= 0xff60) ||
		(code >= 0xffe0 && code <= 0xffe6))))); then
		ui_character_width=2
	fi
}

_ui_text_width() {
	local LC_ALL=C
	local text=$1 offset=0
	ui_text_width=0
	while ((offset < ${#text})); do
		_ui_character "$text" "$offset"
		ui_text_width=$((ui_text_width + ui_character_width))
		offset=$((offset + ui_character_bytes))
	done
}

ui_body_line() {
	local target=$1 text=$2 fd
	case $target in out) fd=1 ;; err) fd=2 ;; *) return 1 ;; esac
	{
		ui_paint "$target" default '│'
		if [[ -n $text ]]; then printf ' %s' "$text"; fi
		printf '\n'
	} >&$fd
}

ui_width() {
	_ui_text_width "$1"
	printf '%s\n' "$ui_text_width"
}

ui_pad() {
	local width=$1 text=$2 size padding
	size=$(ui_width "$text")
	padding=$((width - size))
	if ((padding < 0)); then padding=0; fi
	printf '%s%*s' "$text" "$padding" ''
}

ui_lines=
ui_columns=

_ui_positive() {
	[[ $1 =~ ^[0-9]+$ ]] && ((10#$1 > 0))
}

ui_size() {
	local size= lines columns
	case ${1-} in
	out|err) if ui_tty_size "$1"; then size=$ui_tty_value; fi ;;
	*) return 1 ;;
	esac
	lines=${size%% *}
	columns=
	if [[ $size == *' '* ]]; then columns=${size#* }; fi
	if ! _ui_positive "$lines"; then if ui_tty_tput lines; then lines=$ui_tty_value; else lines=; fi; fi
	if ! _ui_positive "$lines"; then lines=${LINES-}; fi
	if ! _ui_positive "$lines"; then lines=24; fi
	if ! _ui_positive "$columns"; then if ui_tty_tput cols; then columns=$ui_tty_value; else columns=; fi; fi
	if ! _ui_positive "$columns"; then columns=${COLUMNS-}; fi
	if ! _ui_positive "$columns"; then columns=80; fi
	ui_lines=$((10#$lines)) ui_columns=$((10#$columns))
}

ui_rows() {
	if [[ -z ${ui_columns-} ]]; then ui_size err; fi
	_ui_text_width "$1"
	printf '%s\n' "$(((ui_text_width + ui_columns - 1) / ui_columns))"
}

ui_rewind() {
	local target=$1 rows=$2
	[[ $rows =~ ^[0-9]+$ ]] && ((rows > 0)) || return 1
	case $target in
	out) printf '\033[%sA\r\033[J' "$rows" ;;
	err) printf '\033[%sA\r\033[J' "$rows" >&2 ;;
	*) return 1 ;;
	esac
}

ui_steps_active=no
ui_steps_live=no
ui_steps_count=0
ui_steps_wait_interval=30
ui_steps_resized=no
ui_steps_notice_file=
ui_steps_subject=
ui_steps_phase_began=0
ui_steps_owner_subshell=

ui_steps_cleanup() {
	[[ -z ${ui_steps_owner_subshell:-} || $BASH_SUBSHELL == "$ui_steps_owner_subshell" ]] || return 0
	if [[ -n ${ui_steps_notice_file:-} ]]; then rm -f -- "$ui_steps_notice_file" "$ui_steps_notice_file.failed"; fi
	ui_steps_notice_file= ui_steps_active=no ui_steps_live=no ui_steps_resized=no
}

_ui_steps_clip() {
	local LC_ALL=C
	local text=$1 limit=$2 rest=$1 plain= offset=0 width=0 chunk budget
	while [[ $rest == *$'\033['* ]]; do
		plain+=${rest%%$'\033['*}
		rest=${rest#*$'\033['}
		rest=${rest#*m}
	done
	plain+=$rest
	_ui_text_width "$plain"
	if ((ui_text_width <= limit)); then ui_steps_clipped=$text; return 0; fi
	budget=$((limit - 1))
	if ((budget < 0)); then budget=0; fi
	ui_steps_clipped=
	while ((offset < ${#text})); do
		if [[ ${text:offset:1} == $'\033' ]]; then
			chunk=${text:offset}
			chunk=${chunk%%m*}m
			ui_steps_clipped+=$chunk
			offset=$((offset + ${#chunk}))
			continue
		fi
		_ui_character "$text" "$offset"
		if ((width + ui_character_width > budget)); then break; fi
		ui_steps_clipped+=${text:offset:ui_character_bytes}
		width=$((width + ui_character_width))
		offset=$((offset + ui_character_bytes))
	done
	ui_steps_clipped+=$'\033[0m'$(ui_paint "$ui_steps_target" default '…')
}

_ui_steps_time() {
	if (($1 < 60)); then ui_steps_time_text="$1s"
	else ui_steps_time_text="$(($1 / 60))m$(($1 % 60))s"; fi
}

_ui_steps_main() {
	local index=$1 state=${ui_steps_states[$1]} name=${ui_steps_names[$1]} value=${ui_steps_values[$1]}
	local frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏) filled bar_done= bar_rest= i
	printf '%*s' "$ui_steps_indent" ''
	case $state in
	todo) ui_mark "$ui_steps_target" todo "$name" ;;
	ok | fail)
		if [[ -n $value ]]; then name=${ui_steps_padded[$index]}; fi
		ui_mark "$ui_steps_target" "$state" "$name" "$value"
		;;
	active)
		ui_paint "$ui_steps_target" active "${frames[$((ui_steps_frame % 10))]}"
		if ((ui_steps_total > 0)) || [[ -n $ui_steps_elapsed || -n $ui_steps_subname ]]; then name=${ui_steps_padded[$index]}; fi
		printf ' %s' "$name"
		if ((ui_steps_total > 0)); then
			filled=$((18 * ui_steps_progress / ui_steps_total))
			for ((i = 0; i < 18; i++)); do
				if ((i < filled)); then bar_done+=━; else bar_rest+=─; fi
			done
			printf '  '
			if [[ -n $bar_done ]]; then ui_paint "$ui_steps_target" active "$bar_done"; fi
			if [[ -n $bar_rest ]]; then ui_paint "$ui_steps_target" default "$bar_rest"; fi
			if [[ $ui_steps_hide_count != yes ]]; then ui_paint "$ui_steps_target" default " $ui_steps_progress/$ui_steps_total"; fi
		fi
		if [[ -n $ui_steps_elapsed ]]; then printf '  '; ui_paint "$ui_steps_target" default "$ui_steps_elapsed"; fi
		if [[ -n $ui_steps_subname ]]; then printf '  '; ui_paint "$ui_steps_target" default "$ui_steps_subname"; fi
		printf '\n'
		;;
	esac
}

_ui_steps_extra() {
	local index=$1 mark=${ui_steps_extra_marks[$1]} text=${ui_steps_extra_texts[$1]} value=${ui_steps_extra_values[$1]}
	printf '%*s' "$((ui_steps_indent + 4))" ''
	if [[ $mark != - ]]; then
		ui_mark "$ui_steps_target" "$mark" "$text" "$value"
		return
	fi
	printf '%s' "$text"
	if [[ -n $value ]]; then
		if [[ -n $text ]]; then printf '  '; fi
		ui_paint "$ui_steps_target" default "$value"
	fi
	printf '\n'
}

_ui_steps_append_full() {
	local i=$1 j
	ui_steps_text=$(_ui_steps_main "$i" 2>&1)
	ui_steps_buffer+=$ui_steps_text$'\n'
	for ((j = 0; j < ui_steps_extra_count; j++)); do
		((ui_steps_extra_steps[j] == i)) || continue
		ui_steps_text=$(_ui_steps_extra "$j" 2>&1)
		ui_steps_buffer+=$ui_steps_text$'\n'
		if [[ ${ui_steps_states[$i]} == ok || ${ui_steps_states[$i]} == fail ]]; then ui_steps_extra_printed[$j]=yes; fi
	done
}

_ui_steps_append_tail() {
	local i
	for ((i = 0; i < ui_steps_tail_count; i++)); do ui_steps_buffer+=${ui_steps_tail_lines[$i]}$'\n'; done
}

_ui_steps_build_cache() {
	local i=$1 j k=0
	ui_steps_cache=() ui_steps_cache_active=-1
	for ((; i < ui_steps_count; i++)); do
		if [[ ${ui_steps_states[$i]} == active ]]; then ui_steps_cache_active=$k; fi
		ui_steps_text=$(_ui_steps_main "$i" 2>&1)
		_ui_steps_clip "$ui_steps_text" "$((ui_columns - 1))"
		ui_steps_cache[$k]=$ui_steps_clipped
		k=$((k + 1))
		for ((j = 0; j < ui_steps_extra_count; j++)); do
			((ui_steps_extra_steps[j] == i)) || continue
			ui_steps_text=$(_ui_steps_extra "$j" 2>&1)
			_ui_steps_clip "$ui_steps_text" "$((ui_columns - 1))"
			ui_steps_cache[$k]=$ui_steps_clipped
			k=$((k + 1))
		done
	done
	for ((j = 0; j < ui_steps_tail_count; j++)); do
		_ui_steps_clip "${ui_steps_tail_lines[$j]}" "$((ui_columns - 1))"
		ui_steps_cache[$k]=$ui_steps_clipped
		k=$((k + 1))
	done
	ui_steps_cache_count=$k
}

_ui_steps_rewind_text() {
	ui_steps_rewind=
	if ((ui_steps_drawn > 0)); then ui_steps_rewind=$'\033['$ui_steps_drawn$'A\r\033[J'; fi
}

_ui_steps_write() {
	if [[ $ui_steps_target == out ]]; then printf '%s' "$1"; else printf '%s' "$1" >&2; fi
}

_ui_steps_refresh() {
	local mode=${1-live} next=$ui_steps_first pending=$ui_steps_tail_count i j changed=no insert=$ui_steps_insert
	ui_steps_insert= ui_steps_flushed=no
	[[ $ui_steps_live == yes ]] || return 0
	ui_size "$ui_steps_target"
	if [[ $ui_columns != "$ui_steps_columns" || $ui_lines != "$ui_steps_lines" ]]; then changed=yes; fi
	if [[ $ui_steps_resized == yes ]]; then changed=yes; fi
	while ((next < ui_steps_count)) && [[ ${ui_steps_states[$next]} == ok ]]; do next=$((next + 1)); done
	for ((i = next; i < ui_steps_count; i++)); do
		pending=$((pending + 1))
		for ((j = 0; j < ui_steps_extra_count; j++)); do
			if ((ui_steps_extra_steps[j] == i)); then pending=$((pending + 1)); fi
		done
	done
	_ui_steps_rewind_text
	ui_steps_buffer=
	if [[ $changed == yes || $mode == final ]] || ((pending > ui_lines - 1)); then
		if [[ $changed == yes ]]; then ui_steps_rewind=; fi
		ui_steps_buffer=$ui_steps_rewind$insert
		for ((i = ui_steps_first; i < ui_steps_count; i++)); do _ui_steps_append_full "$i"; done
		_ui_steps_append_tail
		_ui_steps_write "$ui_steps_buffer"
		ui_steps_live=no ui_steps_drawn=0 ui_steps_flushed=yes
		return 0
	fi
	ui_steps_frame=$((ui_steps_frame + 1))
	ui_steps_buffer=$ui_steps_rewind$insert
	for ((i = ui_steps_first; i < next; i++)); do _ui_steps_append_full "$i"; done
	_ui_steps_build_cache "$next"
	for ((i = 0; i < ui_steps_cache_count; i++)); do ui_steps_buffer+=${ui_steps_cache[$i]}$'\n'; done
	_ui_steps_write "$ui_steps_buffer"
	ui_steps_first=$next ui_steps_drawn=$pending
	ui_steps_columns=$ui_columns ui_steps_lines=$ui_lines
}

ui_step_tick() {
	[[ $ui_steps_live == yes && $ui_steps_active == yes && $ui_steps_resized != yes ]] || return 0
	((ui_steps_cache_active >= 0)) || return 0
	[[ $BASH_SUBSHELL == "$ui_steps_owner_subshell" ]] || return 0
	ui_size "$ui_steps_target"
	if [[ $ui_columns != "$ui_steps_columns" || $ui_lines != "$ui_steps_lines" ]]; then
		ui_steps_resized=yes
		return 0
	fi
	ui_steps_frame=$((ui_steps_frame + 1))
	ui_steps_text=$(_ui_steps_main "$ui_steps_current" 2>&1)
	_ui_steps_clip "$ui_steps_text" "$((ui_columns - 1))"
	ui_steps_cache[$ui_steps_cache_active]=$ui_steps_clipped
	_ui_steps_rewind_text
	ui_steps_buffer=$ui_steps_rewind
	local i
	for ((i = 0; i < ui_steps_cache_count; i++)); do ui_steps_buffer+=${ui_steps_cache[$i]}$'\n'; done
	_ui_steps_write "$ui_steps_buffer"
	return 0
}

ui_steps_begin() {
	local i width longest=0
	ui_steps_cleanup
	ui_steps_owner_subshell=$BASH_SUBSHELL
	ui_steps_target=${1-} ui_steps_indent=${2-0}
	case $ui_steps_target in
	out) ui_steps_live=$ui_live_out ;;
	err) ui_steps_live=$ui_live_err ;;
	*) return 1 ;;
	esac
	shift 2
	ui_steps_names=("$@") ui_steps_padded=() ui_steps_states=() ui_steps_values=()
	ui_steps_extra_steps=() ui_steps_extra_marks=() ui_steps_extra_texts=() ui_steps_extra_values=() ui_steps_extra_printed=()
	ui_steps_cache=()
	ui_steps_tail_lines=() ui_steps_tail_count=0 ui_steps_shown_rows=0 ui_steps_shown_columns=0 ui_steps_shown_lines=0
	ui_steps_count=$# ui_steps_extra_count=0 ui_steps_current=0 ui_steps_first=0 ui_steps_drawn=0 ui_steps_frame=0
	ui_steps_cache_active=-1 ui_steps_cache_count=0 ui_steps_insert= ui_steps_flushed=no ui_steps_buffer=
	ui_steps_progress=0 ui_steps_total=0 ui_steps_elapsed= ui_steps_subname= ui_steps_last_wait=0 ui_steps_hide_count=no
	for ((i = 0; i < ui_steps_count; i++)); do
		_ui_text_width "${ui_steps_names[$i]}"
		if ((ui_text_width > longest)); then longest=$ui_text_width; fi
	done
	for ((i = 0; i < ui_steps_count; i++)); do
		ui_steps_states[$i]=todo ui_steps_values[$i]=
		ui_steps_padded[$i]=$(ui_pad "$longest" "${ui_steps_names[$i]}")
	done
	ui_steps_active=yes
	if [[ $ui_steps_live == yes ]]; then
		ui_steps_resized=no
		ui_size "$ui_steps_target"
		ui_steps_columns=$ui_columns ui_steps_lines=$ui_lines
		_ui_steps_refresh
	fi
}

ui_steps_show() {
	local i line rest
	if [[ $ui_steps_live == yes ]]; then
		_ui_steps_refresh
		return 0
	fi
	ui_steps_buffer=
	for ((i = 0; i < ui_steps_count; i++)); do _ui_steps_append_full "$i"; done
	_ui_steps_append_tail
	_ui_steps_write "$ui_steps_buffer"
	ui_size "$ui_steps_target"
	ui_steps_shown_columns=$ui_columns ui_steps_shown_lines=$ui_lines ui_steps_shown_rows=0
	rest=$ui_steps_buffer
	while [[ -n $rest ]]; do
		line=${rest%%$'\n'*}; rest=${rest#*$'\n'}
		_ui_steps_clip "$line" 2147483647
		ui_steps_shown_rows=$((ui_steps_shown_rows + (ui_text_width + ui_columns - 1) / ui_columns))
		if ((ui_text_width == 0)); then ui_steps_shown_rows=$((ui_steps_shown_rows + 1)); fi
	done
}

ui_steps_tail() {
	local rest=$1 line rows=$ui_steps_shown_rows capable
	ui_steps_tail_lines=() ui_steps_tail_count=0
	ui_size "$ui_steps_target"
	while [[ -n $rest ]]; do
		line=${rest%%$'\n'*}
		if [[ $rest == *$'\n'* ]]; then rest=${rest#*$'\n'}; else rest=; fi
		ui_steps_tail_lines[$ui_steps_tail_count]=$line
		ui_steps_tail_count=$((ui_steps_tail_count + 1))
		_ui_steps_clip "$line" 2147483647
		rows=$((rows + (ui_text_width + ui_columns - 1) / ui_columns))
		if ((ui_text_width == 0)); then rows=$((rows + 1)); fi
	done
	case $ui_steps_target in out) capable=$ui_live_out ;; err) capable=$ui_live_err ;; esac
	if [[ $capable != yes || $ui_steps_shown_columns != "$ui_columns" || $ui_steps_shown_lines != "$ui_lines" ]] || ((rows > ui_lines - 1)); then
		ui_steps_live=no
		return 0
	fi
	ui_steps_live=yes ui_steps_drawn=$rows ui_steps_columns=$ui_columns ui_steps_lines=$ui_lines ui_steps_resized=no
}

ui_step_start() {
	ui_steps_current=$(($1 - 1))
	((ui_steps_current >= 0 && ui_steps_current < ui_steps_count)) || return 1
	ui_steps_states[$ui_steps_current]=active
	ui_steps_progress=0 ui_steps_total=0 ui_steps_elapsed= ui_steps_subname= ui_steps_last_wait=0 ui_steps_hide_count=no
	_ui_steps_refresh
}

ui_step_progress() {
	ui_steps_progress=$1 ui_steps_total=$2 ui_steps_subname=${3-} ui_steps_hide_count=no
	if [[ ${4-} == nocount ]]; then ui_steps_hide_count=yes; fi
	if ((ui_steps_progress < 0)); then ui_steps_progress=0; fi
	if ((ui_steps_progress > ui_steps_total)); then ui_steps_progress=$ui_steps_total; fi
	_ui_steps_refresh
}

ui_step_wait() {
	_ui_steps_time "$1"
	ui_steps_elapsed=$ui_steps_time_text
	_ui_steps_refresh
	if [[ $ui_steps_live == no && $ui_steps_flushed == no ]] && (($1 - ui_steps_last_wait >= ui_steps_wait_interval)); then
		ui_steps_text=$(printf '%*s' "$ui_steps_indent" ''; ui_paint "$ui_steps_target" default "… ${ui_steps_names[$ui_steps_current]}  $ui_steps_elapsed")
		_ui_steps_write "$ui_steps_text"$'\n'
		ui_steps_last_wait=$1
	fi
}

_ui_steps_plain_done() {
	local j
	ui_steps_buffer=
	ui_steps_text=$(_ui_steps_main "$ui_steps_current" 2>&1)
	ui_steps_buffer+=$ui_steps_text$'\n'
	for ((j = 0; j < ui_steps_extra_count; j++)); do
		if ((ui_steps_extra_steps[j] == ui_steps_current)) && [[ ${ui_steps_extra_printed[$j]} == no ]]; then
			ui_steps_text=$(_ui_steps_extra "$j" 2>&1)
			ui_steps_buffer+=$ui_steps_text$'\n'
			ui_steps_extra_printed[$j]=yes
		fi
	done
	_ui_steps_write "$ui_steps_buffer"
}

ui_step_done() {
	ui_steps_states[$ui_steps_current]=ok ui_steps_values[$ui_steps_current]=${1-}
	_ui_steps_refresh
	if [[ $ui_steps_live == no && $ui_steps_flushed == no ]]; then _ui_steps_plain_done; fi
}

ui_step_fail() {
	ui_steps_states[$ui_steps_current]=fail ui_steps_values[$ui_steps_current]=${1-}
	_ui_steps_refresh final
	if [[ $ui_steps_live == no && $ui_steps_flushed == no ]]; then _ui_steps_plain_done; fi
	ui_steps_live=no ui_steps_drawn=0
}

ui_step_line() {
	local index=$ui_steps_extra_count
	ui_steps_extra_steps[$index]=$ui_steps_current ui_steps_extra_marks[$index]=$1
	ui_steps_extra_texts[$index]=$2 ui_steps_extra_values[$index]=${3-} ui_steps_extra_printed[$index]=no
	ui_steps_extra_count=$((index + 1))
	if [[ $ui_steps_live == yes && $ui_steps_current -lt $ui_steps_first ]]; then
		ui_steps_text=$(_ui_steps_extra "$index" 2>&1)
		ui_steps_insert=$ui_steps_text$'\n'
		ui_steps_extra_printed[$index]=yes
		_ui_steps_refresh
	elif [[ $ui_steps_live == yes ]]; then
		_ui_steps_refresh
	elif [[ ${ui_steps_states[$ui_steps_current]} != active && ${ui_steps_states[$ui_steps_current]} != todo ]]; then
		ui_steps_text=$(_ui_steps_extra "$index" 2>&1)
		_ui_steps_write "$ui_steps_text"$'\n'
		ui_steps_extra_printed[$index]=yes
	fi
}

ui_notice() {
	[[ ${ui_steps_active:-no} == yes ]] || return 1
	if [[ -n ${ui_steps_notice_file:-} ]]; then
		printf '%s\t%s\t%s\n' "$1" "$2" "${3-}" >>"$ui_steps_notice_file" || return 1
	else
		ui_step_line "$@"
	fi
}

ui_notice_flush() {
	local mark text value
	[[ ${ui_steps_active:-no} == yes && -n ${ui_steps_notice_file:-} && -s $ui_steps_notice_file ]] || return 0
	while IFS=$'\t' read -r mark text value || [[ -n $mark ]]; do
		ui_step_line "$mark" "$text" "$value"
	done <"$ui_steps_notice_file"
	: >"$ui_steps_notice_file"
}

ui_phase_start() {
	[[ ${ui_steps_active:-no} == yes ]] || return 0
	ui_steps_subject=
	clock_now
	ui_steps_phase_began=$clock_value
	ui_step_start "$1"
}

ui_phase_active() { [[ ${ui_steps_active:-no} == yes ]]; }

ui_phase_progress() {
	[[ ${ui_steps_active:-no} == yes ]] || return 0
	ui_steps_subject=${3-}
	ui_step_progress "$1" "$2" "${3-}"
}

ui_phase_subject() {
	[[ ${ui_steps_active:-no} == yes ]] || return 0
	ui_steps_subject=${1-}
}

ui_phase_done() {
	[[ ${ui_steps_active:-no} == yes ]] || return 0
	ui_notice_flush
	ui_steps_subject=
	ui_step_done "${1-}"
}

ui_phase_done_counted() {
	[[ ${ui_steps_active:-no} == yes ]] || return 0
	clock_now
	_ui_steps_time "$((clock_value - ${ui_steps_phase_began:-$clock_value}))"
	ui_phase_done "$1  $ui_steps_time_text"
}

ui_phase_fail() {
	[[ ${ui_steps_active:-no} == yes && ${ui_steps_states[$ui_steps_current]:-} == active ]] || return 0
	if [[ -n ${ui_steps_notice_file:-} ]]; then
		[[ ! -e $ui_steps_notice_file.failed ]] || return 0
		: >"$ui_steps_notice_file.failed"
	fi
	ui_notice_flush
	ui_step_fail "${1:-$ui_steps_subject}"
}
