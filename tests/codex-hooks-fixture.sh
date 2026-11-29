# フックの応答を差し替える Codex スタブを用意する。
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/tmp"
test_dir=$(mktemp -d "$root/tmp/codex-hooks-test.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
mkdir -p "$test_dir/bin" "$test_dir/home"
cp "$root/tests/codex-hooks-stub.py" "$test_dir/codex-hooks-stub.py"
cat >"$test_dir/bin/codex" <<STUB
#!/usr/bin/env bash
exec python3 "$test_dir/codex-hooks-stub.py" "$test_dir" "\$@"
STUB
chmod +x "$test_dir/bin/codex"
export PATH="$test_dir/bin:$PATH"
source "$root/lib/project.sh"
