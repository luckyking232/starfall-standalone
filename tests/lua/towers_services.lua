-- Original D415 protobuf, menu, live battle bridge, recipient services and
-- packed slot. The only seeded progress is the preceding 24 tower clears.
local case,send,flush,windows,menu=...
require("DailyTaskData")
require("DailyTaskService")
require("RedDot_Task")
WindowMsgEnum.Common.E_MSG_DAILY_TASK_UPDATE=777
require("CarnivalData")
require("CarnivalService")
RED_DOT_DATA_TYPE.TASK=777
WindowMsgEnum.CarnivalWindow={GET_TASK=1,GET_GOODS=2}
windows.CarnivalWindow={name="CarnivalWindow"}
windows.CarnivalRewardWindow={name="CarnivalRewardWindow"}
GetItemTips={Show=function(items,_,nextStep)
  assert(#items>0)
  if nextStep then nextStep() end
end}
menu.click("slot-1")
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess)
local function scene() return assert(AdventureData.GetSceneData(2)) end
local function period() return send("GetLimitChallengeInfoReq",{}) end
local function commissions()
  CarnivalService.GetCarnivalInfoReq()
  flush()
  return CarnivalData.info.stageList[1].taskList
end
local function taskReq(task) return {taskUid=task.uid} end
local function chapter() return {chapterId=50000205,sceneType=2} end
local towerTask=commissions()[2]
if case=="packed-mainline-towers-restart" then
  assert(scene().totalPassed==25 and scene().rewardedChapter==50000205)
  assert(towerTask.state==2 and #period().passStages==0)
  assert(period().tasks[1].state==2)
  send("FetchSceneChapterRewardReq",chapter(),true)
  send("CarnivalGetRewardReq",taskReq(towerTask),true)
  send("RewardLimitChallengeTaskReq",{taskUin=period().tasks[1].uid},true)
  return
end
local season=period()
local id=TableData.GetConfig(season.tasks[1].taskId,"BaseTask").task_parameter[2]
assert(scene().totalPassed==24 and scene().currentStage==50120505)
assert(towerTask.state==1 and #season.tasks==10)
send("GetStagePrepareInfoReq",{stageId=id,sceneType=10,prepareStoreSceneType=10},true)
send("FetchSceneChapterRewardReq",chapter(),true)
send("SweepStageReq",{stageId=50120505},true)
local function fight(kind,sid,uid,remaining,previous)
  local s=TableData.GetConfig(sid,"BaseStage")
  local map=TableData.GetConfig(s.map_id,"BaseMap")
  uid=uid or 1
  local cardId=({10000101,10000104,10000118})[uid]
  local job=TableData.GetConfig(cardId,"BaseCard").type
  local position
  for i,v in ipairs(map.role_site) do
    if (map.role_site_type[i] & (1<<(job-1)))~=0 then position=v break end
  end
  local req={stageId=sid,sceneType=kind,prepareStoreSceneType=kind==10 and 10 or 10000,
    cardUid2Pos={[uid]=assert(position)},leaderCardId=cardId}
  local preparation=send("GetStagePrepareInfoReq",req)
  local init=send("PrepareBattleReq",req).initData
  local units=BattleData.GetAllUnitData()
  local actor=units[1]
  local live={{uid=actor.uid,originId=actor.id,camp=actor.camp,damageRecord=55,
    GetHp=function() return 50 end,GetAttr=function() return 100 end}}
  local won=not remaining
  if kind==10 then
    local group=TableData.GetConfig(s.monster_group_list[1],"BaseMonsterGroup")
    local first=group.monster_site[1]
    if previous then
      -- The dead enemy must remain in the saved roster, but not respawn.
      assert(#preparation.teamState1.cardStates==uid-1)
      for _,v in ipairs(preparation.teamState1.cardStates) do assert(v.hp==0) end
      assert(#init.actorRight.unitList==#group.monster_site)
      assert(#units==#group.monster_site)
      for _,v in ipairs(init.actorRight.unitList) do
        assert(v.hp==(v.pos==first and 0 or previous))
      end
    else
      assert(#units==#group.monster_site+1)
    end
    for i=2,#units do
      local enemy=units[i]
      if previous then assert(enemy.pos~=first and enemy.hp==previous) end
      local hp=enemy.pos==first and 0 or remaining or 0
      live[i]={uid=10000+i,originId=enemy.id,camp=enemy.camp,positionIndex=enemy.pos,
        GetHp=function() return hp end,GetAttr=function() return 100 end}
    end
  end
  BattleControl={curFixedFrame=42}
  BattleScene={IsBattleOver=function() return true end,IsBattleWin=function() return won end,
    GetAllUnit=function() return live end}
  local result={stageId=sid,sceneType=kind,seqId=init.seqId,win=won,
    battleData={initData=BattleData.savedInitData,totalFrame=42}}
  local rsp=send("ChallengeStageReq",result)
  assert(rsp.win==won and (not won or rsp.info.stageId==sid))
  send("ChallengeStageReq",result,true)
  return rsp
end
assert(fight(2,50120505).firstPass and scene().totalPassed==25)
assert(send("FetchSceneChapterRewardReq",chapter()).rewardedChapter==50000205)
assert(send("CarnivalGetRewardReq",taskReq(towerTask)).goods[1].item.count==20000)
assert(commissions()[2].state==2 and ActorData.GetItemCount(21000008)==10)
assert(ActorData.GetExp()==10 and commissions()[3].value==0)
fight(13,50130301)
assert(commissions()[3].value==1 and commissions()[4].value==2)
send("SweepStageReq",{stageId=50130301})
send("SweepStageReq",{stageId=50130301})
assert(commissions()[3].state==1 and commissions()[4].state==1)
send("CarnivalGetRewardReq",taskReq(commissions()[3]))
send("CarnivalGetRewardReq",taskReq(commissions()[4]))
assert(ActorData.GetItemCount(21000008)==30)
assert(send("CarnivalGetRewardReq",{rewardId=70070801}).goods[1].item.count==30000)
send("CarnivalGetRewardReq",{rewardId=70070801},true)
fight(10,id,1,60)
assert(#period().passStages==0)
fight(10,id,2,20,60)
assert(#period().passStages==0)
fight(10,id,3,nil,20)
assert(#period().passStages==1 and period().tasks[1].state==1)
assert(send("RewardLimitChallengeTaskReq",{taskUin=season.tasks[1].uid}).rewards[1].item.itemId)
assert(#send("ResetLimitChallengeReq",{}).passStages==0)
assert(scene().totalPassed==25 and AdventureData.GetSceneData(1).currentStage==50110101)
