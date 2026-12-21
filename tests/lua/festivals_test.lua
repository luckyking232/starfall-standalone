-- D415 data, original wire schema and the same inventory writer as the APK.
package.path="runtime/?.lua;.local/reference/?.lua;"..package.path
local json=require("StandaloneJson")
local pb,protoc=dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
package.loaded.Protoc,package.loaded.pb=protoc,pb
Proto=require("Proto")
protoc:load(Proto.Schema)
pb.option("use_default_values")
TableData=require("TableData")
local function seed()
  local f=assert(io.open("config/local-seed.json","rb"))
  local p=json.decode(f:read("a"))
  f:close()
  return p
end
local p=seed()
local clock=require("StandaloneClock").new()
local events=require("StandaloneFestivals")
local shared={json=json,clock=clock,limits={},items=require("StandaloneItems"),rewards=require("StandaloneRewards"),
  wallet=require("StandaloneWallet"),members=require("StandaloneMembers"),festivals=events}
local now=1797402000
p.actor.createStamp=now-15*86400
p.actor.level=60
local ctx={now=now}
local i=100000
local function allocate() i=i+1;return i end
local original={signInAct={},stageAct={},searchAct={},turnAct={},dropAct={}}
local r={GetActivityAllReq=function() return original end,GetFeatureScheduleReq=function()return {} end}
local function write(name,apply,_,project)
  r[name]=function(q)
    local copy=json.decode(json.encode(p))
    local row,reason=apply(copy,q,{},allocate,ctx.now)
    if not row then return nil,reason end
    assert(json.decode(json.encode(row)))
    for k,v in pairs(copy) do p[k]=v end
    return project and project(row) or row
  end
end
events.bind(r,p,write,json,shared)
shared.passport=require("StandalonePassport")
shared.passport.bind(r,p,write,json,shared)
require("PassportData")
ActivityDungeonData={GetShowId=function() return events.current(p).show end}
local function check(name,q)
  local result,code=r[name.."Req"](q or {},ctx)
  assert(result,name.." "..tostring(code).." "..p.festivalId)
  return pb.decode(name.."Rsp",pb.encode(name.."Rsp",result))
