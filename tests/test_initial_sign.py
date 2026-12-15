"""Initial sign-in uses the original client on both sides of the 1-6 gate."""
import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_initial_sign_rules_without_resources():
    subprocess.run([lua_command(), "-E", "tests/lua/initial_sign_rules.lua"], cwd=ROOT,
                   timeout=30, check=True)


@pytest.mark.parametrize("cleared", [5, 6])
def test_initial_sign_through_original_services(tmp_path, cleared):
    store = tmp_path / "StarfallStandalone"
    (store / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_bytes())
    profile["scenes"][0].update(currentStage=50110101 + cleared, totalPassed=cleared)
    (store / "profile.json").write_text(
        json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8"
    )
    for phase in (["locked"] if cleared == 5 else ["first", "resume", "finished"]):
        case = "packed-initial-sign-" + phase
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=120, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout[-550:] + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
