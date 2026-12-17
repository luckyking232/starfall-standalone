-- Exercise the actual schedule, collection and sweep with small offline tables.
package.path="runtime/?.lua;"..package.path
local json=require("StandaloneJson")
local clock=require("StandaloneClock").new()
local activities=require("StandaloneActivities")
local daily=require("StandaloneDailyTasks")
local now=1797382000
ProtoEnum={TUPLE_TYPE={ITEM=1}}
local tables={
  BaseManorMap={[75000001]={first_site={1}}},
  BaseManorGrid={{coordinate={"-3:-31"}}},
  BaseManorLevelUp={{level_range={1,60},level=1}},
  BaseManorEvent={[76201003]={id=76201003,type=1,sub_type=3,site=1,map_id=75000001,reward={"1:21020001:10"}}},
  BaseChapter={[50003066]={id=50003066,type=7,show_type=1,stages={9}}},
  BaseStage={[9]={},[50150011]={chapter_id=50005001},
    [50130501]={id=50130501,chapter_id=1,chapter_type=13,sweep_type=1,challenge_num=-1,
      cost={"1:21000004:10"},reward_show={"1:1:21000002:1","2:1:21020001:1","2:1:21000003:1"}}},
  BaseCard={{fashion_id=1}},BaseArenaLevel={[50300101]={card_list={1}}},
  BaseDispatchTeam={{}},BaseFeature={[10505]={level=10}},
  BaseTask={[70053005]={task_condition=202,task_parameter={1}},[70053101]={task_condition=600,task_parameter={1,1003}}},
  BaseFixed={[70011701]={int_value=60},[70011702]={array_value="1:21000003:5"},
    [70011703]={int_value=3600},[70011704]={int_value=1},[70011705]={array_value="1:21000003:100"},
    [70011706]={array_value="1:21000001:10"}},
}
TableData={GetTable=function(t)return assert(tables[t],t)end,GetConfig=function(id,t)return tables[t][id] end}
local p={actor={level=3,uin=10001,exp=0},scenes={{sceneType=13,inOpenTime=true,unlocked=true,currentChapter=1,currentStage=0}},
  dailyTasks={stamp=now,slots={{id=70053005,value=0},{id=70053101,value=0}}}}
local funds=0
local shared={json=json,clock=clock,dailyTasks=daily,rewards={apply=function(_,costs,grants)
  local price=costs[1] and costs[1].count or 0
  if price>funds then return nil,"LOW_BALANCE" end
  funds=funds-price
  return grants
end}}
shared.rewards.applyTeam=function(p,costs,items,shared,allocate,now)
 local rewards=require("StandaloneRewards")
 local apply=rewards.apply
 rewards.apply=shared.rewards.apply
 local ret,code=rewards.applyTeam(p,costs,items,shared,allocate,now)
 rewards.apply=apply
 return ret,code
end
local r={GetSupplyInfoReq=function()return {}end,GetWorldBossAllInfoReq=function()return {}end,GetCommonTaskInfoReq=function()return {}end}
activities.bind(r,p,function(name,run)
  r[name]=function(req)return run(p,req,nil,nil,now) end
end,json,shared)
local ctx={now=now}
for i=3,60 do
  p.actor.level=i
  activities.settle(p,clock,now)
  local f=r.GetFeatureScheduleReq({},ctx)
  for name,level in pairs({dailyTask=8,manor=10,arena=17,bossInfo=20,rogueWeekTask=24,dispatch=30,sealBigHookInfo=40}) do
    assert((f[name]~=nil)==(i>=level),name)
  end
  assert((r.GetManorInfoReq({},ctx)~=nil)==(i>=10))
