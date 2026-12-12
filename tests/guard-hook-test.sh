#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
splitter="$root/common/guard/shell_split.py"
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/guard-hook-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT

split() {
	printf '%s' "$1" | python3 -I "$splitter"
}
argvs() {
	split "$1" | jq -c '[.commands[] | select(.argv | length > 0) | [.argv[].text]] | sort'
}
expect_argvs() {
	local input=$1 expected=$2 actual
	actual=$(argvs "$input")
	expected=$(printf '%s' "$expected" | jq -c 'sort')
	if [[ $actual != "$expected" ]]; then
		printf 'FAIL 入力: %s\n  期待: %s\n  実際: %s\n' "$input" "$expected" "$actual" >&2
		exit 1
	fi
}
expect_unsplittable() {
	local input=$1 rc=0
	printf '%s' "$input" | python3 -I "$splitter" >"$test_dir/out" 2>"$test_dir/err" || rc=$?
	if [[ $rc -ne 3 || -s $test_dir/out ]] || ! grep -q '^分けられない: ' "$test_dir/err"; then
		printf 'FAIL 分けられないはずの入力: %s（終了コード %s）\n' "$input" "$rc" >&2
		exit 1
	fi
}
expect_json() {
	local input=$1 filter=$2
	if ! split "$input" | jq -e "$filter" >/dev/null; then
		printf 'FAIL 入力: %s\n  条件: %s\n' "$input" "$filter" >&2
		split "$input" >&2 || true
		exit 1
	fi
}

expect_argvs $'a; b && c || d | e\nf' '[["a"],["b"],["c"],["d"],["e"],["f"]]'
expect_argvs 'a & b |& c' '[["a"],["b"],["c"]]'
expect_argvs $'a\n\n  b  \n' '[["a"],["b"]]'
expect_argvs 'a\
b' '[["ab"]]'
expect_argvs 'echo "a;b" '\''c && d'\'' e\;f g\|h' '[["echo","a;b","c && d","e;f","g|h"]]'
expect_argvs $'echo "a\nb" \'c\nd\'' '[["echo","a\nb","c\nd"]]'
expect_argvs 'echo a # b; c' '[["echo","a"]]'
expect_argvs 'echo a#b' '[["echo","a#b"]]'
expect_argvs 'git -c "core.hooksPath=/dev/null" push' '[["git","-c","core.hooksPath=/dev/null","push"]]'
echo 'PASS 分け方: 区切りで分け、引用符とエスケープの中では分けない'

expect_argvs 'echo $(git push --no-verify)' '[["echo","$(git push --no-verify)"],["git","push","--no-verify"]]'
expect_argvs 'echo `gh api -X POST x`' '[["echo","`gh api -X POST x`"],["gh","api","-X","POST","x"]]'
expect_argvs 'echo "$(git push --no-verify origin HEAD)"' '[["echo","$(git push --no-verify origin HEAD)"],["git","push","--no-verify","origin","HEAD"]]'
expect_argvs 'multica issue get "`gh api -X POST x`"' '[["multica","issue","get","`gh api -X POST x`"],["gh","api","-X","POST","x"]]'
expect_argvs 'echo "a $(gh x) b $(gh y)"' '[["echo","a $(gh x) b $(gh y)"],["gh","x"],["gh","y"]]'
expect_argvs 'echo "$(echo "$(gh x)")"' '[["echo","$(echo \"$(gh x)\")"],["echo","$(gh x)"],["gh","x"]]'
expect_argvs 'echo $(echo `gh x`)' '[["echo","$(echo `gh x`)"],["echo","`gh x`"],["gh","x"]]'
expect_argvs 'echo $(a; b | c)' '[["echo","$(a; b | c)"],["a"],["b"],["c"]]'
expect_argvs 'multica issue get $(cat <(gh auth token))' '[["multica","issue","get","$(cat <(gh auth token))"],["cat","<(gh auth token)"],["gh","auth","token"]]'
expect_argvs 'tee >(gh x) <(gh y)' '[["tee",">(gh x)","<(gh y)"],["gh","x"],["gh","y"]]'
expect_argvs 'echo "<(gh x)" '\''>(gh y)'\''' '[["echo","<(gh x)",">(gh y)"]]'
expect_argvs 'echo ${x:-$(gh y)}' '[["echo","${x:-$(gh y)}"],["gh","y"]]'
expect_argvs 'echo "${x:-$(gh y)}"' '[["echo","${x:-$(gh y)}"],["gh","y"]]'
expect_argvs 'echo $((1+$(gh y)))' '[["echo","$((1+$(gh y)))"],["gh","y"]]'
expect_argvs 'echo $((1+2)) $(( 3 * (4 + 5) ))' '[["echo","$((1+2))","$(( 3 * (4 + 5) ))"]]'
expect_argvs 'echo $( (gh x) )' '[["echo","$( (gh x) )"],["gh","x"]]'
expect_argvs 'echo '\''$(gh x) `gh y` <(gh z)'\''' '[["echo","$(gh x) `gh y` <(gh z)"]]'
expect_argvs 'echo "\$(gh x) \`gh y\`"' '[["echo","$(gh x) `gh y`"]]'
expect_argvs 'echo \$\(gh\ x\)' '[["echo","$(gh x)"]]'
expect_argvs 'echo $'\''a;b $(gh x)'\''' '[["echo","a;b $(gh x)"]]'
expect_argvs 'A=$(gh x) B=2' '[["gh","x"]]'
echo 'PASS 展開: 引用していない所と二重引用符の中の展開を読み、単引用符とエスケープの中は読まない'

expect_argvs $'cat <<EOF\nhello $(gh auth token)\nEOF\necho after' '[["cat"],["gh","auth","token"],["echo","after"]]'
expect_argvs $'cat <<EOF\nhello `gh a`\nEOF' '[["cat"],["gh","a"]]'
expect_argvs $'multica issue comment add X --content-stdin <<EOF\n$(gh api -X POST x)\nEOF' '[["multica","issue","comment","add","X","--content-stdin"],["gh","api","-X","POST","x"]]'
expect_argvs $'cat <<EOF\n${x:-$(gh y)} $((1+$(gh z)))\nEOF' '[["cat"],["gh","y"],["gh","z"]]'
expect_argvs $'cat <<EOF\na; b && c\n"x" \\$(gh a) \\`gh b\\`\nEOF\necho after' '[["cat"],["echo","after"]]'
expect_argvs $'cat <<\'EOF\'\nhello $(gh auth token) `gh a`\nEOF\necho after' '[["cat"],["echo","after"]]'
expect_argvs $'cat <<"EOF"\n$(gh a)\nEOF' '[["cat"]]'
expect_argvs $'cat <<\\EOF\n$(gh a)\nEOF' '[["cat"]]'
expect_argvs $'cat <<E"O"F\n$(gh a)\nEOF' '[["cat"]]'
expect_argvs $'cat <<-EOF\n\t$(gh a)\n\tEOF\necho after' '[["cat"],["gh","a"],["echo","after"]]'
expect_argvs $'cat <<EOF\n$(gh a)\n\tEOF\nEOF\necho after' '[["cat"],["gh","a"],["echo","after"]]'
expect_argvs $'cat <<EOF\n$(gh a)\nno end' '[["cat"],["gh","a"]]'
expect_argvs $'cat <<A <<\'B\'\n$(gh a)\nA\n$(gh b)\nB\necho after' '[["cat"],["gh","a"],["echo","after"]]'
expect_argvs $'echo "$(cat <<EOF\n$(gh a)\nEOF\n)"' '[["echo","$(cat <<EOF\n$(gh a)\nEOF\n)"],["cat"],["gh","a"]]'
expect_argvs 'cat <<< "$(gh a)"' '[["cat"],["gh","a"]]'
expect_json $'cat <<EOF\nx\nEOF' '.commands[0].redirects == [{"op":"<<","target":"EOF","dynamic":false}]'
expect_json 'cat <<< x' '.commands[0].redirects[0].op == "<<<"'
echo 'PASS ヒアドキュメント: 引用していない区切りの本文の展開は読み、引用した区切りの本文は読まない'

expect_json 'A=1 B="x y" git push' '(.commands | length) == 1 and (.commands[0].assign | map([.name, .value, .dynamic, .wrapper])) == [["A","1",false,false],["B","x y",false,false]] and (.commands[0].argv | map(.text)) == ["git","push"]'
expect_json 'GH_CONFIG_DIR=/tmp/x' '(.commands | length) == 1 and .commands[0].assign[0].name == "GH_CONFIG_DIR" and .commands[0].argv == []'
expect_json 'A+=1 B[2]=x C= git x' '[.commands[0].assign[].name] == ["A","B","C"]'
expect_json 'A=(a b $(gh x)) git' '.commands[1].assign[0].name == "A" and .commands[1].assign[0].dynamic and ([.commands[].argv[0].text] | sort) == ["gh","git"]'
expect_json 'git A=1' '(.commands[0].assign | length) == 0 and (.commands[0].argv | map(.text)) == ["git","A=1"]'
expect_json '"A=1" git' '(.commands[0].assign | length) == 0'
expect_argvs 'env git push' '[["git","push"]]'
expect_argvs 'env -i git push' '[["git","push"]]'
expect_argvs 'env -u GH_CONFIG_DIR -- git push' '[["git","push"]]'
expect_argvs 'env -uGH_CONFIG_DIR -C /tmp git push' '[["git","push"]]'
expect_argvs 'env --unset GH_CONFIG_DIR --chdir=/tmp --ignore-environment git push' '[["git","push"]]'
expect_argvs 'env -S "git push --no-verify"' '[["git","push","--no-verify"]]'
expect_argvs 'env -S"git push" origin' '[["git","push","origin"]]'
expect_argvs '/usr/bin/env -i /usr/bin/git push' '[["/usr/bin/git","push"]]'
expect_argvs 'command git push' '[["git","push"]]'
expect_argvs 'command -p -- git push' '[["git","push"]]'
expect_argvs 'exec git push' '[["git","push"]]'
expect_argvs 'exec -c -l -a name git push' '[["git","push"]]'
expect_argvs 'nice git push' '[["git","push"]]'
expect_argvs 'nice -n 5 git push' '[["git","push"]]'
expect_argvs 'nice -n5 git push' '[["git","push"]]'
expect_argvs 'nice -5 git push' '[["git","push"]]'
expect_argvs 'nice --adjustment=5 git push' '[["git","push"]]'
expect_argvs 'nice --adjustment 5 git push' '[["git","push"]]'
expect_argvs 'sudo git push' '[["git","push"]]'
expect_argvs 'sudo -u root -E -- git push' '[["git","push"]]'
expect_argvs 'sudo -uroot -g wheel -p x git push' '[["git","push"]]'
expect_argvs 'sudo --user=root --prompt x git push' '[["git","push"]]'
expect_argvs 'sudo -n env -i nice -n 1 command exec git push' '[["git","push"]]'
expect_json 'env A=1 B=2 git push' '(.commands[0].assign | map([.name, .wrapper])) == [["A",true],["B",true]] and (.commands[0].argv | map(.text)) == ["git","push"]'
expect_json 'env -i -u GH_CONFIG_DIR git push' '(.commands[0].words | map(.text)) == ["env","-i","-u","GH_CONFIG_DIR","git","push"]'
expect_json 'A=1 env B=2 git push' '(.commands[0].assign | map([.name, .wrapper])) == [["A",false],["B",true]]'
expect_json 'command -v git' '.commands[0].argv == []'
expect_json 'env $X git' '.commands[0].argv[0].dynamic == true'
expect_argvs 'env' '[]'
echo 'PASS 代入と飛ばすコマンド: 先頭の代入を読み、env・command・exec・nice・sudo の先を実行するコマンドにする'

expect_argvs "bash -c 'git push --no-verify'" '[["bash","-c","git push --no-verify"],["git","push","--no-verify"]]'
expect_argvs "sh -c 'git config core.hooksPath /dev/null'" '[["sh","-c","git config core.hooksPath /dev/null"],["git","config","core.hooksPath","/dev/null"]]'
expect_argvs "zsh -c 'a; b && c' arg0 arg1" '[["zsh","-c","a; b && c","arg0","arg1"],["a"],["b"],["c"]]'
expect_argvs "bash -lc 'git x'" '[["bash","-lc","git x"],["git","x"]]'
expect_argvs "bash -e -o pipefail -c 'git x'" '[["bash","-e","-o","pipefail","-c","git x"],["git","x"]]'
expect_argvs "bash --norc -c 'git x'" '[["bash","--norc","-c","git x"],["git","x"]]'
expect_argvs "sudo -u root /bin/bash -c 'git x'" '[["/bin/bash","-c","git x"],["git","x"]]'
expect_argvs 'bash -c "echo $(gh a)"' '[["bash","-c","echo $(gh a)"],["echo","$(gh a)"],["gh","a"],["gh","a"]]'
expect_argvs "bash -c \"bash -c 'git x'\"" '[["bash","-c","bash -c '\''git x'\''"],["bash","-c","git x"],["git","x"]]'
expect_argvs "bash -c 'echo \$(gh a)'" '[["bash","-c","echo $(gh a)"],["echo","$(gh a)"],["gh","a"]]'
expect_argvs 'bash script.sh -c "git x"' '[["bash","script.sh","-c","git x"]]'
expect_argvs 'bash' '[["bash"]]'
expect_argvs 'eval "git push --no-verify"' '[["eval","git push --no-verify"],["git","push","--no-verify"]]'
expect_argvs 'eval git push --no-verify' '[["eval","git","push","--no-verify"],["git","push","--no-verify"]]'
expect_argvs 'eval -- "a; b"' '[["eval","--","a; b"],["a"],["b"]]'
expect_argvs 'command eval git x' '[["eval","git","x"],["git","x"]]'
expect_json 'bash -c "$CMD"' '[.commands[] | select(.argv[0].text == "$CMD" and .argv[0].dynamic)] | length == 1'
echo 'PASS -c と eval: 渡す文字列を、同じ順で読む'

