package.path=arg[1].."/?.lua;runtime/?.lua"
local json=require("StandaloneJson")
TableData,Proto=require("TableData"),require("Proto")
local get=TableData.GetConfig
local ok,t=pcall(require,"StandaloneTowers")
assert(ok,t)
local clock=require("StandaloneClock").new()
local shared={clock=clock,json=json,rewards=require("StandaloneRewards"),items=require("StandaloneItems"),
  wallet=require("StandaloneWallet"),teams=require("StandaloneTeams"),battle=require("StandaloneGuildBattle")}
local p={actor={level=6,exp=0,uin=123},items=json.array(),scenes={{sceneType=1,totalPassed=2}}}
local now=clock:start("week",1800000000)+1
local seq,session=500,{}
local function allocate() seq=seq+1 return seq end
local function bind()
  local r={
    GetSceneInfoReq=function(req) return {sceneInfos=req.sceneTypes[1]==1 and {p.scenes[1]} or {}} end,
    GetChapterStageReq=function() return {sceneChapters={}} end,
    GetOpenStagesReq=function() return {openStageIds={}} end,
    FetchSceneChapterRewardReq=function() return "main" end}
  t.bind(r,p,function(name,fn)
    r[name]=function(req) return fn(p,req or {},session,allocate,now) end
  end,json,shared)
  return r
end
local r=bind()
local function scene() return r.GetSceneInfoReq({sceneTypes={1}}).sceneInfos[2] end
local function current(kind,id) return t.current(p,{sceneType=kind,stageId=id},now,shared) end
local function season() return r.GetLimitChallengeInfoReq(nil,{now=now}) end
local function claim(ch) return r.FetchSceneChapterRewardReq({sceneType=2,chapterId=ch}) end
local function restart()
  p=json.decode(json.encode(p))
  assert(t.valid(p,json))
  session,r={},bind()
