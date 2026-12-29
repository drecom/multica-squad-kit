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
  "reason": ["判断に使うため"],
  "replies": ["推奨で", "案 B"]
}
JSON

cat >"$test_dir/action.json" <<'JSON'
{
  "question": "GitHub の認証が切れました",
  "action": "このホストで gh auth login をやり直す",
  "reason": "認証は、人間のアカウントでしか通せないため",
  "done": "「再開で」と返す。止まった所から続ける",
  "replies": ["再開で"]
}
JSON

cat >"$test_dir/merge.json" <<'JSON'
{
  "rows": [
    {"result": "passed", "name": "コードレビュー"},
    {"result": "unchecked", "name": "実機確認", "remaining": "VM での確認は人間が行う"},
    {"result": "failed", "name": "CI", "scope": "outside", "remaining": "依存の取得が 1 件失敗",
      "basis": {"base": "0123456789abcdef0123456789abcdef01234567", "check": "依存の取得"}},
    {"result": "na", "name": "UX", "remaining": "画面に触れない変更のため"},
    {"result": "decide", "name": "セキュリティ", "scope": "kept",
      "items": [{"number": 1, "text": "指摘 1 件を、次のタスクへ回した"}]},
    {"result": "passed", "name": "E2E"},
    {"result": "passed", "name": "最終レビュー"}
  ],
  "replies": ["マージで", "待って"]
}
JSON

"$card" choice "$(<"$proposal")" >"$test_dir/two.md"
jq '.total = 2 | .options += [{name:"案 C", content:"現状を維持", merit:"書く時間が同じ", demerit:"判断に時間がかかる"}] |
	.background = ["カードが長い", "要点を拾えない", "<b>&\u0027\"</b>"] | .reason = ["判断に使うため", "読む量が少ない", "<li>&</li>"]' \
	"$proposal" >"$test_dir/first.json"
"$card" choice "$(<"$test_dir/first.json")" >"$test_dir/first.md"
jq '.index = 2' "$test_dir/first.json" >"$test_dir/second.json"
"$card" choice "$(<"$test_dir/second.json")" >"$test_dir/second.md"
"$card" action "$(<"$test_dir/action.json")" >"$test_dir/action.md"
jq '.replies += ["確認した"] | .action = "<script>\u0000\r\n&\"\u0027</script>"' \
	"$test_dir/action.json" >"$test_dir/action-untrusted.json"
"$card" action "$(<"$test_dir/action-untrusted.json")" >"$test_dir/action-untrusted.md"
"$card" merge "$(<"$test_dir/merge.json")" >"$test_dir/merge.md"
jq '.rows |= (map(select(.result == "passed" or .result == "na")) + [{result:"passed", name:"CI"}])' \
	"$test_dir/merge.json" >"$test_dir/merge-passed.json"
jq '(.rows[] | select(.name == "CI")) |= (.scope = "this" | del(.basis)) |
	(.rows[] | select(.name == "セキュリティ")).scope = "this"' \
	"$test_dir/merge.json" >"$test_dir/merge-failed.json"
jq '.rows = [{result:"decide", name:"コンフリクト", scope:"this", remaining:"解消の方針を選ぶ"}]' \
	"$test_dir/merge.json" >"$test_dir/merge-decide.json"
jq '.rows = [{result:"decide", name:"CI", scope:"this", remaining:"取り消し 1 件"}]' \
	"$test_dir/merge.json" >"$test_dir/merge-ci.json"
jq -s '.[0].rows += .[1].rows | .[0]' "$test_dir/merge-ci.json" "$test_dir/merge-decide.json" >"$test_dir/merge-ci-and-other.json"
jq '.important = true | .rows = [
	{result:"decide", name:"コードレビュー", scope:"kept", items:[1,2,3,5] | map({number:., text:"修正は別のタスクで行う"})},
	{result:"decide", name:"セキュリティ", scope:"kept", items:[range(1;16) * 100] | map({number:., text:"残す指摘"})},
	{result:"unchecked", name:"マージ前の作業", items:[{number:"", text:"確認する"},{text:"結果を報告する"}]},
	{result:"passed", name:"E2E", preexisting:2}]' "$test_dir/merge.json" >"$test_dir/merge-items.json"
jq '.rows[1].name = "<script>&\u0027</script>\u0000\nCI abc:"' \
	"$test_dir/merge.json" >"$test_dir/merge-untrusted.json"
