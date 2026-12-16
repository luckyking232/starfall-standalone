"""D415 expedition references, including absent stage and reward content."""
import json

from tools import extract_mainline_config as config


def table(name):
    data = (config.TOOLS / f"Base{name}.json").read_bytes()
    rows = json.loads(data)
    if f"Base{name}" in config.SELECTORS["expedition"]:
        assert data == config.serialize(rows)
        assert all(str(row["id"]) == key for key, row in rows.items())
    return rows


def test_expedition_does_not_supply_playable_enemy_groups():
    plans = table("Expedition")
    assert len(plans) == 6
    pairs = [pair.split(":") for plan in plans.values() for pair in plan["chapter_ids"].values()]
    assert len(pairs) == 24 and {right for _, right in pairs} == {"46201101"}
    chapters = table("Chapter")
    ids = {left for left, _ in pairs}
    assert ids == {str(start + i) for start in (50002000, 50002100) for i in range(1, 5)}
    assert ids.isdisjoint(chapters)
    assert all(c["type"] != 6 for c in chapters.values())
    assert all(s["chapter_type"] != 6 for s in table("Stage").values())
    groups = table("MonsterGroup")
    assert "46201101" not in groups
    robots = table("ExpeditionRobot")
    assert set(robots) == {"77070501"}
    refs = set(robots["77070501"]["robot_group_ids"].values())
    assert refs == {50412900, 50412910, 50412920}
    assert refs <= set(table("ArenaRobot")["50305032"]["robot_group_ids"].values())
    assert all(str(i) not in groups for i in refs)


def test_expedition_maps_and_reward_thresholds():
    entries = table("ExpeditionMap")
    maps = table("Map")
    assert len(entries) == 3
    for i, map_id in enumerate((10408, 10603, 10803)):
        row = entries[str(101 + i)]
        assert row["map_id"] == map_id and str(map_id) in maps
        assert row["role_num"] == 4 + 2 * i
    rewards = table("ExpeditionReward")
    assert len(rewards) == 10
    for i in range(1, 11):
        row = rewards[str(24010000 + i)]
        assert row["index"] == i and row["unlock_points"] == 3 * i
        assert "reward" not in row
