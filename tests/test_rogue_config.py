"""Verify the D415 Rogue snapshots without the resource submodule or Lua."""

from collections import Counter
from itertools import product
import json

import pytest

from tools.extract_mainline_config import TOOLS, serialize


@pytest.fixture(scope="module")
def tables():
    counts = {
        "Theme": 1, "Chapter": 13, "Node": 151, "NodeReward": 84,
        "CardAttribEnhance": 90, "Talent": 28, "Treasure": 164,
        "Pool": 102, "Score": 16, "Level": 160, "Difficulty": 10,
        "Ending": 4, "Event": 67,
    }
    result = {}
    for name, count in counts.items():
        data = (TOOLS / f"BaseRogue{name}.json").read_bytes()
        rows = json.loads(data)
        assert len(rows) == count and serialize(rows) == data
        assert all(str(row["id"]) == key for key, row in rows.items())
        result[name] = {row["id"]: row for row in rows.values()}
    return result


def test_theme_progress_and_difficulty(tables):
    theme = tables["Theme"][50800001]
    levels = tables["Level"]
    for level in range(1, 161):
        row = levels[theme["id"] * 1000 + level]
        assert row["level"] == level
        assert row["unlock_phase"] == (level - 1) // 40
        assert row.get("max_tag") == (1 if level == 160 else None)
    assert levels[50800001160]["next_exp"] == 700
    difficulties = sorted(tables["Difficulty"].values(), key=lambda r: r["level"])
    assert [row["level"] for row in difficulties] == list(range(10))
    for prev, current in zip(difficulties, difficulties[1:]):
        assert prev["next"] == current["id"] and current["pre"] == prev["id"]
    assert {row["type"] for row in tables["Score"].values()} == set(range(1, 17))


@pytest.mark.parametrize("name", ["Node", "Talent"])
def test_branch_links(tables, name):
    rows = tables[name]
    forward = {(i, j) for i, row in rows.items() for j in row.get("next", {}).values()}
    reverse = {(i, j) for j, row in rows.items() for i in row.get("pre", {}).values()}
    assert forward == reverse
    if name == "Node":
        assert {row["chapter_id"] for row in rows.values()} == tables["Chapter"].keys()
        assert all(rows[i]["chapter_id"] == rows[j]["chapter_id"] for i, j in forward)
        assert Counter(len(row.get("next", {})) for row in rows.values()) == {0: 13, 1: 110, 2: 21, 3: 7}
    else:
        for row in rows.values():
            assert row.get("next", {}).keys() == row.get("next_line", {}).keys()
        assert rows[50804107]["next_line"] == {"1": "CL01", "2": "CL02", "3": "CL03"}


def test_pools_and_node_rewards(tables):
    stages = json.loads((TOOLS / "BaseStage.json").read_bytes())
    pools = tables["Pool"].values()
    assert Counter(row["type"] for row in pools) == {1: 21, 2: 9, 3: 5, 12: 67}
    assert {int(row["parameter"]) for row in pools if row["type"] == 12} == tables["Event"].keys()
    for row in pools:
        if row["type"] != 12:
            assert stages[row["parameter"]]["chapter_type"] == 9
        if "ending_condition" in row:
            assert row["ending_condition"] in tables["Ending"]

    rewards = tables["NodeReward"]
    for node in tables["Node"].values():
        for option in node.get("reward_option", {}).values():
            reward, value = map(int, option.split(":"))
            assert reward in rewards and value > 0
        if "speical_reward_option" in node:
            assert node["speical_reward_option"] in rewards
    for reward in rewards.values():
        if reward["type"] == 7:
            assert int(reward["parameter"]) in tables["Treasure"]


def test_costs_and_text_arguments(tables):
    theme = tables["Theme"][50800001]
    assert (theme["point_item"], theme["talent_item"], theme["tokens_item"]) == (21160004, 21160002, 21160003)
    upgrades = tables["CardAttribEnhance"].values()
    assert {(r["attrib_id"], r["star"], r["level"]) for r in upgrades} == set(
        product((40000102, 40000103, 40000104), range(1, 6), range(6)))
    assert all(row["cost"]["1"].split(":")[1] == str(theme["point_item"]) for row in upgrades)
    talents = tables["Talent"].values()
    costs = [row["cost"]["1"].split(":") for row in talents]
    assert {int(item) for _, item, _ in costs} == {theme["talent_item"]}
    assert sum(int(n) for _, _, n in costs) == theme["talent_max"] == 74
    for name, expected in (("Talent", 26), ("NodeReward", 59)):
        args = [row["des"]["__fn__"] for row in tables[name].values()]
        assert all(call[0] == "T" for call in args)
        assert sum(len(call) == 3 for call in args) == expected
    assert tables["Talent"][50804101]["des"]["__fn__"] == ["T", 80267101, 10]
    assert tables["NodeReward"][50841005]["des"]["__fn__"] == ["T", 80275005, 25]
