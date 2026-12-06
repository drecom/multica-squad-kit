body_table_file="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/review-body-table.tsv"
body_table() {
	local kind=$1 round=$2 callback=$3 only=${4-} expect label json tail count=0
	while IFS=$'\t' read -r -u 3 expect label json tail; do
		[[ -n $expect && $expect != '#'* ]] || continue
		[[ $only != representative || $tail == 代表$'\t'* ]] || continue
		json=$(jq -nc --argjson text "$json" --arg kind "$kind" --arg round "$round" \
			'$text | gsub("\\{B\\}"; "{K}\n前の回: {R}") | gsub("\\{K\\}"; $kind) | gsub("\\{R\\}"; $round)')
		"$callback" "$expect" "$label" "$json" "${tail##*$'\t'}"
		count=$((count + 1))
	done 3<"$body_table_file"
	body_table_count=$count
}
