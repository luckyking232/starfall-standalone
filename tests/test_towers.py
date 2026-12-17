"""Exercise the same D415 rows and inventory services as the packed runtime."""
import subprocess

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_tower_lifecycle():
    subprocess.run([lua_command(), "-E", "tests/lua/towers.lua", str(REFERENCE_ROOT)],
                   cwd=ROOT, timeout=100, check=True)


def test_packed_towers_and_commissions(tmp_path):
    from tools.compose_packed_runtime import compose
    import json
    import sys

    seed = ROOT / "config/local-seed.json"
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", seed))
    directory = tmp_path / "StarfallStandalone"
    (directory / "diagnostics").mkdir(parents=True)
    profile = json.loads(seed.read_bytes())
    profile["actor"].update(level=17, exp=0)
    profile["towers"] = dict(schema=1, count=24, rewarded=50000204, history={}, stamps={})
    (directory / "profile.json").write_text(json.dumps(
        dict(schema=1, session=0, revision=1, profile=profile)), encoding="utf-8")
    for case in ("packed-mainline-towers", "packed-mainline-towers-restart"):
        result = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), case, sys.executable], cwd=ROOT, capture_output=True, timeout=130,
            encoding="utf-8", errors="replace")
        log = (directory / "diagnostics/lua.log").read_text(encoding="utf-8", errors="replace")
        assert result.returncode == 0, log[-2400:] + result.stderr[-900:]
        assert f"RUNTIME_OK {case}" in result.stdout
