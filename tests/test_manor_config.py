"""Check D415 exploration snapshots without Lua or the game assets."""

from collections import Counter
import json
import re

import pytest

from tools.extract_mainline_config import TOOLS, serialize


@pytest.fixture(scope="module")
def tables():
    counts = {
        "ManorMap": 9, "ManorGrid": 178, "ManorMapSub": 9, "ManorGoTo": 7,
        "ManorEvent": 389, "ManorNode": 448, "ManorReward": 22, "ManorLevelUp": 5,
        "ActivityGameMap": 210, "ActivityGameMonster": 44,
    }
    result = {}
    for name, count in counts.items():
        data = (TOOLS / f"Base{name}.json").read_bytes()
        rows = json.loads(data)
        assert len(rows) == count
        assert all(str(row["id"]) == key for key, row in rows.items())
        assert serialize(rows) == data
        result[name] = {r["id"]: r for r in rows.values()}
    return result


def test_exploration_coordinates_and_regions(tables):
    maps, grids, regions = tables["ManorMap"], tables["ManorGrid"], tables["ManorMapSub"]
    for row in maps.values():
        assert grids[row["first_site"]["1"]]["map_id"] == row["id"]
    assert grids[75101000]["coordinate"] == {"1": "-3:-31"}
    assert sum(len(g["coordinate"]) for g in grids.values()) == 372
    for grid in grids.values():
        assert grid["map_id"] in maps
        assert all(re.fullmatch(r"-?\d+:-?\d+", xy) for xy in grid["coordinate"].values())
    events = tables["ManorEvent"]
    assert sum("site" in e for e in events.values()) == 165
    # D415 uses region 1 across maps for these 18 rows. Preserve both IDs.
    cross_map = []
    for event in events.values():
        assert event["map_id"] in maps
        if "site" in event:
            assert grids[event["site"]]["map_id"] == event["map_id"]
        if "map_sub_id" in event and regions[event["map_sub_id"]]["map_id"] != event["map_id"]:
            assert (event["map_id"], event["map_sub_id"]) == (75000101, 1)
            cross_map.append(event["id"])
        assert all(required in events for required in event.get("open_pre", {}).values())
    assert sorted(cross_map) == list(range(76801001, 76801019))
    for entry in tables["ManorGoTo"].values():
        assert all(region in regions for region in entry["map_sub_id"].values())
    assert tables["ManorGoTo"][75600103]["event_type"] == {"1": "1:3"}


def test_plot_event_node_chains(tables):
    nodes = tables["ManorNode"]
    plots = [e for e in tables["ManorEvent"].values() if e["type"] in (2, 10)]
    assert Counter(e["type"] for e in plots) == {2: 21, 10: 41}
    starts = {n["group_id"]: n for n in nodes.values() if "pre" not in n}
    assert len(starts) == len(plots)
    seen = set()
    for event in plots:
        group = int(event["parameter"])
        node = starts[group]
        while True:
            assert node["id"] not in seen
            seen.add(node["id"])
            assert (node["group_id"], node["card_id"]) == (group, event["card_id"])
            assert node["cost"] == {"1": "1:21000013:1"}
            if "next" not in node:
                break
            assert set(node["next"]) == {"1"}
            successor = nodes[node["next"]["1"]]
            assert successor["pre"] == {"1": node["id"]}
            node = successor
    assert seen == nodes.keys()


def test_event_windows_and_rewards(tables):
    events = tables["ManorEvent"].values()
    assert sum("group" in e for e in events) == 221
    assert Counter((e["map_id"], e["open_time_type"], e["end_time"])
                   for e in events if "open_time_type" in e) == {
        (75000101, 1, 8): 18, (75010004, 1, 22): 32, (75010007, 1, 22): 32,
    }
    for e in events:
        if "open_time_type" in e:
            assert 1 <= e["open_time"] < e["end_time"]
        elif e["type"] == 10:
            assert e["open_time"] < e["end_time"]
    assert Counter(e["reset_time"]["1"] for e in events if e["reset_type"] == 2) == {"1:0500:MX0": 16}
    assert Counter(tuple(k for k in ("reward", "reward_pool", "drop_reward") if k in e) for e in events) == {
        ("reward",): 204, ("reward_pool",): 15, ("drop_reward",): 55, (): 115,
    }
    levels = {r["level"] for r in tables["ManorLevelUp"].values()}
    assert levels == {1, 2, 3, 4, 5}
    for pool in {e["reward_pool"] for e in events if "reward_pool" in e}:
        rows = [r for r in tables["ManorReward"].values() if r["group_id"] == pool]
        for level in levels:
            assert sum(r["level"]["1"] <= level <= r["level"]["2"] for r in rows) == 1


def test_activity_games_have_separate_ids(tables):
    maps = tables["ActivityGameMap"].values()
    monsters = tables["ActivityGameMonster"].values()
    assert sum("item_site" in row for row in maps) == 197
    assert {row["game_id"] for row in monsters} == {70441010}
    assert all(row["game_id"] != 70441010 for row in maps)
