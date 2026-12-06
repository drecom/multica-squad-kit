# multica-squad-kit-managed
export SQUAD_KIT_ALLOWED_REPOS='{{ALLOWED_REPOS_FILE}}'
case $PATH in
	'{{AGENT_BIN_DIR}}':*) ;;
	*) export PATH='{{AGENT_BIN_DIR}}':"$PATH" ;;
esac

if [ -n "${MULTICA_CLI_PATH-}" ] && [ "$MULTICA_CLI_PATH" != '{{AGENT_BIN_DIR}}/multica' ] &&
	[ -f '{{AGENT_BIN_DIR}}/multica' ] && [ -x '{{AGENT_BIN_DIR}}/multica' ]; then
	export SQUAD_KIT_MULTICA_CLI="$MULTICA_CLI_PATH"
	export MULTICA_CLI_PATH='{{AGENT_BIN_DIR}}/multica'
fi
