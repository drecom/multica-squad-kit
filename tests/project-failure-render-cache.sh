#!/usr/bin/env bash
_project_failure_template_apply_definition=$(declare -f template_apply)
_project_failure_template_apply_definition=${_project_failure_template_apply_definition#template_apply}
eval "_project_failure_template_apply$_project_failure_template_apply_definition"
unset _project_failure_template_apply_definition

template_apply() {
 local key entry result=0
 if [[ $# != 2 || ! -f $1 || ! -f $2 ]]; then
  _project_failure_template_apply "$@"
  return
 fi
 key=$({
  printf '%s\0' "${LC_ALL-}" "${LC_CTYPE-}" "${LANG-}"
  cat "$1" || exit
  printf '\0'
  cat "$2"
 } | shasum -a 256) || return
 key=${key%% *}
 entry=$TEST_PROJECT_RENDER_CACHE/$key
 if [[ ! -f $entry.ready ]]; then
  _project_failure_template_apply "$@" >"$entry.out" 2>"$entry.err" || result=$?
  if [[ $result == 0 ]]; then
   : >"$entry.ready"
  fi
 fi
 cat "$entry.out"
 cat "$entry.err" >&2
 return "$result"
}
