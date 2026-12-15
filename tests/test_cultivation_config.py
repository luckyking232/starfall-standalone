"""Cross-check D415 member data without a resource checkout or Lua installation."""

import sys

import pytest

from tools import build, extract_cultivation_config as growth


def rows(name, count):
    data = build.read_json((growth.TOOLS / f"BaseCard{name}.json").read_bytes())
    assert len(data) == count
    assert all(str(row["id"]) == key for key, row in data.items())
    return {row["id"]: row for row in data.values()}


def test_shared_models_and_internal_levels():
    cards = rows("", 109)
    levels = rows("LevelUp", 6800)
    costs = rows("LevelUpCost", 340)
    models = {row["grow_model_id"] for row in cards.values()}
    assert len(models) == 20
    assert {row["grow_cost_model_id"] for row in cards.values()} == {40003001}
    start = 0
    for cap in (30, 70, 130, 220, 340):
        for level in range(start + 1, cap + 1):
            step = costs[40003001 * 1000 + level]
            assert step["cost_money"] == 1
            if level == cap:
                assert step["next_exp"] == 0
            else:
                assert step["next_exp"] > 0
            for model in models:
                assert levels[model * 1000 + level]["level_show"] == level - start
        start = cap

    assert cards[10000101]["grow_model_id"] == 40002102
    assert costs[40003001001]["next_exp"] == 100
    assert levels[40002102030]["add_attr"] == levels[40002102031]["add_attr"]
    assert levels[40002102281]["level_show"] == 61


def test_quality_and_grade_have_separate_keys_and_terminal_rows():
    cards = rows("", 109)
    quality = rows("QualityUp", 555)
    grades = rows("GradeUp", 666)
    assert {card["star"] for card in cards.values()} == {1, 2, 3, 4, 5}
    assert cards[10000101]["name"] == {"__fn__": ["T", 80101101]}
    for table in (quality, grades):
        assert {key // 1000 for key in table} == set(cards) | {10000225, 10000226}
    for card, base in cards.items():
        assert (base["level"], base["quality"], base["grade"]) == (1, 0, 0)
        assert (base["quality_max"], base["grade_max"]) == (4, 5)
        previous = 0
        for stage, cap in enumerate((30, 70, 130, 220, 340)):
            row = quality[card * 1000 + stage]
            assert (row["card_level_max"], row["card_level_max_show"]) == (cap, cap - previous)
            assert ("cost" in row) == (stage < base["quality_max"])
            previous = cap
        for grade in range(6):
            row = grades[card * 1000 + grade]
            assert row["unlock_skill_id"] == base["unlock_skill_ids"].get(str(grade), 0)
            if grade < base["grade_max"]:
                assert row["cost"]["1"].startswith(f"1:{base['convert_item']}:")
            else:
                assert "cost" not in row


def test_write_and_check_preserve_equivalent_originals(monkeypatch, tmp_path, capsys):
    path = tmp_path / "BaseCard.json"
    snapshot = growth.canonical({"id": 1, "star": 1})
    monkeypatch.setattr(growth, "extract", lambda: {path: snapshot})
    monkeypatch.setattr(sys, "argv", ["extract_cultivation_config", "--write"])
    growth.main()
    assert path.read_bytes() == snapshot
    original = b'{"star": 1, "id": 1}'
    path.write_bytes(original)
    growth.main()
    assert path.read_bytes() == original
    monkeypatch.setattr(sys, "argv", ["extract_cultivation_config", "--check"])
    growth.main()
    for invalid in (b'{"id":1,"star":true}', b'{"id":1,"star":1.0}', b'{"id":1,"star":2}',
                    b'{"id":1,"star":2,"star":1}'):
        path.write_bytes(invalid)
        with pytest.raises(SystemExit) as error:
            growth.main()
        assert error.value.code != 0 and path.name in capsys.readouterr().err
        assert path.read_bytes() == invalid
