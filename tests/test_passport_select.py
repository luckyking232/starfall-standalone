"""Manual passport phase selection keeps one snapshot per phase."""

import subprocess

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command

REQUIRED = (
    "BaseBattlePass", "BaseBattlePassLevel", "BaseBattlePassReward", "BaseBattlePassport",
    "BaseTask", "BaseFeature", "BaseItem", "BasePayProduct", "BaseFashion", "BaseCard",
    "TableData", "Protoc", "Proto", "BaseActivity", "BaseActivityStageConfig",
)


def test_manual_passport_phase(tmp_path):
    if any(not (REFERENCE_ROOT / f"{name}.lua").is_file() for name in REQUIRED):
        pytest.skip("Run python -m tools.prepare_resources to prepare the D415 tables")
    (tmp_path / "StarfallStandalone").mkdir()
    run = subprocess.run(
        [lua_command(), "tests/lua/passport_select_test.lua", str(tmp_path), str(REFERENCE_ROOT)],
        cwd=ROOT, timeout=120, capture_output=True, encoding="utf-8", errors="replace",
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "PASSPORT_SELECT_OK" in run.stdout
