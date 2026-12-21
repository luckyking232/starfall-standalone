local case,login,menu,drain,path,read,waiter,windows=...
os.time=function() return 1780884000 end
local function flush()
  drain()
  local log=read(path.."diagnostics/lua.log")
  assert(#waiter.waitMsgTable==0 and not log:find("%-error") and not log:find("rejected"),log:sub(-1100))
end
local function send(name,req)
  local answer
  Net.Send(name,req,function(r) answer=r end)
  flush()
  return assert(answer,name)
end
for _,name in ipairs({"AdventureMgr","BattleMgr","BattleData","BattleService","FormationData","FormationMgr",
    "FormationService","FriendData","FriendService","ArenaData","ArenaMgr","ArenaService"}) do require(name) end
RaidBossData=require("RaidBossData")
RaidBossMgr=require("RaidBossMgr")
RaidBossService=require("RaidBossService")
WorldBossData=require("WorldBossData")
WorldBossMgr=require("WorldBossMgr")
WorldBossService=require("WorldBossService")
BATTLE_CAMP_FLAG={LEFT=1,RIGHT=2}
BATTLE_CONFIG_ENUM={FIXED_FPS=30}
ATTR_ENUM={max_hp=ProtoEnum.ATTR_ID.MAX_HP}
BattleMgr.isBattleServer=true
BattleMgr.InitBattle=function(msg)
  BattleData.InitBattleData=msg
  BattleData.InitData()
end
BattleMgr.CloseBattle=function() end
local finish
BattleMgr.OpenFinishWindow=function(result) finish=result end
require("BattleControl")
require("BattleSummonWait")
BattleVoice={StopAllVoice=function() end}
BattleRecord={SaveRecordFile=function() end}
UpdateManager.RemoveFixedUpdateHandler=function() end
SKILL_TYPE_ENUM={SMALL=1,UNIQUE=2,BURST_CARD=3}
BattleControl.curFixedFrame=30
BattleOperation={ChooseBurstSkill=function() end}
Assets={GetFullVersion=function() return "A162.D415.O170.V6" end}
for _,name in ipairs({"ArenaWindow","ArenaRecordWindow","RaidBossWindow","RaidBossPlayerRankWindow",
    "RaidBossRewardShowWindow","RaidBossQuickRewardWindow","FormationWindow","FriendWindow"}) do
  windows[name]={name=name}
end
WindowMsgEnum.FRIEND={UPDATE_LIST=1}
WindowMsgEnum.Arena={}
WindowMsgEnum.Adventure.REFRESH_BOSS_MAP=5
WindowMsgEnum.RaidBossWindow={}
WindowMsgEnum.RaidBossPlayerRankWindow={}
WindowMsgEnum.RaidBossRewardShowWindow={}
GetItemTips={Show=function(t) assert(#t>0) end}
require("DailyTaskData")
require("DailyTaskService")
require("RedDot_Task")
RED_DOT_DATA_TYPE.TASK=777
WindowMsgEnum.Common.E_MSG_DAILY_TASK_UPDATE=777
login.OnShowAnimationEnd()
menu.click("slot-1")
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess and ActorData.GetLevel()==40)
local overview=send("GetFeatureScheduleReq",{})
assert(overview.manor.manorInfo.mapId==75000001 and not overview.manor.manorInfo.rookieFinished)
assert(overview.arena and overview.bossInfo and overview.worldBoss.schedule)
assert(overview.bossInfo.curStage==send("GetBossInfoReq",{}).curStage)
assert(overview.manorScene and overview.stageActInfo and overview.sealBigHookInfo)
assert(overview.arena.curSeason==send("ArenaGetAllReq",{}).curSeason)
assert(overview.limitChallenge.activityId==send("GetLimitChallengeInfoReq",{}).activityId)
ArenaService.ArenaGetAllReq()
ArenaService.ArenaGetTopRankReq()
RaidBossService.GetRaidBossInfoReq()
RaidBossService.GetPlayerRankInfoReq(1)
WorldBossService.GetWorldBossAllInfoReq()
WorldBossService.GetWorldBossRankReq(0)
flush()
assert(#ArenaData.Rank.rankList==50 and #ArenaData.Info.matchInfo.opponents==3)
assert(RaidBossData.GetPlayerRankInfoAt(1).name:find("NPC") and WorldBossData.GetPlayerRankInfoAt(1).name:find("NPC"))
-- Keep the simulation marker and the entire number on one line in the compact ranking.
assert(WorldBossData.GetPlayerRankInfoAt(1).name=="NPC·001")
if case=="packed-encounters-restart" then
  assert(ArenaData.Info.fightNum==4 and RaidBossData.GetRemainingChallenges(false)==1)
  assert(WorldBossData.GetChallengeInfo().formation.damage==713)
  assert(WorldBossData.GetChallengeInfo().fetchedDailyRewardCnt==1)
  assert(#send("ArenaGetRecordReq",{}).records==1)
  return
end
local units={}
BattleScene={IsBattleWin=function() return true end,IsBattleOver=function() return true end,
  Stop=function() end,GetAllUnit=function() return units end,GetSkillInfos=function() return {} end,
  GetArenaMapId=function() return BattleData.initData.mapId end}
local function start(scene,id,opponent,simulate)
  BattleMgr.isBattleServer=true
  FormationService.GetStagePrepareInfoReq(scene,id)
  flush()
  BattleService.PrepareBattleReq({sceneType=scene,stageId=id,arenaOpponentUin=opponent,simulate=simulate,
    cardUid2Pos={[1]=503},leaderCardId=10000101,buildUid2Pos={}})
  flush()
  assert(BattleData.stageType==scene and BattleData.burstLeft==1001)
  units={}
  for _,v in ipairs(BattleData.GetAllUnitData()) do
    local hp=v.hp or TableData.GetConfig(v.id,"BaseMonster").max_hp
    units[#units+1]={originId=v.id,id=v.id,uid=v.uid,camp=v.camp,positionIndex=v.pos,damageRecord=200,savedTriggerSkillList={},
      GetAttr=function() return hp end,GetHp=function() return v.camp==2 and 0 or hp end}
  end
  finish=nil
  BattleControl.isOver=false
  BattleMgr.isBattleServer=false
  BattleData.leftTotalDamage=713
  if opponent then
    assert(BattleData.burstRight==1001)
    BattleSummonWait.DealSummonWaitList()
  end
  BattleControl.Stop()
  flush()
  assert(finish and finish.win and finish.battleData.totalFrame==30)
end
local id=RaidBossData.GetRaidBossData().curStage
RaidBossService.StartBossChallengeReq()
flush()
start(7,id,nil,true)
assert(RaidBossData.GetRemainingChallenges(false)==3)
assert(send("GetBattleRecordReq",{battleUid=BattleData.battleUid}).record.win)
start(7,id)
assert(RaidBossData.GetRankUpdateInfo().highScore>0)
RaidBossService.GetRewardReq(id)
flush()
RaidBossService.SweepReq(id,1)
flush()
assert(RaidBossData.GetRemainingChallenges(false)==1)
start(34,TableData.GetConfig(WorldBossMgr.GetCurrentSeasonConfig().chapter_id,"BaseChapter").stages[1])
WorldBossService.FetchWorldBossDailyRewardReq()
flush()
local enemy=ArenaData.Info.matchInfo.opponents[1]
ArenaService.ArenaGetOpponentFormationReq(enemy.rank)
flush()
start(5,enemy.rank,enemy.info.uin)
ArenaService.ArenaGetAllReq()
flush()
assert(ArenaData.Info.highRank==enemy.rank)
local record=send("GetBattleRecordReq",{battleUid=BattleData.battleUid}).record
assert(record.win and #record.data>0)
ActorService.GetFriendDefenceFormationReq(91000001)
flush()
start(81,nil,91000001)
assert(#send("GetFriendFightRecordReq",{}).records==1)
