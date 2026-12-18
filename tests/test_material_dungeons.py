"""D415 material stages, including the original adventure and sweep consumers."""
import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.project_inputs import ROOT, REFERENCE_ROOT
from tools.toolchain import lua_command


def test_material_rules_without_resources():
    data = {}
    for name, field in (("BaseChapter", "type"), ("BaseStage", "chapter_type")):
        rows = json.loads((ROOT / "tools" / f"{name}.json").read_bytes())
        data[name] = {key: row for key, row in rows.items() if 11 <= row[field] <= 15}
    subprocess.run([lua_command(), "-E", "tests/lua/material_rules.lua"], cwd=ROOT,
                   input=json.dumps(data).encode(), timeout=30, check=True)


def test_material_catalog():
    subprocess.run([lua_command(), "-E", "tests/lua/material_catalog.lua", str(REFERENCE_ROOT)],
                   cwd=ROOT, timeout=90, check=True)


@pytest.mark.parametrize("scenario", ["material", "material-growth"])
def test_material_services(tmp_path, scenario):
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    p = json.loads(seed.read_bytes())
    p["actor"].update(level=9, exp=0)
    if scenario == "material-growth":
        p["cards"][0].update(level=29)
        p["items"] = [i for i in p["items"] if i["itemId"] not in (21000003, 21010001)]
        next(i for i in p["items"] if i["itemId"] == 21000004)["count"] = 200
    (directory / "profile.json").write_text(json.dumps(
        dict(schema=1, session=0, revision=1, profile=p)), encoding="utf-8")
    for step in (scenario, scenario + "-restart"):
        case = "packed-mainline-" + step
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True, timeout=120,
            encoding="utf-8", errors="replace")
        assert run.returncode == 0, run.stdout[-1100:] + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
