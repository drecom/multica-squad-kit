# multica-squad-kit-managed
export SQUAD_KIT_ALLOWED_REPOS='{{ALLOWED_REPOS_FILE}}'
# ランタイムが PATH を組み替えても、通常の gh はガードを先に選ぶ。
case $PATH in
	'{{AGENT_BIN_DIR}}':*) ;;
	*) export PATH='{{AGENT_BIN_DIR}}':"$PATH" ;;
esac

# デーモンの CLI を残し、変数で呼ぶ役の投稿もガードへ渡す。
if [ -n "${MULTICA_CLI_PATH-}" ] && [ "$MULTICA_CLI_PATH" != '{{AGENT_BIN_DIR}}/multica' ] &&
	[ -f '{{AGENT_BIN_DIR}}/multica' ] && [ -x '{{AGENT_BIN_DIR}}/multica' ]; then
	export SQUAD_KIT_MULTICA_CLI="$MULTICA_CLI_PATH"
	export MULTICA_CLI_PATH='{{AGENT_BIN_DIR}}/multica'
fi
