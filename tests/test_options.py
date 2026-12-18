from pathlib import Path
import subprocess

import pytest

from tools.toolchain import lua_command

ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("reference", [False, True], ids=["isolated", "original"])
def test_options(tmp_path, reference):
    sources = ROOT / ".local/reference"
    if reference and not (sources / "SettingUtil.lua").exists():
        pytest.skip("Optional original PlayerPrefsUtil and SettingUtil unavailable")
    (tmp_path / "StarfallStandalone").mkdir()
    run = subprocess.run(
        [lua_command(), "tests/lua/options_test.lua", str(tmp_path), str(sources) if reference else ""],
        cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=60,
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "OPTIONS_OK" in run.stdout
