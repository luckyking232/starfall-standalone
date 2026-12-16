"""Exercise the fixed D415 campaign tables through the original Lua consumers."""

from pathlib import Path
import subprocess

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_campaign_catalog():
    if not (REFERENCE_ROOT / "Proto.lua").is_file():
        pytest.skip("Run python -m tools.prepare_resources for the D415 client")
    script = Path(__file__).with_name("lua") / "campaign_catalog.lua"
    result = subprocess.run(
        [lua_command(), "-E", str(script), str(REFERENCE_ROOT)], cwd=ROOT, timeout=90,
        capture_output=True, encoding="utf-8", errors="replace",
    )
    assert result.returncode == 0, result.stdout[-600:] + result.stderr
    assert "CAMPAIGN_CATALOG_OK" in result.stdout


def test_campaign_progress():
    script = Path(__file__).with_name("lua") / "campaign_progress.lua"
    result = subprocess.run(
        [lua_command(), "-E", str(script), str(REFERENCE_ROOT)], cwd=ROOT, timeout=120,
        capture_output=True, encoding="utf-8", errors="replace",
    )
    assert result.returncode == 0, result.stdout[-600:] + result.stderr
    assert "CAMPAIGN_PROGRESS_OK" in result.stdout
