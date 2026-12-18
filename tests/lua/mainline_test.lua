local case,login,menu,drain,path,read,waiter,windows=...
local json=require("StandaloneJson")
os.time=function() return 1797282000 end
for _,name in ipairs({"AdventureMgr","BattleMgr","BattleData","BattleService","FormationData","FormationService"}) do
  require(name)
end
BATTLE_CAMP_FLAG={LEFT=1,RIGHT=2}
BATTLE_CONFIG_ENUM={FIXED_FPS=30}
ATTR_ENUM={max_hp=ProtoEnum.ATTR_ID.MAX_HP}
BattleMgr.isBattleServer=true
BattleMgr.InitBattle=function(msg)
  BattleData.InitBattleData=msg
  BattleData.InitData()
end
BattleMgr.CloseBattle=function() end
BattleMgr.OpenFinishWindow=function() end
FormationMgr={GetPrepareSceneType=function() return 10000 end}
PlotPlayMgr={forcePlay=false}
OprRecordUtil.GetRecord=function() return {} end
OprRecordUtil.SaveRecord=function() end
PLAYER_OPERATION_ENUM={ADVENTURE_NEW=1}
windows.PlotDungeonWindow={name="PlotDungeonWindow"}
WindowMsgEnum.Adventure.REFRESH_STAGE=5
Assets={GetFullVersion=function() return "A162.D415.O170.V6" end}
local function flush()
  drain()
  local log=read(path.."diagnostics/lua.log")
  assert(#waiter.waitMsgTable==0 and not log:find("dispatch%-error") and not log:find("encode%-error")
    and not log:find("push%-unknown") and not log:find("refresh%-error"),log:sub(-750))
end
local function raw() return read(path.."profile.json") end
local function send(name,req,reject,retry)
  local before,seq=raw(),Net.msgSequence
  local response,err
  Net.Send(name,req,function(r) response=r end,function(code) err=code end,retry,retry~=nil)
  flush()
  if reject then assert(err and not response and before==raw(),name)
  elseif retry then assert(before==raw() and not err,name)
  else assert(response and not err,name.." "..tostring(err)) end
  return response,seq
end
local function progress(n)
  local scene=AdventureData.GetSceneData(1)
  assert(scene.currentStage==50110101+n and scene.totalPassed==n,"scene "..tostring(scene.currentStage))
  send("GetChapterStageReq",{chapterIds={50000101}})
  local rows=AdventureData.GetSceneChapter(50000101).stages
  assert(not rows[scene.currentStage] and not AdventureData.IsStagePassed(scene.currentStage))
  for i=1,n do
    local row=assert(rows[50110100+i])
    assert(row.challengeCount==0 and AdventureData.IsStagePassed(row.stageId))
  end
  assert(ActorData.GetLevel()==1 and ActorData.GetExp()==5*n)
  assert(ActorData.GetItemCount(21000005)==0 and ActorData.GetItemCount(21000004)==80-5*n)
  assert(ActorData.GetItemCount(21000001)==1500+200*n and ActorData.GetItemCount(21000003)==5000+1000*n)
  assert(ActorData.GetItemCount(21010001)==5000+500*n)
end
login.OnShowAnimationEnd()
if case:match("^packed%-mainline%-towers") then
  return assert(loadfile("tests/lua/towers_services.lua"))(case,send,flush,windows,menu)
end
if case=="packed-mainline-play" then menu.create("Opening") end
if case:match("^packed%-mainline%-material") then
  require("DailyTaskData")
  require("DailyTaskService")
  require("RedDot_Task")
  RED_DOT_DATA_TYPE.TASK=777
  WindowMsgEnum.Common.E_MSG_DAILY_TASK_UPDATE=777
  menu.click("slot-1")
end
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess)
if case=="packed-mainline-play" then
  Time.timeScale=0
  local r=send("FinishGuideReq",{guideId=70720000,step=70710000})
  assert(r.guideId==70720000 and r.step==70710000)
  assert(send("GetGuideProgressReq",{}).finishedGuides[1].steps[1]==70710000)
  Time.timeScale=1
end
if case:match("^packed%-mainline%-material") then
  return assert(loadfile("tests/lua/material_services.lua"))(case,send,flush,windows)
end
EnterClampUtil.WhetherToEnter=function() return true end
local plot={stageId=50110101,sceneType=1,win=true}
local req={stageId=50110102,sceneType=1,prepareStoreSceneType=10000,cardUid2Pos={[1]=303},
  leaderCardId=10000101,buildUid2Pos={}}