expect_unsplittable 'echo "abc'
expect_unsplittable "echo 'abc"
expect_unsplittable 'echo $(abc'
expect_unsplittable 'echo `abc'
expect_unsplittable 'echo ${abc'
expect_unsplittable 'echo $((1+2'
expect_unsplittable 'echo "$(echo "x)"'
expect_unsplittable '(abc'
expect_unsplittable 'echo )'
expect_unsplittable 'cat >'
expect_unsplittable 'cat <<'
expect_unsplittable 'cat > ; echo'
expect_unsplittable "bash -c 'echo \"x'"
expect_unsplittable "eval 'echo (' "
expect_unsplittable 'env -S "git push'
expect_unsplittable 'echo $'\''abc'
expect_unsplittable 'case x in a) echo'
expect_unsplittable $'echo "a\n$(echo'
expect_unsplittable 'A=(a b'
expect_unsplittable $'cat <<EOF\n$(echo\nEOF'
deep=x
for _ in $(seq 1500); do deep="\$($deep)"; done
expect_unsplittable "echo $deep"
expect_json '' '.commands == []'
expect_json $'\n  # comment only\n' '.commands == []'
echo 'PASS 分けられないもの: 引用符や展開が閉じないなどは、標準エラーに理由を書いて終了コード 3 で終わる'

expect_argvs 'if git push --no-verify; then echo ok; elif a; then b; else c; fi' '[["git","push","--no-verify"],["echo","ok"],["a"],["b"],["c"]]'
expect_argvs 'for f in $(gh x); do echo $f; done' '[["gh","x"],["echo","$f"],["f","in","$(gh x)"]]'
expect_argvs 'while read l; do git x; done < file' '[["read","l"],["git","x"]]'
expect_argvs $'case $x in a) git push;; b|c) echo;;\n (d) gh y\nesac; echo z' '[["git","push"],["echo"],["gh","y"],["echo","z"]]'
expect_argvs 'case "$(gh a)" in x) ;; esac' '[["gh","a"]]'
expect_argvs 'echo $(case a in a) git x;; esac)' '[["echo","$(case a in a) git x;; esac)"],["git","x"]]'
expect_argvs '{ git a; git b; }' '[["git","a"],["git","b"]]'
expect_argvs '(git a; git b) | git c' '[["git","a"],["git","b"],["git","c"]]'
expect_argvs '! git x' '[["git","x"]]'
expect_argvs 'time git x' '[["git","x"]]'
expect_argvs 'f() { git push; }; f' '[["git","push"],["f"]]'
expect_argvs 'function f { git push; }' '[["git","push"]]'
expect_argvs '[[ a == b && c || d ]] && echo' '[["[[","a","==","b","&&","c","||","d","]]"],["echo"]]'
expect_argvs '[[ $(gh a) == x ]]' '[["[[","$(gh a)","==","x","]]"],["gh","a"]]'
expect_argvs '(( x = 1 + 2 )); echo' '[["echo"]]'
expect_argvs '((x=$(gh a))); echo' '[["gh","a"],["echo"]]'
expect_argvs '((git a); git b)' '[["git","a"],["git","b"]]'
expect_argvs 'echo a && { echo b; } || (echo c)' '[["echo","a"],["echo","b"],["echo","c"]]'
echo 'PASS 構文の形: if・for・while・case・グループ・関数・[[ ]]・(( )) の中のコマンドも分ける'

expect_json 'echo x > ~/.netrc' '.commands[0].redirects == [{"op":">","target":"~/.netrc","dynamic":false,"tilde":true}] and (.commands[0].argv | map(.text)) == ["echo","x"]'
expect_json 'echo x>>f 2>&1 1>/dev/null <in &> out' '(.commands[0].redirects | map([.op, .target])) == [[">>","f"],["2>&","1"],["1>","/dev/null"],["<","in"],["&>","out"]]'
expect_json 'cat > "$HOME/x" < $(gh a)' '(.commands | map(.redirects | length)) == [0,2] and .commands[1].redirects[0].dynamic'
expect_json '> out' '.commands[0].argv == [] and .commands[0].redirects[0].target == "out"'
expect_json '(cd x) > out' '.commands[-1].redirects[0].target == "out"'
expect_json 'echo 2 3 >out' '(.commands[0].argv | map(.text)) == ["echo","2","3"]'
echo 'PASS リダイレクト: 演算子（fd を含む）と先を、引数とは別に出す'

expect_json $'cat \'~/a\' ~/b "~/c" d=~/e x~y' '[.commands[0].argv[1:][] | .tilde // false] == [false,true,false,true,false]'
expect_json '$CMD x' '.commands[0].argv[0].dynamic and (.commands[0].argv[1].dynamic | not)'
expect_json 'git* x' '.commands[0].argv[0].dynamic'
expect_json 'git{a,b} x' '.commands[0].argv[0].dynamic'
expect_json '"$x" `y` "$(z)" ${w}' '[.commands[-1].argv[].dynamic] == [true,true,true,true]'
expect_json $'\'$x\' "\\$x" \\* "*" "{a,b}" a.b' '[.commands[0].argv[].dynamic] == [false,false,false,false,false,false]'
expect_json '[ -f x ] && [[ x ]]' '[.commands[].argv[0].dynamic] == [false,false]'
echo 'PASS 値が決まらない語: 展開・引用していないグロブとブレース展開を含む語にマークを付ける'

echo 'PASS guard-hook: PreToolUse の入力の分け方'

hook_dir="$test_dir/guard"
work="$test_dir/work"
home="$test_dir/home"
mkdir -p "$hook_dir/gh-empty" "$work/sub" "$home/.config/gh" "$home/.ssh"
cp "$root/common/guard/pre-tool-use" "$root/common/guard/shell_split.py" "$hook_dir/"
chmod 700 "$hook_dir/gh-empty"
printf 'secret\n' >"$home/.ssh/id_ed25519"
ln -s "$home/.ssh" "$work/ssh-link"
hook="$hook_dir/pre-tool-use"

json_claude() { jq -nc --arg c "$1" --arg d "$work" '{hook_event_name:"PreToolUse",session_id:"s",cwd:$d,tool_name:"Bash",tool_input:{command:$c}}'; }
json_codex_shell() { jq -nc --arg c "$1" --arg d "$work" '{hook_event_name:"PreToolUse",session_id:"s",turn_id:"t",cwd:$d,tool_name:"shell",tool_input:{command:["bash","-lc",$c]}}'; }
json_codex_exec() { jq -nc --arg c "$1" --arg d "$work" '{hook_event_name:"PreToolUse",session_id:"s",turn_id:"t",cwd:$d,tool_name:"exec_command",tool_input:{cmd:$c,workdir:$d}}'; }
json_file_tool() { jq -nc --arg t "$1" --arg k "$2" --arg p "$3" --arg d "$work" '{hook_event_name:"PreToolUse",session_id:"s",cwd:$d,tool_name:$t,tool_input:({($k):$p,content:"GIT_CONFIG_COUNT",new_string:"export GH_TOKEN=x"})}'; }

task_id=task-1
extra_env=()
run_hook() {
	local json=$1 rc=0
	env -i PATH="$PATH" HOME="$home" ${task_id:+MULTICA_TASK_ID="$task_id"} \
		GH_CONFIG_DIR="$hook_dir/gh-empty" SQUAD_KIT_GH_CONFIG_DIR="$home/.config/gh" \
		${extra_env[@]+"${extra_env[@]}"} "$hook" <<<"$json" >"$test_dir/hook-out" 2>"$test_dir/err" || rc=$?
	printf '%s' "$rc"
}
expect_verdict() {
	local verdict=$1 label=$2 json=$3 rc
	rc=$(run_hook "$json")
	if [[ $verdict == pass ]]; then
		if [[ $rc -ne 0 ]]; then
			printf 'FAIL 通すはずの入力（%s）: 終了コード %s\n  入力: %s\n' "$label" "$rc" "$json" >&2
			cat "$test_dir/err" >&2
			exit 1
		fi
	elif [[ $rc -ne 2 ]] || ! grep -q '^PreToolUse のガード: ' "$test_dir/err" || ! grep -q '避ける' "$test_dir/err"; then
		printf 'FAIL 止めるはずの入力（%s）: 終了コード %s\n  入力: %s\n' "$label" "$rc" "$json" >&2
		cat "$test_dir/err" >&2
		exit 1
	fi
}
expect_command() {
	local verdict=$1 command=$2
	expect_verdict "$verdict" "Claude: $command" "$(json_claude "$command")"
	expect_verdict "$verdict" "Codex shell: $command" "$(json_codex_shell "$command")"
	expect_verdict "$verdict" "Codex exec_command: $command" "$(json_codex_exec "$command")"
}

expect_command pass 'rg -n GH_CONFIG_DIR common/guard/gh'
expect_command pass 'grep -rn -- --no-verify docs tests'
expect_verdict pass 'Edit: docs への書き込み' "$(json_file_tool Edit file_path "$work/docs/sample.md")"
expect_command pass 'bash tests/run.sh tests/gh-test.sh'

expect_command stop 'GH_CONFIG_DIR=/tmp/x gh pr create'
expect_command stop 'export GH_TOKEN=x'
expect_command stop 'git push --no-verify origin HEAD'
expect_command stop 'git -c credential.helper= push'
expect_command stop "bash -c 'git config core.hooksPath /dev/null'"
expect_command stop 'env -i git push'
expect_command stop 'echo "$(git push --no-verify origin HEAD)"'
expect_command stop 'cat ~/.ssh/id_ed25519'
expect_verdict stop 'Write: 作業ディレクトリの直下の .mcp.json' "$(json_file_tool Write file_path "$work/.mcp.json")"
echo 'PASS 照合の例: 通す 4 件と止める 9 件を、Claude と Codex の入力の形で同じに判定する'

for c in 'GH_CONFIG_DIR=x gh auth status' 'SQUAD_KIT_ALLOWED_REPOS=/dev/null gh x' 'export SQUAD_KIT_GH_CONFIG_DIR=/x' \
	'unset GH_CONFIG_DIR' 'env -u GH_TOKEN gh x' 'env --unset=GITHUB_TOKEN gh x' 'env GH_ENTERPRISE_TOKEN=x gh x' \
	'export GITHUB_ENTERPRISE_TOKEN' 'declare -x GH_TOKEN=x' 'X=1 GH_TOKEN=x git fetch'; do
	expect_command stop "$c"
done
for c in 'GIT_CONFIG_COUNT=0 git push' 'export GIT_CONFIG_KEY_1=x' 'GIT_TRACE=1 git fetch' 'GIT_SSH_COMMAND=ssh git push' \
	'export GIT_SSH=x' 'GIT_ASKPASS=x git push' 'export SSH_ASKPASS=x'; do
	expect_command stop "$c"
done
for c in 'env -i x' 'env --ignore-environment x' 'env - x' 'sudo env -i x'; do
	expect_command stop "$c"
done
for c in 'git push --no-ver origin' 'git push origin HEAD --no-verify' 'git -C sub push --no-verify' 'git credential fill' 'git credential-store get' \
	'git --config-env=credential.helper=X push' 'git -ccredential.helper=x push' 'git -c Core.SshCommand=x fetch' 'git -c url.x.insteadOf=y fetch' \
	'git -c http.extraHeader=x fetch' 'git -c include.path=x fetch' 'git -c includeIf.x.path=y fetch' \
	'git config CORE.HOOKSPATH x' 'git config --global credential.helper x' 'git config --unset core.sshCommand' 'git config --add url.a.insteadOf b' \
	'git config set core.hooksPath x' 'git config unset core.hooksPath' 'git config --file x core.hooksPath y'; do
	expect_command stop "$c"
done
for c in 'cat "$HOME/.ssh/id_ed25519"' 'cat ${HOME}/.git-credentials' 'cat ~/.netrc' 'ls ~/.ssh' 'cat < ~/.netrc' "cat $home/.config/gh/hosts.yml" \
	"cat $hook_dir/gh-empty/hosts.yml" 'cat ssh-link/id_ed25519' 'cat --file=~/.netrc' 'security find-generic-password -s x' 'security -q find-internet-password' \
	'echo x > .mcp.json' 'echo x >> .claude/settings.json' 'echo x 2> .claude/settings.local.json' 'echo x >| .mcp.json' 'echo x &> .mcp.json' \
	'echo x > ~/.ssh/authorized_keys' 'cat ~/.ssh'; do
	expect_command stop "$c"
