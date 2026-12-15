"""Personal profile through the packed runtime and original services."""
import json
import subprocess
import sys

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_player_rules_without_resources():
    subprocess.run([lua_command(), "-E", "tests/lua/player_rules.lua"], cwd=ROOT,
                   timeout=30, check=True)


def test_personal_profile_across_original_services(tmp_path):
    store = tmp_path / "StarfallStandalone"
    (store / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_bytes())
    profile["items"][0]["count"] = 300
    profile["items"].extend([
        dict(itemUid=700, uin=10001, itemId=21182001, count=1, expireStamp=0),
        dict(itemUid=701, uin=10001, itemId=21180001, count=1, expireStamp=1797195660),
    ])
    (store / "profile.json").write_text(
        json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8"
    )
    for phase in ("edit", "reload", "cleared"):
        case = "packed-player-" + phase
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=120, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout[-500:] + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
