"""D415 badge snapshots, including effects shared across all four star ratings."""
from collections import Counter
import sys

import pytest

from tools import build, extract_mainline_config as export


@pytest.fixture(scope="module")
def tables():
    result = {}
    counts = {"BaseBadge": 144, "BaseBadgeAttribute": 84, "BaseBadgeLevelUp": 40,
              "BaseBadgeSuit": 24, "BaseBadgeSuitGroup": 12}
    assert set(export.BADGE_TABLES) == set(counts)
    for name, count in counts.items():
        data = (export.TOOLS / f"{name}.json").read_bytes()
        rows = build.read_json(data)
        assert len(rows) == count and data == export.serialize(rows)
        assert all(str(row["id"]) == key for key, row in rows.items())
        result[name] = {row["id"]: row for row in rows.values()}
    return result


def test_badge_pools_and_growth(tables):
    badges = tables["BaseBadge"]
    levels = tables["BaseBadgeLevelUp"]
    attributes = set()
    used = set()
    for badge in badges.values():
        for field in ("main_attribute", "vice_attribute"):
            pool = badge[field]
            weights = [tuple(map(int, entry.split(":"))) for entry in pool.values()]
            assert all(n > 0 for _, n in weights)
            assert len({key for key, _ in weights}) == len(pool)
            attributes.update(key for key, _ in weights)
            if field == "vice_attribute":
                assert len(pool) == 12 and sum(n for _, n in weights) == 910
            else:
                assert sum(n for _, n in weights) == (90 if badge["type"] == 3 else 100)
        cap = {1: 6, 2: 8, 3: 10, 4: 12}[badge["star"]]
        assert cap == badge["level_max"]
        for level in range(cap + 1):
            key = badge["grow_model_id"] * 1000 + level
            row = levels[key]
            assert row["cost_money"] == 1 and row["vice_type"] in (0, 1, 2)
            assert row["next_exp"] == 0 if level == cap else row["next_exp"] > 0
            used.add(key)
    assert attributes == tables["BaseBadgeAttribute"].keys()
    assert used == levels.keys()


def test_suit_candidates_thresholds_and_text_arguments(tables):
    badges, suits = tables["BaseBadge"], tables["BaseBadgeSuit"]
    usage = Counter()
    for group in tables["BaseBadgeSuitGroup"].values():
        members = {i for i, row in badges.items() if row["suit_group_id"] == group["id"]}
        assert len(members) == 12
        assert {(badges[i]["star"], badges[i]["type"]) for i in members} == {
            (star, part) for star in range(1, 5) for part in range(1, 4)}
        names = [badges[i]["name"] for i in sorted(members) if badges[i]["star"] == 1]
        assert group["des"] == {"__fn__": ["T", 80705000, *names]}
        pair = [suits[sid] for sid in group["suit_id"].values()]
        assert sorted(row["equip_num"] for row in pair) == [2, 3]
        for row in pair:
            usage[row["id"]] += 1
            assert len(row["badge_ids"]) == 12 and set(row["badge_ids"].values()) == members
            assert ("add_attr" in row) != ("buff_list" in row)
            assert len(row["des"]["__fn__"]) >= 3
    assert usage == Counter(suits.keys())
    assert suits[40007001]["des"] == {"__fn__": ["T", 80703001, 15]}
    assert {i for i, row in suits.items() if row["equip_num"] == 2 and "buff_list" in row} == {
        40007015, 40007023}


def test_badge_selector_isolated_from_mainline(monkeypatch, tmp_path):
    badge = tmp_path / "BaseBadge.json"
    stage = tmp_path / "BaseStage.json"
    stage.write_bytes(b"untouched")

    def extract(tables):
        assert tables == export.BADGE_TABLES
        return {badge: b"snapshot"}

    monkeypatch.setattr(export, "extract", extract)
    monkeypatch.setattr(sys, "argv", ["extract_mainline_config", "--badges", "--write"])
    export.main()
    assert badge.read_bytes() == b"snapshot"
    badge.write_bytes(b"drift")
    monkeypatch.setattr(sys, "argv", ["extract_mainline_config", "--badges", "--check"])
    with pytest.raises(SystemExit, match="2"):
        export.main()
    assert badge.read_bytes() == b"drift" and stage.read_bytes() == b"untouched"
