#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p tmp
test_dir=$(mktemp -d "$root/tmp/card.XXXXXX")
trap 'rm -rf -- "$test_dir"' EXIT
card="$root/common/monitor/squad-card"
proposal="$test_dir/choice.json"

cat >"$proposal" <<'JSON'
{
  "question": "どのコメントをカードにするか",
  "index": 1,
  "total": 1,
  "options": [
    {"name": "案 A", "content": "人間宛て", "merit": "判断しやすい", "demerit": "書く時間が増える"},
    {"name": "案 B", "content": "マージの依頼", "merit": "変更が少ない", "demerit": "問いは文字のまま"}
  ],
  "reason": "判断に使うため",
  "replies": ["推奨で", "案 B"]
}
JSON

cat >"$test_dir/action.json" <<'JSON'
{
  "question": "GitHub の認証が切れて、PR を更新できません",
  "action": "このホストで gh auth login をやり直す",
  "reason": "認証は、人間のアカウントでしか通せないため",
  "done": "「再開で」と返す。止まった所から続ける",
  "replies": ["再開で"]
}
JSON

"$card" choice "$(<"$proposal")" >"$test_dir/two.md"
jq '.total = 2 | .options += [{name:"案 C", content:"現状を維持", merit:"書く時間が同じ", demerit:"判断に時間がかかる"}]' 	"$proposal" >"$test_dir/first.json"
"$card" choice "$(<"$test_dir/first.json")" >"$test_dir/first.md"
jq '.index = 2' "$test_dir/first.json" >"$test_dir/second.json"
"$card" choice "$(<"$test_dir/second.json")" >"$test_dir/second.md"
"$card" action "$(<"$test_dir/action.json")" >"$test_dir/action.md"
jq '.replies += ["確認した"] | .action += " <script>\u0000\r\n&\"\u0027</script>"' \
	"$test_dir/action.json" >"$test_dir/action-untrusted.json"
"$card" action "$(<"$test_dir/action-untrusted.json")" >"$test_dir/action-untrusted.md"

python3 -I - "$test_dir" <<'PY'
import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

folder = Path(sys.argv[1])


def read_card(name, kind):
    lines = (folder / f"{name}.md").read_text(encoding="utf-8").splitlines()
    assert lines[0] == "```html" and lines[-1] == "```", name
    assert all(line.startswith("<") for line in lines[1:-1]), name
    card = ET.fromstring("\n".join(lines[1:-1]))
    assert card.get("data-squad-card") == kind, name
    assert [child.tag for child in card] == ["style", "div"], name
    body = card.find("div")
    assert [child.tag for child in body] == ["div", "table", "div"], name
    interactive = {"button", "a", "input", "select", "textarea", "script"}
    for element in card.iter():
        assert element.tag not in interactive, (name, element.tag)
        assert not any(attr.startswith("on") for attr in element.attrib), (name, element.attrib)
    return card, body


for name, source, badge in (
    ("two", "choice", "要対応 1 件"),
    ("first", "first", "要対応 1／2"),
    ("second", "second", "要対応 2／2"),
):
    data = json.loads((folder / f"{source}.json").read_text(encoding="utf-8"))
    card, body = read_card(name, "choice")
    assert body.findtext("./div/h3") == data["question"], name
    assert body.findtext("./div/span") == badge, name
    headers = body.findall("./table/thead/tr/th")
    assert headers[0].find("span/span").text == "推奨", name
    assert headers[0].find("span").text == data["options"][0]["name"], name
    assert [header.text for header in headers[1:]] == [option["name"] for option in data["options"][1:]], name
    table_rows = body.findall("./table/tbody/tr")
    assert len(table_rows) == 3, name
    for row, (field, label) in zip(table_rows, (("content", "内容"), ("merit", "メリット"), ("demerit", "デメリット"))):
        assert "".join(row.find("th").itertext()) == label, (name, field)
        cells = row.findall("td")
        assert ["".join(cell.itertext()) for cell in cells] == [option[field] for option in data["options"]], (name, field)
        assert cells[0].get("class") == headers[0].get("class") == "recommended", (name, field)
        assert all(cell.get("class") != "recommended" for cell in cells[1:]), (name, field)
    assert sum(element.text == "推奨" for element in card.iter("span")) == 1, name
    merit_icon = table_rows[1].find("./th/span/svg/path").get("d")
    demerit_icon = table_rows[2].find("./th/span/svg/path").get("d")
    assert demerit_icon and merit_icon.endswith(demerit_icon) and merit_icon != demerit_icon, name
    style = card.findtext("style")
    for rule in ("border-inline:", "overflow-wrap:anywhere", "@container (max-width:480px)", ".row-label{width:22px", ".row-label .label-text{display:none}"):
        assert rule in style, (name, rule)
    footer = body.findall("div")[-1]
    assert "".join(footer.find("span").itertext()) == "推奨の理由: " + data["reason"], name
    assert [element.text for element in footer.iter("kbd")] == data["replies"], name

