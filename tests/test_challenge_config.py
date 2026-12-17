"""Check the D415 paths independently of game assets or a running client."""

import json

import pytest

from tools.extract_mainline_config import TOOLS, serialize


def rows(name):
    data = (TOOLS / f"Base{name}.json").read_bytes()
    table = json.loads(data)
    assert data == serialize(table)
    assert all(str(row["id"]) == key for key, row in table.items())
    return {int(key): row for key, row in table.items()}


@pytest.fixture(scope="module")
def scenes():
    return rows("Chapter"), rows("Stage")


def levels(scenes, kind, chapter_ids, stage_ids):
    chapters, stages = scenes
    assert {k for k, v in chapters.items() if v["type"] == kind} == set(chapter_ids)
    assert {k for k, v in stages.items() if v["chapter_type"] == kind} == set(stage_ids)
    result = []
    for chapter in chapter_ids:
        ordered = chapters[chapter]["stages"]
        for i in range(1, len(ordered) + 1):
            stage = stages[ordered[str(i)]]
            assert stage["chapter_id"] == chapter
            result.append(stage)
    assert [s["id"] for s in result] == list(stage_ids)
    return result


def test_frost_rewards_and_score_tables(scenes):
    targets, scores = rows("StageChallenge"), rows("StageScore")
    assert len(targets) == 27 and len(scores) == 9
    stages = levels(scenes, 8, [50004001], range(50190001, 50190006))
    chapter_goal = scenes[0][50004001]["challenge_condition"]
    assert chapter_goal == 1201 and targets[chapter_goal]["reward"]["1"] == "1:21000001:110"
    used = []
    for i, stage in enumerate(stages):
        goals = stage["challenge_condition"]
        assert goals == {"1": 1001 + i, "2": 1101 + 3*i, "3": 1102 + 3*i, "4": 1103 + 3*i}
        assert all(targets[t]["reward"] for t in goals.values())
        assert stage["sweep_type"] == 1
        factors = stage["score_factor"]
        used.extend(factors.values())
        spans = [list(scores[k]["time_range"].values()) for k in factors.values()]
        assert spans == ([[0, 2700], [2700, 9999]] if i < 4 else [[0, 9999]])
    assert used == list(range(1001, 1010))
    assert scores[1009]["damage_score"] == {"1": 3600, "2": 1}


def test_manor_entrances_are_separate(scenes):
    jumps, events = rows("ManorGoTo"), rows("ManorEvent")
    # The term used by the Rogue button also occurs on the older Expedition panel.
    for link, event_type in [(75600105, 15), (75600106, 13), (75600107, 18), (75600108, 25)]:
        assert jumps[link]["event_type"] == {"1": str(event_type)}
        assert sum(r["type"] == event_type for r in events.values()) == 1
    assert not any(r["type"] == 11 for r in events.values())
    assert not any(r["type"] == 6 for r in scenes[0].values())
    assert not any(r["chapter_type"] == 6 for r in scenes[1].values())
    assert sum(r["chapter_type"] == 9 for r in scenes[1].values()) == 62


def test_mountain_hook_and_breakthrough(scenes):
    hook = levels(scenes, 71, range(50001101, 50001110),
                  [50150000 + 10*c + i for c in range(1, 10) for i in range(1, 4)])
    assert all(s["on_hook_reward"] and s["on_hook_reward_quick"] and not s["sweep_type"] for s in hook)
    costs = [r["next_exp"] for r in rows("SealOnHookLevel").values()]
    assert len(costs) == 25 and costs[:2] == [500, 525] and costs[-1] == 0
    stages = levels(scenes, 72, [50001201], range(50151001, 50151005))
    for i, stage in enumerate(stages):
        assert stage["cost"] == {"1": "1:21000004:40"}
        assert stage["sweep_type"] == 1 and stage["drop_reward"] == {"1": 22051001 + i}
