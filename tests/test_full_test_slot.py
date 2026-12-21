"""Exercise the optional packed preset with a fresh, isolated slot directory."""
import subprocess

from tools.compose_packed_runtime import compose
from tools.project_inputs import REFERENCE_ROOT, ROOT
from tools.toolchain import lua_command


def test_full_test_slot(tmp_path):
    import pytest
    if not (REFERENCE_ROOT / "BaseCard.lua").exists():
        pytest.skip("Requires the prepared D415 reference tables")
    args = ROOT / "runtime", ROOT / "config/local-seed.json"
    assert b"slots.testProfile = function" not in compose(*args)
    source = compose(*args, include_test_slot=True).decode()
    # Keep the assembled modules, validation and storage. Stop before Unity login.
    program = """
package.path=".local/reference/?.lua;"..package.path
Proto,TableData=require("Proto"),require("TableData")
CS={UnityEngine={Application={persistentDataPath=arg[1]}},xasset={Assets={}},
    SDKManager={Instance={}},System={IO={Directory={CreateDirectory=function()return true end}}}}
for _,name in ipairs({"LoginMgr","LoginData","LoginService"}) do package.loaded[name]=true end
""" + source.split("  Bootstrap.install(factory(1)", 1)[0] + """
  local ui=dofile("tests/lua/menu_fixture.lua")(root)
  local menu=Menu.new(slots,View,trace)
  menu:show()
  assert(#slots:list()==1)
  local a=assert(factory(1):load()).profile
  assert(a.actor.level==60 and #a.cards==107 and #a.badges==0 and not a.guide)
  assert(a.scenes[1].totalPassed==287 and Towers.passed(a)==200 and a.rogue.cleared==9)
  assert(a.festivals["70060502"] and #a.festivals["70060502"].stages>0)
  ui.create("新旅程")
  assert(assert(factory(2):load()).profile.guide.introPending)
  ui.click("preset")
  ui.click("confirm")
  menu:show()
  assert(#slots:list()==3 and assert(factory(3):load()).profile.actor.level==60)
  assert(assert(factory(2):load()).profile.guide.introPending)
  assert(assert(factory(1):load()).profile.actor.level==60)
end,debug.traceback)
assert(ok,failure)
"""
    script = tmp_path / "preset.lua"
    script.write_text(program, encoding="utf-8")
    for slot in ("2", "3"):
        (tmp_path / "StarfallStandalone/slots" / slot).mkdir(parents=True)
    subprocess.run([lua_command(), "-E", script, tmp_path], check=True, cwd=ROOT, timeout=60)
