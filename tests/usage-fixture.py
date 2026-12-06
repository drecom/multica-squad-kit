import copy
import json
import runpy
import sys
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


def run(work, action, name, path):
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
