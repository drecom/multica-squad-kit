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
	grep -qxF "FAIL comments: $1:$3: ${4:-例外に当たらないコメント}" "$test_dir/err" || fail "場所か内容が違う: $1 の $3 行目"
}
ok() {
	local rc=0 out
	put "$1" "$2"
	out=$(run "$sandbox/$1" 2>"$test_dir/err") || rc=$?
	[ "$rc" -eq 0 ] || fail "落ちた: $1"
	[ "$out" = 'PASS comments' ] || fail "PASS の出力でない: $1"
}

deny py/a.py 'x = 1\n# 説明\n' 2
deny py/a.py 'x = 1  # 説明\n' 1
deny py/a.py 'def f():\n    return 1  # 説明\n' 2
deny py/a.py '"""説明"""\nx = 1\n' 1 docstring
deny py/a.py 'def f():\n    """説明\n    続き\n    """\n    return 1\n' 2 docstring
deny py/a.py 'def f():\n    """説明"""\n    return 1\n' 2 docstring
deny py/a.py 'async def f():\n    """説明"""\n    return 1\n' 2 docstring
deny py/a.py 'class A:\n    """説明"""\n    x = 1\n' 2 docstring
deny py/a.py "class A:\n    '''説明'''\n    x = 1\n" 2 docstring
deny py/a.py 'x = 1\n#!/usr/bin/env python3\n' 2
deny bin/tool '#!/usr/bin/env python3\n# 説明\n' 2
ok py/a.py 's = "# コメントでない"\nt = '"'"'# これも'"'"'\nu = f"{s}#"\n'
ok py/a.py 'text = """a\n# b\n"""\nx = 1\n'
ok py/a.py 'def f():\n    x = """説明"""\n    return x\n'
ok py/a.py 'x = 1\n'
ok bin/data.txt '# 説明\n'
echo 'PASS comments: Python のコメントと docstring が落ち、文字列の中の # と docstring でない文字列は通る'

deny cfg/a.yml 'key: value\n# 説明\n' 2
deny cfg/a.yml 'key: value  # 説明\n' 1
deny cfg/a.yml 'list:\n  - a\n  # 説明\n' 3
deny cfg/a.yaml 'key: value # 説明\n' 1
deny cfg/a.toml 'k = 1 # 説明\n' 1
deny cfg/a.toml '[t]\n# 説明\nk = 1\n' 2
deny cfg/a.toml 'k = "a"# 説明\n' 1
deny cfg/a.tsv 'a\tb\n# 説明\n' 2
deny cfg/a.service '[Unit]\n# 説明\n' 2
deny .gitignore 'a\n# 説明\n' 2
deny .gitattributes '# 説明\n' 1
deny common/labels 'a\tb\n# 説明\n' 2
deny common/monitor/squad-run-cut-values '# 説明\n' 1
deny tests/test-weights '# 説明\ntests/a-test.sh 1\n' 1
deny tests/pre-release-tests '# 説明\n' 1
deny .agents/review-paths '# 説明\n' 1
deny cfg/a.yml 'a: 1\n    # 字下げ\n' 2
ok cfg/a.yml 'key: "a # b"\nother: '"'"'a # b'"'"'\nurl: http://x/#frag\nid: a#b\nesc: "a \\" # b"\nquote: '"'"'it'"''"'s # b'"'"'\n'
ok cfg/a.toml 'k = "a # b"\nm = """x # y\nz # w\n"""\nn = '"'"'p # q'"'"'\nj = "a#b"\n'
ok cfg/a.toml 'm = '"'''"'x\n# y\n'"'''"'\n'
ok cfg/a.tsv 'a # b\tc#d\n'
ok .gitignore 'a #b\n/tmp/\n'
ok sub/.agents/review-paths '# 説明\n'
ok other/labels '# 説明\n'
ok cfg/a.yml 'a: 1\n'
ok .github/workflows/a.yml 'jobs:\n  check:\n    steps:\n      - run: |\n          cat <<EOF\n          # Heading\n          EOF\n'
ok cfg/a.yml 'list:\n  - note: >2-\n      # folded text\n  - |+\n    # text\n'
ok cfg/a.yml 'one: "a\n  # double quoted\n  b"\ntwo: '\''a\n  # single quoted\n  it'\'''\''s b'\''\n'
ok cfg/a.yml 'value: &text !!str "a\n  # anchored quoted value\n  b"\n'
deny cfg/a.yml 'run: | # header comment\n  # scalar content\n' 1
deny cfg/a.yml 'run: |2\n  # scalar content\n# YAML comment\n' 3
deny cfg/a.yml 'one: "a\n  # quoted text\n  b" # YAML comment\n' 3
deny cfg/a.yml 'one: a "word # YAML comment\n' 1
echo 'PASS comments: 設定とデータのコメントが落ち、引用符の中の # と、対象の名前でないファイルは通る'

