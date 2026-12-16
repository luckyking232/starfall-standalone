"""Check D415 mainline references even in a checkout without the assets."""

from collections import Counter
import json
import sys

import pytest

from tools import extract_mainline_config as mainline


@pytest.fixture(scope="module")
def tables():
    result = {}
    for name, count in (("BaseStage", 4515), ("BaseChapter", 589), ("BaseMonsterGroup", 2721), ("BaseMap", 183)):
        data = (mainline.TOOLS / f"{name}.json").read_bytes()
        rows = json.loads(data)
        assert len(rows) == count
        assert all(str(row["id"]) == key for key, row in rows.items())
        assert mainline.serialize(rows) == data
        result[name] = {row["id"]: row for row in rows.values()}
    return result


def test_chapter_membership_and_branches(tables):
    chapters, stages = tables["BaseChapter"], tables["BaseStage"]
    members = []
    for chapter in chapters.values():
        for direction in ("pre", "next"):
            assert chapter[direction] == 0 or chapter[direction] in chapters
        ids = chapter["stages"]
        assert set(ids) == {str(i) for i in range(1, len(ids) + 1)}
        for key in ids.values():
            stage = stages[key]
            assert (stage["chapter_id"], stage["chapter_type"]) == (chapter["id"], chapter["type"])
            members.append(key)
    assert len(members) == len(set(members)) == 4422
    assert sum("chapter_id" not in s for s in stages.values()) == 83
    listed = set(members)
    orphaned = {key: s["chapter_id"] for key, s in stages.items() if "chapter_id" in s and key not in listed}
    assert orphaned == dict.fromkeys(range(50112601, 50112611), 50000126)
    assert 50000126 not in chapters and chapters[50000125]["next"] == 0
    assert Counter(len(s.get("next", {})) for s in stages.values()) == {0: 807, 1: 3704, 3: 4}
    assert all(target in stages for s in stages.values() for target in s.get("next", {}).values())
    assert stages[50130503]["next"] == {"1": 50130504, "2": 50130505, "3": 50130506}


def test_stage_types_and_maps(tables):
    stages, chapters = tables["BaseStage"], tables["BaseChapter"]
    groups, maps = tables["BaseMonsterGroup"], tables["BaseMap"]
    assert Counter(s["type"] for s in stages.values()) == {1: 3987, 3: 528}
    assert Counter(s["sweep_type"] for s in stages.values()) == {0: 3832, 1: 683}
    for stage in stages.values():
        if stage["type"] == 3:
            assert "story_id" in stage and "monster_group_list" not in stage and "map_id" not in stage
        else:
            assert set(stage["monster_group_list"]) == {"1"}
            assert stage["monster_group_list"]["1"] in groups and stage["map_id"] in maps
    assert all(m["role_site"].keys() == m["role_site_type"].keys() for m in maps.values())
    assert sum("monster_list" not in g for g in groups.values()) == 14
    for group in groups.values():
        kind = "monster" if "monster_list" in group else "building"
        assert group[kind + "_list"].keys() == group[kind + "_site"].keys()
        if kind == "building":
            assert group["building_camp"].keys() == group["building_list"].keys()
    first = groups[50210101]
    assert [(first["monster_list"][str(i)], first["monster_site"][str(i)]) for i in range(1, 4)] == [
        (31010101, 1102), (31010102, 1104), (31010103, 1303)]

    main = [s for s in stages.values() if s["chapter_type"] == 1]
    assert Counter(s["type"] for s in main) == {1: 165, 3: 132}
    assert all(s["sweep_type"] == 0 for s in main)
    assert sum(c["type"] == 1 for c in chapters.values()) == 25
    assert Counter(s["type"] for s in main if s["chapter_id"] in chapters) == {1: 160, 3: 127}
    assert stages[50110101]["cost"] == {"1": "1:21000004:5"}
    assert stages[50110101]["next"] == {"1": 50110102}
    assert stages[50110102]["monster_group_list"] == {"1": 50210101}
    assert stages[50110102]["map_id"] == 10402


def test_sweep_markers_and_explicit_stamina_costs(tables):
    stages = [row for row in tables["BaseStage"].values() if row["sweep_type"] == 1]
    assert len(stages) == 683 and len({s["chapter_id"] for s in stages}) == 105
    assert all(s["type"] == 1 and s["monster_group_list"] for s in stages)
    assert Counter((s["challenge_num"], "cost" in s) for s in stages) == {
        (-1, True): 95, (-1, False): 178, (1, False): 410,
    }
    assert {s["chapter_type"] for s in stages if s["challenge_num"] == 1} == {23}
    assert {s["chapter_type"] for s in stages if s["challenge_num"] == -1 and "cost" not in s} == {
        8, 22, 61, 62, 63,
    }
    priced = [s for s in stages if "cost" in s]
    assert {s["chapter_type"] for s in priced} == {11, 12, 13, 14, 15, 41, 42, 43, 72}
    assert all(set(s["cost"]) == {"1"} for s in priced)
    distribution = {5: 1, 10: 18, 15: 19, 20: 27, 25: 6, 30: 20, 40: 4}
    assert Counter(s["cost"]["1"] for s in priced) == {
        f"1:21000004:{price}": count for price, count in distribution.items()
    }


def test_accessors_do_not_swallow_neighboring_fields(tables):
    chapters, stages = tables["BaseChapter"], tables["BaseStage"]
    assert chapters[50000101]["name"] == {"__fn__": ["T", 80200000, 1]}
    assert chapters[50000601]["show_type"] == 0
    assert stages[50110101]["name"] == {"__fn__": ["T", 80220001, "01"]}
    assert stages[50130101]["name"] == {"__fn__": ["T", 80202101]}
    assert stages[50130101]["name_subtitle"] == {"__fn__": ["T", 80220002, {"__fn__": ["T", 80220003]}, 1]}
    assert stages[50130101]["stage_level"] == 1
    assert stages[50170011]["rounds"] == stages[50170011]["difficulty_level"] == 1
    assert stages[50180001]["stat_type"] == 1
    assert stages[50190001]["buff_add_trigger_des"] == {"__fn__": ["T", 80970014, 1.67, 80]}


def test_check_detects_drift_without_overwriting(monkeypatch, tmp_path, capsys):
    snapshots = {tmp_path / f"{name}.json": name.encode() for name in mainline.TABLES}
    monkeypatch.setattr(mainline, "extract", lambda: snapshots)
    monkeypatch.setattr(sys, "argv", ["extract_mainline_config", "--write"])
    mainline.main()
    assert {path: path.read_bytes() for path in snapshots} == snapshots
    monkeypatch.setattr(sys, "argv", ["extract_mainline_config", "--check"])
    mainline.main()
    stage = tmp_path / "BaseStage.json"
    stage.write_bytes(b"changed")
    with pytest.raises(SystemExit) as error:
        mainline.main()
    assert error.value.code != 0 and stage.name in capsys.readouterr().err
    assert stage.read_bytes() == b"changed"
