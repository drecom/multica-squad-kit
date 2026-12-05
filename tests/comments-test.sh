#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/comments.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

new_sandbox() {
	local dir
	dir=$(mktemp -d "$test_dir/s.XXXXXX")
	mkdir -p "$dir/scripts"
	cp "$root/scripts/check-comments.py" "$dir/scripts/check-comments.py"
	git -C "$dir" init -q
	printf '%s' "$dir"
}
sandbox=$(new_sandbox)
sha=0123456789abcdef0123456789abcdef01234567

run() { python3 "$sandbox/scripts/check-comments.py" "$@"; }
put() {
	mkdir -p "$(dirname "$sandbox/$1")"
	printf '%b' "$2" >"$sandbox/$1"
}
fail() {
	echo "FAIL comments: $1" >&2
	[ ! -s "$test_dir/err" ] || cat "$test_dir/err" >&2
	exit 1
}
deny() {
	local rc=0
	put "$1" "$2"
	run "$sandbox/$1" >/dev/null 2>"$test_dir/err" || rc=$?
	[ "$rc" -eq 1 ] || fail "終了コードが 1 でない（${rc}）: $1 の $3 行目"
	grep -qxF "FAIL comments: $1:$3: $4" "$test_dir/err" || fail "場所か内容が違う: $1 の $3 行目 $4"
}
ok() {
	local rc=0 out
	put "$1" "$2"
	out=$(run "$sandbox/$1" 2>"$test_dir/err") || rc=$?
	[ "$rc" -eq 0 ] || fail "落ちた: $1"
	[ "$out" = 'PASS comments' ] || fail "PASS の出力でない: $1"
}

deny py/a.py 'x = 1\n# 説明\n' 2 '# 説明'
deny py/a.py 'x = 1  # 説明\n' 1 '# 説明'
deny py/a.py 'def f():\n    return 1  # 説明\n' 2 '# 説明'
deny py/a.py '"""説明"""\nx = 1\n' 1 '"""説明"""'
deny py/a.py 'def f():\n    """説明\n    続き\n    """\n    return 1\n' 2 '"""説明'
deny py/a.py 'def f():\n    """説明"""\n    return 1\n' 2 '"""説明"""'
deny py/a.py 'async def f():\n    """説明"""\n    return 1\n' 2 '"""説明"""'
deny py/a.py 'class A:\n    """説明"""\n    x = 1\n' 2 '"""説明"""'
deny py/a.py "class A:\n    '''説明'''\n    x = 1\n" 2 "'''説明'''"
deny py/a.py 'x = 1\n#!/usr/bin/env python3\n' 2 '#!/usr/bin/env python3'
deny bin/tool '#!/usr/bin/env python3\n# 説明\n' 2 '# 説明'
ok py/a.py 's = "# コメントでない"\nt = '"'"'# これも'"'"'\nu = f"{s}#"\n'
ok py/a.py 'text = """a\n# b\n"""\nx = 1\n'
ok py/a.py 'def f():\n    x = """説明"""\n    return x\n'
ok py/a.py 'x = 1\n'
ok bin/data.txt '# 説明\n'
echo 'PASS comments: Python のコメントと docstring が落ち、文字列の中の # と docstring でない文字列は通る'