deny doc/a.md '# タイトル\n\n<!-- 説明 -->\n' 3
deny doc/a.md '文 <!-- 説明 -->\n' 1
deny doc/a.md '# タイトル\n\n<!--\n説明\n-->\n本文\n' 3
deny doc/a.md '```text\nx\n```\n\n<!-- 説明 -->\n' 5
deny doc/a.md '`a` と `b`\n\n<!-- 説明 -->\n' 3
deny doc/a.md '<!-- IF x -->\n' 1
deny doc/a.md '<!-- ELSE -->\n' 1
deny doc/a.md '<!-- ENDIF -->\n' 1
deny common/agents/sub/a.md '<!-- IF x -->\n' 1
deny common/other.md '<!-- IF x -->\n' 1
deny common/squad.md '<!-- 説明 -->\n' 1
deny common/squad.md '<!-- IF x --> 説明\n' 1
deny common/squad.md ' <!-- IF x -->\n' 1
deny common/squad.md '<!--  ELSE -->\n' 1
deny common/agents/a.md '<!-- ENDIF --> 説明\n' 1
ok doc/a.md '`<!-- 説明 -->` と書く。\n'
ok doc/a.md '``<!-- a ` b -->`` と書く。\n'
ok doc/a.md '```html\n<!-- 説明 -->\n```\n'
ok doc/a.md '~~~\n<!-- 説明 -->\n~~~\n'
ok doc/a.md '````text\n```\n<!-- 説明 -->\n```\n````\n'
ok doc/a.md '- 項目\n\n```bash\n# 説明\n```\n'
ok doc/a.md '# タイトル\n\n本文\n'
echo 'PASS comments: Markdown の HTML コメントが落ち、コードブロックとインラインコードの中は通る。条件の行はひな形以外では落ちる'

ok common/squad.md 'a\n<!-- IF orchestrator -->\nb\n<!-- ELSE -->\nc\n<!-- ENDIF -->\n'
ok common/autopilots.md '<!-- IF usage-monitor -->\nb\n<!-- ENDIF -->\n'
ok common/agents/a.md '<!-- IF orchestrator -->\nb\n<!-- ELSE -->\nc\n<!-- ENDIF -->\n'
ok common/agents/a.md '```text\n<!-- 説明 -->\n```\n'
ok doc/a.md '<!-- markdownlint-disable-next-line MD029 -->\n1. a\n'
ok doc/a.md '<!-- markdownlint-disable -->\n<!-- markdownlint-enable MD013 MD033 -->\n'
deny doc/a.md '<!-- markdownlint-disable MD029 説明 -->\n' 1
ok py/a.py '#!/usr/bin/env python3\nx = 1\n'
ok cfg/a.yml '#!/bin/sh\na: 1\n'
ok py/a.py 'x = 1  # noqa\ny = 2  # noqa: E501\nz = 3  # type: ignore\nw = 4  # noqa: E501,W291\n'
ok py/a.py '# shellcheck disable=SC2086\n# shellcheck source=lib/a.sh\nx = 1\n'
deny py/a.py 'x = 1  # shellcheck disable=SC2086 # 説明\n' 1
deny py/a.py 'x = 1  # noqa 説明\n' 1
deny py/a.py 'x = 1  # type: ignore 説明\n' 1
ok cfg/a.toml '# multica-squad-kit-managed\nk = 1\n'
ok cfg/a.yml '# multica-squad-kit-managed\na: 1\n'
deny cfg/a.toml '# multica-squad-kit-managed 説明\n' 1
deny cfg/a.yml 'a:\n  # multica-squad-kit-managed\n' 2
deny cfg/a.toml 'k = 1 # multica-squad-kit-managed\n' 1
ok .github/workflows/a.yml "jobs:\n  j:\n    steps:\n      - uses: actions/checkout@$sha # v4.1.1\n      - uses: owner/repo/sub/path@$sha # v1.2.3\n"
ok .github/workflows/a.yml "      uses: actions/checkout@$sha # v4.1.1\n"
ok .github/dependabot.yaml "      - uses: a/b@$sha # v0.0.1\n"
deny .github/workflows/a.yml "      - uses: actions/checkout@$sha # v4\n" 1
ok .github/workflows/a.yml '          # 認証情報を残す理由: 確認用の例外\n          persist-credentials: true\n'
ok .github/workflows/a.yml '          # 認証情報を残す理由: 確認用の例外 \n          persist-credentials: true\n'
deny .github/workflows/a.yml '          # 認証情報を残す理由:\n          persist-credentials: true\n' 1
deny .github/workflows/a.yml '          # 認証情報を残す理由: 確認用の例外\n          with:\n          persist-credentials: true\n' 1
deny .github/workflows/a.yml '          # 認証情報を残す理由: 確認用の例外\n          persist-credentials: false\n' 1
deny .github/workflows/a.yml '          # 説明\n          persist-credentials: true\n' 1
deny .github/workflows/release-assets.yml '          # 認証情報を残す理由: 確認用の例外\n          persist-credentials: true\n' 1
deny .github/workflows/a.yml "      - uses: actions/checkout@$sha # v4.1.1 説明\n" 1
deny .github/workflows/a.yml "      - uses: actions/checkout@$sha # 説明\n" 1
deny .github/workflows/a.yml '      - uses: actions/checkout@v4 # v4.1.1\n' 1
deny .github/workflows/a.yml '      - uses: actions/checkout@0123456789abcdef0123456789abcdef0123456 # v4.1.1\n' 1
deny .github/workflows/a.yml '      - run: echo a # v1.2.3\n' 1
deny .github/workflows/a.yml "      - uses: actions/checkout@$sha\n      # v1.2.3\n" 2
deny cfg/a.yml "      - uses: actions/checkout@$sha # v4.1.1\n" 1
ok py/a.py '# SPDX-License-Identifier: MIT\nx = 1\n'
ok py/a.py '# Copyright 2026 Example\nx = 1\n'
ok cfg/a.yml '# SPDX-License-Identifier: MIT\na: 1\n'
ok doc/a.md '<!-- SPDX-License-Identifier: MIT -->\n本文\n'
ok doc/a.md '<!-- Copyright 2026 Example -->\n本文\n'
deny py/a.py '# ライセンスの説明\n' 1
deny py/a.py '# spdx-license-identifier: MIT\n' 1
deny py/a.py '# 参照 Copyright\n' 1
echo 'PASS comments: 例外の行（シバン、lint の抑止、ひな形の条件の行、管理のマーク、Actions のピン、ライセンス）だけの変更は通り、説明を添えたものは落ちる'

