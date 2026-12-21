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


def _d415_collection():
    state = dict(schema=1, chosen=0, extra=0, modes={})
    for group in ("beginner", "regular", "choice", "special", "collection"):
        state[group] = dict(count=0, miss4=0, miss5=0, guaranteed=False, records=[])
    collection = state["collection"]
    for suffix, size in ((13, 1), (21, 10), (22, 1)):
        mode = 24001000 + suffix * 10 + (1 if size == 1 else 2)
        state["modes"][str(mode)] = dict(total=1, day=1, daily=1)
        collection["count"] += size
        collection["records"].append(dict(poolId=24000000 + suffix, index=collection["count"],
                                          timestamp=1700000000 + suffix, ids=[10000153] * size))
    collection.update(miss4=2, miss5=12, guaranteed=True)
    return state


@pytest.mark.parametrize("scenario", ["fresh", "funded", "passport", "collab", "legacy", "legacy-backup"])
def test_gacha_across_original_services(tmp_path, scenario):
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_text(encoding="utf-8"))
    profile["actor"]["level"] = 3  # first eligible level, including the zero-ticket case
    phases = ["fresh"]
    supplies = []
    if scenario == "funded":
        supplies = [(21100001, 33), (21100004, 3)]
        phases = ["funded", "restart", "claimed"]
    elif scenario == "passport":
        supplies = [(21100001, 36), (21100004, 11), (21090005, 1)]
        phases = ["passport", "passport-restart"]
    elif scenario == "collab":
        supplies = [(21100004, 20)]
        phases = ["collab", "collab-restart"]
    elif scenario.startswith("legacy"):
        supplies = [(21100004, 12)]
        profile["recruitment"] = _d415_collection()
        phases = ["legacy", "legacy-restart"]
    for uid, (item_id, count) in enumerate(supplies, 501):
        profile["items"].append(dict(itemUid=uid, itemId=item_id, count=count, uin=10001, expireStamp=0))
    path = directory / "profile.json"
    path.write_text(json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8")
    if scenario == "legacy-backup":
        (directory / "profile.backup.json").write_bytes(path.read_bytes())
        path.write_bytes(b"broken")
    for phase in phases:
        case = "packed-gacha-" + phase
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=120, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
