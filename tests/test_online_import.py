"""Offline contract checks. No live account or network is used."""
import json
import os
import subprocess

import pytest

from tools.compose_packed_runtime import compose, test_slot_seed as generate_roster
from tools.project_inputs import ROOT, REFERENCE_ROOT
from tools.toolchain import java_command, lua_command


def test_snapshot_queries(tmp_path):
    assert (ROOT / "importer/AccountSnapshot.java").exists(), "missing account projection"
    from tools import import_module
    if not import_module.available():
        pytest.skip("Set STARFALL_XL_SOURCE for the pinned Android login client")
    source = tmp_path / "Wire.java"
    source.write_bytes(import_module.source("Wire"))
    subprocess.run([java_command("javac"), "-encoding", "UTF-8", "-d", str(tmp_path), str(source),
                    "importer/AccountSnapshot.java", "tests/AccountSnapshotTest.java"], check=True, cwd=ROOT)
    subprocess.run([java_command("java"), "-ea", "-cp", str(tmp_path),
                    "cn.starfall.gacha.local.AccountSnapshotTest"], check=True, timeout=15)


def test_import_uses_real_store(tmp_path):
    assert (ROOT / "runtime/StandaloneImport.lua").exists(), "missing save import"
    if not (REFERENCE_ROOT / "BaseCard.lua").exists():
        pytest.skip("Requires the D415 references")
    args = ROOT / "runtime", ROOT / "config/local-seed.json"
    src = compose(*args).decode()
    assert "slots.importer =" in src
    start = """
package.path=".local/reference/?.lua;"..package.path
Proto,TableData=require("Proto"),require("TableData")
CS={UnityEngine={Application={persistentDataPath=arg[1]}},xasset={Assets={}},
    SDKManager={Instance={}},System={IO={Directory={CreateDirectory=function()return true end}}}}
for _,name in ipairs({"LoginMgr","LoginData","LoginService"}) do package.loaded[name]=true end
"""
    # Exercise all 107 D415 characters and the end-of-chapter cursor through
    # the same public data format, never a copied device save.
    full = json.loads(generate_roster())
    for card in full["cards"]:
        card.setdefault("ownFashionIds", {})
    full["sealWear"] = [dict(row, job=int(key)) for key, row in full.get("seals", {}).items()]
    full["fashions"] = full.get("unboundFashions", {})
    full["scenes"] = full["scenes"][:1]
    for key in ("plotIdLst", "storyMonsterIds", "clickedStoryEventId", "cardEvents"):
        full.setdefault(key, [])
    (tmp_path / "roster.json").write_text(json.dumps(full, ensure_ascii=False), encoding="utf-8")
    body = (ROOT / "tests/lua/online_import.lua").read_text(encoding="utf-8")
    runner = tmp_path / "check.lua"
    runner.write_text(start + src.split("  Bootstrap.install(factory(1)", 1)[0] + body, encoding="utf-8")
    for slot in (2, 3):
        (tmp_path / f"StarfallStandalone/slots/{slot}").mkdir(parents=True)
    subprocess.run([lua_command(), "-E", runner, tmp_path], check=True, cwd=ROOT, timeout=35)


def test_import_apk():
    assert (ROOT / "tools/import_module.py").exists(), "missing Android import module"
    from tools import import_module as imp
    if not os.environ.get("STARFALL_ANDROID_SDK") or not imp.available():
        pytest.skip("Requires Android SDK and XL login sources")
    module = imp.build()
    assert set(module) == {"assets/standalone/import.dex", "assets/standalone/documents.dex"}
    assert b"CREATE_DOCUMENT" in module["assets/standalone/documents.dex"]
    dex = module["assets/standalone/import.dex"]
    assert dex.startswith(b"dex\n")
    assert b"CredentialStore" not in dex and b"CredentialRenewal" not in dex
    assert b"AccountSnapshot" in dex and b"BiliAuthActivity" in dex and b"TapLoginController" in dex
    assert b"ImportPanel" in dex
    assert b"getActiveNetwork" in dex and "当前设备未联网".encode() in dex
    assert "无法清理旧登录状态".encode() not in dex


def test_client_config_whitelist(tmp_path):
    from tools import import_module as imp
    config = tmp_path / "bilibili-client.json"
    config.write_text('{}')
    with pytest.raises(ValueError):
        imp.bili_asset(config)
    config.write_text(json.dumps(dict(merchant_id="1", app_id="2", server_id="3", client_key="test_value", ignore="x")))
    assert "ignore" not in json.loads(imp.bili_asset(config))