jq '.rows = [
	{result:"unchecked", name:"マージ前の作業", items:[{text:"セットアップを再実行する"},{text:"起動を確認する"}]},
	{result:"decide", name:"コードレビュー", scope:"kept", items:[1,2,5] | map({number:., text:"設定を見直す"})},
	{result:"decide", name:"セキュリティ", scope:"kept", items:[3,4] | map({number:., text:"ログを見直す"})},
	{result:"decide", name:"パフォーマンス", scope:"kept", items:[6,7] | map({number:., text:"一覧を見直す"})},
	{result:"passed", name:"CI"}]' "$test_dir/merge.json" >"$test_dir/merge-details.json"
jq '.rows = [
	{result:"decide", name:"設計・コード", scope:"kept", items:[1,2,5] | map({number:.,text:"設計の指摘"})},
	{result:"decide", name:"設計・セキュリティ", scope:"kept", items:[range(1;16)*100] | map({number:.,text:"設計の指摘"})},
	{result:"decide", name:"設計・UX", scope:"kept", items:[{number:"1",text:"設計の指摘"}]},
	{result:"decide", name:"コード", scope:"kept", items:[{number:1,text:"コードの指摘"}]}]' \
	"$test_dir/merge.json" >"$test_dir/merge-design.json"
jq '.recorded = [{name:"コード", count:3}, {name:"設計・コード（前の結果）", count:2}]' \
	"$test_dir/merge-items.json" >"$test_dir/merge-recorded.json"
jq '.recorded = []' "$test_dir/merge-items.json" >"$test_dir/merge-recorded-none.json"
jq '.recorded = [{name:"<script>&\u0027</script>\u0000\nCI abc:", count:1}]' \
	"$test_dir/merge.json" >"$test_dir/merge-recorded-untrusted.json"
for suffix in passed failed decide ci ci-and-other items untrusted details design recorded recorded-none recorded-untrusted; do
	"$card" merge "$(<"$test_dir/merge-$suffix.json")" >"$test_dir/merge-$suffix.md"
done
jq '.rows = [
	{result:"decide", name:"コード", scope:"kept", items:[{number:1,text:"指摘"}]},
	{result:"unchecked", name:"マージ前の作業", items:[{text:("    確認する\n\n" * 25)}]}
]' "$test_dir/merge.json" | "$card" merge - >"$test_dir/merge-work-pages.md"

list_case() {
	local name=$1 items=$2
	jq --ascii-output --argjson items "$items" \
		'.rows = [{result:"decide", name:"コードレビュー", scope:"kept", items:$items}]' \
		"$test_dir/merge.json" >"$test_dir/$name.json"
	"$card" merge "$(<"$test_dir/$name.json")" >"$test_dir/$name.md"
}
list_case list-wide "$(jq -cn '[{number:1,text:("あ"*800)}]')"
list_case list-narrow "$(jq -cn '[{number:2,text:("abcD"*500)}]')"
list_case list-many "$(jq -cn '[range(1;61) | {number:.,text:"残す指摘"}]')"
list_case list-boundaries "$(jq -cn '[
	{number:3,text:(("あ"*200)+"。"+("い"*10)+"、"+("う"*30))},
	{number:4,text:(("あ"*217)+"）"+("い"*20))},
	{number:5,text:(("&"*454)+"\ud83d\ude00<>\u0027\"終")}]')"
list_case list-untrusted "$(jq -cn '[{number:6,text:"<script>&\u0027\"</script>\u0000\r\n```\nCI abc:\n前の回: inner"}]')"

jq '.background = ["設定はまだ確認していない"] | .assumptions = ["<b>&\u0027\"</b>"]' "$proposal" >"$test_dir/assume-one.json"
jq '.assumptions = ["1. 通知は平日だけ送る", "2. 宛先は担当者だけ", "3. 文面は今のまま"]' "$proposal" >"$test_dir/assume-three.json"
for name in assume-one assume-three; do
	"$card" choice "$(<"$test_dir/$name.json")" >"$test_dir/$name.md"
done