ok skeleton/a.md '<!-- 説明 -->\n'
ok skeleton/a.yml '# 説明\n'
ok tests/fixtures/a.md '<!-- 説明 -->\n'
ok tests/fixtures/a.yml '# 説明\n'
ok tests/fixtures/dir/a.toml '# 説明\n'
deny tests/fixtures/a.py 'x = 1\n# 説明\n' 2
deny tests/other/a.yml '# 説明\n' 1
echo 'PASS comments: skeleton/ と tests/fixtures/ のコード以外のファイルは対象外で、tests/fixtures/ のコードは対象になる'

deny sh/a.sh '#!/usr/bin/env bash\n# 説明\necho a\n' 2
deny sh/a.sh '#!/bin/sh\necho a # 説明\n' 2
deny sh/a.sh '#!/bin/sh\nx() { # 説明\n:; }\n' 2
deny sh/a.sh '#!/bin/sh\nif true; then\n\t# 説明\n\t:\nfi\n' 3
deny sh/a.sh '#!/bin/sh\nx=$(echo a) # 説明\n' 2
deny sh/a.sh '#!/bin/sh\necho a\n#!/bin/sh\n' 3
deny sh/a.sh '#!/bin/sh\necho "a" # "説明"\n' 2
deny bin/tool '#!/bin/bash\n# 説明\n' 2
deny bin/tool '#!/usr/bin/env zsh\n# 説明\n' 2
deny common/shell/lib '# 説明\nx=1\n' 1
deny sh/a.sh '#!/bin/sh\n# shellcheck disable=SC2086 説明\n' 2
deny sh/a.sh '#!/bin/sh\necho a # shellcheck disable=SC2086 説明\n' 2
deny sh/a.sh '#!/bin/sh\n# shellcheck disable=SC2086 # 説明\n' 2
deny sh/a.sh '#!/bin/sh\n# multica-squad-kit-managed 説明\n' 2
deny sh/a.sh '#!/bin/sh\n<!-- IF x -->\n# 説明\n' 3
ok sh/a.sh '#!/bin/sh\necho "# 説明" '"'"'# 説明'"'"' a\\#b\n'
ok sh/a.sh '#!/bin/sh\necho $# ${#x} ${x#a} ${x##*/} a#b "$#" $((1+2))\n'
ok sh/a.sh '#!/bin/sh\nx="a\n# 引用の中"\ny='"'"'a\n# これも'"'"'\n'
ok sh/a.sh '#!/bin/sh\nif [[ $line =~ ^[[:space:]]*(#|$) ]]; then continue; fi\n'
ok sh/a.sh '#!/bin/sh\ncase "$x" in\n\ta) : ;;\nesac\necho $(case a in a) echo b;; esac)\n'
ok sh/a.sh '#!/bin/sh\nx=$(cat <<'"'"'EOF'"'"'\nabc\nEOF\n)\n'
ok sh/a.sh '#!/bin/sh\n# shellcheck disable=SC2086\necho a # shellcheck disable=SC2086\n# shellcheck source=lib/a.sh\n. ./lib/a.sh\n'
ok sh/a.sh '#!/bin/sh\nx=1\n'
ok bin/tool '#!/bin/bash\necho a\n'
ok bin/data '# 説明\n'
ok sh/a.sh '# SPDX-License-Identifier: MIT\n# Copyright 2026 Example\necho a\n'
deny sh/a.sh '#!/bin/sh\necho a # multica-squad-kit-managed\n' 2
ok sh/a.sh '#!/bin/sh\n# multica-squad-kit-managed\necho a\n'
echo 'PASS comments: シェルのコメントが落ち、引用符・$#・${#x}・単語の途中の #・=~ の右辺の中は通る。シバンで判定したファイルも対象になる'