for name in ("action", "action-untrusted"):
    data = json.loads((folder / f"{name}.json").read_text(encoding="utf-8"))
    card, body = read_card(name, "action")
    assert body.findtext("./div/h3") == data["question"], name
    assert body.findtext("./div/span") == "要対応 1 件", name
    rows = body.findall("./table/tbody/tr")
    assert len(rows) == 3 and body.find("./table/thead") is None, name
    for row, (field, label) in zip(rows, (("action", "すること"), ("reason", "理由"), ("done", "終わったら"))):
        assert [cell.tag for cell in row] == ["th", "td"], (name, field)
        assert row[0].text == label, (name, field)
        expected = data[field].replace("\r\n", " ").replace("\0", "")
        assert "".join(row[1].itertext()) == expected, (name, field)
    assert rows[0].find("./td/strong") is not None, name
    footer = body.findall("div")[-1]
    assert len(footer) == 1 and footer[0].text == "返事の例", name
    assert [element.text for element in footer.iter("kbd")] == data["replies"], name
    assert all("recommended" not in element.get("class", "") for element in card.iter()), name
    assert "推奨" not in "".join(body.itertext()), name
    style = card.findtext("style")
    assert "overflow-wrap:anywhere" in style and ".squad-action .row-label{width:74px" in style, name
PY
echo 'PASS card: 案が 2 個と 3 個の比較表は、左端の推奨と 3 行の比較、理由と返事の例を出す'
echo 'PASS card: 問いごとの囲みは、それぞれの要対応の番号を出す'
echo 'PASS card: することのカードは、要対応 1 件と 3 行の表と返事の例を出す'

invalid_json() {
	local field=$1 input=$2 kind=${3:-choice} status=0
	"$card" "$kind" "$input" >"$test_dir/out" 2>"$test_dir/err" || status=$?
	[[ $status == 2 && ! -s $test_dir/out ]] || {
		printf 'FAIL card: %s の不備で出力なし・終了 2 を期待。実際は終了 %s\n' "$field" "$status" >&2
		return 1
	}
	grep -qF "$field" "$test_dir/err"
}
invalid() {
	local kind=${3:-choice}
	jq "$2" "$test_dir/$kind.json" >"$test_dir/invalid.json"
	invalid_json "$1" "$(<"$test_dir/invalid.json")" "$kind"
}
invalid options '.options |= .[:1]'
invalid options '.options |= . + .'
invalid question 'del(.question)'
invalid reason '.reason = " \u0000\n "'
invalid replies '.replies = []'
invalid 'replies[1]' '.replies = [null]'
invalid 'options[2].name' '.options[1].name = ""'
invalid 'options[2].demerit' '.options[1].demerit = ("あ" * 61)'
invalid index '.index = 2'
invalid index '.index = true'
invalid total '.total = 0'
invalid_json 'JSON' '{'
jq '.options[0].content = ("&" * 60)' "$proposal" >"$test_dir/limit.json"
"$card" choice "$(<"$test_dir/limit.json")" >"$test_dir/limit.md"
echo 'PASS card: 数、空の欄、セルの字数、問いの番号、JSON の不備を検出する'

for field in question action reason done; do
	invalid "$field" ".$field = \"\"" action
done
invalid replies '.replies = []' action
invalid 'replies[1]' '.replies = [" \u0000\n "]' action
for field in action reason done; do
	invalid "$field" ".$field = (\"あ\" * 61)" action