ask_card() {
	local name=$1 place=$2 question=$3 background=$4 assumptions=$5 options=$6 replies=$7
	jq -n --arg question "$question" --argjson index "${place%/*}" --argjson total "${place#*/}" \
		--argjson background "$background" --argjson assumptions "$assumptions" \
		--argjson options "$options" --argjson replies "$replies" \
		'{question:$question, index:$index, total:$total, reason:["合意の材料がそろった"], replies:$replies,
		options:($options | map({name:., content:"要件を確定する", merit:"早く着手できる", demerit:"直すと手戻りになる"}))} +
		(if $background == [] then {} else {background:$background} end) +
		(if $assumptions == [] then {} else {assumptions:$assumptions} end)' >"$test_dir/$name.json"
	"$card" choice "$(<"$test_dir/$name.json")"
}
approve='["この要件で進める","直してから進める"]'
ask_card ask-two 1/1 'この要件で進めてよいか' '["目的: 通知の漏れを防ぐ","決めること: ない"]' \
	'["1. 通知は平日だけ送る","2. 宛先は担当者だけ"]' "$approve" '["推奨で","仮定 1 を直す: <直し方>"]' >"$test_dir/ask-two.md"
{
	ask_card ask-four-1 1/2 '仮定 1〜3 でよいか' '["目的: 通知の漏れを防ぐ"]' \
		'["1. 通知は平日だけ送る","2. 宛先は担当者だけ","3. 文面は今のまま"]' \
		'["仮定 1〜3 でよい","仮定を直す"]' '["仮定 1〜3 でよい","仮定 1 を直す: <直し方>"]'
	echo
	ask_card ask-four-2 2/2 'この要件で進めてよいか' '["決めること: ない"]' '["4. 再送はしない"]' \
		"$approve" '["推奨で","仮定 4 を直す: <直し方>"]'
} >"$test_dir/ask-four.md"
{
	ask_card ask-decide-1 1/3 '決めること: 通知の時刻' '["目的: 通知の漏れを防ぐ"]' '[]' \
		'["朝","夜"]' '["通知の時刻は 朝","通知の時刻は 夜"]'
	echo
	ask_card ask-decide-2 2/3 '決めること: 通知の方法' '[]' '[]' \
		'["メール","アプリ"]' '["通知の方法は メール","通知の方法は アプリ"]'
	echo
	ask_card ask-decide-3 3/3 'この要件で進めてよいか' '[]' '[]' "$approve" '["推奨で","要件を直す: <直し方>"]'
} >"$test_dir/ask-decide.md"

python3 -I - "$test_dir" <<'PY'
import json
import sys
import unicodedata
import xml.etree.ElementTree as ET
from pathlib import Path

folder = Path(sys.argv[1])


def read_cards(name):
    text = (folder / f"{name}.md").read_text(encoding="utf-8").strip()
    for block in text.split("\n\n"):
        lines = block.splitlines()
        assert lines[0] == "```html" and lines[-1] == "```", name
        assert all(line.startswith("<") for line in lines[1:-1]), name
        card = ET.fromstring("\n".join(lines[1:-1]))
        assert [child.tag for child in card] == ["style", "div"], name
        body = card.find("div")
        assert [child.tag for child in body if child.get("class") != "background"] == ["div", "table", "div"], name
        interactive = {"button", "a", "input", "select", "textarea", "script"}
        for element in card.iter():
            assert element.tag not in interactive, (name, element.tag)
            assert not any(attr.startswith("on") for attr in element.attrib), (name, element.attrib)
        yield card


def read_card(name, kind):
    cards = list(read_cards(name))
    assert kind == "merge" or len(cards) == 1, name
    assert cards[0].get("data-squad-card") == kind, name
    assert all(card.get("data-squad-card") == "list" for card in cards[1:]), name
    return cards[0], cards[0].find("div")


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
    background = ["background"] if "background" in data else []
    assert [child.get("class") for child in body] == ["heading", *background, None, "footer"], name
    footer = body.findall("div")[-1]
    lists = [(footer.find("div"), "reasons", "推奨の理由:", data["reason"])]
    if background:
        lists.append((body.find("div[@class='background']"), "background", "背景:", data["background"]))
    for block, kind, heading, items in lists:
        assert block.get("class") == kind and [child.tag for child in block] == ["b", "ul"], (name, kind)
        assert block.findtext("b") == heading, (name, kind)
        assert [child.tag for child in block.find("ul")] == ["li"] * len(items), (name, kind)
        assert ["".join(item.itertext()) for item in block.find("ul")] == items, (name, kind)
    assert [element.text for element in footer.iter("kbd")] == data["replies"], name