deny cfg/a.yml 'key: value\n# 説明\n' 2 '# 説明'
deny cfg/a.yml 'key: value  # 説明\n' 1 '# 説明'
deny cfg/a.yml 'list:\n  - a\n  # 説明\n' 3 '# 説明'
deny cfg/a.yaml 'key: value # 説明\n' 1 '# 説明'
deny cfg/a.toml 'k = 1 # 説明\n' 1 '# 説明'
deny cfg/a.toml '[t]\n# 説明\nk = 1\n' 2 '# 説明'
deny cfg/a.toml 'k = "a"# 説明\n' 1 '# 説明'
deny cfg/a.tsv 'a\tb\n# 説明\n' 2 '# 説明'
deny cfg/a.service '[Unit]\n# 説明\n' 2 '# 説明'
deny .gitignore 'a\n# 説明\n' 2 '# 説明'
deny .gitattributes '# 説明\n' 1 '# 説明'
deny common/labels 'a\tb\n# 説明\n' 2 '# 説明'
deny common/monitor/squad-run-cut-values '# 説明\n' 1 '# 説明'
deny tests/test-weights '# 説明\ntests/a-test.sh 1\n' 1 '# 説明'
deny tests/pre-release-tests '# 説明\n' 1 '# 説明'
deny .agents/review-paths '# 説明\n' 1 '# 説明'
deny cfg/a.yml 'a: 1\n    # 字下げ\n' 2 '# 字下げ'
ok cfg/a.yml 'key: "a # b"\nother: '"'"'a # b'"'"'\nurl: http://x/#frag\nid: a#b\nesc: "a \\" # b"\nquote: '"'"'it'"''"'s # b'"'"'\n'
ok cfg/a.toml 'k = "a # b"\nm = """x # y\nz # w\n"""\nn = '"'"'p # q'"'"'\nj = "a#b"\n'
ok cfg/a.toml 'm = '"'''"'x\n# y\n'"'''"'\n'
ok cfg/a.tsv 'a # b\tc#d\n'
ok .gitignore 'a #b\n/tmp/\n'
ok sub/.agents/review-paths '# 説明\n'
ok other/labels '# 説明\n'
ok cfg/a.yml 'a: 1\n'
echo 'PASS comments: 設定とデータのコメントが落ち、引用符の中の # と、対象の名前でないファイルは通る'

deny doc/a.md '# 題\n\n<!-- 説明 -->\n' 3 '<!-- 説明 -->'
deny doc/a.md '文 <!-- 説明 -->\n' 1 '<!-- 説明 -->'
deny doc/a.md '# 題\n\n<!--\n説明\n-->\n本文\n' 3 '<!--'
deny doc/a.md '```text\nx\n```\n\n<!-- 説明 -->\n' 5 '<!-- 説明 -->'
deny doc/a.md '`a` と `b`\n\n<!-- 説明 -->\n' 3 '<!-- 説明 -->'
deny doc/a.md '<!-- IF x -->\n' 1 '<!-- IF x -->'
deny doc/a.md '<!-- ELSE -->\n' 1 '<!-- ELSE -->'
deny doc/a.md '<!-- ENDIF -->\n' 1 '<!-- ENDIF -->'
deny common/agents/sub/a.md '<!-- IF x -->\n' 1 '<!-- IF x -->'
deny common/other.md '<!-- IF x -->\n' 1 '<!-- IF x -->'
deny common/squad.md '<!-- 説明 -->\n' 1 '<!-- 説明 -->'
deny common/squad.md '<!-- IF x --> 説明\n' 1 '<!-- IF x -->'
deny common/squad.md ' <!-- IF x -->\n' 1 '<!-- IF x -->'
deny common/squad.md '<!--  ELSE -->\n' 1 '<!--  ELSE -->'
deny common/agents/a.md '<!-- ENDIF --> 説明\n' 1 '<!-- ENDIF -->'
ok doc/a.md '`<!-- 説明 -->` と書く。\n'
ok doc/a.md '``<!-- a ` b -->`` と書く。\n'
ok doc/a.md '```html\n<!-- 説明 -->\n```\n'
ok doc/a.md '~~~\n<!-- 説明 -->\n~~~\n'
ok doc/a.md '````text\n```\n<!-- 説明 -->\n```\n````\n'
ok doc/a.md '- 項目\n\n```bash\n# 説明\n```\n'
ok doc/a.md '# 題\n\n本文\n'
echo 'PASS comments: Markdown の HTML コメントが落ち、コードブロックとインラインコードの中は通る。条件の行はひな形以外では落ちる'

