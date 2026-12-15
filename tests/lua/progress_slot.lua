-- Read the generated file as a real slot, then send its SceneInfo through the
-- D415 schema and client. This test does not grant features or patch gates.
if ... == "packed" then
  local _,login,menu,drain,root,read,waiter=...
  DailyTaskService={GetCommonTaskInfoReq=function()
    Net.Send("GetCommonTaskInfoReq",{refreshStamp=0})
  end}
  Net.AddListener("GetCommonTaskInfoRsp",function(msg) assert(#msg.taskList==0) end)
  local function flush()
    drain()
    local log=read(root.."diagnostics/lua.log")
    assert(#waiter.waitMsgTable==0 and not log:find("dispatch%-error")
      and not log:find("encode%-error") and not log:find("refresh%-error"),log)
  end
  login.OnShowAnimationEnd()
  menu.click("slot-1")
  menu.choose()
  flush()
  assert(ActorMgr.necessaryInfoSuccess and ActorData.GetLevel()==60)
  assert(AdventureData.IsStagePassed(50110106) and AdventureData.IsStagePassed(50112510))
  assert(CardData.GetCardDataById(10000104).level==1 and CardData.GetCardDataById(10000220).level==30)
  local before=read(root.."profile.json")
  local detail
  WinResConfig.PlayerWindow={name="PlayerWindow"}
  local open=OpenWindow
  OpenWindow=function(name,layer,info,...)
    if name=="PlayerWindow" then detail=info return end
    return open(name,layer,info,...)
  end
  Net.Send("GetSelfDetailInfoReq",{})
  Net.Send("CheckFeatureOpenReq",{featureIds={11402,11503,10122}})
  AdventureService.GetSceneInfoReq({2,11,12,13,14,15})
  AdventureService.GetChapterStageReq({50000101,50000125,50000601,50000701})
  flush()
  assert(detail.currentStage==50112510 and detail.totalCardCount==107)
  assert(ActorData.GetFeatureIsUnlock(11402) and ActorData.GetFeatureIsUnlock(11503))
  assert(not ActorData.GetFeatureIsUnlock(10122))
  assert(AdventureData.GetStageOpen(50000101,50110106))
  assert(AdventureData.IsStagePassed(50130401) and AdventureData.IsStagePassed(50130501))
  assert(AdventureData.GetSceneData(2).totalPassed==200)
  assert(read(root.."profile.json")==before)
  return
end
package.path="runtime/?.lua;.local/reference/?.lua;"..package.path
local json,Store = require("StandaloneJson"),require("PackedStore")
local Bootstrap,Story = require("StandaloneBootstrap"),require("StandaloneStory")
local pb,protoc = dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
package.loaded.pb,package.loaded.Protoc = pb,protoc
Proto,TableData = require("Proto"),require("TableData")
assert(protoc:load(Proto.Schema))
pb.option("use_default_values")
function Split(text,separator)
  local parts={}
  for word in text:gmatch("[^"..separator.."]+") do parts[#parts+1]=word end
  return parts
end
function table.contain(list,id)
  for _,v in ipairs(list) do if id==v then return true end end
  return false
end
local store=Store.new(arg[1],json,nil,nil,function(p,codec)
  return Bootstrap.validProfile(p,codec) and Story.valid(p,codec)
end)
local loaded=assert(store:load())
assert(not loaded.recovered and loaded.revision==1 and loaded.session==0)
local p=loaded.profile
assert(p.actor.level==60 and #p.plotIdLst==142)
require("ActorData")
require("AdventureData")
require("StoryMgr")
EnterClampUtil=require("EnterClampUtil")
ActorMgr={ShowUin=function() end}
ActorData.SaveActorData(p.actor)
local raw=pb.encode("GetSceneInfoRsp",{sceneInfos=p.scenes})
local scenes=pb.decode("GetSceneInfoRsp",raw).sceneInfos
AdventureData.SaveSceneData(scenes)
local main=AdventureData.GetSceneData(ProtoEnum.SCENE_TYPE.MAIN_LINE)
assert(main.currentChapter==50000125 and main.currentStage==0 and main.totalPassed==287)
assert(AdventureData.IsStagePassed(50110106) and AdventureData.IsStagePassed(50112510))
assert(AdventureData.GetMainPlotStageIsOpen(50112510))
assert(AdventureData.GetStageOpen(50000125,50112510))
assert(AdventureData.GetSceneData(ProtoEnum.SCENE_TYPE.CLIMB_TOWER).totalPassed==200)
for kind=11,15 do
  local scene=AdventureData.GetSceneData(kind)
  local chapter=TableData.GetConfig(scene.currentChapter,"BaseChapter")
  for _,stage in ipairs(chapter.stages) do
    assert(AdventureData.GetStageOpen(chapter.id,stage) and AdventureData.IsStagePassed(stage))
  end
end
local stageGates=0
for key,row in pairs(TableData.GetTable("BaseFeature")) do
  if row.stageId then
    assert(EnterClampUtil.WhetherToEnter(key,false))
    stageGates=stageGates+1
  end
end
assert(stageGates==9 and EnterClampUtil.WhetherToEnter(10117,false))
assert(not EnterClampUtil.WhetherToEnter(10122,false))
StoryMgr.InitData()
local plots,reviews={},0
for _,part in ipairs(p.plotIdLst) do plots[part]=true end
assert(#StoryMgr.plotData.mainData==25 and not plots[12601])
for _,chapter in ipairs(StoryMgr.plotData.mainData) do
  local unlocked=StoryMgr.GetUnlockData(chapter.child_ids)
  assert(#unlocked==#chapter.child_ids)
  for _,key in ipairs(unlocked) do
    for _,part in ipairs(TableData.GetConfig(key,"BaseStory").story_ids) do assert(plots[part]) end
    reviews=reviews+1
  end
end
assert(reviews==129)
print("PROGRESS_SLOT_OK")
