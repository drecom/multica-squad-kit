#!/usr/bin/env bash
# 形式検証の確認を 1 つのコマンドで流す。設計は docs/formal-review-round.md。
# 終了コード: 0 = 期待どおり、1 = 期待と違う、3 = 道具（Java・jar・sha256）を使えない
set -euo pipefail
cd "$(dirname "$0")/.."

# 固定する TLC。バージョンを変えるときは、sha256 も同じ Release の tla2tools.jar から取り直す
TLA_VERSION=v1.7.4
TLA_SHA256=936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88
TLA_URL="https://github.com/tlaplus/tlaplus/releases/download/${TLA_VERSION}/tla2tools.jar"
# この TLC の Release が求める Java の最小のバージョン
JAVA_MIN=11

WORK=tmp/formal
SPEC_DIR=formal/review-round

tool_fail() {
	echo "FAIL tool: $*" >&2
	exit 3
}

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | cut -d' ' -f1
	else
		tool_fail 'sha256 を計算する道具（sha256sum か shasum）がありません'
	fi
}

check_java() {
	command -v java >/dev/null 2>&1 || tool_fail "Java がありません（${JAVA_MIN} 以上が必要です）"
	local line version major
	line=$(java -version 2>&1 | head -n 1) || true
	version=$(printf '%s\n' "$line" | sed -n 's/.*version "\([^"]*\)".*/\1/p')
	[[ -n $version ]] || tool_fail "Java のバージョンを読めません: ${line}"
	major=${version%%.*}
	[[ $major == 1 ]] && major=$(printf '%s\n' "$version" | cut -d. -f2)
	[[ $major =~ ^[0-9]+$ ]] || tool_fail "Java のバージョンを読めません: ${version}"
	((major >= JAVA_MIN)) || tool_fail "Java ${version} は古いです（${JAVA_MIN} 以上が必要です）"
}

# jar のパスを JAR に入れる。使えなければ終了 3
resolve_jar() {
	local actual part
	if [[ -n ${SQUAD_KIT_TLA2TOOLS:-} ]]; then
		[[ -f $SQUAD_KIT_TLA2TOOLS ]] || tool_fail "SQUAD_KIT_TLA2TOOLS のファイルがありません: ${SQUAD_KIT_TLA2TOOLS}"
		actual=$(sha256_of "$SQUAD_KIT_TLA2TOOLS")
		[[ $actual == "$TLA_SHA256" ]] || tool_fail "SQUAD_KIT_TLA2TOOLS の sha256 が固定の値と合いません（期待 ${TLA_SHA256}、実際 ${actual}）"
		JAR=$SQUAD_KIT_TLA2TOOLS
		return
	fi
	mkdir -p "$WORK"
	JAR=$WORK/tla2tools.jar
	if [[ -f $JAR ]]; then
		actual=$(sha256_of "$JAR")
		if [[ $actual == "$TLA_SHA256" ]]; then
			return
		fi
		rm -f "$JAR"
		tool_fail "tmp/formal の jar の sha256 が固定の値と合わないので消しました（期待 ${TLA_SHA256}、実際 ${actual}）。もう一度流すと取得し直します"
	fi
	command -v curl >/dev/null 2>&1 || tool_fail 'jar の取得に curl が要りますが、ありません'
	part=$JAR.part.$$
	echo "tla2tools.jar ${TLA_VERSION} を取得します: ${TLA_URL}"
	if ! curl -fsSL --retry 2 --max-time 300 -o "$part" "$TLA_URL"; then
		rm -f "$part"
		tool_fail "jar を取得できません: ${TLA_URL}"
	fi
	actual=$(sha256_of "$part")
	if [[ $actual != "$TLA_SHA256" ]]; then
		rm -f "$part"
		tool_fail "取得した jar の sha256 が固定の値と合いません（期待 ${TLA_SHA256}、実際 ${actual}）"
	fi
	mv "$part" "$JAR"
}

# run_tlc <名前> <仕様の名前> <設定の名前>: <設定>.cfg で TLC を流し、出力を $WORK/<名前>.out に残す
# TLC の終了コードを TLC_RC に、出力の要点を TLC_SUMMARY に入れる
run_tlc() {
	local name=$1 spec=$2 cfg=$3 out=$WORK/$1.out
	rm -rf "$WORK/states-$name"
	TLC_RC=0
	# 幅優先・ワーカー 1 つで、反例が毎回同じになるようにする
	java -XX:+UseParallelGC -cp "$JAR" tlc2.TLC -workers 1 -nowarning \
		-metadir "$WORK/states-$name" -config "$SPEC_DIR/$cfg.cfg" "$SPEC_DIR/$spec.tla" >"$out" 2>&1 </dev/null || TLC_RC=$?
	TLC_SUMMARY=$(grep -E 'states generated' "$out" | tail -n 1 || true)
}

check_java
resolve_jar
tla_info=$(unzip -p "$JAR" META-INF/MANIFEST.MF 2>/dev/null | sed -n 's/^X-Git-Tag: //p' | tr -d '\r' || true)
echo "OK tool: Java 確認済み、tla2tools.jar ${tla_info:-${TLA_VERSION}}（sha256 一致）"

# 設定ごとに TLC を流し、結果を expected.tsv の期待と照合する。
# 結果は「通る」（不変条件が最後まで守られた）か「落ちる」（不変条件 NextWrittenAtMostOnce が破れた）。
# それ以外（仕様の誤りなど）は、期待と合わないものとして扱う。
EXPECTED=$SPEC_DIR/expected.tsv
[[ -f $EXPECTED ]] || { echo "FAIL: ${EXPECTED} がありません" >&2; exit 1; }
mismatch=0
checked=0
while IFS=$'\t' read -r cfg label expect; do
	[[ $cfg != 設定 && -n $cfg ]] || continue
	run_tlc "$cfg" ReviewRound "$cfg"
	if [[ $TLC_RC -eq 0 ]] && grep -q 'Model checking completed. No error has been found.' "$WORK/$cfg.out"; then
		actual=通る
	elif [[ $TLC_RC -eq 12 ]] && grep -q 'Invariant NextWrittenAtMostOnce is violated.' "$WORK/$cfg.out"; then
		actual=落ちる
	else
		actual=想定外
	fi
	checked=$((checked + 1))
	if [[ $actual == "$expect" ]]; then
		echo "PASS ${label}: ${actual}（期待どおり。${TLC_SUMMARY}）"
	else
		mismatch=$((mismatch + 1))
		echo "FAIL ${label}: ${actual}（期待は ${expect}。終了コード ${TLC_RC}。出力: ${WORK}/${cfg}.out）" >&2
		if [[ $actual == 想定外 ]]; then
			tail -n 20 "$WORK/$cfg.out" >&2
		fi
	fi
done <"$EXPECTED"
if [[ $checked -eq 0 ]]; then
	echo "FAIL: ${EXPECTED} に設定がありません" >&2
	exit 1
fi
if [[ $mismatch -ne 0 ]]; then
	exit 1
fi
echo "OK: ${checked} 件の設定が、すべて期待と合いました"
