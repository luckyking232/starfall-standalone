package.path="runtime/?.lua;"..package.path
if package.config:sub(1,1)=="\\" then
  local python=assert(os.getenv("PACKED_STORE_TEST_PYTHON"))
  os.rename=function(src,dst)
    return os.execute(('""%s" "tests/test_packed_store.py" --replace "%s" "%s""'):format(python,src,dst))
  end
end
local root=arg[1]
local dir=root.."/StarfallStandalone/"
local function read(path)
  local f=io.open(path,"rb")
  if not f then return end
  local data=f:read("a"); f:close()
  return data
end
local function write(path,value)
  local f=assert(io.open(path,"wb"))
  assert(f:write(value));assert(f:close())
end
local json=require("StandaloneJson")
local seed=json.decode(assert(read("config/local-seed.json")))
local Store,Slots=require("PackedStore"),require("StandaloneSlots")
local function factory(id)
  return Store.new(root,json,seed,nil,function(p)
    return p.schema==1 and p.actor.uin==10001 and p.actor.openId=="standalone-local" and #p.cards>0
  end,nil,id)
end
local updates={}
UpdateManager={AddUpdateHandler=function(f) updates[f]=true end,RemoveUpdateHandler=function(f) updates[f]=nil end}
CS={UnityEngine={Application={}},System={IO={Directory={}}}}
local ui=dofile("tests/lua/menu_fixture.lua")(root)
local slots=Slots.new(factory)
local menu=require("StandaloneSaveMenu").new(slots,require("StandaloneSaveView"),function()end)
local calls=0
slots.documents=require("StandaloneDocuments").new(dir,function() calls=calls+1 end)
local function finish(status,raw)
  local key=assert(read(dir.."save-file.request"))
  if raw then write(dir.."save-file.input",raw) end
  write(dir.."save-file.result",key.." "..status)
  for f in pairs(updates) do f() end
  assert(not next(updates))
  for _,k in ipairs({"request","result","input","output"}) do assert(not read(dir.."save-file."..k)) end
end
menu:show()
assert(ui.get("file-import") and not ui.get("file-export"))
ui.click("file-import");finish("cancel")
assert(not read(dir.."profile.json") and not ui.get("slot-error"))
ui.click("file-import")
write(dir.."save-file.result","1234567800-99-read-0 loaded")
for tick in pairs(updates) do tick() end
assert(ui.get("slot-error") and not next(updates) and not read(dir.."save-file.request"))
ui.click("file-import")
local realTime=os.time
os.time=function() return realTime()+603 end
for tick in pairs(updates) do tick() end
os.time=realTime
assert(ui.get("slot-error") and not next(updates) and not read(dir.."save-file.request"))
ui.create("登山")
local prior=assert(factory(1):load())
assert(factory(1):transact(prior.revision,"mail:demo",{mailId=9},function(p,alloc)
  p.actor.level=24;p.actor.exp=141;p.items[1].count=4567
  p.exportTest=alloc()
  return {granted=true}
end))
menu:show()
local main,backup=assert(read(dir.."profile.json")),assert(read(dir.."profile.backup.json"))
ui.click("file-export")
local raw=assert(read(dir.."save-file.output"))
assert(raw==main)
finish("saved")
assert(ui.get("file-saved"))
ui.click("file-import");finish("loaded",raw)
assert(ui.get("confirm") and not read(dir.."slots/2/profile.json"))
ui.click("cancel")
assert(not read(dir.."slots/2/profile.json"))
for _,bad in ipairs({"", "{", "{}", "not a save", '{"schema":99}', raw:sub(1,-5),
    raw:gsub('"uin":10001','"uin":1122'),(raw:gsub('"session":0','"session":-4'))}) do
  ui.click("file-import");finish("loaded",bad)
  assert(ui.get("slot-error") and not read(dir.."slots/2/profile.json"))
end
ui.click("file-import");finish("loaded",raw)
local stale=ui.get("confirm").onClick.handler
ui.click("confirm");stale()
assert(#slots:list()==2)
local s2=assert(factory(2):load())
assert(s2.slotName=="登山" and s2.session==0 and s2.profile.actor.level==24)
assert(json.encode(s2.profile)==json.encode(factory(1):load().profile))
assert(factory(2):receipt("mail:demo").result.granted)
local row=slots:list()[2]
assert(factory(2):rename("另一个档",row.revision))
local x,why=slots:exportFile(row)
assert(not x and why=="REVISION_CONFLICT")
menu:show()
ui.click("file-import");finish("loaded",backup);ui.click("confirm")
assert(#slots:list()==3 and factory(3):load().profile.actor.level==1)
local secondBytes=assert(read(dir.."slots/2/profile.json"))
local duplicate,reason=factory(2):importFile(raw,"不允许覆盖")
assert(not duplicate and reason=="SLOT_EXISTS" and read(dir.."slots/2/profile.json")==secondBytes)
local newer,newerReason=slots:previewFile('{"schema":99}')
assert(not newer and newerReason=="STORAGE_NEWER_VERSION")
ui.click("file-export");finish("error")
assert(ui.get("slot-error") and not ui.get("file-saved"))
ui.click("file-export");finish("denied")
assert(ui.get("slot-error").text:find("Documents",1,true) and not ui.get("file-saved"))
ui.click("file-import");finish("denied")
assert(ui.get("slot-error").text:find("Documents",1,true) and #slots:list()==3)
ui.click("file-import");finish("large")
assert(ui.get("slot-error"))
ui.click("file-import");ui.click("cancel")
assert(not next(updates) and not read(dir.."save-file.request"))
ui.click("bin")
assert(not ui.get("file-import") and not ui.get("file-export"))
assert(read(dir.."profile.json")==main and read(dir.."profile.backup.json")==backup)
assert(calls>5)
print("FILE_TRANSFER_OK")