for name, labels in (("assume-one", ["背景:", "仮定:"]), ("assume-three", ["仮定:"])):
    data = json.loads((folder / f"{name}.json").read_text(encoding="utf-8"))
    _, body = read_card(name, "choice")
    assert [child.get("class") for child in body] == ["heading", *["background"] * len(labels), None, "footer"], name
    blocks = body.findall("div[@class='background']")
    assert [block.findtext("b") for block in blocks] == labels, name
    assert ["".join(item.itertext()) for item in blocks[-1].find("ul")] == data["assumptions"], name

for name, count in (("ask-two", 1), ("ask-four", 2), ("ask-decide", 3)):
    cards = list(read_cards(name))
    assert len(cards) == count, name
    headings = [card.findtext("./div/div/h3") for card in cards]
    assert headings.index("この要件で進めてよいか") == count - 1, (name, headings)
    assert len(set(headings)) == count, (name, headings)
    replies = [element.text for card in cards for element in card.iter("kbd")]
    assert len(set(replies)) == len(replies), (name, replies)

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

card, body = read_card("merge", "merge")
assert body.findtext("./div/h3") == "この PR をマージしてよいか"
assert body.findtext("./div/span") == "要対応 3 件"
rows = body.findall("./table/tbody/tr")
assert ["".join(row[0].itertext()) for row in rows] == ["失敗", "判断が要る", "未確認", "通った 3 件", "対象外 1 件"]
assert ["".join(row[1].itertext()) for row in rows] == [
    "CI", "セキュリティ", "実機確認", "コードレビュー・E2E・最終レビュー", "UX（画面に触れない変更のため）",
]
assert [len(row) for row in rows] == [3, 3, 3, 2, 2]
assert all(row[1].get("colspan") == "2" for row in rows[-2:])
symbols = [row.find("./td/span/span/svg/path").get("d") for row in rows]
assert len(set(symbols)) == 5
assert all(row.find("./td/span/span/svg").get("aria-hidden") == "true" for row in rows)
assert [element.text for element in card.iter("kbd")] == ["マージで", "待って"]

card, body = read_card("merge-passed", "merge")
assert [part.get("data-squad-card") for part in read_cards("merge-passed")] == ["merge"]
badge = body.find("./div/span")
assert "".join(badge.itertext()) == "すべて通った" and "attention-all" in badge.get("class").split()
assert len(body.findall("./table/tbody/tr")) == 2

for name, advice in {
    "merge-passed": "マージ。すべての確認が通ったため",
    "merge": "実機確認のあとにマージ。CI の失敗は base でも起き、指摘は直さない扱いに決まったため",
    "merge-failed": "待って。CI を直してからマージ。CI が今回の変更で失敗しているため",
    "merge-decide": "待って。コンフリクトを決めてからマージ。コンフリクトが今回の変更で判断を待っているため",
    "merge-ci": "待って。CI を再実行してからマージ。CI に取り消し 1 件が残り、今回の変更を確認できていないため",
    "merge-ci-and-other": "待って。CI を再実行してからマージ。CI に取り消し 1 件が残り、今回の変更を確認できていないため",
    "merge-items": "マージ前の作業のあとにマージ。指摘は直さない扱いに決まったため重要のタスク。PR の概要と本文の設計も読む",
    "merge-details": "マージ前の作業のあとにマージ。指摘は直さない扱いに決まったため",
}.items():
    _, body = read_card(name, "merge")
    assert "".join(body.find("./div[@class='footer']/span").itertext()) == "推奨: " + advice, name

_, body = read_card("merge-items", "merge")
rows = body.findall("./table/tbody/tr")
assert rows[0][2].text == "指摘 4 件（下の 1〜3・5）"
assert rows[1][2].text == "指摘 15 件（番号 100〜1500。下の一覧）" and len(rows[1][2].text) <= 40
assert rows[2][2].text == "PR の「注意」2 項目（下の一覧）"
assert rows[3][1].text == "E2E（前からある不具合 2 件）"
items_cards = list(read_cards("merge-items"))
recorded_cards = list(read_cards("merge-recorded"))
_, items_body = read_card("merge-items", "merge")
body = recorded_cards[0].find("div")
footer = body.find("./div[@class='footer']")
notes = footer.findall("span[@class='recorded']")
assert len(notes) == 1
assert notes[0].text == "記録のみ 5 件（コード 3、設計・コード（前の結果） 2）"
assert [(child.tag, child.tail) for child in notes[0]] == [
    ("br", "中身は各結果のコメントの「指摘の一覧:」にある。名前と番号で返せば直る"),
]
footer.remove(notes[0])
assert [ET.tostring(card) for card in recorded_cards] == [ET.tostring(card) for card in items_cards]
assert body.findtext("./div/span") == items_body.findtext("./div/span") == "要対応 3 件"
assert (folder / "merge-recorded-none.md").read_bytes() == (folder / "merge-items.md").read_bytes()
for name in ("merge", "merge-items", "merge-recorded-none"):
    _, body = read_card(name, "merge")
    assert "記録のみ" not in "".join(body.itertext()), name