deny ps/a.ps1 '# 説明\n$a = 1\n' 1
deny ps/a.ps1 '$a = 1 # 説明\n' 1
deny ps/a.ps1 '$a = 1\n<# 説明 #>\n' 2
deny ps/a.ps1 '$a = 1\n<#\n説明\n#>\n$b = 2\n' 2
deny ps/a.ps1 '$a = 1 <# 説明 #> + 2\n' 1
deny ps/a.ps1 'Write-Host a#b\n' 1
deny ps/a.ps1 '$h = @"\n# 本文\n"@\n# 説明\n' 4
deny ps/a.ps1 "\$a = 'x' # 説明\n" 1
ok ps/a.ps1 'Write-Host "# 説明" '"'"'# 説明'"'"'\n'
ok ps/a.ps1 '$h = @'"'"'\n# 本文\n<# これも本文 #>\n'"'"'@\n'
ok ps/a.ps1 '$h = @"\n# 本文\n"@\n'
ok ps/a.ps1 'Write-Host "a`"# b"\n'
ok ps/a.ps1 '$a = [regex]'"'"'(\\\\*)"'"'"'\n'
ok ps/a.ps1 '# SPDX-License-Identifier: MIT\n$a = 1\n'
deny ps/a.ps1 '$a = 1 # PSScriptAnalyzer-disable\n' 1
ok ps/a.ps1 '$a = 1\n'
ok ps/a.ps1 '\xef\xbb\xbf$a = 1\n'
deny ps/a.ps1 '\xef\xbb\xbf# 説明\n' 1
echo 'PASS comments: PowerShell のコメントとブロックコメントが落ち、文字列とヒアストリングの中は通る'

deny hd/a.sh '#!/bin/sh\ncat <<EOF\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<-EOF\n\t# 説明\n\tEOF\n' 3
deny hd/a.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"'\nx = 1  # 説明\nPY\n' 3
deny hd/a.sh '#!/bin/sh\npython3 - <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\npython <<'"'"'EOF'"'"'\ndef f():\n    """説明"""\nEOF\n' 4 docstring
deny hd/a.sh '#!/bin/sh\nbash <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\nsh <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\npwsh <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\npwsh <<'"'"'EOF'"'"'\n<# 説明 #>\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\n#!/bin/sh\n# 説明\nEOF\n' 4
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\n#!/usr/bin/env python3\nx = 1  # 説明\nEOF\n' 4
deny hd/a.sh '#!/bin/sh\ncat >out.sh <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat >out.py <<'"'"'EOF'"'"'\nx = 1  # 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat >out.ps1 <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'SH'"'"'\n# 説明\nSH\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'PY'"'"'\nx = 1  # 説明\nPY\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'PS1'"'"'\n# 説明\nPS1\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"' >out.md\n# 説明\nEOF\ncat <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 6
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\n# 説明\nEOF\n# 説明\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\n# 説明\nEOF\n# 説明\n' 5
deny hd/a.sh '#!/bin/sh\nzsh <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\nsource /dev/stdin <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\n. /dev/stdin <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat >out.bash <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat >out.zsh <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'BASH'"'"'\n# 説明\nBASH\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'ZSH'"'"'\n# 説明\nZSH\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'MY_SH'"'"'\n# 説明\nMY_SH\n' 3
ok hd/a.sh '#!/bin/sh\ncat >out.md <<'"'"'EOF'"'"'\n# 見出し\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"' >out.json\n# 説明\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat >out.txt <<'"'"'EOF'"'"'\n# 説明\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat >out.tsv <<'"'"'EOF'"'"'\n# 説明\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat >out.yml <<'"'"'EOF'"'"'\n# 説明\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat >out.yaml <<'"'"'EOF'"'"'\n# 説明\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat >out.toml <<'"'"'EOF'"'"'\n# 説明\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat <<'"'"'MD'"'"'\n# 見出し\nMD\n'
ok hd/a.sh '#!/bin/sh\ncat <<'"'"'DATA'"'"'\n# 説明\nDATA\n'
ok hd/a.sh '#!/bin/sh\ncat <<'"'"'TEXT'"'"'\n# 説明\nTEXT\n'
ok hd/a.sh '#!/bin/sh\ncat <<'"'"'TXT'"'"'\n# 説明\nTXT\n'
ok hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\nx\nEOF\n'
ok hd/a.sh '#!/bin/sh\npython3 - <<'"'"'EOF'"'"'\ns = "# 文字列"\nEOF\n'
deny hd/a.sh '#!/bin/sh\npython3 - <<'"'"'EOF'"'"' >out.md\n# 見出し\nEOF\n' 3
deny hd/a.sh '#!/bin/sh\nif true; then python3 - <<'"'"'EOF'"'"' >out.md\n# 説明\nEOF\nfi\n' 3
deny hd/a.sh '#!/bin/sh\ncase a in a) python3 - <<'"'"'EOF'"'"' >out.md\n# 説明\nEOF\n;; esac\n' 3
ok hd/a.sh '#!/bin/sh\nif true; then cat <<'"'"'EOF'"'"' >out.md\n# 見出し\nEOF\nfi\n'
ok hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\n#!/bin/sh\necho "# 文字列"\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat <<EOF\necho $# ${#x}\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat <<A <<B\nx\nA\ny\nB\n'
deny hd/a.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"' >out.md\n# 見出し\nPY\n' 3
deny hd/a.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\n"閉じない\nEOF\n' 2 '読めない本文'
deny hd/a.sh '#!/bin/sh\npython3 - <<'"'"'EOF'"'"'\nx = "閉じない\nEOF\n' 2 '読めない本文'
deny hd/a.sh '#!/bin/sh\ncat <<A <<B\nx = "閉じない\nA\ny\nB\n' 2 '読めない本文'
ok hd/a.sh '#!/bin/sh\ncat >out.md <<'"'"'EOF'"'"'\n"閉じない\nEOF\n'
ok hd/a.sh '#!/bin/sh\ncat <<'"'"'MD'"'"'\n```\n閉じない\nMD\n'
deny hd/a.sh '#!/bin/sh\necho "閉じない\n' 2 '読めないファイル'
echo 'PASS comments: ヒアドキュメントは、実行する先、シバン、出力先の拡張子、区切りの語、既定の順に見分け、コードの本文のコメントは落ち、データの本文は通る。読めない本文は落ちる'