local function map() send("GetStagePrepareInfoReq",{stageId=50110102,sceneType=1,prepareStoreSceneType=10000}) end
local function start()
  local init=send("PrepareBattleReq",req).initData
  assert(init.actorLeft.burstId==1001 and BattleData.burstLeft==1001)
  assert(#init.randomSeeds==4096 and init.mapId==10402 and BattleData.stageId==50110102)
  assert(init.actorLeft.burstId==TableData.GetConfig(70010029,"BaseFixed").int_value)
  assert(BattleData.burstLeft==1001,"missing usable burst gauge")
  local rows=BattleData.GetAllUnitData()
  assert(#rows==4 and rows[1].uid>=10000 and rows[1].id==10000101)
  local enemies={}
  for i=2,4 do enemies[rows[i].id]=true end
  assert(enemies[31010101] and enemies[31010102] and enemies[31010103])
  return init.seqId
end
if case=="packed-mainline-play" or case=="packed-mainline-poor" then
  map()
  send("PrepareBattleReq",req,true)
  for id=10101,10103 do
    send("ChallengeStageReq",plot,true)
    PlotPlayService.FinishPlotReq(id)
    flush()
    assert(PlotPlayData.IsPlotFinished(id))
  end
  if case=="packed-mainline-poor" then
    send("ChallengeStageReq",plot,true)
    assert(ActorData.GetItemCount(21000004)==4 and ActorData.GetExp()==0)
    return
  end
  progress(0)
  local result
  BattleMgr.SendBattleOverMsg(plot,function(msg)result=msg end)
  flush()
  assert(result and result.firstPass and #result.FirstItemDrops==3)
  send("ChallengeStageReq",plot,true)
  progress(1)
  req.cardUid2Pos={[3333]=303}
  send("PrepareBattleReq",req,true)
  req.cardUid2Pos={[1]=303}
  req.quickBattle=true
  send("PrepareBattleReq",req,true)
  req.quickBattle=nil
  req.simulate=true
  send("PrepareBattleReq",req,true)
  req.simulate=nil
  start() -- leave in the middle of this attempt
  progress(1)
  return
end
send("ChallengeStageReq",plot,true)
if case=="packed-mainline-continue" then
  local scene=AdventureData.GetSceneData(1)
  assert(scene.currentChapter==50000102 and scene.currentStage==50110204)
  assert(scene.rewardedChapter==50000101 and ActorData.GetLevel()==5 and ActorData.GetExp()==5)
  send("FetchSceneChapterRewardReq",{chapterId=50000101,sceneType=1},true)
  assert(#send("GetChapterStageReq",{chapterIds={50000101,50000102}}).sceneChapters==2)
  assert(AdventureData.GetPassedStageInfo(50110109) and AdventureData.GetPassedStageInfo(50110203))
  return
end
if case=="packed-mainline-restart" then
  progress(2)
  map()
  send("PrepareBattleReq",req,true)
  send("ChallengeStageReq",{sceneType=1,stageId=50110103,win=true},true)
  assert(PlotPlayData.IsPlotFinished(10103))
  BattleControl={curFixedFrame=10}
  BattleScene={IsBattleOver=function() return true end,GetAllUnit=function()
    local left=BattleData.GetAllUnitData()[1]
    return {{uid=left.uid,originId=left.id,camp=left.camp,damageRecord=333}}
  end}
  menu.attach()
  local label=menu.controls.Main.MiddleZone.AdventureBtn:GetChild("PlotNameTxt")
  return assert(loadfile("tests/lua/campaign_services.lua"))(send,flush,windows,req,label)
end
progress(1)
map()
local attempt={stageId=50110102,sceneType=1,win=true}
send("ChallengeStageReq",attempt,true)
local won,over=false,false
BattleScene={IsBattleOver=function() return over end,IsBattleWin=function() return won end,
  GetAllUnit=function()
    local unit=BattleData.GetAllUnitData()[1]
    return {{uid=unit.uid,camp=unit.camp,originId=unit.id,damageRecord=345}}
  end}
BattleControl={curFixedFrame=10}
local function begin()
  attempt.seqId=start()
  attempt.battleData={initData=BattleData.savedInitData,totalFrame=10}
end
begin()
send("ChallengeStageReq",attempt,true)
BattleMgr.isPlayback=true
won,over=true,true
send("ChallengeStageReq",attempt,true)
BattleMgr.isPlayback=false
attempt.battleData.totalFrame=11
send("ChallengeStageReq",attempt,true)
attempt.battleData.totalFrame=10
won,over=false,false
attempt.win,attempt.abort=false,true
assert(not send("ChallengeStageReq",attempt).win)
progress(1)
begin()
attempt.abort,over=false,true
assert(not send("ChallengeStageReq",attempt).win)
progress(1)
begin()
attempt.win=true
send("ChallengeStageReq",attempt,true)
won=true
local prior=attempt.seqId
begin()
local active=attempt.seqId
attempt.seqId=prior
send("ChallengeStageReq",attempt,true)
attempt.seqId=active
local result,seq=send("ChallengeStageReq",attempt)
assert(result.win and result.firstPass and result.battleData.initData.seqId==active)
assert(#result.FirstItemDrops==3 and result.info.stageId==50110102)
send("ChallengeStageReq",attempt,false,seq)
send("ChallengeStageReq",attempt,true)
progress(2)
