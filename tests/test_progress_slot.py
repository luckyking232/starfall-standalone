"""Rebuild a private progress slot using the locked configuration and host Lua."""

import json
import subprocess
import sys

import pytest

from tools.compose_packed_runtime import compose
from tools.make_progress_slot import build
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


pytestmark = pytest.mark.skipif(
    not (REFERENCE_ROOT / "BaseStoryChapter.lua").is_file(),
    reason="Run python -m tools.prepare_resources to exercise the D415 slot generator",
)
SEED = ROOT / "config/local-seed.json"


def test_progress_original_client(tmp_path):
    slot = tmp_path / "StarfallStandalone/profile.json"
    command = [sys.executable, "-m", "tools.make_progress_slot", "--output", str(slot)]
    result = subprocess.run(command, cwd=ROOT, capture_output=True, timeout=60)
    assert result.returncode == 0, result.stderr
    summary = json.loads(result.stdout)
    assert summary["chapters"] == 25 and summary["stages"] == 287 and summary["reviews"] == 129
    content = slot.read_bytes()
    profile = json.loads(content)["profile"]
    seed = json.loads(SEED.read_bytes())
    for key in ("items", "cards", "teams", "badges"):
        assert profile[key] == seed[key]
    assert len(profile["storyList"]) == 92 and len(profile["storyMonsterIds"]) == 79
    assert profile["scenes"][0]["rewardedChapter"] == 0
    assert not {"plotRewardSteps", "passport", "shop", "purchase", "clickedStoryEventId"} & profile.keys()
    verify = subprocess.run(
        [lua_command(), "tests/lua/progress_slot.lua", str(tmp_path)],
        cwd=ROOT, capture_output=True, timeout=60,
    )
    assert verify.returncode == 0 and b"PROGRESS_SLOT_OK" in verify.stdout, verify.stderr
    assert subprocess.run(command, cwd=ROOT, capture_output=True, timeout=60).returncode != 0
    assert slot.read_bytes() == content


def test_progress_template_isolation(tmp_path):
    template = tmp_path / "template.json"
    source = json.loads(SEED.read_bytes())
    source["actor"]["name"] = "QA"
    source["scenes"][0]["rewardedChapter"] = 50000102
    source["plotRewardSteps"] = [1040603007]
    source["_store"] = {"schema": 1, "lastUid": 9007199254740993, "lastAction": 1, "receipts": {
        "local:1": {"key": "local:1", "revision": 2, "params": {}, "result": {}},
    }}
    original = json.dumps(dict(schema=1, revision=2, session=1, profile=source)).encode()
    template.write_bytes(original)
    new = build(template)["envelope"]
    assert template.read_bytes() == original and new["revision"] == 1 and new["session"] == 0
    p = new["profile"]
    assert p["scenes"][0]["rewardedChapter"] == 50000102 and p["actor"]["name"] == "QA"
    assert p["plotRewardSteps"] == [1040603007]
    assert p["_store"]["lastUid"] == 9007199254740993 and p["_store"]["receipts"] == {}
    assert p["_store"]["lastAction"] == 0


def test_default_fashions_leave_shop_purchases_available():
    result = build(SEED, "default")
    roster = result["stats"]["roster"]
    assert roster["cards"] == roster["fashions"] == 107
    assert roster["items"] == 290 and roster["badges"] == 36 and roster["collections"] == 8


def test_packed_progress_login_and_chapter_queries(tmp_path):
    slot = tmp_path / "StarfallStandalone"
    (slot / "diagnostics").mkdir(parents=True)
    (tmp_path / "o").write_bytes(compose(ROOT / "runtime", SEED))
    result = build(SEED, "all")
    profile = result["envelope"]["profile"]
    assert len(profile["cards"]) == 107 and result["stats"]["roster"]["fashions"] == 308
    assert profile["_store"]["lastUid"] == result["stats"]["roster"]["lastUid"]
    (slot / "profile.json").write_text(json.dumps(result["envelope"]), encoding="utf-8")
    for _ in range(2):
        run = subprocess.run(
            [lua_command(), "tests/lua/runtime_test.lua", str(ROOT), str(REFERENCE_ROOT),
             str(tmp_path), "packed-progress", sys.executable],
            cwd=ROOT, capture_output=True, timeout=100, encoding="utf-8", errors="replace",
        )
        assert run.returncode == 0, run.stdout + run.stderr
        assert "RUNTIME_OK packed-progress" in run.stdout
