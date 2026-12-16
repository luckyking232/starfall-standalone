"""Exercise the original daily supply service, clock and slot persistence."""

import json
import subprocess
import sys

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_supply_capacity_and_slot_isolation():
    subprocess.run([lua_command(), "-E", "tests/lua/supply_rules.lua"], cwd=ROOT,
                   timeout=30, check=True)


def test_supply_across_original_services(tmp_path):
    store = tmp_path / "StarfallStandalone"
    (store / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_bytes())
    profile["actor"]["level"] = 3  # test supply claims after the activity opens
    (store / "profile.json").write_text(
        json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8"
    )
    for phase in ("supply", "supply-restart"):
        case = "packed-" + phase
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=100, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout[-500:] + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
