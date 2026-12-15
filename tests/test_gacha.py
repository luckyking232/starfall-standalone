"""Recruitment pools, pity floors and record persistence across two host runs."""
import json
import subprocess
import sys

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_gacha_across_original_services(tmp_path):
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    profile = json.loads(seed.read_text(encoding="utf-8"))
    (directory / "profile.json").write_text(
        json.dumps(dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8"
    )
    for phase in ("gacha", "gacha-restart"):
        case = "packed-" + phase
        if phase.endswith("restart"):
            saved = json.loads((directory / "profile.json").read_text(encoding="utf-8"))
            saved["profile"]["gacha"]["pity"].update(miss5=69, miss4=9)
            (directory / "profile.json").write_text(json.dumps(saved), encoding="utf-8")
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True,
            timeout=120, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert f"RUNTIME_OK {case}" in run.stdout
