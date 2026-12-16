"""Daily training and team XP through the original D415 services."""
import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_daily_task_rules_without_resources():
    subprocess.run([lua_command(), "-E", "tests/lua/daily_task_rules.lua"], cwd=ROOT,
                   timeout=30, check=True)


@pytest.mark.parametrize("level", [3, 8, 11])
def test_daily_tasks_through_services(tmp_path, level):
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    profile = json.loads(seed.read_bytes())
    profile["actor"]["level"] = level
    if level == 11:
        profile["actor"]["exp"] = 40
    if level == 8:
        profile["items"].append(dict(itemUid=501, itemId=21000015, count=40,
                                     uin=10001, expireStamp=0))
    path = directory / "profile.json"
    path.write_text(json.dumps(dict(schema=1, session=0, revision=1, profile=profile)),
                    encoding="utf-8")
    for phase in {3: ["locked"], 8: ["play", "restart"], 11: ["badges"]}[level]:
        case = "packed-daily-tasks-" + phase
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=120, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout[-900:] + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