end
local catalog=events.catalog()
assert(#catalog==40 and events.current(p).id==70060502)
local seen,stages,games,signs={},0,0,0
for _,e in ipairs(catalog) do
  assert(not seen[e.show]);seen[e.show]=true
  p.festivalId=e.id
  local infos=check("GetBattlePassInfo").info
  assert(#infos==2 and infos[2].passPortId==e.config.pass_port_id)
  PassportData.infoArr=infos
  assert(PassportData.GetActivityPassport()==infos[2])
  assert(#infos[2].dailyTask==5 and #infos[2].openList==2 and infos[2].lv==0)
  local a=check("GetActivityAll")
  local s=check("GetFeatureSchedule")
  assert(#a.stageAct==1 and #original.stageAct==0)
  assert(a.stageAct[1].baseInfo.activityId==e.id and s.stageActInfo.stageAct[1].baseInfo.activityId==e.id)
  assert(a.stageAct[1].curDay>=1 and #a.stageAct[1].signDay==0)
  for _,id in ipairs(e.config.game_id or {}) do
    assert(check("ActivityGetMiniGame",{activityId=e.id,gameId=id}).gameId==id)
    games=games+1
  end
  local q={activityId=e.id,signDay=0}
  assert(not r.ActivityStageSignInReq({activityId=0,signDay=0}))
  local paid=check("ActivityStageSignIn",q)
  assert(#paid.signDay==a.stageAct[1].curDay and not r.ActivityStageSignInReq(q))
  signs=signs+#paid.signDay
  for _,spec in ipairs(e.config.common_chapter_ids) do
    local ch=TableData.GetConfig(tonumber(spec:match("^%d+")),"BaseChapter")
    for _,id in ipairs(ch.stages) do
      local stage=TableData.GetConfig(id,"BaseStage")
      assert(events.check(p,stage,shared,now))
      if stage.type==3 then assert(events.plot(p).id==id) end
      local result={win=true}
      assert(events.finish(p,stage,result,shared,allocate,now))
      assert(result.firstPass and not events.check(p,stage,shared,now))
      stages=stages+1
    end
  end
  local view=check("GetFeatureSchedule").stageActInfo.stageAct[1]
  assert(#view.finishStages>0)
  local task={activityId=e.id,taskUid=0}
  if e.show==2 then
    assert(#check("ActivityStageTaskReward",task).changeTask>0)
    assert(not r.ActivityStageTaskRewardReq(task))
    local purchase={gridId=70430201,buyCount=1}
    assert(check("ActivityStageShopBuy",purchase).boughtItem[70430201]==1)
    assert(not r.ActivityStageShopBuyReq({gridId=70430201,buyCount=5}))
  end
end
assert(not r.ActivityStageShopBuyReq({gridId=70430201,buyCount=1}))
p.festivalId=70060502
assert(check("GetActivityAll").stageAct[1].boughtItem[70430201]==1)
assert(not r.ActivityStageSignInReq({activityId=p.festivalId,signDay=0}))
local mini={activityId=p.festivalId,gameId=70441002,records={counts={[42]=2},point=75}}
assert(not r.ActivityRewardMiniGameReq(mini,ctx))
check("ActivityPlayMiniGame",mini)
check("ActivityPlayMiniGame",mini)
-- Complete the five event tasks using real minigame, stage and wallet hooks.
local pass=events.current(p).config.pass_port_id
local q={phaseId=pass,taskUid=0}
local earned=check("BattlePassTaskReward",q)
assert(earned.exp==200 and earned.info.passPortId==pass)
assert(not r.BattlePassTaskRewardReq(q))
local chapter=events.current(p).config.cream_chapter_ids
local ch=TableData.GetConfig(tonumber(chapter:match("^%d+")),"BaseChapter")
local stage=TableData.GetConfig(ch.stages[1],"BaseStage")
assert(events.finish(p,stage,{win=true},shared,allocate,now))
shared.passport.track(p,now,{{itemId=21000004,count=100}},{},shared)
local level=check("BattlePassTaskReward",q)
assert(level.exp==300 and level.info.lv==1 and level.info.exp==0)
local claim={phaseId=pass,rewardAll=true}
local rewards=check("BattlePassGetReward",claim)
assert(#rewards.goods>0 and rewards.info.rewards[1].rewardLvs[1]==1 and rewards.info.rewards[2].rewardLvs[1]==1)
assert(not r.BattlePassGetRewardReq(claim))
p.festivalId=70060501
assert(check("GetBattlePassInfo").info[2].lv==0 and not r.BattlePassTaskRewardReq(q))
p.festivalId=70060502
local saved=json.decode(json.encode(p))
assert(shared.passport.valid(saved,json) and check("GetBattlePassInfo").info[2].lv==1)
assert(not r.BattlePassGetRewardReq(claim))
local after=check("ActivityGetMiniGame",mini)
assert(after.miniDailyNum==2 and after.miniHighScore==75 and after.records[1].counts[42]==2)
assert(check("ActivityRewardMiniGame",mini).miniDailyStat==ProtoEnum.TASK_STATE.REWARD)
assert(not r.ActivityRewardMiniGameReq(mini,ctx))
ctx.now=now+86400
assert(check("BattlePassTaskReward",q).exp==100)
assert(not r.BattlePassGetRewardReq(claim))
assert(check("ActivityGetMiniGame",mini).miniDailyNum==0)
assert(not r.ActivityRewardMiniGameReq(mini,ctx))
local other=seed()
other.actor.createStamp=now
assert(events.current(other).show==2 and not other.festivals)
-- Exercise both concrete games for every two-game daily task. A zero
-- selector in BaseTask means either game of the same activity.
local dual=0
for _,event in ipairs(catalog) do
  local ids=event.config.game_id
  if #ids==2 then
    dual=dual+1
    p.festivalId=event.id
    local function task()
      local pass=check("GetBattlePassInfo").info[2]
      for _,item in ipairs(pass.dailyTask) do
        local base=TableData.GetConfig(item.taskId,"BaseTask")
        if base.task_condition==267 then
          assert(base.task_parameter[3]==0)
          return item
        end
      end
      error("missing mini-game task")
    end
    for i,id in ipairs(ids) do
      ctx.now=now+i*86400
      assert(task().value==0)
      assert(not r.ActivityPlayMiniGameReq(mini,ctx))
      assert(not r.ActivityPlayMiniGameReq({activityId=event.id,gameId=mini.gameId,records=mini.records},ctx))
      assert(task().value==0)
      check("ActivityPlayMiniGame",{activityId=event.id,gameId=id,records=mini.records})
      local row=task()
      assert(row.value==1 and row.state==ProtoEnum.TASK_STATE.FINISHED,tostring(id))
      local request={phaseId=event.config.pass_port_id,taskUid=row.uid}
      assert(check("BattlePassTaskReward",request).exp==100)
      check("ActivityPlayMiniGame",{activityId=event.id,gameId=ids[3-i],records=mini.records})
      assert(task().state==ProtoEnum.TASK_STATE.REWARD and not r.BattlePassTaskRewardReq(request,ctx))
    end
  end
end
assert(dual==8)

-- Exercise D415's real registry, route selection and early InitBtnTxt
-- controllers. Stand in for the native FairyGUI widgets and window host.
CS={UnityEngine={Application={}},System={IO={Directory={}}},UIManager={Singleton={}}}
local ui=dofile("tests/lua/menu_fixture.lua")(".")
CS.FairyGUI.FillType={Scale=1}
require("LuaWinRegister")
require("ActivityDungeonMgr")
local function noop() end
function T(id) return tostring(id) end
UIUtil={GetResUrl=function(asset)return asset end,SetText=noop}
ChangeUIController,ChangeController=noop,noop
ld=function(_,done)done()end
local buttons,opened,waiting,selected
local function prefix(i) return "Activity"..(i==1 and "" or i) end
for i=1,4 do
  local name=prefix(i).."DungeonWindow"
  local packageName=WinResConfig[name].package
  package.preload[packageName.."_ActivityDungeonWindowByName"]=function()
    _G["Get"..packageName.."_ActivityDungeonWindowUis"]=function()
      buttons=setmetatable({root={GetTransition=noop}},{
        __index=function(t,k) t[k]=CS.FairyGUI.GComponent();return t[k] end})
      return {Main=buttons}
    end
  end
  local window=require(name)
  window.InitBtn,window.UpdateInfo,window.InitRedDot,window.LoadBg=noop,noop,noop,noop
end
function OpenWindow(name)
  opened=name
  if name==prefix(selected.show).."DungeonWindow" and selected.show<=4 then
    require(name).OnInit({argTable={},SetViewAsync=function(_,_,_,show)show({Center=noop})end})
  end
end
ActivityDungeonData.GetActivityStageByShowId=function(id)return id==selected.show and {} end
ActivityDungeonData.GetActivityData=function()return selected.config end
ActivityDungeonData.GetActivityInfo=function()return check("GetActivityAll").stageAct[1] end
ActivityDungeonData.SaveShowId=function(id)assert(selected.show==id)end
ActivityDungeonService={GetActivityAllReq=function(done)done()end}
PassportService={GetBattlePassInfoReq=function(done)waiting=done end}
package.loaded.HomeWindow={ShowSchedule=noop}
package.loaded.ActorInfoWindow={UpdateSetTips=noop}
package.loaded.LotteryWindow={}
require("Home_HomeWindowByName")
GetHome_HomeWindowUis=function(parent)
  return {Main={BottomLeft={root=parent,ScheduleBtn=CS.FairyGUI.GComponent()}}}
end
UIMgr.CreateObject=function()
  local banner=CS.FairyGUI.GComponent()
  banner:AddChild(CS.FairyGUI.GComponent()).name="PicLoader"
  return banner
end
local view=require("StandaloneSaveView")
view.festivals=events
view.bindHome(noop,error,{session={read=function()return {profile=p}end}})
local routes=0
for _,event in ipairs(catalog) do
  if event.show<=4 or event.map or event.show==6 or event.show==40 then
    p.festivalId,selected=event.id,event
    local root=CS.FairyGUI.GComponent()
    GetHome_HomeWindowUis(root)
    opened,waiting=nil,nil
    root:GetChild("local-festival").onClick.handler()
    if event.show<=4 then
      assert(opened==prefix(event.show).."DungeonWindow" and buttons.PassBtn.visible)
      buttons.PassBtn.onClick.handler()
    elseif event.map then
      ui.click("route-Passport")
    else
      assert(opened==prefix(event.show).."DungeonWindow" and not waiting)
    end
    if event.show<=4 or event.map then
      routes=routes+1
      assert(waiting)
      PassportData.infoArr=check("GetBattlePassInfo").info
      waiting()
      assert(opened==prefix(event.show).."PassportWindow" and ActivityDungeonMgr.activityIndex==0)
    end
  end
end
assert(routes==11)
print("catalog, stages, games, signs",#catalog,stages,games,signs)
