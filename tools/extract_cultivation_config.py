"""Regenerate or verify five D415 member growth snapshots from the pinned bundles."""

import argparse
import json
from pathlib import Path
import subprocess
import tempfile

from . import apk_directory, build, prepare_resources, project_inputs
from .patch_packed_login import ORIGINAL_SHA256
from .toolchain import lua_command


TABLES = ["BaseCard", "BaseCardLevelUp", "BaseCardLevelUpCost", "BaseCardQualityUp", "BaseCardGradeUp"]
TOOLS = project_inputs.ROOT / "tools"

# Keep the contributor's string-keyed Lua indices and symbolic translation calls.
EXPORT = b"""
assert(_VERSION == "Lua 5.4")
package.path = arg[1] .. "/?.lua;runtime/?.lua"
local json = require("StandaloneJson")
TableData = require("TableData")
Proto = require("Proto")
function T(id) return {__fn__ = {"T", id}} end

local function snapshot(value)
  if type(value) == "function" then return value() end
  if type(value) ~= "table" then return value end
  local copy = {}
  for k, v in pairs(value) do copy[tostring(k)] = snapshot(v) end
  return copy
end

local result = {}
for i = 2, #arg do
  local name, rows = arg[i], {}
  for id in pairs(TableData.GetTable(name)) do
    local row = TableData.GetConfig(id, name)
    assert(row.id == id)
    rows[tostring(id)] = snapshot(row)
  end
  result[name] = rows
end
io.write(json.encode(result))
"""


def extract() -> dict[Path, bytes]:
    stage = project_inputs.resource_root() / project_inputs.FROZEN_STAGE
    read = prepare_resources._read_reference_bundle
    modules = read(apk_directory.checked_path(stage / project_inputs.LOGIN_BUNDLE),
                   ORIGINAL_SHA256, ["Proto", "TableData"])
    modules.update(read(apk_directory.checked_path(stage / prepare_resources.LUA_CONFIG_BUNDLE),
                        prepare_resources.LUA_CONFIG_SHA256, TABLES))
    root = project_inputs.ROOT
    local = apk_directory.checked_path(root / ".local")
    local.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cultivation-", dir=local) as directory:
        temporary = Path(directory)
        for name, data in modules.items():
            (temporary / name).write_bytes(data)
        result = subprocess.run([lua_command(), "-E", "-", temporary.relative_to(root).as_posix(), *TABLES],
                                cwd=root, input=EXPORT, stdout=subprocess.PIPE, check=True)
    tables = build.read_json(result.stdout)
    return {TOOLS / f"{name}.json": canonical(tables[name]) for name in TABLES}


def canonical(value: dict) -> bytes:
    # Ignore whitespace and original field order but distinguish true, 1 and 1.0.
    return (json.dumps(value, ensure_ascii=False, sort_keys=True, allow_nan=False,
                       separators=(",", ":")) + "\n").encode("utf-8")


def matches(path: Path, expected: bytes) -> bool:
    try:
        return canonical(build.read_json(path.read_bytes())) == expected
    except (FileNotFoundError, ValueError):
        return False


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--check", action="store_true", help="compare all five files without writing them")
    action.add_argument("--write", action="store_true", help="restore missing or changed files in tools/")
    args = parser.parse_args()
    try:
        snapshots = extract()
        changed = [path for path, data in snapshots.items() if not matches(apk_directory.checked_path(path), data)]
        if args.write:
            for path in changed:
                apk_directory.checked_path(path).write_bytes(snapshots[path])
        elif changed:
            parser.error("snapshot mismatch: " + ", ".join(path.name for path in changed))
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"{parser.prog}: {error}\n")
    print("D415 cultivation snapshots " + ("written" if args.write else "verified"))


if __name__ == "__main__":
    main()
