"""Check contributor references against D415. Amounts need separate evidence."""
import json
from pathlib import Path


def test_daily_drop_references():
    root = Path(__file__).resolve().parents[1] / "tools"
    data = json.loads((root / "drop_table.json").read_bytes())
    stages = json.loads((root / "BaseStage.json").read_bytes())
    samples = data["groups"]
    estimates = {k: v for k, v in data["local_daily"].items() if k.isdecimal()}
    assert len(samples) == len(estimates) == 7 and samples.keys().isdisjoint(estimates)
    assert data["_source"]["group_evidence"] == "unverified"
    assert data["_source"]["sweep_samples"] == 0
    for group, items in (samples | estimates).items():
        stage, = (s for s in stages.values() if int(group) in s.get("drop_reward", {}).values())
        assert stage["drop_reward"] == {"1": int(group)}
        assert 11 <= stage["chapter_type"] <= 15
        assert stage["first_reward"] == {"1": "1:21000002:1"}
        assert stage["sweep_type"] == 1
        assert all(type(n) is int and n > 0 for pair in items for n in pair)
        ids = [item for item, count in items]
        shown = {int(v.split(":")[2]) for v in stage["reward_show"].values() if v.startswith("2:1:")}
        assert len(ids) == len(shown) and set(ids) == shown
