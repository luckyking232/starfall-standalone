"""Cross-check D415 seal snapshots without a resource checkout or Lua."""
import pytest

from tools import build
from tools.extract_mainline_config import TOOLS, serialize


@pytest.fixture(scope="module")
def tables():
    result = {}
    counts = {"BaseSeal": 120, "BaseSealJob": 4, "BaseSealBigLevelUp": 1084,
              "BaseSealBigQualityUp": 36, "BaseSealBigAddUp": 44, "BaseSealOnHookLevel": 25}
    for name, count in counts.items():
        data = (TOOLS / f"{name}.json").read_bytes()
        rows = build.read_json(data)
        assert len(rows) == count and data == serialize(rows)
        assert all(str(row["id"]) == key for key, row in rows.items())
        result[name] = {row["id"]: row for row in rows.values()}
    return result


def test_jobs_sockets_and_recipes(tables):
    jobs = tables["BaseSealJob"]
    seals = tables["BaseSeal"]
    assert [(jobs[i]["job"], jobs[i]["seal_big_id"]) for i in range(21170001, 21170005)] == [
        (1, 21180001), (2, 21180002), (4, 21180003), (5, 21180004)]
    attributes = {1: 40000103, 2: 40000104, 3: 40000102}
    expected = set()
    for job in jobs.values():
        assert job["holes"] == {"1": 1, "2": 2, "3": 3}
        for slot in job["holes"].values():
            expected.update((job["job"], slot, level) for level in range(1, 11))
    assert {(row["job"], row["attr_type"], row["level"]) for row in seals.values()} == expected
    for row in seals.values():
        job, slot, level = row["job"], row["attr_type"], row["level"]
        attr, number = row["value"]["1"].rsplit(":", 1)
        assert attr == f"1:{attributes[slot]}" and int(number) > 0
        if level == 10:
            assert not {"cost", "cost_seal", "next_seal_id", "pro", "cost_lucky", "add_pro"} & row.keys()
            continue
        target = seals[row["next_seal_id"]]
        assert (target["job"], target["attr_type"], target["level"]) == (job, slot, level + 1)
        assert row["cost_seal"] == 2 and row["cost"] == {"1": "1:21000003:1000"}
        if level <= 3:
            assert row["pro"] == 10000 and "cost_lucky" not in row and "add_pro" not in row
        else:
            assert row["cost_lucky"] == {"1": f"1:21000023:{level - 3}"}
            assert row["add_pro"] == 1000 * (level - 3)
            assert row["pro"] + row["add_pro"] == 10000


def test_main_seal_curves(tables):
    caps = [15, 30, 45, 75, 105, 135, 180, 225, 270]
    for job in tables["BaseSealJob"].values():
        base = job["seal_big_id"] * 1000
        index = job["seal_big_id"] - 21180000
        for level in range(271):
            row = tables["BaseSealBigLevelUp"][base + level]
            assert ("add_attr" in row) == (level > 0)
            if level in (0, 270):
                assert "cost" not in row
            else:
                amount = int(row["cost"]["1"].split(":")[2])
                assert amount > 0
                assert row["cost"] == {"1": f"1:{21000500 + index}:{amount}", "2": f"1:21000003:{amount}"}
        for quality, cap in enumerate(caps):
            rank = tables["BaseSealBigQualityUp"][base + quality]
            assert rank["level_max"] == cap and rank["show_type"] == quality
            assert [int(rank["cost"][str(i)].split(":")[1]) for i in range(1, 4)] == [
                21000003, 21000510 + index, 21000521]
        assert tables["BaseSealBigAddUp"][base] == {"id": base}
        for step in range(1, 11):
            row = tables["BaseSealBigAddUp"][base + step]
            assert row["add_attr"] == 1000 * step and row["level_condition"] == 10
            assert ("cost" in row) == (step < 10)


def test_hook_experience_has_its_own_key_space(tables):
    rows = tables["BaseSealOnHookLevel"]
    exp = [rows[21000030 * 1000 + level]["next_exp"] for level in range(1, 26)]
    assert exp[0] == 500 and exp[-2:] == [16156, 0]
    assert all(a < b for a, b in zip(exp, exp[1:-1]))
