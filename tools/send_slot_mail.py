"""Send offline system mail to a local slot copy. Never replace an existing file.

Example letters.json:
[{"title":"补给","content":"请查收","attachment":"1:21000001:30|1:21000003:120"}]
Each attachment is type:id:count. D415 supports 1 item, 2 member, 3 badge,
4 outfit. Omit attachment for a note. All new attachments must be claimable
together in a dry run. The output still contains unread and unclaimed mail.
The optional key identifies one delivery in the slot's PackedStore receipt ledger.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

from .prepare_resources import _protected_output
from .project_inputs import REFERENCE_ROOT, ROOT, base_root, resource_root
from .toolchain import lua_command


def _unique_fields(pairs):
    fields = {}
    for key, value in pairs:
        if key in fields:
            raise ValueError(f"Duplicate letter field {key!r}")
        fields[key] = value
    return fields


def _batch(path: Path) -> tuple[list[dict], str]:
    rows = json.loads(path.read_text(encoding="utf-8-sig"), object_pairs_hook=_unique_fields)
    if not isinstance(rows, list) or not rows:
        raise ValueError("Expected a non-empty list of letters")
    for index, row in enumerate(rows, 1):
        if not isinstance(row, dict) or set(row) - {"title", "content", "attachment"}:
            raise ValueError(f"Invalid fields in letter {index}")
        row.setdefault("attachment", "")
        if not all(isinstance(row.get(k), str) and "\x00" not in row[k]
                   for k in ("title", "content", "attachment")) or not row["title"].strip():
            raise ValueError(f"Invalid title, content or attachment in letter {index}")
    canonical = json.dumps(rows, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode()
    return rows, hashlib.sha256(canonical).hexdigest()


def send(source: Path, letters: Path, output: Path, *, key: str | None = None,
         now: int | None = None) -> dict:
    if not (REFERENCE_ROOT / "BaseItem.lua").is_file():
        raise ValueError("Run python -m tools.prepare_resources to prepare D415")
    if key is not None and (not key.strip() or "\x00" in key):
        raise ValueError("Empty or invalid business key")
    if now is not None and (type(now) is not int or not 0 <= now < 2**63):
        raise ValueError("Expected nonnegative Unix seconds")
    output = _protected_output(resource_root(), base_root(), output, "mail slot")
    if output.exists():
        raise FileExistsError(f"Output already exists: {output}")
    rows, digest = _batch(letters)
    request = dict(letters=rows, digest=digest, key="qa-mail:" + (key or digest))
    if now is not None:
        request["now"] = now
    original = source.read_bytes()
    output.parent.mkdir(parents=True, exist_ok=True)
    # Lua sees only the private copy, never a device or the input slot. Use
    # an adjacent temporary directory for atomic, no-replace publication.
    with tempfile.TemporaryDirectory(dir=output.parent) as staging:
        staged = Path(staging) / "StarfallStandalone/profile.json"
        staged.parent.mkdir()
        staged.write_bytes(original)
        run = subprocess.run(
            [lua_command(), str(ROOT / "tools/send_slot_mail.lua"), str(ROOT)], cwd=staging,
            input=json.dumps(request).encode(), capture_output=True, timeout=120,
        )
        if run.returncode:
            raise ValueError(run.stderr.decode("utf-8", errors="replace").strip())
        summary = json.loads(run.stdout)
        summary["operationKey"] = summary["key"]
        summary["key"] = key or digest
        if summary["replayed"]:
            if staged.read_bytes() != original:
                raise ValueError("A replay unexpectedly changed the slot")
        elif staged.with_name("profile.backup.json").read_bytes() != original:
            raise ValueError("Unexpected backup in staged transaction")
        if os.name == "nt":
            staged.rename(output)  # Windows rename fails if the target exists.
        else:
            os.link(staged, output)
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--input", type=Path, required=True, help="Read-only v1 slot envelope")
    parser.add_argument("--letters", type=Path, required=True, help="UTF-8 JSON list of letters")
    parser.add_argument("--output", type=Path, required=True, help="New profile.json, never overwritten")
    parser.add_argument("--key", help="Stable delivery ID. Defaults to SHA-256 of the normalized batch")
    parser.add_argument("--now", type=int, help="Unix seconds, defaults to the current local clock")
    args = parser.parse_args()
    try:
        result = send(args.input, args.letters, args.output, key=args.key, now=args.now)
    except (ValueError, OSError, subprocess.TimeoutExpired) as error:
        parser.error(str(error))
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()