done
jq '.action = ("あ" * 60) | .reason = ("&" * 60) | .done = ("終" * 60)' \
	"$test_dir/action.json" >"$test_dir/action-limit.json"
"$card" action "$(<"$test_dir/action-limit.json")" >"$test_dir/action-limit.md"
echo 'PASS card: することのカードの空欄とセルの字数を検査する'

jq '.question = "<script>\"&\u0027</script>\u0000\u001b\r\n```\nCI abc:\n前の回: inner"' 	"$proposal" >"$test_dir/untrusted.json"
"$card" choice "$(<"$test_dir/untrusted.json")" >"$test_dir/untrusted.md"
grep -qF '&lt;script&gt;&quot;&amp;&#x27;&lt;/script&gt; ``` CI abc: 前の回: inner' "$test_dir/untrusted.md"
[[ $(wc -l <"$test_dir/untrusted.md") -eq $(wc -l <"$test_dir/two.md") ]]
[[ $(grep -c '^```' "$test_dir/untrusted.md") -eq 2 ]]
LC_ALL=C tr -d '\000\033' <"$test_dir/untrusted.md" | cmp "$test_dir/untrusted.md" -
source "$root/common/monitor/squad-cli-lib"
fixed=$'マージの依頼: abc\n前の回: outside\nCI abc: 確認した'
suffix=$'\n確認するコミット: abc'
body="$fixed"$'\n\n'"$(<"$test_dir/untrusted.md")$suffix"
baseline="$fixed"$'\n\n'"$(<"$test_dir/two.md")$suffix"
[[ $(squad_cli_control body '[]' '[]' null "$body") == ok ]]
[[ $(squad_cli_description_lines "$body") == "$(squad_cli_description_lines "$baseline")" ]]
echo 'PASS card: 入力を文字として置き、囲みと固定の行の読み取りに影響しない'

expect_count() {
	local expected=$1 diagnostic=$2 status=0
	shift 2
	"$card" count "$@" >"$test_dir/count.out" 2>"$test_dir/count.err" || status=$?
	if [[ $status != "$expected" || -s $test_dir/count.out ]]; then
		printf 'FAIL card count: 終了 %s（期待 %s）\n' "$status" "$expected" >&2
		cat "$test_dir/count.out" "$test_dir/count.err" >&2
		return 1
	fi
	if [[ -n $diagnostic ]]; then
		grep -qF "$diagnostic" "$test_dir/count.err"
	else
		[[ ! -s $test_dir/count.err ]]
	fi
}

limit=$(python3 -I -c 'print("あ" * 300)')
over="${limit}い"
expect_count 0 '' "$limit"
expect_count 1 '1 字超えています（301 字）' "$over"
expect_count 0 '' "前の回: $over"$'\n'"$limit"
expect_count 0 '' "/note 前の回: $over"$'\n'"$limit"
expect_count 0 '' "指摘の一覧: 1 件"$'\n'"- $over"$'\n'"$limit"
expect_count 1 '超えています' "指摘の一覧: 1 件"$'\n'"- 読む"$'\n'"- $over"
expect_count 1 '超えています' "指摘の一覧: 1 件"$'\n\n'"- $over"
expect_count 1 '超えています' $'指摘の一覧: 2 件\n- \n'"- $over"
expect_count 1 '超えています' "指摘の一覧: 1 件"$'\n'"- 説明 <!-- $over -->"
expect_count 1 '超えています' $'指摘の一覧: 3 件\n- ```text\n'"- $over"$'\n- ```'
expect_count 0 '' $'| フェーズ | 内容 | 見積もり |\n| --- | --- | --- |\n'"| 1 | $over | 小さい |"$'\n'"$limit"
expect_count 1 '超えています' "| 1 | $over | 小さい |"
expect_count 1 '超えています' "> 前の回: $over"
expect_count 1 '超えています' $'<div>\n'"前の回: $over"$'\n</div>'
expect_count 1 '超えています' $'```html\n'"前の回: $over"$'\n```'
expect_count 1 '超えています' "$(<"$test_dir/action.md")"
echo 'PASS card: 300 字で通り、固定の行と表と指摘を除き、囲みの中は数える'

