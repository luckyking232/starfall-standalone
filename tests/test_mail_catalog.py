"""Exercise every D415 BaseItem and cross-check the examples in docs/mail-catalog.md."""
from collections import Counter
import json
import re
import subprocess

import pytest

from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_mail_catalog(tmp_path):
    modules = (
        "BaseItem", "BaseFeature", "BaseTask", "BaseFixed", "BaseBuyTime", "BasePlayerLevelUp",
        "BaseBattlePassport", "BaseBattlePass", "BaseBadge", "BaseBadgeAttribute",
        "Util", "GetItemTips", "TableData", "Protoc", "Proto",
    )
    if any(not (REFERENCE_ROOT / f"{name}.lua").is_file() for name in modules):
        pytest.skip("Run python -m tools.prepare_resources to prepare the D415 mail references")
    (tmp_path / "StarfallStandalone").mkdir()
    run = subprocess.run(
        [lua_command(), "tests/lua/mail_catalog_test.lua", str(tmp_path), str(REFERENCE_ROOT)],
        cwd=ROOT, capture_output=True, timeout=120,
    )
    assert run.returncode == 0, run.stderr.decode(errors="replace")
    rows = json.loads(run.stdout)
    assert len(rows) == len({row["id"] for row in rows}) == 727
    counts = Counter(row["type"] for row in rows)
    assert counts == {
        1: 1, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1, 7: 1, 8: 1, 9: 2, 10: 1, 11: 1, 12: 1, 13: 1,
        14: 1, 16: 120, 17: 1, 101: 1, 102: 151, 103: 3, 104: 111, 105: 4, 106: 3, 107: 7,
        108: 30, 109: 71, 110: 80, 116: 5, 201: 23, 202: 63, 203: 13, 204: 4, 205: 6,
        301: 4, 302: 8, 401: 4,
    }
    # A configured inventory row need not have a normal bag entry or icon.
    assert sum(not row["hasName"] for row in rows) == 13
    assert sum(not row["hasIcon"] for row in rows) == 16
    assert Counter(row["bag"] for row in rows) == {0: 252, 1: 177, 2: 64, 3: 114, 4: 120}
    doc = (ROOT / "docs/mail-catalog.md").read_text(encoding="utf-8")
    examples = re.findall(r"^\| (\d+) \| [^|]+ \| (\d+) \| (\d+) \|", doc, re.MULTILINE)
    assert len(examples) == len(counts)
    assert {int(kind): int(n) for kind, n, _ in examples} == counts
    types = {row["id"]: row["type"] for row in rows}
    for kind, _, example in examples:
        assert types[int(example)] == int(kind)
    print("D415 ordinary mail, single and batch", dict(sorted(counts.items())))
    print("D415 bagType (0=absent)", Counter(row["bag"] for row in rows))
