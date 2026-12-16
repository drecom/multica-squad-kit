import copy
import json
import runpy
import sys
from datetime import datetime, timezone
from pathlib import Path

root = Path(__file__).resolve().parents[1]
fixtures = root / "tests/fixtures/cli"


def overlay(name, before, after, location=()):
    if isinstance(before, dict) and isinstance(after, dict):
        if location == ("rateLimitsByLimitId",):
            prototype = next(iter(before.values()))
            return {key: overlay(name, prototype, value, location + (key,)) for key, value in after.items()}
        if not after.keys() <= before.keys():
            raise AssertionError(f"見本にない鍵です: {name}: {location}")
        result = copy.deepcopy(before)
        for key, value in after.items():
            prior = before[key]
            if key == "secondary" and prior is None and isinstance(value, dict):
                prior = before["primary"]
            result[key] = overlay(name, prior, value, location + (key,))
        return result
    return after


CLAUDE_NAMES = {"session": "Current session", "weekly_all": "Current week (all models)"}


def claude_name(slot):
    if slot["kind"] == "weekly_scoped":
        return f"Current week ({slot['model']})"
    return CLAUDE_NAMES[slot["kind"]]


def display_time(epoch):
    moment = datetime.fromtimestamp(epoch, timezone.utc)
    hour = moment.hour % 12 or 12
    minute = f":{moment.minute:02d}" if moment.minute else ""
    return f"{moment:%b} {moment.day} at {hour}{minute}{'am' if moment.hour < 12 else 'pm'} (UTC)"


def display_text(spec):
    lines = [""]
    for slot in spec["slots"]:
        line = f"{claude_name(slot)}: {slot['percent']}% used"
        if slot["kind"] == "weekly_all" and spec.get("display") != "old":
            line += " · day 6 of 7"
        if slot.get("text") or slot.get("epoch") is not None:
            line += " · resets " + (slot.get("text") or display_time(slot["epoch"]))
        lines.append(line)
    return "\n".join(lines)


def limit_of(slot):
    limit = {"kind": slot["kind"], "percent": slot["percent"]}
    if slot.get("epoch") is not None:
        limit["resets_at"] = datetime.fromtimestamp(slot["epoch"], timezone.utc).strftime("%Y-%m-%dT%H:%M:%S+00:00")
    if slot["kind"] == "weekly_scoped":
        limit["scope"] = {"model": {"display_name": slot["model"]}}
    return limit


def usage_report(spec, variant):
    limits = [limit_of(slot) for slot in spec["slots"]]
    first = limits[0] if limits else {}
    broken = {
        "no_limits": {"rate_limits": {}},
        "limits_object": {"rate_limits": {"limits": {}}},
        "element_not_object": {"rate_limits": {"limits": [1] + limits}},
        "kind_not_string": {"rate_limits": {"limits": [dict(first, kind=1)] + limits[1:]}},
        "percent_string": {"rate_limits": {"limits": [dict(first, percent="20")] + limits[1:]}},
        "percent_bool": {"rate_limits": {"limits": [dict(first, percent=True)] + limits[1:]}},
        "percent_negative": {"rate_limits": {"limits": [dict(first, percent=-1)] + limits[1:]}},
        "resets_unreadable": {"rate_limits": {"limits": [dict(first, resets_at="tomorrow")] + limits[1:]}},
        "resets_naive": {"rate_limits": {"limits": [dict(first, resets_at="2026-10-27T01:00:00")] + limits[1:]}},
    }
    return broken.get(variant, {"rate_limits": {"limits": limits}})


def claude_rows(spec):
    variant = spec.get("break")
    rows = [json.dumps(row, ensure_ascii=False, separators=(",", ":")) for row in spec.get("system", [])]
    if spec.get("display") not in ("old", "new"):
        report = {"type": "assistant", "usage_report": usage_report(spec, variant)}
        if variant == "null_report":
            report["usage_report"] = None
        elif variant == "non_object":
            report["usage_report"] = "x"
        elif variant == "non_assistant":
            report["type"] = "user"
        if variant == "two_reports":
            rows += [json.dumps(report, ensure_ascii=False, separators=(",", ":"))] * 2
        elif variant == "null_and_valid":
            rows.append(json.dumps(dict(report, usage_report=None), separators=(",", ":")))
            rows.append(json.dumps(report, ensure_ascii=False, separators=(",", ":")))
        elif variant == "same_key_twice":
            text = json.dumps(report, ensure_ascii=False, separators=(",", ":"))
            rows.append(text[:-1] + ',"usage_report":null}')
        else:
            rows.append(json.dumps(report, ensure_ascii=False, separators=(",", ":")))
    result = {"type": "result", "subtype": "success", "is_error": False, "result": display_text(spec)}
    result.update(spec.get("result", {}))
    rows.append(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
    return rows


def claude_values(path):
    text = Path(path).read_text().strip()
    decoder = json.JSONDecoder()
    while text:
        try:
            value, end = decoder.raw_decode(text)
        except ValueError:
            print(text)
            return
        text = text[end:].lstrip()
        if isinstance(value, dict) and "slots" in value:
            print("\n".join(claude_rows(value)))
        elif isinstance(value, dict) and "type" not in value and "result" in value:
            print(json.dumps(dict({"type": "result", "subtype": "success"}, **value),
                             ensure_ascii=False, separators=(",", ":")))
        else:
            print(json.dumps(value, ensure_ascii=False, separators=(",", ":")))


def run(work, action, name, path):
    if name == "claude-usage":
        return claude_values(path)
    original = json.loads((fixtures / f"{name}.json").read_text())[0]
    text = Path(path).read_text().strip()
    decoder = json.JSONDecoder()
    while text:
        try:
            value, end = decoder.raw_decode(text)
        except ValueError:
            print(text)
            break
        if name == "codex-rate-limits":
            if value.get("id") == 2 and isinstance(value.get("result"), dict):
                value["result"] = overlay(name, original, value["result"])
        else:
            value = overlay(name, original, value)
        print(json.dumps(value, ensure_ascii=False, separators=(",", ":")))
        text = text[end:].lstrip()


if __name__ == "__main__":
    run(None, "emit", *sys.argv[1:3])