_, body = read_card("merge-recorded-untrusted", "merge")
assert body.find(".//span[@class='recorded']").text == "記録のみ 1 件（<script>&'</script> CI abc: 1）"

_, body = read_card("merge-untrusted", "merge")
assert body.findall("./table/tbody/tr")[2][1].text == "<script>&'</script> CI abc:"

def detail_cards(name):
    cards = list(read_cards(name))
    assert cards[0].get("data-squad-card") == "merge" and len(cards) >= 2, name
    assert all(card.get("data-squad-card") == "list" for card in cards[1:]), name
    bodies = [card.find("div") for card in cards[1:]]
    for index, body in enumerate(bodies, 1):
        heading = "残した指摘と、マージの前にすること"
        if len(bodies) > 1:
            heading += f"（{index}／{len(bodies)}）"
        assert body.findtext("./div/h3") == heading, name
        assert body.findtext("./div/span") == "中身の一覧", name
        assert not any("attention" in node.get("class", "").split() for node in body.iter()), name
        numbered = any(row[1].text[0].isdigit() for row in body.findall("./table/tbody/tr"))
        footer = body.find("./div[@class='footer']")
        if numbered:
            assert footer.findtext("span") == "直してほしい指摘は、名前と番号で返す", name
            assert footer.find("span/kbd") is not None, name
        else:
            assert len(footer) == 0, name
        assert [node.text for node in body.findall("./table/thead/tr/th")] == ["確認の名前", "番号", "残した指摘・すること"], name
        assert body.find("./table/tbody/tr/td").text, name
    return bodies


details, = detail_cards("merge-details")
detail_rows = details.findall("./table/tbody/tr")
assert [row[0].text for row in detail_rows] == [
    "コードレビュー", None, None, "セキュリティ", None, "パフォーマンス", None, "マージ前の作業", None,
]
assert [row[1].text for row in detail_rows] == ["1", "2", "5", "3", "4", "6", "7", "・", "・"]
assert [index for index, row in enumerate(detail_rows) if row.get("class") == "continues"] == [0, 1, 3, 5, 7]
assert details.findtext("./div[@class='footer']/span/kbd") == "コードレビュー 1 を直して"
assert "overflow-wrap:anywhere" in list(read_cards("merge-details"))[1].findtext("style")
assert details.findall("./table/colgroup/col")[1].get("class") == "detail-number"
work_pages = detail_cards("merge-work-pages")
assert len(work_pages) > 1
work = [row[2].text for page in work_pages for row in page.findall("./table/tbody/tr") if row[1].text.startswith("・")]
assert "".join(work) == "    確認する\n\n" * 25
_, decision = read_card("merge-details", "merge")
decision_rows = decision.findall("./table/tbody/tr")
assert [(row[1].text, row[2].text) for row in decision_rows[:-1]] == [
    ("コードレビュー", "指摘 3 件（下の 1〜2・5）"),
    ("セキュリティ", "指摘 2 件（下の 3〜4）"),
    ("パフォーマンス", "指摘 2 件（下の 6〜7）"),
    ("マージ前の作業", "PR の「注意」2 項目（下の一覧）"),
]


def cell_lines(text, columns):
    units = sum(2 if unicodedata.east_asian_width(char) in ("W", "F") else 1 for char in text)
    return (units + columns * 2 - 1) // (columns * 2)