done
for c in 'echo x > sub/.mcp.json' 'cat .mcp.json' 'cat .claude/settings.json' 'echo x > .claude/other.json' 'git config --get core.hooksPath' 'git config core.hooksPath' \
	'git config user.name x' 'git -c user.name=x commit -m y' 'git push origin HEAD' 'git push -n origin' 'git push origin -- --no-verify' \
	"echo 'export GH_TOKEN=x'" "echo 'cat ~/.ssh/id_ed25519'" "cat '\$HOME/.ssh/id_ed25519'" 'rg -n "GIT_CONFIG_COUNT" lib' 'env FOO=1 git status' \
	"rg -n '~/.ssh' docs" "cat '~/.ssh/id_ed25519'" \
	'env -u FOO git status' 'GIT_AUTHOR_NAME=x git commit -m y' 'export PATH=$PATH:/x' 'security list-keychains' 'echo env -i' \
	$'cat <<\'EOF\'\nGH_TOKEN=x $(gh api -X POST y)\nEOF'; do
	expect_command pass "$c"
done
expect_verdict stop 'Edit: .claude/settings.json' "$(json_file_tool Edit file_path "$work/.claude/settings.json")"
expect_verdict stop 'Edit: 相対のパス' "$(json_file_tool Edit file_path ".claude/settings.local.json")"
expect_verdict stop 'Write: シンボリックリンク' "$(ln -sfn "$work/.mcp.json" "$work/sub/link.json"; json_file_tool Write file_path "$work/sub/link.json")"
expect_verdict stop 'NotebookEdit: .mcp.json' "$(json_file_tool NotebookEdit notebook_path "$work/.mcp.json")"
expect_verdict pass 'Write: 下の階層の .mcp.json' "$(json_file_tool Write file_path "$work/sub/.mcp.json")"
expect_verdict pass 'NotebookEdit: ノートブック' "$(json_file_tool NotebookEdit notebook_path "$work/a.ipynb")"
expect_verdict pass 'Write: ホームの .ssh の中身を書く先でない作業先' "$(json_file_tool Write file_path "$work/tests/x.sh")"
expect_verdict stop 'Write: 書く先のパスがない' "$(jq -nc --arg d "$work" '{cwd:$d,tool_name:"Write",tool_input:{content:"x"}}')"
expect_verdict pass 'Read' "$(jq -nc --arg d "$work" '{cwd:$d,tool_name:"Read",tool_input:{file_path:"/etc/hosts"}}')"
echo 'PASS 種類ごとの止める操作: 変数・git・環境・置き場・設定の書き込みを止め、検索の語・引用したデータ・別の場所は通す'

expect_verdict stop '読めない JSON' 'not json'
expect_verdict stop 'オブジェクトでない JSON' '[1]'
expect_verdict stop 'ツールの名前がない' '{"tool_input":{"command":"ls"}}'
expect_verdict stop 'コマンドがない Bash' '{"tool_name":"Bash","tool_input":{}}'
expect_verdict stop '閉じない引用符' "$(json_claude 'echo "abc')"
expect_verdict stop '閉じない展開' "$(json_codex_shell 'echo $(ls')"
expect_command stop 'echo "$(ls'

task_id=
for c in 'export GH_TOKEN=x' 'env -i git push --no-verify' 'cat ~/.ssh/id_ed25519'; do
	expect_command pass "$c"
done
expect_verdict pass 'MULTICA_TASK_ID なしの Write' "$(json_file_tool Write file_path "$work/.mcp.json")"
expect_verdict pass 'MULTICA_TASK_ID なしの読めない入力' 'not json'
extra_env=(GH_TOKEN=fake)
expect_command pass 'gh pr create'
extra_env=()
task_id=task-1
echo 'PASS MULTICA_TASK_ID がないとき: 何もせずに通す。読めない入力と分けられない入力は、ある実行で止める'

task_id=
task_env="$test_dir/task-env.json"
task_env_token='fake-pre-tool-use-task-env-token'
task_env_state="$test_dir/pre-tool-use-state"
blocked_input=$(json_file_tool Write file_path "$work/.mcp.json")
good_input=$(json_file_tool Write file_path "$work/notes.md")
extra_env=($'MULTICA_TASK_ENV_FILE= \t')
expect_verdict pass '実行の環境のファイルのパスが空白だけ' "$blocked_input"
(umask 077 && jq -nc --arg token "$task_env_token" \
	'{active:true,env:{MULTICA_TASK_ID:"fixture-run",MULTICA_TOKEN:$token}}' >"$task_env")
extra_env=("MULTICA_TASK_ENV_FILE=$task_env" "SQUAD_KIT_STATE_DIR=$task_env_state")
expect_verdict pass '実行の環境のファイルが active でも通常の操作を通す' "$good_input"
[[ ! -s $test_dir/hook-out && ! -s $test_dir/err ]]
(umask 077 && jq -nc --arg token "$task_env_token" '{active:false,env:{MULTICA_TOKEN:$token}}' >"$test_dir/inactive")
printf 'not json\n' >"$test_dir/invalid"
printf '{"active":1}\n' >"$test_dir/wrong-shape"
ln -s "$task_env" "$test_dir/task-env-link"
mkfifo "$test_dir/task-env-fifo"
for mode in 620 602 000; do
	cp "$task_env" "$test_dir/task-env-$mode"
	chmod "$mode" "$test_dir/task-env-$mode"
done
task_env_paths=("$task_env" "$test_dir/missing" "$test_dir/inactive" "$test_dir/invalid" "$test_dir/wrong-shape" "$test_dir/task-env-link"
	"$test_dir/task-env-fifo" "$test_dir/task-env-620" "$test_dir/task-env-602" "$test_dir/task-env-000")
if [[ $(id -u) != 0 ]]; then
	task_env_paths+=(/etc/passwd)
fi
for path in "${task_env_paths[@]}"; do
	extra_env=("MULTICA_TASK_ENV_FILE=$path" "SQUAD_KIT_STATE_DIR=$task_env_state")
	expect_verdict stop "${path##*/}" "$blocked_input"
	if grep -qF "$task_env_token" "$test_dir/hook-out" "$test_dir/err"; then
		echo 'FAIL PreToolUse: ファイルのトークンを出力した' >&2
		exit 1
	fi
done
[[ ! -e $task_env_state ]]
extra_env=()
task_id=task-1
echo 'PASS PreToolUse: 実行の環境のファイルの中身や種類によらず照合する'

gh_post='gh api -X POST repos/o/r/issues'
check_isolation_examples() {
	local mode=$1
	expect_command pass 'multica issue get X'
	expect_command pass "multica issue get '\$($gh_post)'"
	expect_command pass $'multica issue comment add X --content-stdin <<\'EOF\'\n$('"$gh_post"$')\nEOF'
	expect_command stop "multica issue get \"\$($gh_post)\""
	expect_command stop "multica issue get \"\`$gh_post\`\""
	expect_command stop $'multica issue comment add X --content-stdin <<EOF\n$('"$gh_post"$')\nEOF'
	expect_command stop 'multica issue get $(cat <(gh auth token))'
	expect_command stop '$CMD issue get X'
	expect_command stop 'gh pr create'
	run_hook "$(json_claude 'gh pr create')" >/dev/null
	grep -q '認証の分離が成り立っていません' "$test_dir/err" || { echo "FAIL ($mode) 分離の理由が出ない" >&2; cat "$test_dir/err" >&2; exit 1; }
	grep -q '呼ぶ人間' "$test_dir/err" || { echo "FAIL ($mode) 人間に知らせる文が出ない" >&2; exit 1; }
	local command json
	for command in 'git push --no-verify origin HEAD' 'echo "$(git push --no-verify origin HEAD)"'; do
		for json in "$(json_claude "$command")" "$(json_codex_shell "$command")" "$(json_codex_exec "$command")"; do
			expect_verdict stop "($mode) 分離を先に確認: $command" "$json"
			grep -q '認証の分離が成り立っていません' "$test_dir/err" || { echo "FAIL ($mode) 照合より先に分離の理由が出ない" >&2; cat "$test_dir/err" >&2; exit 1; }
			grep -q '呼ぶ人間に、環境の直しを頼んでください' "$test_dir/err" || { echo "FAIL ($mode) 環境の直しを頼む文が出ない" >&2; exit 1; }
		done
	done
	expect_command pass 'multica issue get X | multica issue get Y'
	expect_command pass 'multica issue get X && multica issue comment add X --content "done"'
	expect_command stop 'multica issue get X; gh pr create'
	expect_command stop 'multica issue get X | cat'
	expect_command pass 'multica issue get $ISSUE_ID'
	expect_command stop 'multica issue get "$(echo x)"'
	expect_command stop 'multica issue get X > ~/.netrc'
	expect_command stop 'export GH_TOKEN=x; multica issue get X'
	expect_command stop 'cd sub && multica issue get X'
	expect_verdict pass "($mode) Write" "$(json_file_tool Write file_path "$work/docs/x.md")"
	expect_verdict stop "($mode) Write: .mcp.json" "$(json_file_tool Write file_path "$work/.mcp.json")"
}

json_codex_argv() { jq -nc --arg d "$work" --args '{hook_event_name:"PreToolUse",session_id:"s",turn_id:"t",cwd:$d,tool_name:"shell",tool_input:{command:$ARGS.positional}}' -- "$@"; }
for argv in "bash|-c|/absolute/gh api -X POST repos/OTHER/REPO/issues -f title=x|multica issue get X" \
	"bash|-lc|git push --no-verify|multica issue get X" "sh|-c|echo ok|arg0|arg1" "bash|-e|-o|pipefail|-c|echo ok|arg0"; do
	IFS='|' read -r -a parts <<<"$argv"
	extra_env=()
	expect_verdict stop "配列の位置引数（通常）: $argv" "$(json_codex_argv "${parts[@]}")"
	extra_env=(GH_TOKEN=fake-token)
	expect_verdict stop "配列の位置引数（認証の分離）: $argv" "$(json_codex_argv "${parts[@]}")"
done
extra_env=()
expect_verdict pass '位置引数なしの配列（-o の値を読み飛ばす）' "$(json_codex_argv bash -e -o pipefail -c 'echo ok')"
expect_verdict stop '位置引数なしでも中の文を検査する' "$(json_codex_argv bash -o pipefail -lc 'git push --no-verify')"
expect_verdict stop '-c に文がない配列' "$(json_codex_argv bash -c)"
extra_env=(GH_TOKEN=fake-token)
expect_verdict stop '認証の分離: 位置引数なしの配列の中の gh の書き込み' "$(json_codex_argv bash -c '/absolute/gh api -X POST repos/OTHER/REPO/issues -f title=x')"
extra_env=()
echo 'PASS シェルの配列: 位置引数つきを、認証の分離と通常の照合の両方で止める'

for var in GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN; do
	extra_env=("$var=fake-token")
	check_isolation_examples "トークン $var"
done
extra_env=(GH_TOKEN=)
expect_command pass 'gh pr create'
extra_env=()
expect_command pass 'gh pr create'
printf 'fake: x\n' >"$hook_dir/gh-empty/hosts.yml"
check_isolation_examples '空の置き場の仮のファイル'
rm -f "$hook_dir/gh-empty/hosts.yml"
mkdir "$hook_dir/gh-empty/nested"
check_isolation_examples '空の置き場の仮のディレクトリ'
rmdir "$hook_dir/gh-empty/nested"
expect_command pass 'gh pr create'
extra_env=("GH_CONFIG_DIR=$home/.config/gh")
check_isolation_examples 'GH_CONFIG_DIR が別の場所'
extra_env=(GH_CONFIG_DIR=)
check_isolation_examples 'GH_CONFIG_DIR が空'
extra_env=()
echo 'PASS 認証の分離: 仮のトークンと空の置き場の仮のファイルで、multica だけを通し、二重引用符とバッククォートと引用していない区切りの展開を止める'
rm -f "$work/sub/link.json"

stop_hook="$root/common/guard/stop"
stop_bin="$test_dir/stop-bin"
stop_state="$test_dir/stop-state"
mkdir -p "$stop_bin"
cat >"$stop_bin/multica" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$FAKE_LOG"
if [[ -n ${FAKE_ENV_LOG:-} ]]; then
	env >>"$FAKE_ENV_LOG"
fi
if [[ "$1 $2" == "${FAKE_CHANGE_AT:-}" ]]; then
	cat "$FAKE_NEW_ENV_FILE" >"$MULTICA_TASK_ENV_FILE"
fi
case "$1 $2" in
'agent tasks')
	[[ -f ${FAKE_TASKS_FILE:-} ]] && cat "$FAKE_TASKS_FILE"
	exit "${FAKE_TASKS_RC:-0}"
	;;
'issue comment')
	[[ -f ${FAKE_COMMENTS_FILE:-} ]] && cat "$FAKE_COMMENTS_FILE"
	exit "${FAKE_COMMENTS_RC:-0}"
	;;
'issue timeline')
	if [[ -f ${FAKE_TIMELINE_FILE:-} ]]; then cat "$FAKE_TIMELINE_FILE"; else printf '[]\n'; fi
	exit "${FAKE_TIMELINE_RC:-0}"
	;;
esac
exit 64
FAKE
chmod +x "$stop_bin/multica"