deny tests/fixtures/ci-install/generate.sh '#!/bin/sh\n# 説明\n' 2
deny tests/fixtures/ci-install/generate.sh '#!/bin/sh\ncat <<'"'"'EOF'"'"'\n# 説明\nEOF\n' 3
ok tests/fixtures/ci-install/generate.sh '#!/bin/sh\necho a\n'
ok tests/fixtures/ci-install/generate.sh '#!/bin/sh\necho "# 説明"\ncat >o.md <<'"'"'EOF'"'"'\n# 見出し\nEOF\n'
ok tests/fixtures/ci-install/out.txt '# 説明\n'
echo 'PASS comments: tests/fixtures/ci-install/generate.sh は対象で、その中の文字列とデータのヒアドキュメントは通る'

put multi/a.py 'x = 1  # 説明\n'
put multi/b.md '<!-- 説明 -->\n'
rc=0
run "$sandbox/multi/a.py" "$sandbox/multi/b.md" >"$test_dir/out" 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 1 ] || fail "複数の指摘で終了コードが 1 でない（${rc}）"
[ ! -s "$test_dir/out" ] || fail '指摘があるのに標準出力に出た'
[ "$(grep -c '^FAIL comments: ' "$test_dir/err")" -eq 2 ] || fail '指摘が 1 件ずつ 1 行に並んでいない'
grep -qxF 'FAIL comments: multi/a.py:1: 例外に当たらないコメント' "$test_dir/err" || fail 'multi/a.py の指摘がない'
grep -qxF 'FAIL comments: multi/b.md:1: 例外に当たらないコメント' "$test_dir/err" || fail 'multi/b.md の指摘がない'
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
grep -qxF 'FAIL comments: sub/ng.md:1: 例外に当たらないコメント' "$test_dir/err" || fail '追跡中の sub/ng.md の指摘がない'
grep -qxF 'FAIL comments: other/ng.py:1: 例外に当たらないコメント' "$test_dir/err" || fail '追跡中の other/ng.py の指摘がない'
! grep -qF 'untracked.md' "$test_dir/err" || fail '追跡していないファイルを検査した'
rc=0
run "$sandbox/sub" >"$test_dir/out" 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 1 ] || fail "ディレクトリの指定で指摘が出ない（${rc}）"
grep -qxF 'FAIL comments: sub/ng.md:1: 例外に当たらないコメント' "$test_dir/err" || fail 'ディレクトリの指定で sub/ng.md の指摘がない'
! grep -qF 'other/ng.py' "$test_dir/err" || fail 'ディレクトリの指定の外を検査した'
git -C "$sandbox" rm -q --cached -f sub/ng.md other/ng.py
rc=0
out=$(run 2>"$test_dir/err") || rc=$?
[ "$rc" -eq 0 ] || fail "追跡中のファイルが通らない（${rc}）"
[ "$out" = 'PASS comments' ] || fail 'PASS の出力でない'
echo 'PASS comments: 引数なしは追跡中のファイルだけを検査し、パスの指定はその範囲に絞る'

sandbox=$(new_sandbox)
put secret.py '# fixture-private-marker\n'
deny secret.py '# fixture-private-marker\n' 1
if grep -qF 'fixture-private-marker' "$test_dir/err"; then
	fail '診断にコメント本文がある'