ok common/squad.md 'a\n<!-- IF orchestrator -->\nb\n<!-- ELSE -->\nc\n<!-- ENDIF -->\n'
ok common/autopilots.md '<!-- IF usage-monitor -->\nb\n<!-- ENDIF -->\n'
ok common/agents/a.md '<!-- IF orchestrator -->\nb\n<!-- ELSE -->\nc\n<!-- ENDIF -->\n'
ok common/agents/a.md '```text\n<!-- 説明 -->\n```\n'
ok doc/a.md '<!-- markdownlint-disable-next-line MD029 -->\n1. a\n'
ok doc/a.md '<!-- markdownlint-disable -->\n<!-- markdownlint-enable MD013 MD033 -->\n'
deny doc/a.md '<!-- markdownlint-disable MD029 説明 -->\n' 1 '<!-- markdownlint-disable MD029 説明 -->'
ok py/a.py '#!/usr/bin/env python3\nx = 1\n'
ok cfg/a.yml '#!/bin/sh\na: 1\n'
ok py/a.py 'x = 1  # noqa\ny = 2  # noqa: E501\nz = 3  # type: ignore\nw = 4  # noqa: E501,W291\n'
ok py/a.py '# shellcheck disable=SC2086\n# shellcheck source=lib/a.sh\nx = 1\n'
deny py/a.py 'x = 1  # shellcheck disable=SC2086 # 説明\n' 1 '# shellcheck disable=SC2086 # 説明'
deny py/a.py 'x = 1  # noqa 説明\n' 1 '# noqa 説明'
deny py/a.py 'x = 1  # type: ignore 説明\n' 1 '# type: ignore 説明'
ok cfg/a.toml '# multica-squad-kit-managed\nk = 1\n'
ok cfg/a.yml '# multica-squad-kit-managed\na: 1\n'
deny cfg/a.toml '# multica-squad-kit-managed 説明\n' 1 '# multica-squad-kit-managed 説明'
deny cfg/a.yml 'a:\n  # multica-squad-kit-managed\n' 2 '# multica-squad-kit-managed'
deny cfg/a.toml 'k = 1 # multica-squad-kit-managed\n' 1 '# multica-squad-kit-managed'
ok .github/workflows/a.yml "jobs:\n  j:\n    steps:\n      - uses: actions/checkout@$sha # v4.1.1\n      - uses: owner/repo/sub/path@$sha # v1.2.3\n"
ok .github/workflows/a.yml "      uses: actions/checkout@$sha # v4.1.1\n"
ok .github/dependabot.yaml "      - uses: a/b@$sha # v0.0.1\n"
deny .github/workflows/a.yml "      - uses: actions/checkout@$sha # v4\n" 1 '# v4'
deny .github/workflows/a.yml "      - uses: actions/checkout@$sha # v4.1.1 説明\n" 1 '# v4.1.1 説明'
deny .github/workflows/a.yml "      - uses: actions/checkout@$sha # 説明\n" 1 '# 説明'
deny .github/workflows/a.yml '      - uses: actions/checkout@v4 # v4.1.1\n' 1 '# v4.1.1'
deny .github/workflows/a.yml '      - uses: actions/checkout@0123456789abcdef0123456789abcdef0123456 # v4.1.1\n' 1 '# v4.1.1'
deny .github/workflows/a.yml '      - run: echo a # v1.2.3\n' 1 '# v1.2.3'
deny .github/workflows/a.yml "      - uses: actions/checkout@$sha\n      # v1.2.3\n" 2 '# v1.2.3'
deny cfg/a.yml "      - uses: actions/checkout@$sha # v4.1.1\n" 1 '# v4.1.1'
ok py/a.py '# SPDX-License-Identifier: MIT\nx = 1\n'
ok py/a.py '# Copyright 2026 Example\nx = 1\n'
ok cfg/a.yml '# SPDX-License-Identifier: MIT\na: 1\n'
ok doc/a.md '<!-- SPDX-License-Identifier: MIT -->\n本文\n'
ok doc/a.md '<!-- Copyright 2026 Example -->\n本文\n'
deny py/a.py '# ライセンスの説明\n' 1 '# ライセンスの説明'
deny py/a.py '# spdx-license-identifier: MIT\n' 1 '# spdx-license-identifier: MIT'
deny py/a.py '# 参照 Copyright\n' 1 '# 参照 Copyright'
echo 'PASS comments: 例外の行（シバン、lint の抑止、ひな形の条件の行、管理のマーク、Actions のピン、ライセンス）だけの変更は通り、説明を添えたものは落ちる'