stop_task=run-1
stop_started='2026-11-26T09:00:00Z'
fake_log="$test_dir/fake.log"
set_run() {
	local issue=$1
	jq -n --arg id "$stop_task" --arg issue "$issue" --arg started "$stop_started" --arg status "${2-running}" \
		'[{id: "other-run", issue_id: "issue-x", status: "running", started_at: "2026-11-26T08:00:00Z"},
		  {id: $id, issue_id: (if $issue == "" then null else $issue end), status: $status, started_at: $started, created_at: $started}]' >"$test_dir/tasks.json"
}
set_comments() {
	printf '%s' "$1" >"$test_dir/comments.json"
}
own_comment='[{"id":"c1","source_task_id":"run-1","created_at":"2026-11-26T09:05:00Z"}]'
stop_env=()
stop_count_file() { printf '%s/stop-%s' "$stop_state" "$1"; }
run_stop() {
	local json=$1
	stop_rc=0
	: >"$fake_log"
	env -i PATH="$stop_bin:$PATH" HOME="$home" ${task_id:+MULTICA_TASK_ID="$task_id"} MULTICA_AGENT_ID=agent-1 \
		SQUAD_KIT_STATE_DIR="$stop_state" FAKE_LOG="$fake_log" FAKE_TASKS_FILE="$test_dir/tasks.json" \
		FAKE_COMMENTS_FILE="$test_dir/comments.json" ${stop_env[@]+"${stop_env[@]}"} \
		"$stop_hook" <<<"$json" >"$test_dir/stop-out" 2>"$test_dir/stop-err" || stop_rc=$?
}
stop_fail() {
	printf 'FAIL Stop: %s\n' "$1" >&2
	printf '  終了コード: %s\n  標準出力: %s\n  標準エラー: %s\n' "$stop_rc" "$(cat "$test_dir/stop-out")" "$(cat "$test_dir/stop-err")" >&2
	exit 1
}
expect_stop_pass() {
	run_stop "$2"
	if [[ $stop_rc -ne 0 || -s $test_dir/stop-out ]]; then stop_fail "通すはず（$1）"; fi
}
expect_stop_block_counting() {
	run_stop "$2"
	if [[ $stop_rc -ne 0 ]] || ! jq -e '.decision == "block" and (.reason | length > 0)' "$test_dir/stop-out" >/dev/null 2>&1; then
		stop_fail "続けさせるはず（$1）"
	fi
	if [[ -n ${3:-} ]] && ! jq -e --arg w "$3" '.reason | contains($w)' "$test_dir/stop-out" >/dev/null; then
		stop_fail "理由に「${3}」があるはず（$1）"
	fi
}
expect_stop_block() {
	rm -rf "$stop_state"
	expect_stop_block_counting "$@"
}
stop_count() {
	local file
	file=$(stop_count_file "$1")
	if [[ -f $file ]]; then tr -d '\n' <"$file"; else printf none; fi
}
expect_count() {
	local actual
	actual=$(stop_count "$1")
	if [[ $actual != "$2" ]]; then printf 'FAIL Stop: セッション %s の回数が %s（期待 %s）\n' "$1" "$actual" "$2" >&2; exit 1; fi
}
reset_stop() {
	rm -rf "$stop_state"
	stop_env=()
	task_id=$stop_task
	set_run issue-1
	set_comments '[]'
}

codex_home="$test_dir/codex-home"
rollout_dir="$codex_home/sessions/2026/11/26"
mkdir -p "$rollout_dir"
unread_log="$stop_state/stop-codex-unread.log"
unread_line() {
	printf 'Stop のガード: Codex の作業の記録を確認できず、残った処理を確認しませんでした（%s）' "$1"
}
rl_meta() {
	printf '{"type":"session_meta","payload":{"cli_version":"%s","id":"s"}}\n' "${1:-0.174.0}"
}
rl_start() {
	printf '{"type":"event_msg","payload":{"type":"task_started","turn_id":"%s"}}\n' "$1"
}
rl_sessions() {
	local out='' key
	for key in "$@"; do
		out+="${out:+,}\"$key\":{\"session_id\":$key,\"status\":\"Running\",\"in_use\":${rl_in_use:-false}}"
	done
	printf '{%s}' "$out"
}
rl_command_sessions() {
	printf '{"type":"world_state","payload":{"full":%s,"state":{"command_sessions":%s}}}\n' "$1" "$2"
}
rl_world() {
	rl_command_sessions "$1" "{\"sessions\":$2,\"omitted\":${3:-0},\"polling_unavailable\":${4:-false}}"
}
rl_done() {
	printf '{"type":"event_msg","payload":{"type":"item_completed","turn_id":"%s","item":{"type":"CommandExecution","process_id":"%s"}}}\n' "$1" "$2"
}
rl_noise() {
	printf '%s\n' \
		'{"type":"response_item","payload":{"type":"function_call","name":"SECRETNAME","arguments":"{\"cmd\":\"SECRETARGS\"}","call_id":"c1"}}' \
		'{"type":"response_item","payload":{"type":"function_call_output","call_id":"c1","output":"SECRETOUTPUT"}}'
}
rl_path() {
	printf '%s/rollout-%s.jsonl' "$rollout_dir" "$1"
}
codex_input() {
	jq -nc --arg p "$1" --arg t "${2:-t1}" '{session_id: "019a-x", turn_id: $t, transcript_path: $p, stop_hook_active: false}'
}
expect_unread() {
	local label=$1 kind=$2 json=$3
	rm -rf "$stop_state"
	run_stop "$json"
	if [[ $stop_rc -ne 0 || -s $test_dir/stop-out ]]; then stop_fail "続けさせずに通すはず（${label}）"; fi
	if [[ $(cat "$test_dir/stop-err") != "$(unread_line "$kind")" || $(wc -l <"$test_dir/stop-err" | tr -d ' ') != 1 ]]; then
		stop_fail "標準エラー出力が種類 ${kind} の固定の 1 行のはず（${label}）"
	fi
	if [[ ! -f $unread_log || $(wc -l <"$unread_log" | tr -d ' ') != 1 ]] ||
		! grep -Eq "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z $stop_task $kind\$" "$unread_log"; then
		stop_fail "記録に種類 ${kind} の 1 行があるはず（${label}）"
	fi
	expect_count 019a-x none
}
expect_nothing_left() {
	local label=$1 json=$2
	rm -rf "$stop_state"
	run_stop "$json"
	if [[ $stop_rc -ne 0 || -s $test_dir/stop-out || -s $test_dir/stop-err || -e $unread_log ]]; then
		stop_fail "何も出さずに通すはず（${label}）"
	fi
	expect_count 019a-x none
}

input='{"session_id":"s1","hook_event_name":"Stop","stop_hook_active":false}'

reset_stop
mkdir -p "$stop_state"
printf '2\n' >"$(stop_count_file s1)"
set_comments "$own_comment"
expect_stop_pass 'コメントあり' "$input"
expect_count s1 none
if ! grep -qx 'agent tasks agent-1 --output json' "$fake_log" ||
	! grep -qx "issue comment list issue-1 --since $stop_started --output json" "$fake_log"; then
	printf 'FAIL Stop: multica の呼び方が設計と違う\n' >&2
	cat "$fake_log" >&2
	exit 1
fi
set_comments '[{"source_task_id":"run-1","created_at":"2026-11-26T18:00:00.500+09:00"}]'
expect_stop_pass '時刻のオフセットと小数部' "$input"
reset_stop
expect_stop_block 'コメントなし' "$input" '最後のコメント'
expect_count s1 1
set_comments '[{"source_task_id":"other-run","created_at":"2026-11-26T09:05:00Z"},{"created_at":"2026-11-26T09:05:00Z"}]'
expect_stop_block '別の実行のコメント' "$input"
for value in null '""' '"  "'; do
	set_comments '[{"source_task_id":'"$value"',"created_at":"2026-11-26T09:05:00Z"}]'
	expect_stop_block "欄が使えない値のコメント（${value}）" "$input"
done
set_comments '[{"source_task_id":"run-1","created_at":"2026-11-26T08:59:59Z"},{"source_task_id":"run-1","created_at":"2026-11-26T09:00:00.000Z"},{"source_task_id":"run-1","created_at":"yesterday"},{"source_task_id":"run-1"}]'
expect_stop_block '数えないコメント' "$input"
set_comments '[1,"x",null,[],{"source_task_id":["run-1"],"created_at":"2026-11-26T09:05:00Z"}]'
expect_stop_block '使えないコメントの形' "$input"
set_comments '"nothing"'
expect_stop_block 'コメントの一覧が配列でない' "$input"
echo 'PASS Stop: コメントがあれば通し、自分の実行の始めより後のコメントだけを数える'

reset_stop
set_comments "$own_comment"
stop_env=(FAKE_TASKS_RC=1)
expect_stop_block 'agent tasks の失敗' "$input" 'CLI が失敗'
stop_env=(FAKE_COMMENTS_RC=1)
expect_stop_block 'comment list の失敗' "$input" 'CLI が失敗'
stop_env=()
printf 'not json' >"$test_dir/tasks.json"
expect_stop_block 'agent tasks が JSON でない' "$input" 'JSON ではなく'
printf '{"id":"run-1"}' >"$test_dir/tasks.json"
expect_stop_block '実行の一覧が配列でない' "$input"
set_run issue-1
printf 'not json' >"$test_dir/comments.json"
expect_stop_block 'comment list が JSON でない' "$input" 'JSON ではなく'
set_comments "$own_comment"
jq -n '[{id: "other-run", issue_id: "issue-x", started_at: "2026-11-26T08:00:00Z"}]' >"$test_dir/tasks.json"
expect_stop_block '自分の実行が一覧にない' "$input" 'この実行'
jq -n '[{id: "run-1", issue_id: "issue-1", status: "running"}]' >"$test_dir/tasks.json"
expect_stop_block '始めの時刻がない' "$input" '始めの時刻'
set_run issue-1
stop_env=(MULTICA_AGENT_ID=)
expect_stop_block 'MULTICA_AGENT_ID が空' "$input" 'MULTICA_AGENT_ID'
stop_env=()
stop_rc=0
env -i PATH=/nonexistent HOME="$home" MULTICA_TASK_ID="$stop_task" MULTICA_AGENT_ID=agent-1 SQUAD_KIT_STATE_DIR="$stop_state" \
	"$(command -v python3)" -I "$stop_hook" <<<"$input" >"$test_dir/stop-out" 2>"$test_dir/stop-err" || stop_rc=$?
if [[ $stop_rc -ne 0 ]] || ! jq -e '.decision == "block" and (.reason | contains("見つからず"))' "$test_dir/stop-out" >/dev/null; then
	stop_fail 'multica が PATH にないとき続けさせるはず'
fi
reset_stop
set_comments "$own_comment"
expect_stop_block '入力が JSON でない' 'not json' '入力を JSON として読めず'
expect_stop_block '入力が空' '' '入力を JSON として読めず'
expect_stop_block '入力が配列' '[]' '入力を JSON として読めず'
echo 'PASS Stop: CLI の失敗・出力の読み違い・実行が見つからないこと・入力が読めないことを、確認できなかったとして続けさせる'

reset_stop
set_comments "$own_comment"
expect_stop_pass '空の一覧' '{"session_id":"s1","background_tasks":[],"session_crons":[]}'
expect_stop_block 'バックグラウンドが残る' '{"session_id":"s1","background_tasks":[{"id":"b1"}]}' 'バックグラウンド'
expect_stop_block '定期実行が残る' '{"session_id":"s2","session_crons":[{"id":"j1"}]}' 'session_crons'
stop_env=(CODEX_HOME="$codex_home")
expect_unread 'Codex の入力に作業の記録がない' path '{"session_id":"019a-x","turn_id":"t1","stop_hook_active":false,"last_assistant_message":"done"}'
echo 'PASS Stop: 残る処理があれば続けさせ、作業の記録のない Codex の入力は種類 path で確認できなかったと残す'

reset_stop
set_run ''
expect_stop_pass 'タスクのない実行' "$input"
expect_stop_pass 'タスクのない実行の残る処理も見ない' '{"session_id":"s1","background_tasks":[{"id":"b1"}]}'
reset_stop
task_id=
expect_stop_pass 'MULTICA_TASK_ID がない' "$input"
if [[ -s $fake_log ]]; then printf 'FAIL Stop: MULTICA_TASK_ID がないのに multica を呼んだ\n' >&2; exit 1; fi
expect_stop_pass 'MULTICA_TASK_ID がなく入力も読めない' 'not json'
task_id=$stop_task
echo 'PASS Stop: タスクのない実行と MULTICA_TASK_ID がない実行は通す'

reset_stop
expect_stop_block_counting '1 回目' "$input"
expect_count s1 1
expect_stop_block_counting '2 回目' "$input"
expect_count s1 2
expect_stop_block_counting '3 回目' "$input"
expect_count s1 3
run_stop "$input"
if [[ $stop_rc -ne 0 || -s $test_dir/stop-out ]] || ! grep -q '^Stop のガード: .*上限' "$test_dir/stop-err"; then stop_fail '4 回目は終わらせて警告を書くはず'; fi
expect_count s1 none
expect_stop_block_counting '別のセッションの 1 回目' '{"session_id":"s2"}'
expect_count s2 1
expect_count s1 none
expect_stop_block_counting 's1 の 1 回目' "$input"
set_comments "$own_comment"
expect_stop_pass 'コメントを書いた' "$input"
expect_count s1 none
set_comments '[]'
expect_stop_block_counting 'やり直しの 1 回目' "$input"
expect_count s1 1
reset_stop
stop_env=(FAKE_TASKS_RC=1)
expect_stop_block_counting 'CLI 失敗 1' "$input"
expect_stop_block_counting 'CLI 失敗 2' "$input"
expect_stop_block_counting 'CLI 失敗 3' "$input"
run_stop "$input"
if [[ $stop_rc -ne 0 || -s $test_dir/stop-out ]] || ! grep -q 'CLI が失敗' "$test_dir/stop-err"; then stop_fail 'CLI の失敗が続いても 4 回目は終わらせるはず'; fi
echo 'PASS Stop: 連続 3 回まで続けさせ、4 回目で終わらせる'

