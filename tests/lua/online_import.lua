  local ui=dofile("tests/lua/menu_fixture.lua")(root)
  local menu=Menu.new(slots,View,trace)
  local updates,opened={},0
  UpdateManager={AddUpdateHandler=function(f) updates[f]=true end,RemoveUpdateHandler=function(f) updates[f]=nil end}
  slots.importer=Import.new(standalone,json,seed,validate,function()
    opened=opened+1
  end)
  local function read(path)
    local f=io.open(standalone..path,"rb")
    if not f then return nil end
    local txt=f:read("a"); f:close(); return txt
  end
  local function returned(data, expected)
    data.request=read("import.request")
    assert(data.request and #data.request>0)
    local f=assert(io.open(standalone.."import.result","wb"))
    f:write(json.encode(data));f:close()
    for tick in pairs(updates)do tick() end
    assert(not next(updates) and not read("import.result") and not read("import.request"))
    assert(#slots:list()==expected)
  end
  local function sample()
    return json.decode([[{"schema":1,"actor":{"name":"测试团长","level":30,"createStamp":1700000000,"exp":100,
      "uin":991100,"openId":"do-not-keep","deviceId":"other-device","faceId":12001011},
      "cards":[{"cardId":10000101,"cardUid":987654,"level":1,"grade":0,"quality":0,"exp":0,"skill2Level":{},"ownFashionIds":{}}],
      "items":[{"itemId":21000001,"count":68,"expireStamp":0,"itemUid":123456789},{"itemId":21000003,"count":73,"expireStamp":1}],
      "fashions":{},"teams":[{"teamId":1,"name":"首队","cardIds":[10000101]}],"badges":[],"sealWear":[],
      "storyList":[],"plotIdLst":[],"cardEvents":[],"storyMonsterIds":[],"clickedStoryEventId":[],
      "scenes":[{"sceneType":1,"currentChapter":50000101,"currentStage":50110101,"totalPassed":0}],
      "password":"never-store","_store":{"receipts":{"fake":true}},"purchase":{"amount":123}}]])
  end
  menu:show()
  assert(ui.get("import") and not read("profile.json") and opened==0)
  ui.click("import")
  returned(sample(),0)
  assert(ui.get("confirm") and not read("profile.json"))
  ui.click("cancel")
  assert(not read("profile.json") and not read("import.request"))
  ui.create("原档")
  local original=read("profile.json")
  assert(opened==1)
  ui.click("import"); assert(opened==2)
  returned({status="cancelled"},1)
  assert(read("profile.json")==original)
  local realTime=os.time
  ui.click("import")
  os.time=function() return realTime()+601 end
  for tick in pairs(updates) do tick() end
  os.time=realTime
  assert(not next(updates) and ui.get("slot-error") and not read("import.request"))
  assert(read("profile.json")==original)
  ui.click("import")
  local staleResult=sample()
  staleResult.request="1-1"
  local staleFile=assert(io.open(standalone.."import.result","wb"))
  staleFile:write(json.encode(staleResult));staleFile:close()
  for tick in pairs(updates)do tick() end
  assert(not next(updates) and ui.get("slot-error") and not read("import.result"))
  assert(read("profile.json")==original)
  ui.click("import");returned({status="error"},1)
  assert(ui.get("slot-error") and not read("slots/2/profile.json"))
  ui.click("import")
  local broken=sample();broken.items=nil
  returned(broken,1)
  assert(ui.get("slot-error") and not read("slots/2/profile.json"))
  ui.click("import");returned(sample(),1)
  ui.click("cancel")
  assert(not read("slots/2/profile.json"))
  ui.click("import");returned(sample(),1)
  local stale=ui.get("confirm").onClick.handler
  ui.click("confirm")
  stale()
  assert(#slots:list()==2)
  local saved=assert(factory(2):load()).profile
  assert(saved.actor.level==30 and saved.actor.uin==10001 and saved.actor.openId=="standalone-local")
  assert(saved.actor.name=="测试团长" and #saved.items==1 and saved.items[1].count==68)
  assert(saved.items[1].uin==10001 and saved.items[1].itemUid~=123456789)
  assert(saved.cards[1].cardUid~=987654 and saved.teams[1].cardIds[1]==10000101)
  assert(not saved.purchase and not saved.guide and not read("slots/2/profile.json"):find("never%-store"))
  assert(not read("slots/2/profile.json"):find("do%-not%-keep"))
  assert(read("profile.json")==original)
  for _,mutate in ipairs({
    function(s) s.cards[1].cardId=1234 end,
    function(s) s.cards[2]=s.cards[1] end,
    function(s) s.cards[1].quality=500 end,
    function(s) s.teams[1].cardIds[1]=10000199 end,
    function(s) s.items[1].count=-4 end,
    function(s) s.scenes[1].currentChapter=999999 end,
    function(s) s.schema=59 end,
  })do
    local s=sample();mutate(s);ui.click("import");returned(s,2)
    assert(ui.get("slot-error") and not read("slots/3/profile.json"))
  end
  ui.click("import");ui.click("cancel")
  assert(not next(updates) and not read("import.request"))
  assert(read("profile.json")==original)
  local file=assert(io.open(arg[1].."/roster.json","rb"))
  local full=json.decode(file:read("a"))
  file:close()
  full.items[#full.items+1]={itemId=21090326,count=9,expireStamp=0}
  full.sealWear[1].bigSealAddUpLevel=1
  local jobKey=tostring(full.sealWear[1].job)
  full.scenes[1].totalPassed=0
  local saved2=read("slots/2/profile.json")
  ui.click("import");returned(full,2)
  assert(ui.get("confirm"),"full roster failed")
  ui.click("confirm")
  local endgame=assert(factory(3):load()).profile
  assert(#endgame.cards==107 and endgame.actor.level==60 and endgame.scenes[1].totalPassed==287)
  assert(endgame.cards[1].grade==5 and endgame.cards[1].skill2Level["41001101"]==3)
  assert(#endgame.teams[1].cardIds==8 and endgame.seals["1"])
  assert(endgame.importReserve.items[1].itemId==21090326 and endgame.importReserve.items[1].count==9)
  assert(endgame.importReserve.sealAmplification[jobKey]==1 and endgame.seals[jobKey].bigSealAddUpLevel==0)
  assert(#endgame.items==#full.items-1 and validate(endgame))
  for _,item in ipairs(endgame.items) do assert(item.itemId~=21090326) end
  assert(read("profile.json")==original and read("slots/2/profile.json")==saved2)
end,debug.traceback)
assert(ok,failure)
