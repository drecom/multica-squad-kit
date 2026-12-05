import json
import runpy
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
fixture_files = {
    "gh": "gh-fixture.py",
    "multica": "multica-fixture.py",
    "pr-watch": "pr-watch-fixture.py",
    "review-wait": "review-wait-fixture.py",
    "usage": "usage-fixture.py",
    "metrics": "metrics-cli-fixture.py",
    "improve": "improve-cli-fixture.py",
}


def load(file):
    return runpy.run_path(str(root / "tests" / file))


def main(argv):
    split = argv.index("--")
    (kind, work, command, calls, action, *spec), args = argv[:split], argv[split + 1:]
    if calls != "-":
        with (Path(work) / calls).open("a") as stream:
            stream.write(json.dumps(args, ensure_ascii=False, separators=(",", ":")) + "\n")
    if action != "record":
        load(fixture_files[kind])["run"](work, action, *spec)


if __name__ == "__main__":
    main(sys.argv[1:])