fi
mkdir -p "$test_dir/outside"
printf '%s\n' '# fixture-outside-marker' >"$test_dir/outside/sample.py"
ln -s "$test_dir/outside/sample.py" "$sandbox/link.py"
put moved/sample.py 'value = 1\n'
git -C "$sandbox" add link.py moved/sample.py
mv "$sandbox/moved" "$sandbox/original"
ln -s "$test_dir/outside" "$sandbox/moved"
rc=0
run >"$test_dir/out" 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 1 ] || fail '追跡中のリンクを拒まなかった'
for name in link.py moved/sample.py; do
	grep -qxF "FAIL comments: $name:1: 安全に読めないパス" "$test_dir/err" || fail "リンクの診断がない: $name"
	rc=0
	run "$sandbox/$name" >"$test_dir/out" 2>"$test_dir/direct-err" || rc=$?
	[ "$rc" -eq 2 ] || fail "引数のリンクを拒まなかった: $name"
done
if grep -qF 'fixture-outside-marker' "$test_dir/err" "$test_dir/direct-err"; then
	fail 'リンクの診断にチェックアウト外の本文がある'
fi
echo 'PASS comments: 診断を場所と違反の種類に限り、追跡中のリンクと引数のリンクを拒む'

sandbox=$(new_sandbox)
commit_all() {
	git -C "$sandbox" add -A
	git -C "$sandbox" -c user.name=t -c user.email=t@example.com commit -q -m "$1"
}
same_run() {
	same_rc=0
	python3 "$sandbox/scripts/check-comments.py" same "$@" >"$test_dir/same-out" 2>"$test_dir/same-err" || same_rc=$?
}
same_equal() {
	same_run "$@"
	[ "$same_rc" -eq 0 ] || fail "同じはずの差が出た（${same_rc}）: $*"
	[ ! -s "$test_dir/same-out" ] || fail "同じはずなのに差を出した: $*"
}
same_differ() {
	local needle=$1
	shift
	same_run "$@"
	[ "$same_rc" -eq 1 ] || fail "差があるのに終了コードが 1 でない（${same_rc}）: ${needle}"
	grep -qxF -- "$needle" "$test_dir/same-out" || fail "差の行がない: $needle"
}
put yaml.yml 'run: | # YAML comment\n  cat <<EOF\n  # Heading\n  EOF\nvalue: "a\n  # quoted text\n  b"\n'
put base.sh '#!/bin/sh\n# 説明\necho a # 説明\n\n# 説明\nx=1\n'
put base.py '"""説明"""\n\n\ndef f():\n    """説明"""\n    return 1  # 説明\n'
put base.ps1 '$a = 1 # 説明\n<# 説明 #>\n$b = 2\n'
put base.yml 'a: 1 # 説明\n# 説明\n\nb: 2\n'
put base.md '# タイトル\n\n<!-- 説明 -->\n'
put exc.sh '#!/bin/sh\n# shellcheck disable=SC2086\necho $a\n'
put heredoc.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"'\nx = 1  # 説明\nPY\ncat >out.md <<'"'"'EOF'"'"'\n# 見出し\nEOF\ncat <<'"'"'EOF'"'"'\n# 説明\nEOF\n'
commit_all base
base_commit=$(git -C "$sandbox" rev-parse HEAD)
same_equal "$base_commit"
put base.sh '#!/bin/sh\necho a\nx=1\n'
put base.py 'def f():\n    return 1\n'
put base.ps1 '$a = 1\n$b = 2\n'
put base.yml 'a: 1\n\nb: 2\n'
put base.md '# タイトル\n'
put heredoc.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"'\nx = 1\nPY\ncat >out.md <<'"'"'EOF'"'"'\n# 見出し\nEOF\ncat <<'"'"'EOF'"'"'\nEOF\n'
put yaml.yml 'run: |\n  cat <<EOF\n  # Heading\n  EOF\nvalue: "a\n  # quoted text\n  b"\n'
same_equal "$base_commit"
same_equal "$base_commit" "$sandbox/base.sh" "$sandbox/base.py"
echo 'PASS comments: same は、例外でないコメントだけを消した変更を同じと読み、終了コード 0 で何も出さない'

