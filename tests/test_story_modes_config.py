"""Validate the D415 story, arena and WorldBoss snapshots without Lua or game assets."""
from collections import Counter

import pytest

from tools import build
from tools.extract_mainline_config import TOOLS, serialize


@pytest.fixture(scope="module")
def tables():
    counts = {
        "Story": 573, "StoryChapter": 25, "StoryCg": 28, "StoryCgChapter": 10,
        "StoryMonster": 79, "StoryMonsterCamp": 6, "StoryRelation": 5,
        "ArenaLevel": 1, "ArenaMap": 4, "ArenaRankReward": 134, "ArenaRobot": 41,
        "ArenaTargetRule": 19, "WorldBoss": 9, "WorldBossPhase": 21,
        "WorldBossReward": 90, "WorldBossSpawn": 20,
    }
    result = {}
    for name, count in counts.items():
        data = (TOOLS / f"Base{name}.json").read_bytes()
        rows = build.read_json(data)
        assert len(rows) == count and data == serialize(rows)
        assert all(str(row["id"]) == key for key, row in rows.items())
        result[name] = {row["id"]: row for row in rows.values()}
    return result


def test_story_review_and_conditions(tables):
    stages = build.read_json((TOOLS / "BaseStage.json").read_bytes())
    story, chapters = tables["Story"], tables["StoryChapter"]
    for row in (*story.values(), *chapters.values()):
        condition, stage = row["open_condition"].split(":")
        assert condition == "70020200" and stage in stages
    children = [key for row in chapters.values() for key in row["child_ids"].values()]
    assert len(children) == len(set(children)) == 129 and set(children) < story.keys()
    assert all(row["type"] == 1 for row in chapters.values())
    assert chapters[70110001]["open_condition"] == "70020200:50110108"
    assert story[70200101]["open_condition"] == "70020200:50110101"
    assert story[70200101]["story_ids"] == {"1": 10120, "2": 10101}
    for row in story.values():
        ids = row["story_ids"]
        assert ids and set(ids) == {str(i) for i in range(1, len(ids) + 1)}
        assert all(isinstance(key, int) and key > 0 for key in ids.values())


def test_story_gallery_and_original_gaps(tables):
    grouped = {key for row in tables["StoryCgChapter"].values() for key in row["child_ids"].values()}
    gallery = tables["StoryCg"].keys()
    assert grouped & gallery == set(range(70140001, 70140011))
    assert grouped - gallery == set(range(70141001, 70141011))
    assert len(gallery - grouped) == 18
    monsters = tables["StoryMonster"].values()
    assert {row["camp_id"] for row in monsters} == tables["StoryMonsterCamp"].keys()
    for row in monsters:
        for key in ("level", "max_hp", "atk", "def"):
            assert row[key]["__fn__"][0] == "T"
    assert {i for i, row in tables["StoryRelation"].items()
            if row["child_num"] != len(row["child_ids"])} == {70120002, 70120003, 70120005}


def test_arena_maps_opponents_and_rewards(tables):
    level = tables["ArenaLevel"][50300101]
    assert level["card_list"].keys() == level["card_site"].keys() == {"1", "2", "3", "4"}
    assert tables["ArenaMap"][level["arena_map_id"]]["initial_tag"] == 1
    maps = build.read_json((TOOLS / "BaseMap.json").read_bytes())
    assert all(str(row["map_id"]) in maps for row in tables["ArenaMap"].values())
    robots = sorted(tables["ArenaRobot"].values(), key=lambda row: row["region_low"])
    assert all(len(row["robot_group_ids"]) == 6 for row in robots)
    # Adjacent robot regions share an endpoint. Target regions do not.
    assert all(a["region_high"] == b["region_low"] for a, b in zip(robots, robots[1:]))
    rules = sorted(tables["ArenaTargetRule"].values(), key=lambda row: row["region_low"])
    assert rules[0]["region_low"] == 1 and rules[-1]["region_high"] == 2001
    assert all(a["region_high"] + 1 == b["region_low"] for a, b in zip(rules, rules[1:]))
    for row in rules:
        for pos in (1, 2, 3):
            assert row[f"player{pos}_high"] <= row[f"player{pos}_low"]
    rewards = tables["ArenaRankReward"].values()
    season = [row for row in rewards if row["type"] == 2]
    assert Counter(row["phase"] for row in season) == dict.fromkeys(range(7), 18)
    assert all(row["rank_high"] == 1 for row in season)
    weekly = sorted((row["rank_high"], row["rank_low"]) for row in rewards if row["type"] == 3)
    assert weekly == [(1, 1), (2, 2), (3, 10), (11, 100), (101, 200), (201, 500), (501, 1000), (1001, 2000)]


def test_world_boss_schedule_phases_and_spawns(tables):
    chapters = build.read_json((TOOLS / "BaseChapter.json").read_bytes())
    for phase in range(1, 10):
        row = tables["WorldBoss"][50700000 + phase]
        assert row["phase"] == phase and row["next"] == (row["id"] + 1 if phase < 9 else 0)
        assert row["notice_begin"] <= row["notice_end"] == row["challenge_begin"] - 1 < row["challenge_end"]
        assert chapters[str(row["chapter_id"])]["type"] == 34
        assert row["phase_group_id"] == 101 + (phase - 1) % 3
        assert row["boss_id"] in row["monster_id"].values()
        assert all(row[f"reward{i}"] for i in range(1, 4))
    for group, size in ((101, 6), (102, 8), (103, 6)):
        stages = [r for r in tables["WorldBossPhase"].values() if r["group_id"] == group]
        stages.sort(key=lambda row: row["phase"])
        assert [r["phase"] for r in stages] == list(range(1, 8))
        assert [r["duration"] for r in stages] == [26, 25, 25, 25, 25, 25, 28]
        assert [r.get("spawn_group_id") for r in stages] == [None] + [group + 900] * 6
        spawns = [r for r in tables["WorldBossSpawn"].values() if r["group_id"] == group + 900]
        assert {r["time"] for r in spawns} == {0, 3, 6, 9}
        assert len(spawns) == len({r["summon_group_id"] for r in spawns}) == size


def test_world_boss_rank_ranges_only_cover_six_phases(tables):
    rewards = tables["WorldBossReward"].values()
    assert Counter(row["phase"] for row in rewards) == dict.fromkeys(range(1, 7), 15)
    for phase in range(1, 7):
        rows = [row for row in rewards if row["phase"] == phase]
        ranks = sorted((r["rank_high"], r["rank_low"]) for r in rows if r["rank_type"] == 1)
        ratios = sorted(r["rank_low"] for r in rows if r["rank_type"] == 2 and r["rank_high"] == 0)
        assert ranks == [(1, 1), (2, 2), (3, 3), (4, 7), (8, 13), (14, 20), (21, 30), (31, 40), (41, 50)]
        assert ratios == [500, 1000, 2000, 4000, 7000, 10000]