end
assert(not r.ManorReportPositionReq({coordinate="99:-9999"}))
assert(r.ManorReportPositionReq({coordinate="-2:-33"}))
assert(r.GetManorInfoSimpleReq().manorInfo.coordinate=="-2:-33")
local box={eventId=76201003}
assert(r.ManorProcessEventReq(box).rewards[1].item.count==10)
assert(p.dailyTasks.slots[2].value==1 and not r.ManorProcessEventReq(box))
local stage={stageId=50130501}
assert(not r.SweepStageReq(stage) and p.dailyTasks.slots[1].value==0)
funds=20
p.scenes[1].currentStage=stage.stageId
assert(not r.SweepStageReq(stage) and funds==20)
p.scenes[1].currentStage=0
local result=assert(r.SweepStageReq(stage))
assert(#result.rewards==2 and result.rewards[1].itemId==21020001 and result.rewards[2].count==500)
assert(p.dailyTasks.slots[1].value==1 and funds==10 and p.actor.exp==0)
now=now+125
assert(r.FetchSealBigHookRewardReq({}).rewards[1].count==10)
assert(not r.FetchSealBigHookRewardReq({}))
local fast={fastCollect=true,consumeType=1}
assert(r.FetchSealBigHookRewardReq(fast).rewards[1].count==100 and funds==0)
assert(not r.FetchSealBigHookRewardReq(fast))

-- The same monster must be retryable after a retreat. Only a verified
-- victory can open its dependent supply tile.
shared.activities=activities
tables.BaseManorEvent[76201004]={id=76201004,type=1,sub_type=1,site=1,map_id=75000001,parameter="50600001"}
tables.BaseManorEvent[76201005]={id=76201005,type=1,sub_type=3,site=1,map_id=75000001,
  reward={"1:21000001:10"},open_pre={76201004}}
local monster={chapter_type=31,id=50600001}
local fight={eventId=76201004}
local dependent={eventId=76201005}
local function settleBattle(win)
  return activities.finishStage(p,monster,{win=win},fight,shared,nil,now)
end
assert(not r.ManorProcessEventReq(dependent) and not r.ManorProcessEventReq(fight))
assert(settleBattle(false) and not r.ManorProcessEventReq(dependent))
assert(settleBattle(true) and not settleBattle(true))
assert(r.ManorProcessEventReq(dependent).rewards[1].item.count==10)
assert(not r.ManorProcessEventReq(dependent))
-- A second arena read cannot replenish a used attempt.
local trials=require("StandaloneTrials")
shared.trials=trials
activities.bind(r,p,function(name,run)
  r[name]=function(req)return run(p,req,nil,nil,now) end
end,json,shared)
local arena=r.ArenaGetAllReq({},ctx)
local op={rank=arena.matchInfo.opponentRanks[1]}
assert(arena.nextFightTime<=now and arena.fightNum==5)
assert(trials.finish(p,{chapter_type=5},{win=true},{opponent=op},shared,now))
assert(r.ArenaGetAllReq({},ctx).fightNum==4 and r.ArenaGetAllReq({},ctx).highRank==op.rank)
assert(r.ArenaGetAllReq({},{now=now+86400}).fightNum==5)

-- Only a stalled, committed boss victory can recover. Never close a
-- different battle or a normal finish screen, even after a slot change.
local tick,current,open,finish,tries,closed,cleared
CS={UnityEngine={Time={realtimeSinceStartup=0}}}
local time=CS.UnityEngine.Time
UpdateManager={AddUpdateHandler=function(f) assert(not tick);tick=f end,
  RemoveUpdateHandler=function(f) assert(f==tick);tick=nil end}
WinResConfig={BattleUIWindow={name="battle"},BattleFinishWindow={name="result"}}
UIMgr={IsWindowOpen=function(_,s) return (s=="battle" and open) or (s=="result" and finish) end,
  CloseWindow=function(_,s) assert(s=="result");finish=false end}
local committed={win=true,battleData={initData={sceneType=7,stageId=23,seqId=42}}}
BattleControl={isOver=true}
BattleData={battleUid=42,stageId=23,stageType=7,Clear=function() cleared=true end}
BattleMgr={OpenFinishWindow=function(v) assert(v==committed);tries=tries+1 end,
  CloseBattle=function() closed=true end}
FloatTipsUtil={ShowWarnTips=function() assert(closed and cleared) end}
local function arm()
  current,open,finish,tries,closed,cleared=true,true,false,0,false,false
  time.realtimeSinceStartup=0
  trials.watchVictory({isCurrent=function()return current end},committed)
end
arm();open=false;tick();assert(not tick and not closed and tries==0)
arm();current=false;time.realtimeSinceStartup=14;tick();assert(not tick and not closed)
arm();BattleData.battleUid=43;tick();assert(not tick and not closed);BattleData.battleUid=42
arm();time.realtimeSinceStartup=3;tick();assert(tries==0)
time.realtimeSinceStartup=5;tick();tick();assert(tries==1)
open=false;finish=true;tick();assert(not tick and not closed and finish)
arm();finish=true;time.realtimeSinceStartup=5;tick();assert(tries==0)
time.realtimeSinceStartup=13;tick();assert(not tick and not finish and closed and cleared)