def detail_items(name):
    items = []
    for body in detail_cards(name):
        group = None
        height = 130
        for row in body.findall("./table/tbody/tr"):
            title, label, text = (cell.text or "" for cell in row)
            group = title or group
            assert group, name
            height += 20 * max(cell_lines(title, 7), cell_lines(text, 19)) + 10
            if label.endswith(" 続き"):
                last_group, last_label, previous = items.pop()
                assert (last_group, last_label) == (group, label.removesuffix(" 続き")), name
                items.append((group, last_label, previous + text))
            else:
                items.append((group, label, text))
        assert height <= 440, (name, height)
    return items


for name in ("list-wide", "list-narrow", "list-many", "list-boundaries"):
    data = json.loads((folder / f"{name}.json").read_text(encoding="utf-8"))
    source = data["rows"][0]["items"]
    assert detail_items(name) == [("コードレビュー", str(item["number"]), item["text"]) for item in source], name
for name in ("list-wide", "list-narrow", "list-many"):
    assert len(detail_cards(name)) > 1, name
assert detail_cards("list-wide")[1].findall("./table/colgroup/col")[1].get("class") == "detail-number-wide"
text_by_label = {
    row[1].text: row[2].text for body in detail_cards("list-boundaries") for row in body.findall("./table/tbody/tr")
    if not row[1].text.endswith(" 続き")
}
assert text_by_label == {"3": "あ" * 200 + "。", "4": "あ" * 217 + "）", "5": "&" * 454 + "😀"}

design = detail_items("merge-design")
assert design == ([('設計・コード', str(n), '設計の指摘') for n in (1, 2, 5)]
                  + [('設計・セキュリティ', str(n), '設計の指摘') for n in range(100, 1501, 100)]
                  + [('設計・UX', '1', '設計の指摘'), ('コード', '1', 'コードの指摘')])
_, design_table = read_card("merge-design", "merge")
design_rows = design_table.findall("./table/tbody/tr")
assert [(row[1].text, row[2].text) for row in design_rows] == [
    ("設計・コード", "指摘 3 件（下の 1〜2・5）"),
    ("設計・セキュリティ", "指摘 15 件（番号 100〜1500。下の一覧）"),
    ("設計・UX", "指摘 1 件（下の 1）"), ("コード", "指摘 1 件（下の 1）"),
]
assert all(len(row[2].text) <= 40 for row in design_rows)
assert detail_items("list-untrusted") == [("コードレビュー", "6", "<script>&'\"</script> ``` CI abc: 前の回: inner")]
PY
echo 'PASS card: 案が 2 個と 3 個の比較表は、左端の推奨と 3 行の比較、理由と返事の例を出す'
echo 'PASS card: 問いごとの囲みは、それぞれの要対応の番号を出す'
echo 'PASS card: することのカードは、要対応 1 件と 3 行の表と返事の例を出す'
echo 'PASS card: マージの判断の表は要対応の行を上に並べ、結果の記号、件数、推奨、指摘の番号を出す'
echo 'PASS card: 記録のみは件数の行だけを足し、表・要対応の件数・推奨・前からある不具合を変えない'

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
invalid 'reason[1]' '.reason = [" \u0000\n "]'
invalid 'background[1]' '.background = [null]'
for field in reason background assumptions; do
	for items in '"1 段落の文"' '[]' '["あ","い","う","え"]' 'null'; do
		invalid "squad-card: $field は 1〜3 項目の配列にしてください" ".$field = $items"
	done
done
invalid replies '.replies = []'
invalid 'replies[1]' '.replies = [null]'
invalid 'options[2].name' '.options[1].name = ""'
invalid index '.index = 2'
invalid index '.index = true'
invalid total '.total = 0'
invalid_json 'JSON' '{'
echo 'PASS card: 数、空の欄、箇条書きの項目の数、問いの番号、JSON の不備を検出する'

limit_case() {
	local kind=$1 base=$2 path=$3 field=$4 limit=$5
	jq "$path = (\"&\" * $limit)" "$test_dir/$base.json" >"$test_dir/limit.json"
	"$card" "$kind" "$(<"$test_dir/limit.json")" >"$test_dir/limit.md"
	jq "$path = (\"あ\" * $((limit + 1)))" "$test_dir/$base.json" >"$test_dir/invalid.json"
	invalid_json "squad-card: $field は $limit 字以内にしてください" "$(<"$test_dir/invalid.json")" "$kind"
}
limit_case choice first '.question' question 20
for number in 0 1 2; do
	for field in name content merit demerit; do
		limit_case choice first ".options[$number].$field" "options[$((number + 1))].$field" 30
	done
	limit_case choice first ".reason[$number]" "reason[$((number + 1))]" 30
	limit_case choice first ".background[$number]" "background[$((number + 1))]" 30
