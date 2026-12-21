"""Small source-only checks for the optional local text archive."""
import json
from pathlib import Path
import subprocess

import pytest

from tools import extract_mainline_config as config, extract_story_text as story


def fixture():
    return {
        "BaseStorySimple": {
            "100": {"id": 100, "type": 4, "key_tag": 1, "next": 200,
                    "remark": {"__fn__": ["T", 810]}},
            "200": {"id": 200, "option_num": 2, "option_next": {"1": "100", "2": "100"}},
            "300": {"id": 300, "next": 404},
        },
        "BasePlotDialog": {"900": {"id": 900, "talk_text": {"__fn__": ["T_S", 99000000001]}}},
        "BaseWord_cn": {"810": {"id": 810, "name": "a\nb", "sub_name": "分支"}},
        "BasePlotWord_cn": {"99000000001": {"id": 99000000001, "name": "对白"}, "7": {"id": 7}},
    }


def test_indices_and_missing_rows():
    tables = fixture()
    files, report = story.project(tables)
    assert json.loads(files["BaseStorySimple.json"]) == tables["BaseStorySimple"]
    assert report["missing_next"] == {"300": 404}
    assert report["choices"] == report["key_tags"] == 1
    words = files["BasePlotWord_cn.lua.txt"].decode().splitlines()
    assert words == ['[7] {}', '[99000000001] {"name": "对白"}']
    key, body = files["BaseWord_cn.lua.txt"].decode().strip().split(" ", 1)
    assert key == "[810]" and json.loads(body) == {"name": "a\nb", "sub_name": "分支"}


def test_foreign_text_keys_and_missing_choices():
    tables = fixture()
    call = tables["BasePlotDialog"]["900"]["talk_text"]["__fn__"]
    for fn, key in (("T", 99000000001), ("T_S", 810)):
        call[:] = fn, key
        with pytest.raises(ValueError, match="talk_text"):
            story.project(tables)
    tables = fixture()
    choices = tables["BaseStorySimple"]["200"]["option_next"]
    choices["1"] = "404"
    with pytest.raises(ValueError, match="target"):
        story.project(tables)
    del choices["1"]
    with pytest.raises(ValueError, match="positions"):
        story.project(tables)


def test_archive_integrity(tmp_path, monkeypatch):
    root = tmp_path / "story"
    monkeypatch.setattr(story, "DESTINATION", root)
    files, _ = story.project(fixture())
    story.publish(files, False)
    story.publish(files, True)
    target = root / "BaseWord_cn.lua.txt"
    target.write_bytes(b"changed")
    with pytest.raises(ValueError, match="BaseWord_cn"):
        story.publish(files, True)
    assert target.read_bytes() == b"changed"
    monkeypatch.setattr(story, "DESTINATION", story.inputs.BASE_ROOT / "story")
    with pytest.raises(ValueError, match="overlap"):
        story.publish(files, False)


def test_two_lua_word_accessors(tmp_path):
    # Run the production projection against a tiny TableData without game files.
    (tmp_path / "Proto.lua").write_text("return {}", encoding="ascii")
    (tmp_path / "TableData.lua").write_text("""
        local row = {id=11, remark=function() return T(810) end,
                     talk_text=function() return T_S(99000000001) end}
        return {GetTable=function() return {[11]=row} end, GetConfig=function() return row end}
    """, encoding="ascii")
    response = subprocess.run([config.lua_command(), "-E", "-", tmp_path.as_posix(), "Test"],
                              cwd=story.inputs.ROOT, input=config.EXPORT, capture_output=True, check=True)
    row = json.loads(response.stdout)["Test"]["11"]
    assert row["remark"] == {"__fn__": ["T", 810]}
    assert row["talk_text"] == {"__fn__": ["T_S", 99000000001]}


def test_manifest_and_portable_source_list():
    meta = json.loads(story.MANIFEST.read_bytes())
    assert meta["version"] == story.inputs.RESOURCE_VERSION
    assert meta["rows"] == dict(BaseStorySimple=34776, BasePlotDialog=48176,
                                BasePlotWord_cn=70874, BaseWord_cn=64625)
    assert (meta["key_tags"], meta["choices"], meta["dialog_texts"], meta["remarks"]) == (113, 280, 47918, 34496)
    files = json.loads((config.TOOLS / "story_source_inventory.json").read_bytes())
    assert len(files) == len({x["file"] for x in files}) == 89
    assert sum(x["file"].endswith("_fui.bytes") for x in files) == 80
    for row in files:
        assert set(row) == {"file", "group", "lines"} and row["lines"] > 0
        assert Path(row["file"]).name == row["file"] and not set("\\:/") & set(row["file"])
