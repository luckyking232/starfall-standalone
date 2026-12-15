"""Build an independent offline QA slot from D415 and a seed or QA template."""

import argparse
import json
from pathlib import Path
import subprocess

from .prepare_resources import _protected_output
from .project_inputs import REFERENCE_ROOT, ROOT, base_root, resource_root
from .toolchain import lua_command


def build(template: Path, roster: str | None = None) -> dict:
    """Use host Lua for both fixed configuration lookup and save validation."""
    if not (REFERENCE_ROOT / "BaseStoryChapter.lua").is_file():
        raise ValueError("Run python -m tools.prepare_resources before making a progress slot")
    run = subprocess.run(
        [lua_command(), "tools/progress_slot.lua", roster or "keep"],
        input=template.read_bytes(), capture_output=True, cwd=ROOT, timeout=90,
    )
    if run.returncode:
        raise ValueError(run.stderr.decode("utf-8", errors="replace").strip())
    return json.loads(run.stdout)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=ROOT / "config/local-seed.json",
                        help="Raw local seed or an isolated v1 QA envelope")
    parser.add_argument("--output", type=Path, required=True, help="New profile.json path")
    parser.add_argument("--roster", choices=("all", "default"), help="Optionally add a QA roster")
    args = parser.parse_args()
    output = args.output
    if output.exists() or output.is_symlink():
        parser.error("Choose a new output file. Existing slots are never replaced.")
    try:
        output = _protected_output(resource_root(), base_root(), output, "QA slot")
        result = build(args.input, args.roster)
        payload = json.dumps(result["envelope"], ensure_ascii=False, separators=(",", ":")).encode()
        output.parent.mkdir(parents=True, exist_ok=True)
        with output.open("xb") as dest:
            dest.write(payload)
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        parser.error(str(error))
    print(json.dumps(result["stats"], sort_keys=True, ensure_ascii=False))


if __name__ == "__main__":
    main()