done
for number in 0 1 2; do
	limit_case choice assume-three ".assumptions[$number]" "assumptions[$((number + 1))]" 30
done
limit_case choice first '.replies[0]' 'replies[1]' 30
limit_case choice first '.replies[1]' 'replies[2]' 30
limit_case action action '.question' question 20
for field in action reason done; do
	limit_case action action ".$field" "$field" 30
done
limit_case action action '.replies[0]' 'replies[1]' 30
jq '.question = ("あ" * 20 + "\u0000") | .reason = [("あ" * 14) + "\r\n" + ("あ" * 15)]' \
	"$proposal" >"$test_dir/limit.json"
"$card" choice "$(<"$test_dir/limit.json")" >"$test_dir/limit.md"
jq '.replies = [("あ" * 31)]' "$test_dir/merge.json" >"$test_dir/limit.json"
"$card" merge "$(<"$test_dir/limit.json")" >"$test_dir/limit.md"
echo 'PASS card: 2 種類のカードは見出し 20 字・ほかの欄 30 字まで。マージのカードの返事は数えない'

for field in question action reason done; do
	invalid "$field" ".$field = \"\"" action
done
invalid replies '.replies = []' action
invalid 'replies[1]' '.replies = [" \u0000\n "]' action
echo 'PASS card: することのカードの空欄と返事の例を検査する'

invalid rows '.rows = []' merge
invalid result '.rows[0].result = "running"' merge
invalid scope 'del(.rows[2].scope)' merge
invalid scope '.rows[2].scope = "guess"' merge
invalid kept '.rows[2] |= (.scope = "kept" | del(.basis) | .items = [{number:1,text:"CI を直す"}])' merge
invalid kept '.rows[2] |= (.name = "コンフリクト" | .scope = "kept" | del(.basis) | .items = [{number:1,text:"衝突を解消する"}])' merge
invalid kept '.rows[4].items = [{text:"番号なし"}]' merge
invalid kept '.rows[4].result = "unchecked"' merge
invalid number '.rows[4].items += [{number:"01",text:"重複した番号"}]' merge
invalid basis 'del(.rows[2].basis)' merge
invalid basis.base '.rows[2].basis.base = ("a" * 39)' merge
invalid basis.check '.rows[2].basis.check = ""' merge
invalid basis '.rows[2].name = "セキュリティ"' merge
invalid basis '.rows[2].result = "decide"' merge
invalid basis '.rows[4].basis = .rows[2].basis' merge
invalid remaining '.rows[1].remaining = ("あ" * 41)' merge
invalid number '.rows[4].items = [{number:false,text:"指摘"}]' merge
invalid name '.rows[4].items = [{number:1,text:"保留"}] | .rows += [.rows[4]]' merge
invalid name '.rows[4] |= (.name = ("あ" * 106) | .items = [{number:1,text:"保留"}])' merge
invalid 'recorded は配列' '.recorded = null' merge
invalid 'recorded は配列' '.recorded = {name:"コード",count:1}' merge
invalid 'recorded[1] は name と count' '.recorded = ["コード"]' merge
invalid 'recorded[1] は name と count' '.recorded = [{name:"コード",count:1,text:"指摘"}]' merge
invalid 'recorded[1].name' '.recorded = [{count:1}]' merge
invalid 'recorded[1].name' '.recorded = [{name:" ",count:1}]' merge
for count in 0 -1 1.5 true '"1"' null; do
	invalid 'recorded[1].count' ".recorded = [{name:\"コード\",count:$count}]" merge
done
invalid 'recorded[2].name が重なっています' '.recorded = [{name:"コード",count:1},{name:" コード ",count:2}]' merge
"$card" count --human "$(<"$test_dir/merge-recorded.md")"
"$card" count --human "$(<"$test_dir/merge.md")"
"$card" count --human "$(<"$test_dir/list-untrusted.md")"
merge_body=$'マージの判断をお願いします。\nhead の取り込み: base の取り込みだけ\nCI abcdef0: 失敗あり\n\n'"$(<"$test_dir/merge-failed.md")"
"$card" count --human "$merge_body"
grep -qF '待って。CI を直してからマージ' <<<"$merge_body"
echo 'PASS card: マージの判断の表は結果・scope・basis・字数・番号を検査し、人間向けの本文として通る'