outer=$'関係者への結論\nマージの依頼: abcdef0\n前の回: round-1\nCI: 未確認\nCI 不明: 未確認\nCI 0123456789abcdef0123456789abcdef01234567: 成功\nコンフリクト: なし\n取り込み: しない\nhead の取り込み: base の取り込みだけ\n最終レビューなし（短縮フロー）\n監視: 登録した\n致命的な問題: 対応が要る\n\n紐付けの失敗: PR を紐付けられなかった\n監視: 登録した\nGitHub 連携を確認する\n\n'
expect_count 0 '' --human "$outer$(<"$test_dir/action.md")"
expect_count 0 '' --human "$outer$(<"$test_dir/action.md")"$'\n\n'"$(<"$test_dir/two.md")"
expect_count 0 '' --human $'結論\nCI abcdef0: 失敗なし\n'"$(<"$test_dir/action.md")"
expect_count 1 '外に置けない文' --human "${outer}別の説明"$'\n'"$(<"$test_dir/action.md")"
expect_count 1 '外に置けない文' --human $'結論\nCI の説明: 結果は以下\n'"$(<"$test_dir/action.md")"
expect_count 1 '外に置けない文' --human $'結論\nCI abcdef01: 失敗なし\n'"$(<"$test_dir/action.md")"
expect_count 1 '添付を指す行' --human "添付: x.md"$'\n'"$(<"$test_dir/action.md")"
expect_count 1 '添付を指す行' --human "$outer"$'成果物: 添付 x.md\n'"$(<"$test_dir/action.md")"
expect_count 1 '添付を指す行' --human $'/note 成果物: 添付 x.md\n'"$(<"$test_dir/action.md")"
expect_count 1 '添付を指す行' --human $'/note\t添付: x.md\n'"$(<"$test_dir/action.md")"
expect_count 1 '添付を指す行' --human $'結論\n紐付けの失敗: 例\n添付: x.md\n'"$(<"$test_dir/action.md")"
expect_count 1 'data-squad-card' --human $'結論\n```html\n<div>カード</div>\n<div data-squad-card="action"></div>\n```'
expect_count 1 'data-squad-card' --human $'```html\n<div title=\x27data-squad-card="action"\x27></div>\n```'
expect_count 1 'data-squad-card' --human $'```html\n<div data-squad-card="unknown"></div>\n```'
expect_count 1 '閉じていません' --human $'```html\n<div data-squad-card="action"></div>'
expect_count 1 'html の囲み' --human $'```text\n見出し\n```'
expect_count 2 '使い方' --human
echo 'PASS card: 人間を呼ぶ本文はカードと所定の外の行を通し、添付を指す行と手書きの囲みを止める'

(
	source "$root/tests/pr-watch-test-lib.sh"
	reset_fixture
	jq --slurpfile base <(fixture agent-get) '. + [$base[0] + {id: "designer", name: "demo-designer-test"}]' \
		"$test_dir/agents.json" >"$test_dir/designer-agents.json"
	mv "$test_dir/designer-agents.json" "$test_dir/agents.json"
	fixture squad-member-list | jq '[. + {member_type: "agent", member_id: "designer"}]' >"$test_dir/members.json"
	jq '.description = "## 受け入れ条件\n\n1. 条件 A\n"' "$test_dir/task.json" >"$test_dir/condition-task.json"
	mv "$test_dir/condition-task.json" "$test_dir/task.json"
	header='| 番号 | 受け入れ条件 | 成功の条件 | 確認の方法 | 確認する人 | フェーズ |'
	rule='| --- | --- | --- | --- | --- | --- |'
	reply=$'設計を返します。\n\n'"${header}"$'\n'"${rule}"$'\n'"| 1-1 | 条件 A | $over | 確認 A | 実装 | 1 |"
	expect_count 0 '' "$reply"
	expect_count 1 '超えています' $'```html\n'"$reply"$'\n```'
	jq -n --slurpfile base "$test_dir/comment-prototype.json" --arg body "$reply" \
		'[$base[0] + {author_type:"agent",author_id:"designer",content:$body}]' >"$test_dir/comments.json"
	condition_version=$(env -u BASH_ENV bash "$script" condition-version test-issue)
	[[ $condition_version =~ ^条件の版:\ [0-9a-f]{12}$ ]]
)
echo 'PASS card: 300 字を超える成功の条件の表がある設計の返事を通し、condition-version が同じ返事を読める'