put base.sh '#!/bin/sh\necho b\nx=1\n'
same_differ '-echo a' "$base_commit"
same_differ '+echo b' "$base_commit"
put base.sh '#!/bin/sh\necho a\nx=1\n'
put base.py 'def f():\n    return 2\n'
same_differ '-  return 1' "$base_commit"
put base.py 'def f():\n    return 1\n'
put base.ps1 '$a = 1\n$b = 3\n'
same_differ '-$b = 2' "$base_commit"
put base.ps1 '$a = 1\n$b = 2\n'
put base.yml 'a: 1\nb: 2\n'
same_differ '-' "$base_commit"
put base.yml 'a: 1\n\nb: 2\n'
put yaml.yml 'run: |\n  cat <<EOF\n  EOF\nvalue: "a\n  # quoted text\n  b"\n'
same_differ '-  # Heading' "$base_commit" "$sandbox/yaml.yml"
put yaml.yml 'run: |\n  cat <<EOF\n  # Heading\n  EOF\nvalue: "a\n  b"\n'
same_differ '-  # quoted text' "$base_commit" "$sandbox/yaml.yml"
put yaml.yml 'run: |\n  cat <<EOF\n  # Heading\n  EOF\nvalue: "a\n  # quoted text\n  b"\n'
put exc.sh '#!/bin/sh\necho $a\n'
same_differ '-# shellcheck disable=SC2086' "$base_commit"
put exc.sh '#!/bin/sh\n# shellcheck disable=SC2086\necho $a\n'
put exc.sh 'echo $a\n# shellcheck disable=SC2086\n'
same_differ '-#!/bin/sh' "$base_commit"
put exc.sh '#!/bin/sh\n# shellcheck disable=SC2086\necho $a\n'
put heredoc.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"'\nx = 2\nPY\ncat >out.md <<'"'"'EOF'"'"'\n# 見出し\nEOF\ncat <<'"'"'EOF'"'"'\nEOF\n'
same_differ '-x = 1' "$base_commit"
put heredoc.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"'\nx = 1\nPY\ncat >out.md <<'"'"'EOF'"'"'\nEOF\ncat <<'"'"'EOF'"'"'\nEOF\n'
same_differ '-# 見出し' "$base_commit"
put heredoc.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"'\nx = 1\nPY\ncat >out.md <<'"'"'EOF'"'"'\n# 見出し\nEOF\ncat <<'"'"'EOF'"'"'\nEOF\n'
put heredoc.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"'\nx = 1\nPY\ncat >out.md <<'"'"'EOF'"'"'\n# 見出し\nEOF\ncat <<'"'"'MD'"'"'\n# 見出し\nMD\n'
same_differ '+# 見出し' "$base_commit"
put heredoc.sh '#!/bin/sh\npython3 - <<'"'"'PY'"'"'\nx = 1\nPY\ncat >out.md <<'"'"'EOF'"'"'\n# 見出し\nEOF\ncat <<'"'"'EOF'"'"'\nEOF\n'
put new.sh '#!/bin/sh\necho new\n'
git -C "$sandbox" add new.sh
same_differ '+echo new' "$base_commit"
git -C "$sandbox" rm -q --cached -f new.sh
rm -f "$sandbox/new.sh"
rm -f "$sandbox/base.sh"
same_differ '-echo a' "$base_commit"
put base.sh '#!/bin/sh\necho a\nx=1\n'
put base.sh '#!/bin/sh\necho a\n\nx=1\n'
same_equal "$base_commit" "$sandbox/base.py"
put base.md '# 別のタイトル\n'
same_equal "$base_commit" "$sandbox/base.md"
same_equal "$base_commit"
echo 'PASS comments: same は、コードの変更、例外の行の削除、データのヒアドキュメントの本文の変更、ファイルの有無を差として diff に出し、終了コード 1 にする'

same_run "$base_commit" "$sandbox/base.py"
[ "$same_rc" -eq 0 ] || fail "パスを絞った same が通らない（${same_rc}）"
put base.py 'def f():\n    return 3\n'
same_run "$base_commit" "$sandbox/base.sh"
[ "$same_rc" -eq 0 ] || fail "ほかのファイルの変更を差にした（${same_rc}）"
same_run "$base_commit" "$sandbox/base.py"
[ "$same_rc" -eq 1 ] || fail "パスを絞った same が差を見落とした（${same_rc}）"
put base.py 'def f():\n    return 1\n'
same_run no-such-commit
[ "$same_rc" -eq 2 ] || fail "ないコミットで終了コードが 2 でない（${same_rc}）"
grep -qF 'no-such-commit' "$test_dir/same-err" || fail 'ないコミットの名前を出していない'
same_run
[ "$same_rc" -eq 2 ] || fail "BASE なしで終了コードが 2 でない（${same_rc}）"
same_run --bad
[ "$same_rc" -eq 2 ] || fail "不正な引数で終了コードが 2 でない（${same_rc}）"
same_run "$base_commit" /etc/hosts
[ "$same_rc" -eq 2 ] || fail "リポジトリの外のパスで終了コードが 2 でない（${same_rc}）"
put unreadable.sh '#!/bin/sh\necho "閉じない\n'
git -C "$sandbox" add unreadable.sh
same_run "$base_commit" "$sandbox/unreadable.sh"
[ "$same_rc" -eq 1 ] || fail "読めないファイルで終了コードが 1 でない（${same_rc}）"
grep -qxF 'FAIL comments: unreadable.sh: 読めないファイル' "$test_dir/same-err" || fail '読めないファイルを出していない'
mv "$sandbox/base.py" "$sandbox/original.py"
ln -s "$test_dir/outside/sample.py" "$sandbox/base.py"
same_run "$base_commit" "$sandbox/base.py"
[ "$same_rc" -eq 2 ] || fail 'same がリンクを引数として受け取った'
same_run "$base_commit"
[ "$same_rc" -eq 1 ] || fail 'same が追跡中のリンクを拒まなかった'
grep -qxF 'FAIL comments: base.py:1: 安全に読めないパス' "$test_dir/same-err" || fail 'same がリンクの診断を出していない'
if grep -qF 'fixture-outside-marker' "$test_dir/same-out" "$test_dir/same-err"; then
	fail 'same の出力にチェックアウト外の本文がある'
