"""Exercise the original Shop loader against the pinned build 23 ZIP layout."""

import hashlib
import json
import struct
import subprocess
import zipfile

import pytest

from tools import project_inputs as inputs
from tools.toolchain import lua_command


def test_d105_banners_inside_original_volume():
    source = inputs.CACHE_ROOT / inputs.APK_NAME
    if not source.exists() or not (inputs.REFERENCE_ROOT / "ShopWindow.lua").exists():
        pytest.skip("Prepare the fixed original APK and D415 consumers first")
    key = "36c603302cb10e4006b52b0274e3bf09"
    with zipfile.ZipFile(source) as archive, source.open("rb") as raw:
        config = json.loads(archive.read("assets/PlayerAssets/playerassets.json"))
        atlas = next(row["offset"] for row in config["data"] if row["key"] == key)
        volume = archive.getinfo("assets/PlayerAssets/playerassets.assets")
        assert volume.compress_type == zipfile.ZIP_STORED
        raw.seek(volume.header_offset + 26)
        name, extra = struct.unpack("<HH", raw.read(4))
        offset = raw.tell() + name + extra + atlas
        # The catalog hashes the 32-byte prefix as well. LoadFromFile and
        # the PlayerAssets index point at the UnityFS signature after it.
        raw.seek(offset - 32)
        assert hashlib.md5(raw.read(1102926)).hexdigest() == key
    run = subprocess.run(
        [lua_command(), "tests/lua/market_view_test.lua", str(inputs.REFERENCE_ROOT), str(source), str(offset)],
        cwd=inputs.ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=30,
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "ATLAS_OK" in run.stdout