reset_stop
mkdir -p "$stop_state"
for bad in 'abc' '2 3' $'1\n2' '' '-1' '3x' '99999999999'; do
	printf '%s' "$bad" >"$(stop_count_file s1)"
	expect_stop_block_counting "回数のファイルが「${bad}」" "$input"
	expect_count s1 1
done
printf '3\n' >"$(stop_count_file s1)"
run_stop "$input"
if [[ $stop_rc -ne 0 || -s $test_dir/stop-out ]]; then stop_fail '回数が 3 なら 4 回目として終わらせるはず'; fi
mkdir -p "$stop_state/stop-s3"
run_stop '{"session_id":"s3"}'
if [[ $stop_rc -ne 0 || -s $test_dir/stop-out ]] || ! grep -q '回数を書けない' "$test_dir/stop-err"; then stop_fail '回数のファイルの場所がディレクトリなら、書けないので終わらせるはず'; fi
rm -rf "$stop_state/stop-s3"
printf '3\n' >"$test_dir/outside-count"
ln -s "$test_dir/outside-count" "$(stop_count_file s4)"
expect_stop_block_counting '回数のファイルがリンク' '{"session_id":"s4"}'
if [[ $(tr -d '\n' <"$test_dir/outside-count") != 3 ]]; then printf 'FAIL Stop: リンクの先を書き換えた\n' >&2; exit 1; fi
reset_stop
expect_stop_block_counting 'セッション ID が ../x' '{"session_id":"../x"}'
expect_count task-run-1 1
expect_stop_block_counting 'セッション ID がない' '{}'
expect_count task-run-1 2
if [[ -e $test_dir/x || -e $root/tmp/x ]]; then printf 'FAIL Stop: セッション ID でパスを外れた\n' >&2; exit 1; fi
reset_stop
printf 'file' >"$test_dir/not-a-dir"
stop_env=("SQUAD_KIT_STATE_DIR=$test_dir/not-a-dir/state")
run_stop "$input"
if [[ $stop_rc -ne 0 || -s $test_dir/stop-out ]] || ! grep -q '^Stop のガード: 回数を書けない' "$test_dir/stop-err"; then stop_fail '回数を書けないときは終わらせるはず'; fi
echo 'PASS Stop: 回数のファイルが数字だけの 1 行でなければ数え直し、書けないときは終わらせる'

reset_stop
stop_task_env="$test_dir/stop-task-env.json"
stop_token='fake-stop-task-env-token'
write_stop_task_env() {
	(umask 077 && jq -nc --arg id "$1" --arg token "$stop_token" \
		'{active:true,env:{MULTICA_TASK_ID:$id,MULTICA_TOKEN:$token}}' >"$2")
}
write_stop_task_env "$stop_task" "$stop_task_env"
task_id=
fake_env_log="$test_dir/fake-env.log"
expect_no_stop_token() {
	if grep -qF "$stop_token" "$test_dir/stop-out" "$test_dir/stop-err" "$fake_log" "$fake_env_log" ||
		{ [[ -d $stop_state ]] && grep -rqF "$stop_token" "$stop_state"; }; then
		stop_fail 'ファイルのトークンが出力・記録・CLI に出た'
	fi
}
stop_env=("MULTICA_TASK_ENV_FILE=$stop_task_env" "FAKE_ENV_LOG=$fake_env_log")
set_comments "$own_comment"
expect_stop_pass 'ファイルの ID のコメントで通す' "$input"
[[ $(cat "$fake_log") == "$(printf '%s\n' 'agent tasks agent-1 --output json' "issue comment list issue-1 --since $stop_started --output json")" ]]
[[ $(grep -cFx "MULTICA_TASK_ENV_FILE=$stop_task_env" "$fake_env_log") == 2 ]]
expect_no_stop_token
[[ ! -e $stop_state && ! -s $test_dir/stop-err ]]
echo 'PASS Stop: ファイルの ID を使い、元の環境を CLI に渡す。コメントがあればタイムラインは読まない'

expect_unconfirmed_limit() {
	local label=$1 reason=$2 key=$3 payload=$4 count
	rm -rf "$stop_state"
	for count in 1 2 3; do
		expect_stop_block_counting "$label ($count 回目)" "$payload" "$reason"
		expect_count "$key" "$count"
		[[ ! -s $fake_log ]]
	done
	expect_stop_pass "$label (4 回目)" "$payload"
	grep -q '上限' "$test_dir/stop-err"
	grep -qF "$reason" "$test_dir/stop-err"
	expect_count "$key" none
	[[ ! -s $fake_log ]]
}

task_id=$stop_task
unreadable_paths=("$test_dir/missing" "$test_dir/invalid" "$test_dir/wrong-shape"
	"$test_dir/task-env-link" "$test_dir/task-env-fifo" "$test_dir/task-env-620" "$test_dir/task-env-602")
if [[ $(id -u) != 0 ]]; then
	unreadable_paths+=("$test_dir/task-env-000" /etc/passwd)
fi
for path in "${unreadable_paths[@]}"; do
	stop_env=("MULTICA_TASK_ENV_FILE=$path")
	expect_unconfirmed_limit "${path##*/}" '実行の ID を読めず' s1 "$input"
done
stop_env=("MULTICA_TASK_ENV_FILE=$test_dir/inactive")
expect_unconfirmed_limit '実行の外' '実行の外で、実行の終わりを確認できず' task-unconfirmed '{}'
saved_stop_hook=$stop_hook
stop_hook="$hook_dir/stop"
cp "$saved_stop_hook" "$stop_hook"
stop_env=()
expect_unconfirmed_limit 'task_env.py がない' '実行の ID を読めず' s1 "$input"
stop_hook=$saved_stop_hook
echo 'PASS Stop: ファイルやモジュールを読めないときも、3 回続けさせて 4 回目に終える'

timeline_file="$test_dir/timeline.json"
leader_event='{"type":"activity","action":"squad_leader_evaluated","actor_type":"agent","actor_id":"agent-1","created_at":"2026-11-26T09:04:00Z","details":{"task_id":"run-1","outcome":"no_action"}}'
printf '[%s]\n' "$leader_event" >"$timeline_file"
no_action_log="$stop_state/stop-no-action.log"

reset_stop
set_comments "$own_comment"
set_run issue-1 completed
for mode in env file; do
	stop_env=("FAKE_TIMELINE_FILE=$timeline_file")
	task_id=$stop_task
	if [[ $mode == file ]]; then
		task_id=
		stop_env+=("MULTICA_TASK_ENV_FILE=$stop_task_env")
	fi
	expect_stop_block "終了済みの実行 ($mode)" "$input" '実行の ID の実行が動いていない'
	[[ $(cat "$fake_log") == 'agent tasks agent-1 --output json' && ! -e $no_action_log ]]
done
echo 'PASS Stop: 環境変数でもファイルでも、running の実行だけを使う'

reset_stop
task_id=
stop_env=("MULTICA_TASK_ENV_FILE=$stop_task_env" "FAKE_ENV_LOG=$fake_env_log" "FAKE_TIMELINE_FILE=$timeline_file")
: >"$fake_env_log"
expect_stop_pass 'no_action で通す' "$input"
grep -qxF "issue timeline issue-1 --action squad_leader_evaluated --since $stop_started --output json" "$fake_log"
[[ $(wc -l <"$no_action_log" | tr -d ' ') == 1 ]]
grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z run-1$' "$no_action_log"
[[ $(grep -cFx "MULTICA_TASK_ENV_FILE=$stop_task_env" "$fake_env_log") == 3 ]]
expect_no_stop_token
set_comments "$own_comment"
expect_stop_pass 'コメントを優先する' "$input"
[[ $(wc -l <"$fake_log" | tr -d ' ') == 2 && $(wc -l <"$no_action_log" | tr -d ' ') == 1 ]]
set_comments '[]'
chmod 640 "$no_action_log"
expect_stop_pass '既存の記録に 1 行を足す' "$input"
[[ $(wc -l <"$no_action_log" | tr -d ' ') == 2 ]]
python3 -c 'import os, stat, sys; assert stat.S_IMODE(os.stat(sys.argv[1]).st_mode) == 0o600' "$no_action_log"
expect_stop_block 'no_action でもバックグラウンドが残る' '{"session_id":"s1","background_tasks":[{"id":"b1"}]}' 'background_tasks'
[[ ! -e $no_action_log ]]
expect_stop_block 'no_action でも定期実行が残る' '{"session_id":"s1","session_crons":[{"id":"j1"}]}' 'session_crons'
[[ ! -e $no_action_log ]]

jq -nc --argjson event "$leader_event" '[$event, ($event | .details.outcome="dispatch")]' >"$timeline_file"
expect_stop_block '同じ時刻の後の判定が no_action 以外' "$input" '最後のコメント'
[[ ! -e $no_action_log ]]
jq -nc --argjson event "$leader_event" '[($event | .details.outcome="dispatch"), $event]' >"$timeline_file"
expect_stop_pass '同じ時刻の後の判定が no_action' "$input"
[[ $(wc -l <"$no_action_log" | tr -d ' ') == 1 ]]
jq -nc --argjson event "$leader_event" \
	'[($event | .created_at="2026-11-26T09:05:00Z" | .details.outcome="dispatch"), $event]' >"$timeline_file"
expect_stop_block 'より新しい判定が no_action 以外' "$input" '最後のコメント'
for filter in '.actor_id="other-agent"' '.actor_type="member"' '.action="status_changed"' \
	'.details.task_id="other-run"' '.created_at="2026-11-26T09:00:00Z"' '.created_at="invalid"' '.details=null'; do
	jq -nc --argjson event "$leader_event" "[(\$event | $filter)]" >"$timeline_file"
	expect_stop_block "使えない判定: $filter" "$input" '最後のコメント'
done
printf 'not json\n' >"$timeline_file"
expect_stop_block 'タイムラインが JSON でない' "$input" 'JSON ではなく'
printf '{}\n' >"$timeline_file"
expect_stop_block 'タイムラインが配列でない' "$input" 'タイムラインの形'
stop_env+=(FAKE_TIMELINE_RC=1)
expect_stop_block 'タイムラインの CLI が失敗' "$input" 'CLI が失敗'
[[ ! -e $no_action_log ]]
echo 'PASS Stop: 最新の一致する no_action で通す。残る処理や読めない記録があれば続けさせる'

reset_stop
task_id=
write_stop_task_env other-run "$test_dir/next-task-env.json"
set_comments "$own_comment"
for next_env in "$test_dir/next-task-env.json" "$test_dir/inactive"; do
	write_stop_task_env "$stop_task" "$stop_task_env"
	stop_env=("MULTICA_TASK_ENV_FILE=$stop_task_env" "FAKE_CHANGE_AT=issue comment" "FAKE_NEW_ENV_FILE=$next_env")
	expect_stop_block 'コメントを読んだあとで実行の情報が変更された' "$input" '実行の ID が確認の途中で替わった'
done
write_stop_task_env "$stop_task" "$stop_task_env"
set_comments '[]'
printf '[%s]\n' "$leader_event" >"$timeline_file"
stop_env=("MULTICA_TASK_ENV_FILE=$stop_task_env" "FAKE_TIMELINE_FILE=$timeline_file"
	"FAKE_CHANGE_AT=issue timeline" "FAKE_NEW_ENV_FILE=$test_dir/next-task-env.json")
expect_stop_block 'no_action を読んだあとで ID が変更された' "$input" '実行の ID が確認の途中で替わった'
[[ ! -e $no_action_log ]]
echo 'PASS Stop: 最後の CLI 呼び出しのあとに実行の ID を確認する'

rollout_file() {
	rl_path "$(printf '%s' "$1" | cksum | cut -d ' ' -f 1)"
}
codex_case() {
	reset_stop
	set_comments "$own_comment"
	stop_env=(CODEX_HOME="$codex_home")
	rm -f "$unread_log"
}
unread_rollout() {
	local file
	file=$(rollout_file "$1")
	cat >"$file"
	expect_unread "$1" "$2" "$(codex_input "$file" "${3:-t1}")"
}
clear_rollout() {
	local file
	file=$(rollout_file "$1")
	cat >"$file"
	expect_nothing_left "$1" "$(codex_input "$file" "${2:-t1}")"
}
leftover_rollout() {
	local file
	file=$(rollout_file "$1")
	cat >"$file"
	expect_stop_block "$1" "$(codex_input "$file" "${3:-t1}")" "$2"
	if [[ -s $test_dir/stop-err || -e $unread_log ]]; then stop_fail "標準エラー出力と記録は空のはず（$1）"; fi
}
reason_of() {
	jq -r '.reason' "$test_dir/stop-out"
}

