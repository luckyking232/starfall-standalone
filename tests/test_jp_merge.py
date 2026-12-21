"""Checks for the checked-in JP merge manifest and embedded JP script module."""
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]


def test_jp_merge_manifest_matches_the_frozen_resource_delta():
    manifest = json.loads((ROOT / "config/jp-merge.json").read_text(encoding="utf-8"))
    assert manifest["schema"] == 1
    assert manifest["source"] == "starfall-standalone CN D415 frozen resources plus JP-only bundles"
    assert manifest["resourceVersion"] == 134405862109014364
    assert manifest["baselineManifest"] == {"bundles": 7523, "files": 7539}
    assert manifest["mergedManifest"] == {"bundles": 7626, "files": 7642}
    assert manifest["jpScriptBundle"] == {
        "hash": "557cde0e7ee77127a45ae205d32157d4",
        "size": 7190690,
        "scriptCount": 278,
        "sourceName": "assets_lualogic_jp",
    }
    bundles = manifest["extraBundles"]
    assert len(bundles) == 103
    assert len({item["hash"] for item in bundles}) == 103
    named = [item for item in bundles if "name" in item]
    unnamed = sorted(item["hash"] for item in bundles if "name" not in item)
    assert len(named) == 100
    assert unnamed == [
        "45e54a87e671a341980279ca34acc4e7",
        "557cde0e7ee77127a45ae205d32157d4",
        "e6ebbba600baa5505fbb9ab37c411b40",
    ]
    index = manifest["jpOnlyIndex"]
    assert len(index) == 170
    assert len({item["hash"] for item in index}) == 170
    assert sum(item["mergedStandalone"] for item in index) == 100
    assert len(manifest["extraCategoryManifests"]) == 3


def test_embedded_jp_script_module_lists_278_unique_entries():
    source = (ROOT / "runtime/StandaloneJpScripts.lua").read_text(encoding="utf-8")
    entries = re.findall(r'^  \["([^"]+)"\] = "([A-Za-z0-9+/=]+)",$', source, re.M)
    names = [name for name, _ in entries]
    assert len(entries) == 278
    assert names == sorted(names)
    assert len(set(names)) == 278
    assert "ActivityDungeon0001_ActivityDungeonByName" in names
    assert "CrossoverAct01_MiniGameService" in names
    assert "MessageMgr" in names
    assert "play-jp-scripts" in source