fi
echo 'PASS comments: same はパスで範囲を絞り、ないコミット・引数の不足・リポジトリの外のパスは終了コード 2、読めないファイルは終了コード 1'

table=tests/fixtures/comments/kinds.tsv
sandbox=$(new_sandbox)
row_fail() {
	fail "${table}:$1 ($2): $3"
}
row_path() {
	printf 'rows/%s/%s' "$1" "$(basename "$2")"
}
while IFS=$'\t' read -r id path content expect edited; do
	number=$((${number:-0} + 1))
	file=$(row_path "$id" "$path")
	put "$file" "$content"
	rc=0
	run "$sandbox/$file" >"$test_dir/out" 2>"$test_dir/err" || rc=$?
	case "$expect" in
		ok)
			[ "$rc" -eq 0 ] || row_fail "$number" "$id" "通るはずが落ちた（${rc}）"
			;;
		deny:*)
			[ "$rc" -eq 1 ] || row_fail "$number" "$id" "落ちるはずが終了コード ${rc}"
			grep -qxF "FAIL comments: $file:${expect#deny:}: 例外に当たらないコメント" "$test_dir/err" || row_fail "$number" "$id" '場所か内容が違う'
			;;
		*)
			row_fail "$number" "$id" "期待の書き方が違う: $expect"
			;;
	esac
done <"$root/$table"
echo "PASS comments: 表（${table}）の行ごとに、YAML の値とヒアドキュメントの出力先の判定が期待どおり"

git -C "$sandbox" add -A
git -C "$sandbox" -c user.name=t -c user.email=t@example.com commit -q -m rows
rows_base=$(git -C "$sandbox" rev-parse HEAD)
number=0
while IFS=$'\t' read -r id path content expect edited; do
	number=$((number + 1))
	file=$(row_path "$id" "$path")
	put "$file" "$edited"
	rc=0
	python3 "$sandbox/scripts/check-comments.py" same "$rows_base" "$sandbox/$file" >"$test_dir/same-out" 2>"$test_dir/same-err" || rc=$?
	case "$expect" in
		ok)
			[ "$rc" -eq 1 ] || row_fail "$number" "$id" "same が本文の変更を差にしなかった（${rc}）"
			grep -q '^-' "$test_dir/same-out" && grep -q '^+' "$test_dir/same-out" || row_fail "$number" "$id" 'same の標準出力に変えた行の差がない'
			[ ! -s "$test_dir/same-err" ] || row_fail "$number" "$id" "same の標準エラーが空でない: $(head -c 200 "$test_dir/same-err")"
			;;
		deny:*)
			[ "$rc" -eq 0 ] || row_fail "$number" "$id" "same がコメントだけの削除を差にした（${rc}）"
			[ ! -s "$test_dir/same-out" ] || row_fail "$number" "$id" 'same が差を出した'
			[ ! -s "$test_dir/same-err" ] || row_fail "$number" "$id" "same の標準エラーが空でない: $(head -c 200 "$test_dir/same-err")"
			;;
	esac
done <"$root/$table"
echo "PASS comments: 同じ表の行で、same はコメントだけの削除を同じと読み、通るはずの本文の変更を差にする"

sandbox=$(new_sandbox)
put boom.sh '#!/bin/sh\necho a\n'
git -C "$sandbox" add boom.sh
boom_script="$test_dir/boom.py"
cat >"$boom_script" <<'PYEOF'
import importlib.util
import sys

spec = importlib.util.spec_from_file_location('check_comments', sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def boom(*arguments):
    raise IndexError('想定外')


module.collect = boom
module.side_text = boom
sys.exit(module.main(sys.argv[2:]))
PYEOF
grep -q '^def main' "$sandbox/scripts/check-comments.py" || fail '例外の境界のテストが、検査の入口 main を見つけられない'
rc=0
(cd "$sandbox" && python3 "$boom_script" "$sandbox/scripts/check-comments.py") >"$test_dir/out" 2>"$test_dir/err" || rc=$?
[ "$rc" -eq 1 ] || fail "想定外の例外で終了コードが 1 でない（${rc}）"
grep -qxF 'FAIL comments: boom.sh:1: 読めないファイル' "$test_dir/err" || fail '想定外の例外の診断にファイル名がない'
! grep -q Traceback "$test_dir/err" || fail '想定外の例外で traceback が出た'
echo 'PASS comments: 想定外の例外は、traceback を出さずファイル名つきの「読めないファイル」にする'
