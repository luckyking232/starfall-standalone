-- Exercise all the shared surfaces with and without the persistent UI package.
package.path="runtime/?.lua;"..package.path
CS={UnityEngine={Application={}},System={IO={Directory={}}}}
local ui=dofile("tests/lua/menu_fixture.lua")("")
local gui=CS.FairyGUI
gui.FillType={ScaleFree=4}
local view=require("StandaloneSaveView")
local row={id=99,name="一二三四五六七八九十甲乙",level=60,members=107}
local state={items={row,{id=1,name="第二份"}},row=row,canImport=true,files=true,
  page=1,pages=1,pageSize=3,binCount=0}
local last
local function send(name) last=name end
local function art(parent, key)
  for _,o in ipairs(parent.children) do
    if o.url=="ui://tey9g4p9"..key then
      assert(o.kind=="Loader" and o.fill==4 and o.touchable==false)
      assert(o.width>0 and o.height>0)
      return o
    end
  end
end
view.render(state,send)
assert(art(ui.get("save-card"),"v3tgrmdd"),"missing native panel")
assert(art(ui.get("slot-99"),"xzk6nrmi9") and art(ui.get("slot-1"),"xzk6nrmie"))
assert(art(ui.get("play"),"ket6rm4b"))
ui.click("play");assert(last=="play")
state.dialog="rename"
view.render(state,send)
assert(art(ui.get("dialog"),"v3tgrmdd"))
assert(ui.get("label-input").text==row.name)
ui.click("cancel");assert(last=="cancel")
state.dialog=nil
state.bin=true
view.render(state,send)
assert(not ui.get("play") and ui.get("restore") and ui.get("purge"))
local new=gui.UIObjectFactory.NewObject
gui.UIObjectFactory.NewObject=function(k) if k=="Loader" then error("unavailable") end return new(k) end
state.bin=false
view.render(state,send)
assert(not art(ui.get("save-card"),"v3tgrmdd"))
ui.click("import");assert(last=="import")
ui.click("file-export");assert(last=="file-export")
view.close()
assert(not ui.get("save-manager"))
print("THEME_OK")