jq '.question = "<script>\"&\u0027</script>\u0000\u001b" | .reason = ["\r\n```\nCI abc:\n前の回: inner"]' \
	"$proposal" >"$test_dir/untrusted.json"
"$card" choice "$(<"$test_dir/untrusted.json")" >"$test_dir/untrusted.md"
grep -qF '<h3>&lt;script&gt;&quot;&amp;&#x27;&lt;/script&gt;</h3>' "$test_dir/untrusted.md"
grep -qF '<li> ``` CI abc: 前の回: inner</li>' "$test_dir/untrusted.md"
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
body="$fixed"$'\n\n'"$(<"$test_dir/list-untrusted.md")$suffix"
[[ $(squad_cli_control body '[]' '[]' null "$body") == ok ]]
[[ $(squad_cli_description_lines "$body" | jq -c 'map(.[1])') == "$(squad_cli_description_lines "$baseline" | jq -c 'map(.[1])')" ]]
echo 'PASS card: 入力を文字として置き、囲みと固定の行の読み取りに影響しない'
echo 'PASS card: 中身の一覧は番号と名前を合わせ、上限で分け、続きの文を保つ'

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
printf '%s' "$limit" | "$card" count -
printf '%s' "$over" >"$test_dir/count-over.txt"
expect_count 1 '超えています' - <"$test_dir/count-over.txt"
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
for name in ask-two ask-four ask-decide; do
	expect_count 0 '' --human $'要件の合意を求めます\n'"$(<"$test_dir/$name.md")"
done
echo 'PASS card: 合意の問いは 1〜3 枚で作れ、承認を尋ねるカードは最後の 1 枚で、見出しと返事の例が重ならない'
run=$(printf '00000000-0000-4000-8000-%012x' 1)
sha=0123456789abcdef0123456789abcdef01234567
for line in "止める実行: ${run}（claude-implementer）" "止めた実行: ${run}（コードレビュー（Claude））" \
	"最後に push されたコミット: $sha" "最後に push されたコミット: ${sha:0:7}" \
	'最後に push されたコミット: 未確認（PR がない）' 'PR の紐付け: 未確認（link-check が終了 3）'; do
	expect_count 0 '' --human $'結論\n'"$line"$'\n'"$(<"$test_dir/action.md")"
done
for line in "止める実行: ${run:0:8}（claude-implementer）" "止めた実行: $run" "止めた実行: ${run}（）" \
	"止めた実行: ${run}（claude-implementer）。次の担当を待つ" "止めた実行: ${run}（claude-implementer）続き（あり）" \
	"最後に push されたコミット: ${sha:0:6}" "最後に push されたコミット: ${sha}8" "最後に push されたコミット: ${sha} を確認した" \
	'最後に push されたコミット: 未確認' 'PR の紐付け: 未確認' 'PR の紐付け: 未確認（理由）。続き' 'PR の紐付け: 確認した'; do
	expect_count 1 '外に置けない文' --human $'結論\n'"$line"$'\n'"$(<"$test_dir/action.md")"
done
echo 'PASS card: 人間を呼ぶ本文はカードと所定の外の行を通し、添付を指す行と手書きの囲みを止める'

mention='[@担当者](mention://member/example-owner)'
many='1 行目: 結論は 1 文にしてください'
for line in '結論' '結論。' "$mention マージを判断してください。" "$mention マージを判断してください。  " \
	'「止まった。再開する？」の返事を選んでください。' '「外の「内。」の語。」を選んでください。' \
	'[@A. 担当。](mention://member/example-owner) 選んでください。' '前の回: 一つ。二つ。'; do
	expect_count 0 '' --human "$line"$'\n'"$(<"$test_dir/action.md")"
done
for line in '一つ目です。二つ目です。' "$mention レビューが済みました。判断してください。" "$mention 止まりました！選んでください。" \
	"$mention 待ちますか？選んでください" '「止まった」。「選んで」ください。' "$mention どれにしますか？" '/note 一つ。二つ。'; do
	expect_count 1 "$many" --human "$line"$'\n'"$(<"$test_dir/action.md")"
done
expect_count 0 '' --human "$(<"$test_dir/action.md")"
echo 'PASS card: 人間を呼ぶ 1 行目は結論の 1 文だけを通す'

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
