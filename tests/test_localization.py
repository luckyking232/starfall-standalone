"""Checks for the runtime Chinese overrides of frozen CN word tables."""
import json
from pathlib import Path
import subprocess

from tools import build_localization
from tools.compose_packed_runtime import compose
from tools.toolchain import lua_command

ROOT = Path(__file__).resolve().parents[1]
EXPECTED = {"BaseWord_cn": 517, "BasePlotWord_cn": 804}


def _has_kana(text: str) -> bool:
    return any(
        0x3040 <= ord(char) <= 0x30FF or 0xFF66 <= ord(char) <= 0xFF9D
        for char in text
    )


def test_override_mapping_is_complete_and_format_preserving():
    data = json.loads(build_localization.SOURCE.read_text(encoding="utf-8"))
    assert set(data) == set(EXPECTED)
    for table, expected in EXPECTED.items():
        entries = data[table]
        assert len(entries) == expected, f"{table} override count changed"
        for key, item in entries.items():
            assert key.isdigit()
            source, translated = item["source"], item["zh"]
            assert _has_kana(source), f"{table}[{key}] source no longer needs translation"
            assert translated.strip(), f"{table}[{key}] translation is empty"
            if (table, key) == ("BaseWord_cn", "80882001"):
                # ACE(工藤ともり、CHiCO) is a music credit kept verbatim.
                assert translated == source
            else:
                assert not _has_kana(translated), f"{table}[{key}] still contains kana"
            assert source.count("%s") == translated.count("%s"), f"{table}[{key}] %s drift"
            assert source.count("%%") == translated.count("%%"), f"{table}[{key}] %% drift"
            assert source.count("\n") == translated.count("\n"), f"{table}[{key}] newline drift"
    assert data["BaseWord_cn"]["80101199"]["zh"] == "雪拉"
    assert data["BaseWord_cn"]["80101200"]["zh"] == "蕾姆"


def test_generated_runtime_module_is_current():
    data = json.loads(build_localization.SOURCE.read_text(encoding="utf-8"))
    assert build_localization.OUTPUT.read_bytes() == build_localization.render(data).encode("utf-8")


def test_runtime_wrapper_semantics():
    run = subprocess.run(
        [lua_command(), "-E", "tests/lua/localization_test.lua"], cwd=ROOT,
        capture_output=True, encoding="utf-8", errors="replace", timeout=30,
    )
    assert run.returncode == 0, run.stdout + run.stderr
    assert "LOCALIZATION_OK" in run.stdout


def test_composed_runtime_embeds_localization():
    payload = compose(ROOT / "runtime", ROOT / "config/local-seed.json")
    assert b"local Localization = (function()" in payload
    assert "loc-install".encode() in payload
    assert b"StandaloneLocalization" not in payload  # inlined as an anonymous module