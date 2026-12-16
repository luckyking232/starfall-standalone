"""D415 TideDungeon uses 3 scene types and 9 building-based stages."""
import json

from tools import extract_mainline_config as config


def table(name):
    return json.loads((config.TOOLS / f"Base{name}.json").read_bytes())


def test_tide_chapters_stage_goals_and_buildings():
    chapters, stages = table("Chapter"), table("Stage")
    groups, maps = table("MonsterGroup"), table("Map")
    kinds = {61, 62, 63}
    assert sum(c["type"] in kinds for c in chapters.values()) == 3
    assert sum(s["chapter_type"] in kinds for s in stages.values()) == 9
    for i in range(3):
        chapter = chapters[str(50001001 + i)]
        assert chapter["type"] == 61 + i
        assert list(chapter["stages"].values()) == [50180001 + 10 * i + j for j in range(3)]
        for j, sid in enumerate(chapter["stages"].values()):
            stage = stages[str(sid)]
            assert stage["chapter_type"] == chapter["type"] and stage["chapter_id"] == chapter["id"]
            assert stage["type"] == 1 and str(stage["map_id"]) in maps
            assert stage["limit_frame"] == 3600 and stage["win_condition"] == f"2::{56 + j * 14}"
            assert stage["monster_group_list"] == {"1": 50282001 + i * 10 + j}
            group = groups[str(stage["monster_group_list"]["1"])]
            assert group["building_list"] == {"1": 13320011 + 100 * i + 10 * j}
            assert group["building_camp"] == {"1": 2} and set(group["building_site"]) == {"1"}
            assert not group.get("monster_list")
            assert list(stage["first_reward"].values()) == [
                "1:21000001:40", f"1:21010103:{30 if j == 2 else 20}", "1:21000003:25000",
            ]
