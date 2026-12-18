local send,flush,windows,req,homeStage=...
-- Cross the first two level gates and the chapter boundary with the original
-- D415 responses. Only the scene result and presentation are controlled.
local function expect(id,lv,xp)
  local s=AdventureData.GetSceneData(1)
  assert(s.currentStage==id and ActorData.GetLevel()==lv and ActorData.GetExp()==xp,
    ("stage %d, Lv%d +%d"):format(s.currentStage,ActorData.GetLevel(),ActorData.GetExp()))
end
local rewards
local openedChapter
PLAYER_PREF_ENUM={PLOT_ANIM_CHAPTER_OPEN=1}
PlayerPrefsUtil={SetInt=function(key,id)
  assert(key==PLAYER_PREF_ENUM.PLOT_ANIM_CHAPTER_OPEN)
  openedChapter=id
end}
GetItemTips={Show=function(items,_,close)
  rewards=items
  if close then close() end
end}
windows.LevelUpWindow={name="LevelUpWindow"}
local oldOpen=OpenWindow
function OpenWindow(name,...)
  if name~="LevelUpWindow" then return oldOpen(name,...) end
end
local function nextPlot(id)
  local part=TableData.GetConfig(id,"BaseStage").story_id
  while part do
    PlotPlayService.FinishPlotReq(part)
    flush()
    part=TableData.GetConfig(part,"BasePlotPart").next_part
  end
  BattleMgr.SendBattleOverMsg({sceneType=1,stageId=id,win=true})
  flush()
end
local function nextFight(id,success)
  local stage=TableData.GetConfig(id,"BaseStage")
  local layout=TableData.GetConfig(stage.map_id,"BaseMap")
  local job=TableData.GetConfig(10000101,"BaseCard").type
  for i,pos in ipairs(layout.role_site) do
    if (layout.role_site_type[i] & (1 << (job-1)))~=0 then req.cardUid2Pos={[1]=pos} break end
  end
  req.stageId=id
  send("GetStagePrepareInfoReq",{stageId=id,sceneType=1,prepareStoreSceneType=10000})
  local init=send("PrepareBattleReq",req).initData
  BattleScene.IsBattleWin=function() return success end
  BattleMgr.SendBattleOverMsg({seqId=init.seqId,sceneType=1,stageId=id,win=success,abort=false,
    battleData={initData=BattleData.savedInitData,totalFrame=10}})
  flush()
end
local function complete(id)
  if TableData.GetConfig(id,"BaseStage").type==3 then nextPlot(id) else nextFight(id,true) end
end
local first={chapterId=50000101,sceneType=1}
send("FetchSceneChapterRewardReq",first,true)
complete(50110103)
expect(50110104,2,0)
assert(ActorData.GetItemCount(21000004)==95)
complete(50110104)
complete(50110105)
expect(50110106,3,0)
assert(ActorData.GetItemCount(21000004)==115)
complete(50110106)
expect(50110107,3,5)
assert(PlotPlayData.IsPlotFinished(10105))
assert(send("GetStoryListReq",{}).storyList[1]==70140021)
assert(send("GetActivityAllReq",{}).signInAct[1].baseInfo.activityId==70060410)
complete(50110107)
homeStage.text="07 深入险地"
complete(50110108)
expect(50110109,4,0)
assert(homeStage.text=="07 深入险地")
complete(50110109)
expect(50110201,4,5)
assert(homeStage.text=="","chapter entry left the previous stage title on Home")
assert(#rewards==3 and AdventureData.GetSceneData(1).currentChapter==50000102 and openedChapter==50000101)
send("FetchSceneChapterRewardReq",{chapterId=50000102,sceneType=1},true)
local opal=ActorData.GetItemCount(21000001)
AdventureService.FetchSceneChapterRewardReq(50000101,1)
flush()
assert(ActorData.GetItemCount(21000001)==opal+500 and #rewards==3)
assert(AdventureData.GetSceneData(1).rewardedChapter==50000101)
send("FetchSceneChapterRewardReq",first,true)
complete(50110201)
complete(50110202)
expect(50110203,4,25)
local before=ActorData.GetItemCount(21000004)
nextFight(50110203,false)
expect(50110203,4,25)
assert(ActorData.GetItemCount(21000004)==before)
nextFight(50110203,true)
expect(50110204,5,5)
