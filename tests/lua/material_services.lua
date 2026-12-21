local case,send,flush,windows=...
local gold,stage=50130101,50130201
local function count(id) return ActorData.GetItemCount(id) end
local function refresh()
  AdventureService.GetSceneInfoReq({1,11,12,13,14,15})
  AdventureService.GetChapterStageReq({50000301,50000401,50000501,50000601,50000706})
  flush()
  local scene=AdventureData.GetSceneData(12)
  assert(scene and scene.inOpenTime and scene.unlocked,"daily practice scene is missing")
  assert(AdventureData.GetSceneData(1).currentStage==50110101)
  assert(AdventureData.GetStageOpen(50000301,gold))
  if not AdventureData.IsStagePassed(gold) then
    assert(not AdventureData.GetStageOpen(50000301,gold+1))
  end
  assert(not AdventureData.GetStageOpen(50000706,50130551))
end
refresh()
local function card()return CardData.GetCardDataById(10000101) end
if case=="packed-mainline-material-growth-restart" then
  assert(card().quality==1 and card().skill2Level[41011101]==2)
  assert(count(21030201)==0 and count(21020002)==0 and count(21040001)==1)
  assert(AdventureData.IsStagePassed(gold) and AdventureData.GetStageOpen(50000301,gold+1))
  return
end
if case=="packed-mainline-material-restart" then
  assert(AdventureData.StageCanSweep(stage) and not AdventureData.StageCanSweep(gold))
  assert(AdventureData.GetPassedStageInfo(stage).challengeCount==7)
  assert(count(21000002)==1 and count(21010001)>5000)
  assert(ActorData.GetLevel()==10 and ActorData.GetExp()==35)
  assert(count(21000004)==50 and not AdventureData.IsStagePassed(gold))
  send("SweepStageReq",{stageId=gold},true)
  return