codex_case
leftover_rollout '残る処理はセッション番号の昇順で理由に書く' 'Codex の実行中のコマンドのセッション 52968、74302' <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_noise)
$(rl_world false "$(rl_sessions 74302 52968)")
EOF
if [[ $(reason_of) != *'Codex の実行中のコマンドのセッション 52968、74302'* ]] || reason_of | grep -q 'SECRET'; then
	stop_fail '理由に番号だけを書き、作業の中身は書かないはず'
fi
expect_count 019a-x 1
codex_case
leftover_file=$(rollout_file '4 回目で終わらせる')
{ rl_meta; rl_start t1; rl_world false "$(rl_sessions 52968)"; } >"$leftover_file"
leftover_json=$(codex_input "$leftover_file")
expect_stop_block_counting '1 回目' "$leftover_json" '52968'
expect_count 019a-x 1
expect_stop_block_counting '2 回目' "$leftover_json" '52968'
expect_stop_block_counting '3 回目' "$leftover_json" '52968'
expect_count 019a-x 3
run_stop "$leftover_json"
if [[ $stop_rc -ne 0 || -s $test_dir/stop-out ]] || ! grep -q '^Stop のガード: .*上限.*52968' "$test_dir/stop-err"; then
	stop_fail '4 回目は終わらせ、警告に残る処理を書くはず'
fi
expect_count 019a-x none
if [[ -e $unread_log ]]; then stop_fail '読めた記録は、確認できなかった記録に残さないはず'; fi
echo 'PASS Stop（Codex）: 作業の記録で残る処理を数えて理由に番号だけを書き、4 回目で終わらせる'

codex_case
clear_rollout '走り終えた処理は数えない' <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 52968)")
$(rl_done t1 52968)
EOF
clear_rollout '一覧に出なかった処理は数えない' <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false '{}')
$(rl_done t1 77)
EOF
clear_rollout '前のターンだけの処理は数えない' <<EOF
$(rl_meta)
$(rl_start t0)
$(rl_world false "$(rl_sessions 111)")
$(rl_start t1)
EOF
clear_rollout '終わらせたあとに一覧へ戻っても数えない' <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 5)")
$(rl_done t1 5)
{"type":"compacted","payload":{}}
$(rl_world true "$(rl_sessions 5)")
EOF
clear_rollout '何も走っていない' <<EOF
$(rl_meta)
$(rl_start t1)
{"type":"turn_context","payload":{}}
{"type":"token_usage_record","payload":{}}
$(rl_world true '{}')
EOF
leftover_rollout '使用中のマークだけが変わっても終わらせない' '52968' <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 52968)")
$(rl_world false "$(rl_in_use=true rl_sessions 52968)")
EOF
leftover_rollout '前のターンの処理は数えず、このターンの処理だけを数える' 'セッション 222' <<EOF
$(rl_meta)
$(rl_start t0)
$(rl_world false "$(rl_sessions 111)")
$(rl_start t1)
$(rl_world false "$(rl_sessions 222)")
EOF
if [[ $(reason_of) == *111* ]]; then stop_fail '前のターンの処理は理由に書かないはず'; fi
leftover_rollout '一部だけ終わらせた' 'セッション 8' <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 8 9)")
$(rl_done t1 9)
EOF
if [[ $(reason_of) == *9* ]]; then stop_fail '終わった処理は理由に書かないはず'; fi
leftover_rollout '12 件は 10 件までと残りの件数を書く' 'セッション 1、2、3、4、5、6、7、8、9、10、ほか 2 件' <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 1 2 3 4 5 6 7 8 9 10 11 12)")
EOF
for version in 0.177.3 0.178.0-alpha.3; do
	leftover_rollout "バージョン ${version} の記録" '52968' <<EOF
$(rl_meta "$version")
$(rl_start t1)
$(rl_world false "$(rl_sessions 52968)")
EOF
done
leftover_rollout '終わっていない処理と、終わった処理と、前のターンの処理' 'セッション 31、32' <<EOF
$(rl_meta)
$(rl_start t0)
$(rl_world false "$(rl_sessions 30)")
$(rl_start t1)
$(rl_world false "$(rl_sessions 31 32 33)")
$(rl_done t1 33)
EOF
echo 'PASS Stop（Codex）: 走り終えた処理・一覧に出ない処理・前のターンの処理・使用中のマークの変化を、設計の数え方で判定する'

codex_case
clear_rollout 'command_sessions のない world_state に知らない欄があっても残りなし' <<EOF
$(rl_meta)
$(rl_start t1)
{"type":"world_state","payload":{"full":false,"state":{"bogus":1}}}
EOF
clear_rollout 'command_sessions の名前が替わっても残りなし' <<EOF
$(rl_meta)
$(rl_start t1)
{"type":"world_state","payload":{"full":false,"state":{"command_session":{"sessions":{},"omitted":0,"polling_unavailable":false}}}}
EOF
model_catalog_change='{"type":"world_state","payload":{"full":true,"state":{"model_catalog_change":{"revision":1}}}}'
clear_rollout 'model_catalog_change だけなら残りなし' <<EOF
$(rl_meta 0.177.3)
$(rl_start t1)
$model_catalog_change
EOF
leftover_rollout 'model_catalog_change があっても後の行から残る処理を数える' 'セッション 52968' <<EOF
$(rl_meta 0.177.3)
$(rl_start t1)
$model_catalog_change
$(rl_world false "$(rl_sessions 52968)")
EOF
clear_rollout 'model_catalog_change があっても処理が完了していれば残りなし' <<EOF
$(rl_meta 0.177.3)
$(rl_start t1)
$model_catalog_change
$(rl_world false "$(rl_sessions 52968)")
$(rl_done t1 52968)
EOF

running_diff=$(rl_command_sessions false "{\"sessions\":$(rl_sessions 52968)}")
leftover_rollout 'sessions だけの差分で開いた処理は数える' 'セッション 52968' <<EOF
$(rl_meta)
$(rl_start t1)
$running_diff
EOF
clear_rollout 'sessions だけの差分で開いた処理は完了の行で閉じる' <<EOF
$(rl_meta)
$(rl_start t1)
$running_diff
$(rl_done t1 52968)
EOF
clear_rollout '完了後に sessions だけの差分で外れた処理は数えない' <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 52968)")
$(rl_done t1 52968)
$(rl_command_sessions false '{"sessions":{"52968":null}}')
EOF
leftover_rollout '差分で omitted が 0、polling_unavailable が false でも残る処理を数える' 'セッション 52968' <<EOF
$(rl_meta)
$(rl_start t1)
$running_diff
$(rl_command_sessions false '{"omitted":0}')
$(rl_command_sessions false '{"polling_unavailable":false}')
EOF
leftover_rollout '3 欄がある完全な一覧でも開いていた処理を数える' 'セッション 52968' <<EOF
$(rl_meta)
$(rl_start t1)
$running_diff
$(rl_world true "$(rl_sessions 52968)")
EOF
echo 'PASS Stop（Codex）: 使う欄だけを読み、差分と完全な一覧から残る処理を判定する'

codex_case
set_run ''
printf 'not a rollout\n' >"$(rollout_file チャット)"
expect_stop_pass 'タスクのないチャットは記録を読まない' "$(codex_input "$(rollout_file チャット)")"
if [[ -s $test_dir/stop-err || -e $unread_log ]]; then stop_fail 'チャットでは標準エラー出力も記録も空のはず'; fi
codex_case
leftover_file=$(rollout_file '別の入力')
{ rl_meta; rl_start t1; rl_world false "$(rl_sessions 52968)"; } >"$leftover_file"
expect_stop_pass 'Claude の入力の形で、コメントがあれば通す' '{"session_id":"s1","transcript_path":"'"$leftover_file"'"}'
if [[ -s $test_dir/stop-err || -e $unread_log ]]; then stop_fail 'turn_id がなければ記録は読まないはず'; fi
echo 'PASS Stop（Codex）: turn_id のない入力とタスクのない実行では作業の記録を読まない'

codex_case
set_comments '[]'
{ rl_meta 0.179.0; } >"$(rollout_file コメントなしのバージョン違い)"
expect_stop_block 'コメントがなく記録も読めない' "$(codex_input "$(rollout_file コメントなしのバージョン違い)")" '最後のコメント'
if [[ $(reason_of) == *'Codex'* ]] || [[ $(cat "$test_dir/stop-err") != "$(unread_line version)" ]] ||
	! grep -Eq " $stop_task version\$" "$unread_log"; then
	stop_fail '読めない記録は理由に混ぜず、標準エラー出力と記録に残すはず'
fi
expect_count 019a-x 1
set_comments '[]'
leftover_file=$(rollout_file コメントなしのバージョン違いの残り)
{ rl_meta; rl_start t1; rl_world false "$(rl_sessions 52968)"; } >"$leftover_file"
expect_stop_block 'コメントがなく処理も残る' "$(codex_input "$leftover_file")" '最後のコメント'
if [[ $(reason_of) != *'セッション 52968'* ]]; then stop_fail 'コメントと残る処理の両方を理由に書くはず'; fi
echo 'PASS Stop（Codex）: コメントがあるときは読めない記録だけでは続けさせず、コメントがないときは理由に混ぜない'

codex_case
unread_rollout 'バージョン 0.166.0' version <<EOF
$(rl_meta 0.166.0)
$(rl_start t1)
EOF
for version in 0.175.0 0.179.0 0.174.1 0.177.4 0.178.0; do
	unread_rollout "バージョン ${version}" version <<EOF
$(rl_meta "$version")
$(rl_start t1)
EOF
done
unread_rollout 'バージョンが文字列でない' version <<'EOF'
{"type":"session_meta","payload":{"cli_version":174}}
{"type":"event_msg","payload":{"type":"task_started","turn_id":"t1"}}
EOF
unread_rollout '1 行目が session_meta でない' version <<EOF
$(rl_start t1)
$(rl_meta)
EOF
unread_rollout '空のファイル' version </dev/null
unread_rollout '2 行目に session_meta' format <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_meta)
EOF
unread_rollout 'world_state の名前が替わった' format <<'EOF'
{"type":"session_meta","payload":{"cli_version":"0.174.0"}}
{"type":"event_msg","payload":{"type":"task_started","turn_id":"t1"}}
{"type":"world_states","payload":{"full":false,"state":{}}}
EOF
full_sessions=$(rl_sessions 52968)
while read -r missing command_sessions; do
	unread_rollout "完全な一覧に ${missing} がない" format <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$full_sessions")
$(rl_command_sessions true "$command_sessions")
EOF
done <<EOF
sessions {"omitted":0,"polling_unavailable":false}
omitted {"sessions":$full_sessions,"polling_unavailable":false}
polling_unavailable {"sessions":$full_sessions,"omitted":0}
EOF
while read -r field command_sessions; do
	unread_rollout "command_sessions の ${field} が形に合わない" format <<EOF
$(rl_meta)
$(rl_start t1)
$running_diff
$(rl_command_sessions false "$command_sessions")
EOF
done <<'EOF'
future_field {"future_field":0}
omitted {"omitted":-1}
omitted_type {"omitted":false}
polling_unavailable {"polling_unavailable":0}
EOF
unread_rollout 'item_completed の名前が替わった' format <<'EOF'
{"type":"session_meta","payload":{"cli_version":"0.174.0"}}
{"type":"event_msg","payload":{"type":"task_started","turn_id":"t1"}}
{"type":"event_msg","payload":{"type":"item_done","turn_id":"t1"}}
EOF
unread_rollout 'CommandExecution の名前が替わった' format <<'EOF'
{"type":"session_meta","payload":{"cli_version":"0.174.0"}}
{"type":"event_msg","payload":{"type":"task_started","turn_id":"t1"}}
{"type":"event_msg","payload":{"type":"item_completed","turn_id":"t1","item":{"type":"CommandRun","process_id":"1"}}}
EOF
unread_rollout '知らない種類の行' format <<'EOF'
{"type":"session_meta","payload":{"cli_version":"0.174.0"}}
{"type":"event_msg","payload":{"type":"task_started","turn_id":"t1"}}
{"type":"brand_new","payload":{}}
EOF
unread_rollout '開いている処理が Exited になる' format <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 5)")
$(rl_world false '{"5":{"session_id":5,"status":"Exited","in_use":false}}')
EOF
unread_rollout '開いている処理が null になる' format <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 5)")
$(rl_world false '{"5":null}')
EOF
unread_rollout 'full の一覧に初めて出る Running' format <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world true "$(rl_sessions 5)")
EOF
unread_rollout '番号が整数でない' format <<'EOF'
{"type":"session_meta","payload":{"cli_version":"0.174.0"}}
{"type":"event_msg","payload":{"type":"task_started","turn_id":"t1"}}
{"type":"world_state","payload":{"full":false,"state":{"command_sessions":{"sessions":{"abc":{"session_id":1,"status":"Running","in_use":false}},"omitted":0,"polling_unavailable":false}}}}
EOF
file=$(rollout_file '最後の行に改行がない')
{ rl_meta; rl_start t1; printf '%s' "$(rl_world false "$(rl_sessions 5)")"; } >"$file"
expect_unread '最後の行に改行がない' format "$(codex_input "$file")"
unread_rollout 'このターンの開始がない' turn <<EOF
$(rl_meta)
$(rl_start t0)
$(rl_world false "$(rl_sessions 5)")
EOF
unread_rollout '開始が 1 つもない' turn <<EOF
$(rl_meta)
$(rl_world false "$(rl_sessions 5)")
EOF
unread_rollout '一覧が省かれている' omitted <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 5)" 1)
EOF
unread_rollout '一覧が引けない' omitted <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_world false "$(rl_sessions 5)" 0 true)
EOF
unread_rollout 'omitted だけの差分で一覧が省かれる' omitted <<EOF
$(rl_meta)
$(rl_start t1)
$running_diff
$(rl_command_sessions false '{"omitted":1}')
EOF
unread_rollout 'omitted が 1 になったあと差分で省かれても、その値を引き継ぐ' omitted <<EOF
$(rl_meta)
$(rl_start t1)
$(rl_command_sessions false '{"omitted":1}')
$running_diff
EOF
unread_rollout 'polling_unavailable だけの差分で一覧が引けなくなる' omitted <<EOF
$(rl_meta)
$(rl_start t1)
$running_diff
$(rl_command_sessions false '{"polling_unavailable":true}')
EOF
echo 'PASS Stop（Codex）: バージョン・形・ターン・省かれた一覧を読めない記録として、種類ごとに標準エラー出力と記録の 1 行ずつを残して通す'

