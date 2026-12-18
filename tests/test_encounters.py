"""Exercise the encounter adapters with D415 data and its original services."""
import json
from pathlib import Path
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.toolchain import lua_command

ROOT = Path(__file__).resolve().parents[1]
REFERENCE = ROOT / ".local/reference"
pytestmark = pytest.mark.skipif(
    not (REFERENCE / "BaseWorldBoss.lua").exists(),
    reason="Run python -m tools.prepare_resources to exercise D415 battle services",
)


def invoke(*args):
    result = subprocess.run(
        [lua_command(), *map(str, args)], cwd=ROOT, capture_output=True,
        encoding="utf-8", errors="replace", timeout=150,
    )
    assert result.returncode == 0, result.stdout + result.stderr
    return result.stdout


def test_account_tools():
    assert "ACCOUNT_TOOLS_OK" in invoke("tests/lua/account_tools.lua")


def test_encounters(tmp_path):
    (tmp_path / "StarfallStandalone").mkdir()
    for step in ("run", "reopen"):
        assert "ENCOUNTERS_OK " + step in invoke("tests/lua/encounters.lua", tmp_path, step)


def test_encounter_services_in_packed_runtime(tmp_path):
    from tools import prepare_resources as refs, project_inputs as inputs
    from tools.patch_packed_login import ORIGINAL_SHA256

    stage = inputs.resource_root() / inputs.FROZEN_STAGE
    services = [
        name + suffix for name in ("Arena", "WorldBoss", "RaidBoss")
        for suffix in ("Data", "Mgr", "Service")
    ]
    services += ["BattleControl", "BattleSummonWait"]
    directory = tmp_path / "refs"
    directory.mkdir()
    for name, blob in refs._read_reference_bundle(
        stage / inputs.LOGIN_BUNDLE, ORIGINAL_SHA256, services
    ).items():
        (directory / name).write_bytes(blob)
    (tmp_path / "StarfallStandalone/diagnostics").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", ROOT / "config/local-seed.json"))
    profile = json.loads((ROOT / "config/local-seed.json").read_text(encoding="utf-8"))
    profile["actor"].update(level=40, createStamp=1780883900)
    # The original result window opens after mainline 50110103.
    profile["scenes"][0].update(currentStage=50110104, totalPassed=3)
    envelope = dict(schema=1, revision=1, session=0, profile=profile)
    (tmp_path / "StarfallStandalone/profile.json").write_text(json.dumps(envelope), encoding="utf-8")

    # Reuse the original dispatch / menu / timer fixture with one additional
    # test case, keeping the packed payload and all implementation files intact.
    harness = (ROOT / "tests/lua/runtime_test.lua").read_text(encoding="utf-8")
    marker = 'local loginWindow = originalRequire("LoginWindow")'
    assert harness.count(marker) == 1
    hook = """
if case:match("^packed%-encounters") then
  package.path = persistent.."/refs/?.lua;"..package.path
  assert(loadfile("tests/lua/encounters_packed.lua"))(
    case,loginWindow,menu,drain,bridgePath,read,waiter,windows)
  print("RUNTIME_OK "..case)
  return
end
"""
    entry = tmp_path / "run.lua"
    entry.write_text(harness.replace(marker, marker + hook), encoding="utf-8")
    for case in ("packed-encounters", "packed-encounters-restart"):
        assert "RUNTIME_OK " + case in invoke(entry, ROOT, REFERENCE, tmp_path, case, sys.executable)
