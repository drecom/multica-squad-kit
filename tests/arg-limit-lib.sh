#!/usr/bin/env bash

install_arg_limit_jq() {
 local bin_dir=$1 record=$2 real_jq big status
 real_jq=$(command -v jq) || { echo 'install_arg_limit_jq: jq が見つからない' >&2; return 1; }
 mkdir -p "$bin_dir"
 cat >"$bin_dir/jq" <<WRAP
#!/bin/bash
too_long=\$(
 LC_ALL=C
 for arg in "\$@"; do ((\${#arg} < 131072)) || { echo 1; break; }; done
 for name in \$(compgen -e); do value=\${!name}; ((\${#name} + 1 + \${#value} < 131072)) || { echo 1; break; }; done
)
if [[ -n \$too_long ]]; then printf 'jq %.200s\\n' "\$*" >>"$record"; echo 'jq: Argument list too long' >&2; exit 126; fi
if [[ -n \${JQ_FAIL_ON:-} ]]; then
 joined="\$*"
 if [[ \$joined == \$JQ_FAIL_ON ]]; then echo 'jq: injected failure' >&2; exit 5; fi
fi
exec "$real_jq" "\$@"
WRAP
 chmod +x "$bin_dir/jq"
 big=$(head -c 131072 /dev/zero | tr '\0' a)
 [[ $("$bin_dir/jq" -n --arg v "${big%a}" '$v|length') == 131071 ]] || return 1
 status=0; "$bin_dir/jq" -n --arg v "$big" '$v|length' >/dev/null 2>&1 || status=$?
 [[ $status == 126 ]] || return 1
 status=0; env "BIG=${big:0:131068}" "$bin_dir/jq" -n '1' >/dev/null 2>&1 || status=$?
 [[ $status == 126 ]] || return 1
 [[ $(env "BIG=${big:0:131067}" "$bin_dir/jq" -n '1') == 1 ]] || return 1
 : >"$record"
}

assert_no_rejected_calls() {
 local record=${1:-$test_dir/rejected-calls}
 if [[ -s $record ]]; then
  echo '131,072 バイト以上の引数で拒んだ呼び出しがある:' >&2
  cat "$record" >&2
  return 1
 fi
}

arg_limit_finish() {
 local exit_code=$1 dir=$2
 assert_no_rejected_calls "$dir/rejected-calls" || exit_code=1
 rm -rf -- "$dir"
 exit "$exit_code"
}
