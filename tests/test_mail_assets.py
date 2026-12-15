"""Check D415 mail preview, claim and save behavior for non-inventory rewards."""

import subprocess

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_d415_mail_assets():
    modules = (
        "TableData", "Proto", "Protoc", "Util", "UIUtil", "MailWindow", "MailData",
        "MailService", "GetItemTips", "GetItemTipsWindow", "BaseFixed", "BaseItem",
        "BaseCard", "BaseCardHandBook", "BaseCardQualityUp", "BaseCardLevelUp",
        "BaseBadge", "BaseBadgeAttribute", "BaseBadgeLevelUp", "BaseFashion",
        "BaseStoryCg", "BaseStoryMonster", "BaseSound", "BaseGift",
    )
    if any(not (REFERENCE_ROOT / f"{name}.lua").is_file() for name in modules):
        pytest.skip("Run python -m tools.prepare_resources to prepare the D415 mail references")
    run = subprocess.run(
        [lua_command(), "tests/lua/mail_assets_test.lua", str(REFERENCE_ROOT)],
        cwd=ROOT, capture_output=True, timeout=120, encoding="utf-8", errors="replace",
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "MAIL_ASSETS_OK 107 144 201" in run.stdout
