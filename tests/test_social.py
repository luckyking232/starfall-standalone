from pathlib import Path
import subprocess

import pytest

from tools.toolchain import lua_command

ROOT = Path(__file__).resolve().parents[1]


@pytest.mark.parametrize("reference", [False, True], ids=["isolated", "original"])
def test_social(reference):
    sources = ROOT / ".local/reference"
    if reference and not (sources / "ChatData.lua").exists():
        pytest.skip("Optional D415 Friend/Chat/Ranklist consumers unavailable")
    run = subprocess.run(
        [lua_command(), "tests/lua/social_test.lua", ".local/reference" if reference else ""],
        cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=60,
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "SOCIAL_OK" in run.stdout


def test_social_reopen(tmp_path):
    if not (ROOT / ".local/reference/Protoc.lua").exists():
        pytest.skip("D415 protobuf schema unavailable")
    (tmp_path / "StarfallStandalone").mkdir()
    for step in ("write", "reopen"):
        run = subprocess.run(
            [lua_command(), "tests/lua/social_store.lua", str(tmp_path), ".local/reference", step],
            cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace", timeout=60,
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert "SOCIAL_STORE_OK" in run.stdout