end
local unlockChapter=get(50005001,"BaseChapter")
TimeLimitedTowerMgr={GetChapterConfig=function() return unlockChapter end}
AdventureData={GetSceneData=function(kind)
  assert(kind==2)
  local row=scene()
  local stages={}
  for _,v in ipairs(row.curChapterInfo.stages) do stages[v.stageId]=v end
  row.curChapterInfo.stages=stages
  return row
end}
assert(scene().sceneOpenStamp==nil and scene().sceneCloseStamp==nil)
assert(scene().currentChapter==50000201 and not scene().unlocked)
assert(not current(2,50120101) and not claim(50000201))
assert(r.FetchSceneChapterRewardReq({sceneType=1})=="main")
assert(#season().passStages==0 and not current(10,season().tasks[1].taskId))
p.actor.level=7
for i=1,200 do
  local ch=50000201+(i-1)//5
  local chapter=get(ch,"BaseChapter")
  local id=chapter.stages[1+(i-1)%5]
  local min=tonumber(chapter.open_condition:match("^70020100:(%d+)"))
  if p.actor.level<min then
    assert(scene().currentStage==0 and not current(2,id))
    p.actor.level=min
  end
  assert(t.stageId(i)==id and scene().currentStage==id and scene().totalPassed==i-1,i)
  assert(not current(2,t.stageId(i+1)) and not current(10,id) and not claim(ch))
  local row={}
  assert(t.win(p,assert(current(2,id)),row,allocate,now,shared))
  assert(row.firstPass and #row.FirstItemDrops==3 and not current(2,id))
  assert(not t.win(p,get(id,"BaseStage"),{},allocate,now,shared))
  if i==24 or i==25 or i==26 then
    season()
    local visible=TimeLimitedTowerMgr.GetChapterConfig()
    if i==25 then
      assert(scene().currentStage==0 and not visible.open_condition)
    else assert(visible==unlockChapter) end
    assert(unlockChapter.open_condition=="70020200:50120505")
  end
  if i%5==0 then
    assert(claim(ch).rewardedChapter==ch and not claim(ch))
    restart()
  end
end
assert(shared.items.count(p.items,21000001,now)==48000)
assert(t.passed(p)==200 and p.scenes[1].totalPassed==2 and scene().currentStage==0)
local info=season()
local function collect(uid) return r.RewardLimitChallengeTaskReq({taskUin=uid}) end
local function reset() return r.ResetLimitChallengeReq({}) end
assert(not reset() and not collect(info.tasks[1].uid))
local seen={}
for week=1,25 do
  info=season()
  assert(not seen[info.activityId] and #info.tasks==10 and #info.passStages==0)
  seen[info.activityId]=true
  local activity=get(info.activityId,"BaseActivity")
  local chapter=get(tonumber(activity.parameter:match("^%d+")),"BaseChapter")
  assert(activity.type==12601 and chapter.open_condition=="70020200:50120505")
  for i,id in ipairs(chapter.stages) do
    local task=get(info.tasks[i].taskId,"BaseTask")
    assert(task.task_parameter[2]==id and task.task_condition==211)
    local unlock=info.startStamp+(get(id,"BaseStage").unlock_time or 0)
    if unlock>now then
      now=unlock-1
      assert(not current(10,id))
      now=unlock
    end
    assert(not current(10,chapter.stages[i+1]))
    assert(t.win(p,assert(current(10,id)),{},allocate,now,shared))
    assert(#season().passStages==i and not current(10,id))
    local uid=info.tasks[i].uid
    local reward=assert(collect(uid))
    assert(reward.rewards[1].item and reward.rewards[1].item.itemId)
    assert(reward.task.state==2 and not collect(uid))
  end
  assert(#reset().passStages==0 and not reset())
  restart()
  assert(season().tasks[1].state==2 and t.passed(p)==200)
  now=info.endStamp+1
  assert(not collect(info.tasks[1].uid))
end
assert(season().activityId==get(70060801+(info.activityId-70060800)%25,"BaseActivity").id)

-- Use the real D415 prepare validator and bridge. Only the frozen battle
-- units are controlled, so no fabricated client score can drive settlement.
p.cards={{cardUid=11,cardId=10000101,level=1,quality=1,grade=1,skill2Level={}}}
shared.card=function(d,id)
  assert(d==p and id==p.cards[1].cardId)
  return p.cards[1],{[ProtoEnum.ATTR_ID.MAX_HP]=100}
end
local id=get(season().tasks[1].taskId,"BaseTask").task_parameter[2]
local s=get(id,"BaseStage")
local map=get(s.map_id,"BaseMap")
local job=get(p.cards[1].cardId,"BaseCard").type
local site
for i,v in ipairs(map.role_site) do
  if (map.role_site_type[i] & (1<<(job-1)))~=0 then site=v break end
end
local req={stageId=id,sceneType=10,prepareStoreSceneType=10,cardUid2Pos={[11]=assert(site)}}
local function prepare() return r.GetStagePrepareInfoReq(req,{now=now,session=session}) end
local function start() return t.start(p,req,session,allocate,now,shared,json) end
assert(type(r.GetStagePrepareInfoReq)=="function" and prepare())
assert(r.ExitStagePrepareReq(req,{session=session}) and not start())
assert(prepare())
req.simulate=true
assert(start().init.simulate and p.towers.run.passed==0)
req.simulate=nil
local active=assert(start())
assert(not active.init.simulate and not p.commonFormation and not reset())
local init=shared.battle.expand(active.init)
local group=get(s.monster_group_list[1],"BaseMonsterGroup")
BATTLE_CAMP_FLAG={LEFT=1,RIGHT=2}
ATTR_ENUM={max_hp=1}
local function unit(camp,uid,id,pos,hp)
  return {camp=camp,uid=uid,originId=id,positionIndex=pos,GetHp=function() return hp end,
    GetAttr=function() return 100 end}
end
local units={unit(1,init.actorLeft.unitList[1].uid,10000101,site,60),
             unit(2,10000,group.monster_list[1],group.monster_site[1],40)}
for i=2,#group.monster_list do
  units[i+1]=unit(2,9999+i,group.monster_list[i],group.monster_site[i],40)
end
BattleScene={GetAllUnit=function() return units end}
local result={units={{cardUid=11,pos=site}}}
assert(t.finish(p,active,result,false,true,now,shared))
assert(not reset() and not next(p.towers.run.left))
active=assert(start())
local function rejects()
  local copy=json.decode(json.encode(p))
  assert(not t.finish(copy,active,result,false,false,now,shared))
  assert(not next(copy.towers.run.left) and not next(copy.towers.run.right))
end
local last=table.remove(units)
rejects()
units[#units+1]=last
last.originId=last.originId+100000
rejects()
last.originId=last.originId-100000
units[#units+1]=last
rejects()
units[#units]=nil
local oldKey=season().endStamp
assert(not t.finish(p,active,result,false,false,oldKey,shared))
assert(t.finish(p,active,result,false,false,now,shared))
restart()
local roster=prepare()
assert(roster.teamState1.cardStates[1].uid==11 and roster.teamState1.cardStates[1].hp==0)
assert(roster.teamState2.cardStates[1].hp==40 and not start())
local before=now
now=oldKey
local nextEvent=season()
local nextId=get(nextEvent.tasks[1].taskId,"BaseTask").task_parameter[2]
local fresh=r.GetStagePrepareInfoReq({sceneType=10,stageId=nextId,prepareStoreSceneType=10},
    {now=now,session={}})
assert(#fresh.teamState1.cardStates==0 and #fresh.teamState2.cardStates==0 and not fresh.info)
now=before
assert(reset() and not start())
assert(prepare())
active=assert(start())
assert(not t.finish(p,active,result,true,false,now+604800*25,shared))
assert(t.finish(p,active,result,true,false,now,shared))
assert(t.win(p,s,{},allocate,now,shared))
restart()
assert(p.towers.run.left["11"].hp==60 and not next(p.towers.run.right))
assert(reset() and season().tasks[1].state==1)
assert(collect(season().tasks[1].uid))
-- All 25 manual variants preserve independent weekly clears and claims.
local auto=season().activityId
local beforeSwitch=json.encode(p)
assert(#t.rotationView(p,shared,now).rows==25)
assert(not t.choose(p,70060826))
local previous
for i=1,25 do
  local choice=70060800+i
  assert(t.choose(p,choice))
  restart()
  local view=season()
  assert(view.activityId==choice and view.tasks[1].uid~=previous)
  if previous then assert(not collect(previous)) end
  previous=view.tasks[1].uid
  if choice~=auto then
    assert(#view.passStages==0)
    local first=get(view.tasks[1].taskId,"BaseTask").task_parameter[2]
    assert(t.win(p,assert(current(10,first)),{},allocate,now,shared))
    assert(collect(previous) and not collect(previous))
  end
end
for i=1,25 do
  assert(t.choose(p,70060800+i))
  restart()
  assert(season().tasks[1].state==2 and not collect(season().tasks[1].uid))
end
assert(t.choose(p,0) and season().activityId==auto and season().tasks[1].state==2)
p=json.decode(beforeSwitch)
restart()
local bad=json.decode(json.encode(p))
bad.towers.stamps["50124005"]=-1
assert(not t.valid(bad,json))
bad=json.decode(json.encode(p))
bad.towers.run.stamps["50110101"]=now
assert(not t.valid(bad,json))
bad=json.decode(json.encode(p))
bad.towers.run=false
assert(not t.valid(bad,json))
p.towers.run.best=-1
assert(not t.valid(p,json))

-- The permanent and limited catalogues share the unchanged D415 battle
-- initializer. Verify every map, monster, slot, pre-buff and actual launch.
require("CardData")
require("BattleData")
BattleMgr={isBattleServer=true}
BATTLE_CONFIG_ENUM={FIXED_FPS=30}
function SimpleCopy(src)
  local dst={}
  for k,v in pairs(src) do dst[k]=v end
  return dst
end
local count=0
for _,c in pairs(TableData.GetTable("BaseChapter")) do
  if t.supports(c.type) then
    for _,sid in ipairs(c.stages) do
      local stage=get(sid,"BaseStage")
      assert(stage.type==1 and stage.sweep_type==0 and not stage.cost and not stage.drop_reward)
      assert(#stage.monster_group_list==1 and stage.chapter_id==c.id and stage.chapter_type==c.type)
      local groupId=stage.monster_group_list[1]
      local enemies=get(groupId,"BaseMonsterGroup")
      local pos=get(stage.map_id,"BaseMap").role_site[1]
      BattleData.InitBattleData={initData=shared.battle.expand({
        seqId=sid,stageId=sid,sceneType=c.type,mapId=stage.map_id,limitFrame=0,
        quickBattle=false,simulate=false,specialBattleIndex=0,
        actorLeft={uin=10001,burstId=1001,unitList={{uin=10001,uid=1,id=10000101,pos=pos}}},
        actorRight={uin=0,unitList={},monsterGroupId=groupId}
      })}
      BattleData.InitData()
      assert(BattleData.stageType==c.type and BattleData.burstLeft==1001)
      local expected={}
      for i,unit in ipairs(enemies.monster_list) do
        assert(get(unit,"BaseMonster"))
        expected[enemies.monster_site[i]]=unit
      end
      local actual=BattleData.GetAllUnitData()
      assert(#actual==#enemies.monster_list+1,sid)
      for i=2,#actual do assert(expected[actual[i].pos]==actual[i].id,sid) end
      for i,buff in ipairs(stage.buff_list or {}) do assert(BattleData.buffList[i].preBuffId==buff) end
      count=count+1
    end
  end
end
assert(count==450)
