"""Host checks for the offline activity projection and optional reading data."""
import subprocess

import pytest

from tools.project_inputs import ROOT
from tools.story_reader import chapters
from tools.toolchain import lua_command


def test_activity_rules():
    subprocess.run([lua_command(), "-E", "tests/lua/activity_rules.lua"], cwd=ROOT,
                   timeout=30, check=True)


def test_festival_windows_and_progress():
    subprocess.run([lua_command(), "-E", "tests/lua/festivals_test.lua"], cwd=ROOT,
                   timeout=60, check=True)


def test_abyss_dungeons_and_rogue_routes():
    subprocess.run([lua_command(), "-E", "tests/lua/depths_test.lua"], cwd=ROOT,
                   timeout=90, check=True)


def test_story_pages(tmp_path):
    file = tmp_path / "text.txt"
    row = "旅人说" * 177 + "。"
    body = "正文\n" + "".join(f"第一幕　章节{i}\n{row}\n" for i in range(30))
    file.write_text(body, encoding="utf-8")
    with pytest.raises(ValueError):
        chapters(file)
    file.write_text(body + "附录 · 说明\n终\n", encoding="utf-8-sig")
    entries = chapters(file)
    assert len(entries) == 31 and entries[-1]["pages"] == [["终"]]
    assert all(1 <= len(page) <= 10 for chapter in entries for page in chapter["pages"])
    assert "".join(line for page in entries[25]["pages"] for line in page) == row
