"""Embed the JP-only lualogic scripts into one runtime module.

The D416 assets_lualogic_jp bundle duplicates the CN lualogic bundle name and
must not be loaded through xasset beside it. This tool extracts the 278 JP-only
Lua assets needed by Jp1, CrossoverAct01 and the ActivityDungeon0001 windows and
writes runtime/StandaloneJpScripts.lua deterministically.

Usage:
  python -m tools.build_jp_scripts --bundle path/to/assets_lualogic_jp.bundle
  python -m tools.build_jp_scripts --check --bundle path/to/assets_lualogic_jp.bundle
"""
from __future__ import annotations

import argparse
import base64
import os
from pathlib import Path
import sys

if not __package__:
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from tools import resource_reader

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "runtime/StandaloneJpScripts.lua"
DEFAULT_BUNDLE = Path(os.environ.get("STARFALL_RESOURCE_ROOT", ROOT / "resources/game")) / (
    "frozen/Bundles/557cde0e7ee77127a45ae205d32157d4.bundle"
)
EXPECTED_COUNT = 278
PREFIXES = ("ActivityDungeon0001_", "CrossoverAct01_", "ActivityJp1", "ActivityPlayingScrew")
EXACT = {"ActivityDungeon1_ReviewWordByName", "MessageMgr"}


def selected(name: str) -> bool:
    stem = name[:-4] if name.endswith(".lua") else name
    return stem in EXACT or stem.startswith(PREFIXES)


def extract(bundle: Path) -> list[tuple[str, bytes]]:
    environment = resource_reader.load_environment(bundle.read_bytes())
    scripts = []
    for asset_object in environment.objects:
        if asset_object.type.name != "TextAsset":
            continue
        asset = asset_object.read()
        name = str(asset.m_Name)
        if not selected(name):
            continue
        stem = name[:-4] if name.endswith(".lua") else name
        scripts.append((stem, resource_reader.script_from_value(asset.m_Script)))
    scripts.sort()
    if len(scripts) != EXPECTED_COUNT:
        raise ValueError(f"expected {EXPECTED_COUNT} JP scripts, found {len(scripts)}")
    return scripts


def literal(text: str) -> str:
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(scripts: list[tuple[str, bytes]]) -> bytes:
    lines = [
        "-- Generated from the D416 assets_lualogic_jp bundle's 278 JP-only Lua assets.",
        "-- The game's Lua VM uses a custom header/opcode layout, so these raw game-format",
        "-- chunks are replayed through package.preload instead of loading the duplicate-name",
        "-- assets_lualogic_jp.bundle through xasset.",
        "local encodedScripts = {",
    ]
    for name, raw in scripts:
        encoded = base64.b64encode(raw).decode("ascii")
        lines.append(f"  [{literal(name)}] = {literal(encoded)},")
    lines.append("}")
    return ("\n".join(lines) + "\n" + TAIL).encode("utf-8")


TAIL = '\nlocal alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"\nlocal values = {}\nfor index = 1, #alphabet do\n  values[alphabet:sub(index, index)] = index - 1\nend\n\nlocal function decode(text)\n  local parts, length = {}, 0\n  local accumulator, bits = 0, 0\n  for index = 1, #text do\n    local char = text:sub(index, index)\n    if char == "=" then break end\n    local value = assert(values[char], "invalid base64 input")\n    accumulator = (accumulator << 6) | value\n    bits = bits + 6\n    if bits >= 8 then\n      bits = bits - 8\n      length = length + 1\n      parts[length] = string.char((accumulator >> bits) & 0xff)\n    end\n  end\n  return table.concat(parts)\nend\n\nlocal module = {scripts = {}, decode = decode}\n\nfunction module.install(trace)\n  local count = 0\n  for name, encoded in pairs(encodedScripts) do\n    local function loader(modname, ...)\n      local source, failure = load(decode(encoded), "@" .. tostring(name) .. ".lua.bytes")\n      if not source then\n        if trace then trace("play-jp-script-error " .. tostring(name) .. " " .. tostring(failure)) end\n        error(failure, 0)\n      end\n      if trace then trace("play-jp-script " .. tostring(name)) end\n      return source(modname, ...)\n    end\n    package.preload[name] = loader\n    module.scripts[name] = encoded\n    count = count + 1\n  end\n  if trace then trace("play-jp-scripts " .. count) end\n  return count\nend\n\nreturn module\n'


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundle", type=Path, default=DEFAULT_BUNDLE)
    parser.add_argument("--output", type=Path, default=OUTPUT)
    parser.add_argument("--check", action="store_true", help="verify the runtime module is current")
    args = parser.parse_args()
    payload = render(extract(args.bundle))
    if args.check:
        if not args.output.is_file() or args.output.read_bytes() != payload:
            raise SystemExit(f"{args.output} is out of date; run tools.build_jp_scripts")
        print(f"{args.output} matches {EXPECTED_COUNT} JP scripts")
        return
    args.output.write_bytes(payload)
    print(f"Wrote {args.output} ({len(payload)} bytes, {EXPECTED_COUNT} JP scripts)")


if __name__ == "__main__":
    main()