end
assert(not AdventureData.StageCanSweep(stage))
local ids=send("GetOpenStagesReq",{stageIds={gold,stage,gold+1,50130551}}).openStageIds
assert(#ids==2 and ids[1]==gold and ids[2]==stage)
assert(#send("ActivityGetStageDropMultiReq",{stageId=stage}).dropMultis==0)
local req={stageId=stage,sceneType=12,prepareStoreSceneType=10000,cardUid2Pos={[1]=303}}
send("SweepStageReq",{stageId=stage},true)
send("PrepareBattleReq",req,true)
send("GetStagePrepareInfoReq",{sceneType=12,stageId=stage+1,prepareStoreSceneType=10000},true)
local function begin(id,kind)
  req.stageId,req.sceneType=id or stage,kind or 12
  send("GetStagePrepareInfoReq",req)
  local init=send("PrepareBattleReq",req).initData
  assert(init.actorLeft.burstId==1001 and init.sceneType==req.sceneType and init.stageId==req.stageId)
  return {sceneType=req.sceneType,stageId=req.stageId,seqId=init.seqId,win=true,
    battleData={initData=BattleData.savedInitData,totalFrame=42}}
end
local won=false
BattleControl={curFixedFrame=42}
BattleScene={IsBattleOver=function()return true end,IsBattleWin=function()return won end,
  GetAllUnit=function()
    local l=BattleData.GetAllUnitData()[1]
    return {{uid=l.uid,originId=l.id,camp=l.camp,damageRecord=55}}
  end}
if case=="packed-mainline-material-growth" then
  -- All five resources come from the selected stages. The level-29 fixture
  -- starts with neither gold nor XP material. No upgrade inventory is injected.
  won=true
  local function clear(id,kind)
    local result=send("ChallengeStageReq",begin(id,kind))
    assert(result.firstPass and result.info.chapterId==TableData.GetConfig(id,"BaseStage").chapter_id)
  end
  assert(count(21000003)==0 and count(21010001)==0)
  clear(gold,11)
  clear(stage,12)
  clear(50130411,14)
  clear(50130511,15)
  clear(50130301,13)
  assert(count(21000002)==5 and count(21030201)==1 and count(21020002)==1)
  send("SweepStageReq",{stageId=50130411})
  send("SweepStageReq",{stageId=50130511})
  local curGold,curStock=count(21000003),count(21010001)
  local uid
  for _,row in pairs(ActorData.GetItems()) do if row.itemId==21010001 then uid=row.itemUid end end
  assert(uid and curGold>=3830 and curStock>=830)
  windows.CardDetailsWindow={name="CardDetailsWindow"}
  windows.BreachUpTipsWindow={name="BreachUpTipsWindow"}
  WindowMsgEnum.CardWindow={BREACH_UP=1,PLAY_GROW_UP_VOICE=2}
  BUBBLE_TYPE_ENUM={QUALITY=1}
  CardMgr.InitData(10000101)
  CardLevelUpWindow={RefreshLvUp=function()end}
  CardService.LevelupCardReq(10000101,{[uid]=830})
  flush()
  assert(card().level==30 and count(21010001)==curStock-830)
  CardService.QualityUpCardReq(10000101)
  flush()
  assert(card().quality==1 and count(21030201)==0 and count(21020002)==0)
  assert(count(21000003)==curGold-3830)
  CardService.LevelupCardSkillReq(10000101,41011101)
  flush()
  assert(card().skill2Level[41011101]==2 and count(21040001)==1)
  return
end
local attempt=begin()
send("ChallengeStageReq",attempt,true)
attempt.win=false
assert(not send("ChallengeStageReq",attempt).win)
assert(count(21000004)==80 and not AdventureData.IsStagePassed(stage))
local aborted=begin()
aborted.win,aborted.abort=false,true
assert(not send("ChallengeStageReq",aborted).win)
assert(count(21000004)==80 and not AdventureData.IsStagePassed(stage))
won=true
attempt=begin()
local result,seq=send("ChallengeStageReq",attempt)
assert(result.win and result.firstPass and #result.FirstItemDrops==1 and #result.itemDrops==1)
local amount=result.itemDrops[1].count
assert(amount>0 and result.itemDrops[1].itemId==21010001 and count(21010001)==5000+amount)
assert(count(21000004)==70 and count(21000002)==1 and ActorData.GetExp()==20)
assert(AdventureData.StageCanSweep(stage) and AdventureData.GetStageOpen(50000401,stage+1))
send("ChallengeStageReq",attempt,false,seq)
send("ChallengeStageReq",attempt,true)
assert(send("GetCommonTaskInfoReq",{}).taskList[3].task.value==1)
local again=send("ChallengeStageReq",begin())
assert(again.win and not again.firstPass and #again.FirstItemDrops==0 and #again.itemDrops==1)
assert(count(21000004)==60 and count(21000002)==1)
windows.SweepWindow={name="SweepWindow"}
WindowMsgEnum.SweepWindow={SWEEP_RESULT=11}
require("SweepService")
local received=0
local deliver=UIMgr.SendWindowMessage
function UIMgr:SendWindowMessage(name,kind,msg,...)
  if name=="SweepWindow" and kind==11 then
    assert(#msg.rewards==1 and msg.rewards[1].count==amount and #msg.activityDrops==0)
    assert(msg.level==ActorData.GetLevel() and msg.exp==ActorData.GetExp())
    received=received+1
  else return deliver(self,name,kind,msg,...) end
end
for i=1,5 do
  local prev=Net.msgSequence
  SweepService.SweepStageReq(stage)
  flush()
  if i==1 then send("SweepStageReq",{stageId=stage},false,prev) end
end
assert(received>=5 and count(21010001)==5000+7*amount and count(21000002)==1)
assert(ActorData.GetLevel()==10 and ActorData.GetExp()==35)
-- Level ten wakes up the home screen's optional exploration status read.
local manor=assert(send("GetManorInfoSimpleReq",{}).manorInfo)
assert(manor.mapId==75000001 and not manor.rookieFinished and not manor.rookieReward)
local overview=send("GetFeatureScheduleReq",{})
assert(overview.manor.manorInfo.mapId==manor.mapId)
assert(overview.manor.manorInfo.coordinate==manor.coordinate)
refresh()
assert(AdventureData.GetPassedStageInfo(stage).challengeCount==7)
assert(send("GetCommonTaskInfoReq",{}).taskList[3].task.value==1)
-- End this process after preparation but before a result. On restart the
-- interrupted stage must be unclaimed, with the 50 remaining energy intact.
begin(gold,11)
assert(count(21000004)==50 and not AdventureData.IsStagePassed(gold))
