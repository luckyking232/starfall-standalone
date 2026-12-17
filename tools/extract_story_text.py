"""Export the pinned D415 story tables with their original text keys under .local/."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from . import extract_mainline_config as config, prepare_resources, project_inputs as inputs


TABLES = ("BaseStorySimple", "BasePlotDialog", "BaseWord_cn", "BasePlotWord_cn")
DESTINATION = inputs.ROOT / ".local" / "story-text"
MANIFEST = config.TOOLS / "story_text_manifest.json"


def word_lines(words):
    """A keyed, lossless line per row. A missing name differs from an empty one."""
    lines = []
    for key in sorted(words, key=int):
        row = words[key]
        if str(row["id"]) != key:
            raise ValueError(f"Word key mismatch at {key}")
        body = {k: v for k, v in row.items() if k != "id"}
        lines.append(f"[{key}] " + json.dumps(body, ensure_ascii=False, sort_keys=True))
    return ("\n".join(lines) + "\n").encode("utf-8")


def references(rows, field, fn, words):
    count = 0
    for key, row in rows.items():
        if field not in row:
            continue
        call = row[field].get("__fn__", [])
        if len(call) < 2 or call[0] != fn or str(call[1]) not in words:
            raise ValueError(f"Unresolved {field} in row {key}: {call}")
        count += 1
    return count


def project(tables):
    nodes, dialogs, words, plot = (tables[name] for name in TABLES)
    branches = 0
    gaps = {}
    for key, row in nodes.items():
        if row.get("next") and str(row["next"]) not in nodes:
            gaps[key] = row["next"]
        if "option_next" not in row:
            continue
        choices = row["option_next"]
        if set(choices) != {str(i) for i in range(1, row["option_num"] + 1)}:
            raise ValueError(f"Invalid choice positions at {key}")
        for dest in choices.values():
            if str(dest) not in nodes:
                raise ValueError(f"Missing choice target {dest} at {key}")
        branches += 1

    files = {
        "BaseStorySimple.json": config.serialize(nodes),
        "BasePlotDialog.json": config.serialize(dialogs),
        "BaseWord_cn.lua.txt": word_lines(words),
        "BasePlotWord_cn.lua.txt": word_lines(plot),
    }
    facts = {
        "version": inputs.RESOURCE_VERSION,
        "rows": {name: len(tables[name]) for name in TABLES},
        "remarks": references(nodes, "remark", "T", words),
        "dialog_texts": references(dialogs, "talk_text", "T_S", plot),
        "choices": branches,
        "key_tags": sum("key_tag" in v for v in nodes.values()),
        "missing_next": gaps,
        "sha256": {name: hashlib.sha256(raw).hexdigest() for name, raw in files.items()},
    }
    return files, facts


def export():
    raw = config.extract(TABLES)
    return project({path.stem: json.loads(data) for path, data in raw.items()})


def publish(files, check):
    def safe(path):
        return prepare_resources._protected_output(
            inputs.resource_root(), inputs.base_root(), path, "story text")

    root = safe(DESTINATION)
    paths = {name: safe(root / name) for name in files}
    if check:
        for name, path in paths.items():
            if path.read_bytes() != files[name]:
                raise ValueError(f"Story archive differs: {name}")
        return
    root.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=root) as staging:
        for name, data in files.items():
            (Path(staging) / name).write_bytes(data)
        for name, path in paths.items():
            (Path(staging) / name).replace(safe(path))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--write", action="store_true", help="write the local archive")
    action.add_argument("--check", action="store_true", help="regenerate in memory and compare to the archive")
    args = parser.parse_args()
    try:
        files, facts = export()
        if facts != json.loads(MANIFEST.read_bytes()):
            raise ValueError("Export differs from the reviewed D415 manifest")
        publish(files, args.check)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    print("Verified" if args.check else "Wrote", DESTINATION, facts["rows"])


if __name__ == "__main__":
    main()