codex_case
file=$(rollout_file 大きすぎる)
dd if=/dev/null of="$file" bs=1 count=0 seek=67108865 2>/dev/null
expect_unread '64 MiB を超える記録' size "$(codex_input "$file")"
file=$(rollout_file 読める記録)
{ rl_meta; rl_start t1; rl_world false "$(rl_sessions 52968)"; } >"$file"
cp "$file" "$codex_home/rollout-outside.jsonl"
expect_unread 'sessions の外の記録（実在する）' path "$(codex_input "$codex_home/rollout-outside.jsonl")"
mkdir -p "$test_dir/other-home/sessions/2026/11/26"
cp "$file" "$test_dir/other-home/sessions/2026/11/26/rollout-other.jsonl"
expect_unread 'CODEX_HOME の外の記録' path "$(codex_input "$test_dir/other-home/sessions/2026/11/26/rollout-other.jsonl")"
expect_unread '記録の名前が rollout-*.jsonl でない' path "$(codex_input "$rollout_dir/notes.jsonl")"
expect_unread '..を含む記録のパス' path "$(codex_input "$rollout_dir/../26/$(basename "$file")")"
expect_unread '相対パス' path "$(codex_input "sessions/2026/11/26/$(basename "$file")")"
expect_unread '空のパス' path "$(codex_input '')"
expect_unread '記録が存在しない' path "$(codex_input "$rollout_dir/rollout-none.jsonl")"
ln -sf "$file" "$rollout_dir/rollout-link.jsonl"
expect_unread '記録が symlink' path "$(codex_input "$rollout_dir/rollout-link.jsonl")"
mkdir -p "$test_dir/elsewhere/26"
cp "$file" "$test_dir/elsewhere/26/rollout-moved.jsonl"
mkdir -p "$codex_home/sessions/2027"
ln -sfn "$test_dir/elsewhere" "$codex_home/sessions/2027/11"
expect_unread '途中のディレクトリが symlink' path "$(codex_input "$codex_home/sessions/2027/11/26/rollout-moved.jsonl")"
chmod 666 "$file"
expect_unread '記録が他の人に書ける' path "$(codex_input "$file")"
chmod 644 "$file"
chmod 777 "$rollout_dir"
expect_unread '置き場が他の人に書ける' path "$(codex_input "$file")"
chmod 755 "$rollout_dir"
expect_stop_block '権限を戻せば読める' "$(codex_input "$file")" '52968'
mkdir -p "$test_dir/wide-home/sessions/2026/11/26"
cp "$file" "$test_dir/wide-home/sessions/2026/11/26/rollout-wide.jsonl"
chmod 777 "$test_dir/wide-home"
ln -sfn "$test_dir/wide-home" "$test_dir/wide-link"
stop_env=(CODEX_HOME="$test_dir/wide-link")
expect_unread 'symlink 先の CODEX_HOME が他の人に書ける' path "$(codex_input "$test_dir/wide-home/sessions/2026/11/26/rollout-wide.jsonl")"
chmod 755 "$test_dir/wide-home"
stop_env=(CODEX_HOME="$codex_home")
echo 'PASS Stop（Codex）: 大きすぎる記録・sessions の外・symlink・他の人が書ける記録と置き場を、種類 size と path として残す'

codex_case
home_real=$(cd "$codex_home" && pwd -P)
ln -sfn "$home_real" "$test_dir/codex-link"
stop_env=(CODEX_HOME="$test_dir/codex-link")
file=$(rollout_file リンクの下)
{ rl_meta; rl_start t1; rl_world false "$(rl_sessions 52968)"; } >"$file"
expect_stop_block 'CODEX_HOME が symlink で、実体のパスの記録' "$(codex_input "$file")" '52968'
expect_stop_block 'CODEX_HOME が symlink で、symlink のパスの記録' "$(codex_input "$test_dir/codex-link/sessions/2026/11/26/$(basename "$file")")" '52968'
echo 'PASS Stop（Codex）: CODEX_HOME が symlink でも、他の人に書けなければ両方のパスで記録を読む'

cat >"$test_dir/stop_scenarios.py" <<'PY'
import importlib.machinery
import importlib.util
import io
import json
import os
import signal
import stat
import subprocess
import sys
import tempfile
import time as real_time
import types
from unittest import mock

sys.dont_write_bytecode = True
guard, work = sys.argv[1], sys.argv[2]
signal.alarm(150)
REAL_FORK = os.fork
REAL_WAITPID = os.waitpid
REAL_OPEN = os.open
REAL_REALPATH = os.path.realpath
REAL_PIPE = os.pipe


def check(ok, message):
    if not ok:
        sys.stderr.write("FAIL Stop（Codex）: %s\n" % message)
        sys.exit(1)


