"""Recruitment through the packed runtime and the original client's protocol."""
import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_gacha_rules_from_snapshots():
    subprocess.run([lua_command(), "-E", "tests/lua/gacha_rules.lua"], cwd=ROOT,
                   timeout=30, check=True)


@pytest.mark.parametrize("funded", [False, True])
def test_gacha_across_original_services(tmp_path, funded):
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_text(encoding="utf-8"))
    phases = ["fresh"]
    if funded:
        for uid, item_id, count in [(501, 21100001, 33), (502, 21100004, 3)]:
            profile["items"].append(dict(itemUid=uid, itemId=item_id, count=count, uin=10001, expireStamp=0))
        phases = ["funded", "restart", "claimed"]
    path = directory / "profile.json"
    path.write_text(json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8")
    for phase in phases:
        case = "packed-gacha-" + phase
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=120, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
