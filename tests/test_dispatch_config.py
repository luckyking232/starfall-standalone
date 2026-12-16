"""D415 dispatch slots, reward windows, amounts and the time unit."""
import json

from tools import extract_mainline_config as config


def table(name):
    data = (config.TOOLS / f"BaseDispatch{name}.json").read_bytes()
    rows = json.loads(data)
    assert data == config.serialize(rows)
    assert all(str(row["id"]) == key for key, row in rows.items())
    return rows


def test_team_slots_and_levels():
    levels = table("Level")
    assert sorted(v["level"] for v in levels.values()) == list(range(1, 21))
    assert all(v["next_exp"] > 0 for v in levels.values())
    teams = table("Team")
    assert len(teams) == 3
    for i, expected in enumerate([(1, 2, 71, 1), (6, 3, 131, 60), (14, 3, 220, 90)], 1):
        team = teams[str(70073300 + i)]
        assert tuple(team[k] for k in ("dispatch_level", "quality_level", "card_level", "card_level_show")) == expected
        assert list(team["job_num"].values()) == [5, 4, 2, 1]
        assert list(team["dispatch_reward"].values()) == [100 * i + j for j in range(1, 5)]


def test_every_unlocked_level_has_one_row_per_duration():
    rewards = table("Reward")
    assert len(rewards) == 168
    used = set()
    for team in table("Team").values():
        for pos, group in team["dispatch_reward"].items():
            for level in range(team["dispatch_level"], 21):
                row, = [r for r in rewards.values() if r["group_id"] == group
                        and r["level_range"]["1"] <= level < r["level_range"]["2"]]
                used.add(row["id"])
                assert row["time"] == (240, 480, 720, 1200)[int(pos) - 1]
                assert row["exadd_rate"] == 20000 and row["exadd_reward"] == row["reward"]
                assert [v.split(":")[1] for v in row["reward"].values()] == ["21000022", "21000025"]
                cost = row["time"] // 20
                assert row["exadd_cost"] == {"1": f"1:21000001:{cost}", "2": f"1:21000024:{cost}"}
    assert len(used) == len(rewards)