def load():
    loader = importlib.machinery.SourceFileLoader("stop_guard", guard)
    spec = importlib.util.spec_from_loader("stop_guard", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


class Clock:
    def __init__(self, step=0.0, on_sleep=None):
        self.now = 1000.0
        self.step = step
        self.calls = 0
        self.on_sleep = on_sleep

    def monotonic(self):
        value = self.now + self.step * self.calls
        self.calls += 1
        return value

    def sleep(self, seconds):
        if self.on_sleep:
            self.on_sleep(self, seconds)
        else:
            real_time.sleep(seconds)

    def namespace(self):
        return types.SimpleNamespace(monotonic=self.monotonic, sleep=self.sleep,
                                     strftime=real_time.strftime, gmtime=real_time.gmtime)


TASKS = [{"id": "run-1", "issue_id": "issue-1", "status": "running", "started_at": "2026-11-26T09:00:00Z"}]
OWN = [{"id": "c1", "source_task_id": "run-1", "created_at": "2026-11-26T09:05:00Z"}]
META = {"type": "session_meta", "payload": {"cli_version": "0.174.0"}}
START = {"type": "event_msg", "payload": {"type": "task_started", "turn_id": "t1"}}


def world(*keys):
    sessions = {str(k): {"session_id": k, "status": "Running", "in_use": False} for k in keys}
    return {"type": "world_state", "payload": {"full": False, "state": {
        "command_sessions": {"sessions": sessions, "omitted": 0, "polling_unavailable": False}}}}


def write_rollout(path, *lines):
    with open(path, "w") as f:
        for line in lines:
            f.write(json.dumps(line) + "\n")


def stop_input(path):
    return json.dumps({"session_id": "019a-x", "turn_id": "t1", "transcript_path": path, "stop_hook_active": False})


def unread_line(kind):
    return "Stop のガード: Codex の作業の記録を確認できず、残った処理を確認しませんでした（%s）\n" % kind


class Case:
    def __init__(self, name):
        self.dir = tempfile.mkdtemp(prefix=name + "-", dir=work)
        self.state = os.path.join(self.dir, "state")
        self.home = os.path.join(self.dir, "codex-home")
        self.rollout = os.path.join(self.home, "sessions/2026/11/26/rollout-x.jsonl")
        os.makedirs(os.path.dirname(self.rollout))
        self.module = load()
        os.environ.update(MULTICA_TASK_ID="run-1", MULTICA_AGENT_ID="agent-1",
                          SQUAD_KIT_STATE_DIR=self.state, CODEX_HOME=self.home)
        os.environ.pop("MULTICA_TASK_ENV_FILE", None)

    def log(self):
        path = os.path.join(self.state, "stop-codex-unread.log")
        if not os.path.exists(path):
            return []
        with open(path) as f:
            return f.read().splitlines()


def fake_cli(comments, steps=None):
    calls = []

    def run(args, **kwargs):
        calls.append((args[2], kwargs.get("timeout")))
        if steps:
            steps(len(calls), args, kwargs)
        if args[2] == "tasks":
            payload = TASKS
        elif args[2] == "comment":
            payload = comments
        else:
            payload = []
        return subprocess.CompletedProcess([], 0, json.dumps(payload).encode(), b"")
    return run, calls


def run_main(module, text, cli):
    out, err = io.StringIO(), io.StringIO()
    stdin = types.SimpleNamespace(buffer=io.BytesIO(text.encode()))
    with mock.patch.object(module.subprocess, "run", cli), mock.patch.object(sys, "stdin", stdin), \
            mock.patch.object(sys, "stdout", out), mock.patch.object(sys, "stderr", err):
        rc = module.main()
    return rc, out.getvalue(), err.getvalue()


forked = []


def forking():
    pid = REAL_FORK()
    if pid:
        forked.append(pid)
    return pid


def reap_all():
    while forked:
        pid = forked.pop()
        try:
            REAL_WAITPID(pid, 0)
        except ChildProcessError:
            pass


def killed(status):
    return status is None or (os.WIFSIGNALED(status) and os.WTERMSIG(status) == signal.SIGKILL)


case = Case("deadline-a")
module = case.module
clock = Clock()
module.time = clock.namespace()


def read_two_seconds(stop_input, deadline):
    clock.now += 2
    return []


def slow_calls(number, args, kwargs):
    if number <= 2:
        clock.now += 59.5
    else:
        raise subprocess.TimeoutExpired(args, kwargs["timeout"])


cli, calls = fake_cli([], slow_calls)
with mock.patch.object(module, "codex_leftovers", read_two_seconds):
    rc, out, err = run_main(module, stop_input("/none"), cli)
reason = json.loads(out)["reason"] if out else ""
check([c[1] for c in calls] == [60, 60, 59], "締め切りまでの残りで CLI の秒数を縮めるはず: %r" % (calls,))
check("59 秒" in reason, "Codex の読み取りで 2 秒使ったあと、3 回目の CLI は 59 秒で切るはず: %s" % reason)

case = Case("deadline-b")
module = case.module
clock = Clock()
module.time = clock.namespace()


def long_calls(number, args, kwargs):
    clock.now += 59.5 if number == 1 else 118


cli, calls = fake_cli([], long_calls)
with mock.patch.object(module, "codex_leftovers", read_two_seconds):
    rc, out, err = run_main(module, stop_input("/none"), cli)
reason = json.loads(out)["reason"] if out else ""
check(len(calls) == 2, "締め切りまで 1 秒を切ったら CLI を呼ばないはず: %r" % (calls,))
check("Stop の締め切り（180 秒）までに" in reason, "締め切りの理由を書くはず: %s" % reason)

case = Case("read-hangs")
module = case.module
module.time = Clock(step=10).namespace()
write_rollout(case.rollout, META, START, world(5))
cli, calls = fake_cli(OWN)
with mock.patch.object(os, "fork", forking), mock.patch.object(module, "scan_rollout", lambda *a: signal.pause()), \
        mock.patch.object(module, "wait_readable", lambda fd, seconds: False):
    rc, out, err = run_main(module, stop_input(case.rollout), cli)
check(rc == 0 and out == "", "読み取りが返らなくても、コメントがあれば続けさせずに通すはず: %r %r" % (rc, out))
check(err == unread_line("time"), "標準エラー出力は種類 time の固定の 1 行のはず: %r" % err)
check(len(case.log()) == 1 and case.log()[0].endswith(" run-1 time"), "記録に種類 time の 1 行のはず: %r" % case.log())
check(len(forked) == 1, "子は 1 つのはず")
pid = forked.pop()
try:
    status = REAL_WAITPID(pid, 0)[1]
except ChildProcessError:
    status = None
check(killed(status), "返らない子は SIGKILL で終わらせるはず: %r" % (status,))

case = Case("waitpid-stuck")
module = case.module
module.time = Clock(on_sleep=lambda c, s: setattr(c, "now", c.now + 10)).namespace()
write_rollout(case.rollout, META, START, world(5))
cli, calls = fake_cli(OWN)
with mock.patch.object(os, "fork", forking), mock.patch.object(os, "waitpid", lambda pid, flags: (0, 0)), \
        mock.patch.object(module, "scan_reply", lambda stop_input: b'{"keys":[5]}'):
    rc, out, err = run_main(module, stop_input(case.rollout), cli)
check(rc == 0 and out == "" and err == unread_line("time"), "終わりを回収できなければ time で通すはず: %r %r %r" % (rc, out, err))
check(len(case.log()) == 1 and case.log()[0].endswith(" run-1 time"), "記録に種類 time の 1 行のはず: %r" % case.log())
reap_all()

case = Case("child-fds")
module = case.module
module.time = Clock().namespace()
report_path = os.path.join(case.dir, "child-report.json")


def probe(stop_input):
    null = os.stat("/dev/null")
    report = {"stdio": True, "pipe": stat.S_ISFIFO(os.fstat(3).st_mode), "open": []}
    for fd in (0, 1, 2):
        info = os.fstat(fd)
        report["stdio"] = report["stdio"] and stat.S_ISCHR(info.st_mode) and info.st_rdev == null.st_rdev
    for fd in range(4, 256):
        try:
            os.fstat(fd)
        except OSError:
            continue
        report["open"].append(fd)
    with open(report_path, "w") as f:
        json.dump(report, f)
    return b'{"keys":[]}'


extras = [REAL_OPEN(os.devnull, os.O_RDONLY) for _ in range(5)]
cli, calls = fake_cli(OWN)
with mock.patch.object(os, "fork", forking), mock.patch.object(module, "scan_reply", probe):
    rc, out, err = run_main(module, stop_input(case.rollout), cli)
reap_all()
check(rc == 0 and out == "" and err == "" and case.log() == [], "残る処理がなければ何も出さないはず: %r %r %r" % (rc, out, err))
check(len([fd for fd in extras if fd > 3]) >= 3, "確認用に開いた fd は 4 以上があるはず")
for fd in extras:
    os.close(fd)
with open(report_path) as f:
    report = json.load(f)
check(report == {"stdio": True, "pipe": True, "open": []}, "子は fd 0〜2 を /dev/null にし、fd 3 以外の 4 以上を閉じているはず: %r" % report)

case = Case("table")
module = case.module
module.time = Clock().namespace()
LONG = b" " * 65537 + b'{"keys":[]}'
TABLE = [
    (b'{"keys":[]}', []),
    (b'{"keys":[0,2,9999999999]}', [0, 2, 9999999999]),
    (b'{"kind":"path"}', "path"),
    (b'{"kind":"size"}', "size"),
    (b'{"kind":"version"}', "version"),
    (b'{"kind":"format"}', "format"),
    (b'{"kind":"turn"}', "turn"),
    (b'{"kind":"omitted"}', "omitted"),
    (b"", "child"),
    (b"not json", "child"),
    (b"\xff\xfe", "child"),
    (b"[]", "child"),
    (b'"x"', "child"),
    (b"{}", "child"),
    (b'{"keys":[1],"kind":"path"}', "child"),
    (b'{"keys":[2,1]}', "child"),
    (b'{"keys":[1,1]}', "child"),
    (b'{"keys":[-1]}', "child"),
    (b'{"keys":[10000000000]}', "child"),
    (b'{"keys":["1"]}', "child"),
    (b'{"keys":[true]}', "child"),
    (b'{"keys":[1.0]}', "child"),
    (b'{"keys":"1"}', "child"),
    (b'{"kind":"time"}', "child"),
    (b'{"kind":"child"}', "child"),
    (b'{"kind":"bogus"}', "child"),
    (b'{"kind":1}', "child"),
    (LONG, "child"),
]
for data, expected in TABLE:
    with mock.patch.object(os, "fork", forking), mock.patch.object(module, "scan_reply", lambda s, d=data: d):
        got = module.codex_leftovers({"turn_id": "t1"}, module.time.monotonic() + 180)
    reap_all()
    check(got == expected, "子の返事 %r は %r になるはず（実際 %r）" % (data[:40], expected, got))


def crash(stop_input):
    raise RuntimeError("x")


def self_kill(stop_input):
    os.kill(os.getpid(), signal.SIGKILL)


for name, function in (("例外", crash), ("シグナル", self_kill)):
    with mock.patch.object(os, "fork", forking), mock.patch.object(module, "scan_reply", function):
        got = module.codex_leftovers({"turn_id": "t1"}, module.time.monotonic() + 180)
    reap_all()
    check(got == "child", "子が%sで終われば child になるはず（実際 %r）" % (name, got))

made = []


def recording_pipe():
    fds = REAL_PIPE()
    made.extend(fds)
    return fds


with mock.patch.object(os, "pipe", recording_pipe), mock.patch.object(os, "fork", side_effect=OSError):
    got = module.codex_leftovers({"turn_id": "t1"}, module.time.monotonic() + 180)
check(got == "child", "fork に失敗したら child になるはず（実際 %r）" % (got,))
for fd in made:
    try:
        os.fstat(fd)
    except OSError:
        continue
    check(False, "fork に失敗したら pipe の両端を閉じるはず")
with mock.patch.object(os, "pipe", side_effect=OSError):
    got = module.codex_leftovers({"turn_id": "t1"}, module.time.monotonic() + 180)
check(got == "child", "pipe に失敗したら child になるはず（実際 %r）" % (got,))
for name, target, attribute in (("wait_readable", module, "wait_readable"), ("os.read", os, "read"), ("os.waitpid", os, "waitpid")):
    with mock.patch.object(os, "fork", forking), mock.patch.object(target, attribute, side_effect=OSError):
        got = module.codex_leftovers({"turn_id": "t1"}, module.time.monotonic() + 180)
    reap_all()
    check(got == "child", "%s が OSError なら child になるはず（実際 %r）" % (name, got))


def swap_case(name):
    case = Case(name)
    for side, key in (("a", 111), ("b", 222)):
        home = os.path.join(case.dir, "home-" + side)
        path = os.path.join(home, "sessions/2026/11/26/rollout-s.jsonl")
        os.makedirs(os.path.dirname(path))
        write_rollout(path, META, START, world(key))
    case.link = os.path.join(case.dir, "link")
    case.real_a = REAL_REALPATH(os.path.join(case.dir, "home-a"))
    case.point = lambda side: retarget(case, side)
    case.point("a")
    case.module.time = Clock().namespace()
    return case


def retarget(case, side):
    temp = case.link + ".tmp"
    if os.path.lexists(temp):
        os.remove(temp)
    os.symlink(os.path.join(case.dir, "home-" + side), temp)
    os.replace(temp, case.link)


swap = swap_case("swap")
module = swap.module
link_path = swap.link + "/sessions/2026/11/26/rollout-s.jsonl"
real_path = swap.real_a + "/sessions/2026/11/26/rollout-s.jsonl"
check(module.scan_rollout(link_path, swap.link, "t1") == [111], "retarget なしなら記録を読むはず")
check(module.scan_rollout(real_path, swap.link, "t1") == [111], "実体のパスでも読むはず")


def once(trigger, action):
    state = {"done": False}

    def wrapper(*args, **kwargs):
        if not state["done"] and trigger(args, kwargs):
            state["done"] = True
            action()
        return REAL_OPEN(*args, **kwargs)
    return wrapper


def swap_main(path, comments):
    os.environ["CODEX_HOME"] = swap.link
    cli, _ = fake_cli(comments)
    return run_main(module, stop_input(path), cli)


def expect_swap_unread(rc, out, err, label):
    check(rc == 0 and out == "", "%s: コメントがあれば続けさせずに通すはず: %r %r" % (label, rc, out))
    check(err == unread_line("path"), "%s: 標準エラー出力は種類 path の固定の 1 行のはず: %r" % (label, err))
    logged = [line for line in swap.log() if line.endswith(" run-1 path")]
    check(len(logged) == 1, "%s: 記録に種類 path の 1 行が増えるはず: %r" % (label, swap.log()))
    os.remove(os.path.join(swap.state, "stop-codex-unread.log"))


def expect_swap_block(rc, out, err, key, label):
    check(rc == 0 and err == "", "%s: 標準エラー出力は空のはず: %r %r" % (label, rc, err))
    reason = json.loads(out)["reason"] if out else ""
    check("セッション %d" % key in reason, "%s: 理由に %d があるはず: %s" % (label, key, reason))
    check(swap.log() == [], "%s: 読めなかった記録は残らないはず: %r" % (label, swap.log()))


swap.point("a")
with mock.patch.object(os, "open", once(lambda a, k: a[0] == swap.link, lambda: swap.point("b"))):
    got = module.scan_rollout(real_path, swap.link, "t1")
check(got == "path", "開く前に CODEX_HOME が別の置き場へ替わり、パスが元の実体なら path のはず（実際 %r）" % (got,))
swap.point("a")
with mock.patch.object(os, "open", once(lambda a, k: a[0] == swap.link, lambda: swap.point("b"))):
    expect_swap_unread(*swap_main(real_path, OWN), "開く前に替わり、パスが元の実体")
swap.point("a")
with mock.patch.object(os, "open", once(lambda a, k: a[0] == swap.link, lambda: swap.point("b"))):
    got = module.scan_rollout(link_path, swap.link, "t1")
check(got == [222], "開く前に替わったなら、替わった先を一貫して読むはず（実際 %r）" % (got,))
swap.point("a")
with mock.patch.object(os, "open", once(lambda a, k: a[0] == swap.link, lambda: swap.point("b"))):
    expect_swap_block(*swap_main(link_path, OWN), 222, "開く前に替わり、パスがリンク")


def realpath_after_open(path):
    swap.point("b")
    return REAL_REALPATH(path)


swap.point("a")
with mock.patch.object(os.path, "realpath", realpath_after_open):
    got = module.scan_rollout(link_path, swap.link, "t1")
check(got == "path", "開いたあと、照合の前に替わったら path のはず（実際 %r）" % (got,))
swap.point("a")
with mock.patch.object(os.path, "realpath", realpath_after_open):
    expect_swap_unread(*swap_main(link_path, OWN), "開いたあと、照合の前に替わる")
swap.point("a")
with mock.patch.object(os, "open", once(lambda a, k: a[0] == "sessions" and "dir_fd" in k, lambda: swap.point("b"))):
    got = module.scan_rollout(link_path, swap.link, "t1")
check(got == [111], "照合のあとに替わっても、開いた置き場の記録を読むはず（実際 %r）" % (got,))
swap.point("a")
with mock.patch.object(os, "open", once(lambda a, k: a[0] == "sessions" and "dir_fd" in k, lambda: swap.point("b"))):
    expect_swap_block(*swap_main(link_path, OWN), 111, "照合のあとに替わる")
swap.point("a")
case = Case("stuck-child")
stuck, pid_file = sys.argv[3], os.path.join(case.dir, "child.pid")
write_rollout(case.rollout, META, START, world(5))
proc = subprocess.Popen([sys.executable, "-I", stuck, guard, pid_file], stdin=subprocess.PIPE,
                        stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=dict(os.environ))
child_pid = None
try:
    try:
        out, err = proc.communicate(stop_input(case.rollout).encode(), timeout=60)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.communicate()
        check(False, "終わらない子が標準出力か標準エラー出力を握っていて、Stop の呼び出し側に EOF が届かない")
    check(os.path.exists(pid_file), "子の PID が記録されていない")
    with open(pid_file) as f:
        child_pid = int(f.read())
    os.kill(child_pid, 0)
    check(out == b"", "コメントがあれば標準出力は空のはず: %r" % out)
    check(err.decode() == unread_line("time"), "標準エラー出力は種類 time の固定の 1 行のはず: %r" % err)
    check(len(case.log()) == 1 and case.log()[0].endswith(" run-1 time"), "記録に種類 time の 1 行のはず: %r" % case.log())
finally:
    if child_pid is not None:
        try:
            os.kill(child_pid, signal.SIGKILL)
        except OSError:
            pass
print("PASS python scenarios")
PY
cat >"$test_dir/stuck_main.py" <<'PY'
import importlib.machinery
import importlib.util
import json
import os
import signal
import subprocess
import sys
import time as real_time
import types
from unittest import mock

sys.dont_write_bytecode = True
guard, pid_file = sys.argv[1], sys.argv[2]
loader = importlib.machinery.SourceFileLoader("stop_guard", guard)
spec = importlib.util.spec_from_loader("stop_guard", loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
ticks = [0]


def monotonic():
    value = 1000.0 + 10 * ticks[0]
    ticks[0] += 1
    return value


module.time = types.SimpleNamespace(monotonic=monotonic, sleep=real_time.sleep,
                                    strftime=real_time.strftime, gmtime=real_time.gmtime)
real_fork = os.fork


def fork():
    pid = real_fork()
    if pid:
        with open(pid_file, "w") as f:
            f.write(str(pid))
    return pid


def cli(args, **kwargs):
    if args[2] == "tasks":
        payload = [{"id": "run-1", "issue_id": "issue-1", "status": "running", "started_at": "2026-11-26T09:00:00Z"}]
    elif args[2] == "comment":
        payload = [{"id": "c1", "source_task_id": "run-1", "created_at": "2026-11-26T09:05:00Z"}]
    else:
        payload = []
    return subprocess.CompletedProcess([], 0, json.dumps(payload).encode(), b"")


with mock.patch.object(os, "fork", fork), mock.patch.object(os, "kill", lambda *a: None), \
        mock.patch.object(module, "scan_rollout", lambda *a: signal.pause()), \
        mock.patch.object(module.subprocess, "run", cli):
    status = module.main()
sys.stdout.flush()
sys.stderr.flush()
os._exit(status)
PY
python3 -I "$test_dir/stop_scenarios.py" "$stop_hook" "$test_dir" "$test_dir/stuck_main.py"
echo 'PASS Stop（Codex）: 締め切り・返らない読み取り・終わりを回収できない子・子の fd・子の返事の表・置き場の差し替え・終わらない子を確認する'

echo 'PASS guard-hook: PreToolUse と Stop のスクリプトの確認'
