"""Offline slots round-trip via the very same document handoff as Android."""
import json
import os
import subprocess
import sys

import pytest

from tools.toolchain import lua_command
from tools.project_inputs import ROOT


def test_file_round_trip(tmp_path):
    for slot in [1, 2, 3, 4]:
        d = tmp_path / "StarfallStandalone"
        (d if slot == 1 else d / "slots" / str(slot)).mkdir(parents=True)
    subprocess.run([lua_command(), "-E", "tests/lua/save_files.lua", tmp_path], cwd=ROOT, check=True, timeout=40,
                   env={**os.environ, "PACKED_STORE_TEST_PYTHON": sys.executable})


def test_release_runtime_includes_both_save_bridges():
    from tools.compose_packed_runtime import compose
    payload = compose(ROOT / "runtime", ROOT / "config/local-seed.json")
    assert payload.count(b"slots.documents = Documents.new(") == 1
    assert payload.count(b"slots.importer = Import.new(") == 1


def test_release_save_contract():
    from tools import build_packed, import_module
    contract = json.loads((ROOT / "config/runtime-contract.json").read_text(encoding="utf-8"))
    assert set(contract["removedPermissions"]) == build_packed.REMOVE_PERMISSIONS == {"android.permission.READ_PHONE_STATE"}
    assert set(contract["accountImport"]["additionalAssets"]) | {contract["localSaveFiles"]["asset"]} == import_module.MODULE_FILES
    assert {"StandaloneDocuments", "StandaloneImportAndroid", "StandaloneImport"} <= set(contract["entry"]["runtimeComposition"])
    manifest = (ROOT / "base/official-build23/apk/AndroidManifest.xml").read_bytes()
    assert import_module.audit_manifest(build_packed.rewrite_packed_manifest(manifest))


def test_document_bridge():
    from tools import import_module
    if not os.environ.get("STARFALL_ANDROID_SDK"):
        pytest.skip("requires Android SDK 35")
    code = import_module.build_documents()
    assert code.startswith(b"dex\n") and b"CREATE_DOCUMENT" in code and b"OPEN_DOCUMENT" in code
    assert b"android.provider.extra.INITIAL_URI" in code and b"primary:Documents" in code
    assert b"LoginActivity" not in code and b"android.permission" not in code and b"HttpURLConnection" not in code