ok skeleton/a.md '<!-- 説明 -->\n'
ok skeleton/a.yml '# 説明\n'
ok tests/fixtures/a.md '<!-- 説明 -->\n'
ok tests/fixtures/a.yml '# 説明\n'
ok tests/fixtures/dir/a.toml '# 説明\n'
deny tests/fixtures/a.py 'x = 1\n# 説明\n' 2 '# 説明'
deny tests/other/a.yml '# 説明\n' 1 '# 説明'
echo 'PASS comments: skeleton/ と tests/fixtures/ のコード以外のファイルは対象外で、tests/fixtures/ のコードは対象になる'

put multi/a.py 'x = 1  # 説明\n'
put multi/b.md '<!-- 説明 -->\n'
rc=0
run "$sandbox/multi/a.py" "$sandbox/multi/b.md" >"$test_dir/out" 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 1 ] || fail "複数の指摘で終了コードが 1 でない（${rc}）"
[ ! -s "$test_dir/out" ] || fail '指摘があるのに標準出力に出た'
[ "$(grep -c '^FAIL comments: ' "$test_dir/err")" -eq 2 ] || fail '指摘が 1 件ずつ 1 行に並んでいない'
grep -qxF 'FAIL comments: multi/a.py:1: # 説明' "$test_dir/err" || fail 'multi/a.py の指摘がない'
grep -qxF 'FAIL comments: multi/b.md:1: <!-- 説明 -->' "$test_dir/err" || fail 'multi/b.md の指摘がない'
rc=0
run --bad >/dev/null 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 2 ] || fail "不正な引数で終了コードが 2 でない（${rc}）"
rc=0
run "$sandbox/no-such-file" >/dev/null 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 2 ] || fail "ないパスで終了コードが 2 でない（${rc}）"
rc=0
run "$test_dir" >/dev/null 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 2 ] || fail "リポジトリの外のディレクトリで終了コードが 2 でない（${rc}）"
rc=0
run /etc/hosts >/dev/null 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 2 ] || fail "リポジトリの外のファイルで終了コードが 2 でない（${rc}）"
echo 'PASS comments: 指摘は 1 行ずつ標準エラーに出て終了コード 1、不正な引数は終了コード 2'

sandbox=$(new_sandbox)
put keep.md '本文\n'
put sub/ng.md '<!-- 説明 -->\n'
put sub/untracked.md '<!-- 説明 -->\n'
put other/ng.py '# 説明\n'
git -C "$sandbox" add scripts/check-comments.py keep.md sub/ng.md other/ng.py
rc=0
run >"$test_dir/out" 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 1 ] || fail "引数なしで追跡中のファイルの指摘が出ない（${rc}）"
grep -qxF 'FAIL comments: sub/ng.md:1: <!-- 説明 -->' "$test_dir/err" || fail '追跡中の sub/ng.md の指摘がない'
grep -qxF 'FAIL comments: other/ng.py:1: # 説明' "$test_dir/err" || fail '追跡中の other/ng.py の指摘がない'
! grep -qF 'untracked.md' "$test_dir/err" || fail '追跡していないファイルを検査した'
rc=0
run "$sandbox/sub" >"$test_dir/out" 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 1 ] || fail "ディレクトリの指定で指摘が出ない（${rc}）"
grep -qxF 'FAIL comments: sub/ng.md:1: <!-- 説明 -->' "$test_dir/err" || fail 'ディレクトリの指定で sub/ng.md の指摘がない'
! grep -qF 'other/ng.py' "$test_dir/err" || fail 'ディレクトリの指定の外を検査した'
git -C "$sandbox" rm -q --cached -f sub/ng.md other/ng.py
rc=0
out=$(run 2>"$test_dir/err") || rc=$?
[ "$rc" -eq 0 ] || fail "追跡中のファイルが通らない（${rc}）"
[ "$out" = 'PASS comments' ] || fail 'PASS の出力でない'
echo 'PASS comments: 引数なしは追跡中のファイルだけを検査し、パスの指定はその範囲に絞る'
