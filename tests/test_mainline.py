"""D415 plot, battle, chapter progression, growth and item services."""
import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_mainline_rules_without_resources():
    tables = {}
    chapters = json.loads((ROOT / "tools" / "BaseChapter.json").read_bytes())
    reward_stages = [chapters[str(i)]["chapter_reward_stage"] for i in range(50000101, 50000126)]
    for name, ids in (
        ("BaseStage", [50110101, 50110102, 50110109, *reward_stages]),
        ("BaseChapter", [*range(50000101, 50000126), *range(50000201, 50000241)]),
    ):
        source = json.loads((ROOT / "tools" / f"{name}.json").read_bytes())
        tables[name] = {str(i): source[str(i)] for i in ids}
    subprocess.run([lua_command(), "-E", "tests/lua/mainline_rules.lua"], cwd=ROOT,
                   input=json.dumps(tables).encode(), timeout=30, check=True)


@pytest.mark.parametrize("phase", ["play", "poor"])
def test_mainline_opening(tmp_path, phase):
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    if phase == "poor":
        profile = json.loads(seed.read_bytes())
        next(i for i in profile["items"] if i["itemId"] == 21000004)["count"] = 4
        (directory / "profile.json").write_text(
            json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8")
    for step in (["play", "fight", "restart", "continue"] if phase == "play" else ["poor"]):
        case = "packed-mainline-" + step
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=120, encoding="utf-8", errors="replace")
        assert run.returncode == 0, run.stdout[-1100:] + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
