-- Local, slot-owned timed activities. Only the Unity battle resolver can
-- advance a rank or unlock a boss chest. Opening a panel never does so.
local Trials={}
local function cfg(t,id)
  if math.type(id)=="integer" and id>0 then return TableData.GetConfig(id,t,true) end
end
local function contains(rows,id)
  for _,v in ipairs(rows or {}) do if v==id then return true end end
end

local function drops(items,json)
  local rows=json.array()
  for i,v in ipairs(items) do rows[i]={item=v,changeItem=json.array()} end
  return rows
end

local function dispatch(p)
  local d=p.dispatch or {groups={},level=1,exp=0}
  local groups={}
  for id in pairs(TableData.GetTable("BaseDispatchTeam")) do
    -- A returned group is always a live dispatch. An empty placeholder
    -- makes ExploreAFKWindow try to display a completed reward with id 0.
    local live=d.groups[tostring(id)]
    if live then groups[#groups+1]=live end
  end
  table.sort(groups,function(a,b)return a.groupId<b.groupId end)
  return {groups=groups,level=d.level,exp=d.exp}
end

local function startDispatch(p,req,shared,allocate,now)
  local team=cfg("BaseDispatchTeam",req.groupId)
  local reward=cfg("BaseDispatchReward",req.rewardId)
  local d=p.dispatch or {groups={},level=1,exp=0}
  local key=tostring(req.groupId)
  if p.actor.level<30 or not team or not reward or not contains(team.dispatch_reward,reward.group_id)
      or d.groups[key] or d.level<team.dispatch_level or d.level<reward.level_range[1]
      or d.level>=reward.level_range[2] or type(req.cards)~="table" or #req.cards~=#team.job_num then
    return nil,"DISPATCH_INVALID"
  end
  local available,needed={},{}
  for _,card in ipairs(p.cards) do available[card.cardId]=card end
  for _,active in pairs(d.groups) do
    for _,id in ipairs(active.cards) do available[id]=nil end
  end
  for _,job in ipairs(team.job_num) do needed[job]=(needed[job] or 0)+1 end
  for _,id in ipairs(req.cards) do
    local card=available[id]
    local base=card and cfg("BaseCard",id)
    if not base or (needed[base.type] or 0)<=0 or
        (card.level<team.card_level and card.quality<team.quality_level) then return nil,"DISPATCH_INVALID" end
    available[id]=nil
    needed[base.type]=needed[base.type]-1
  end
  local extra=req.extraPos or 0
  local state={groupId=team.id,cards=req.cards,rewardId=reward.id,overStamp=now+reward.time*60,isExtra=extra~=0}
  if extra~=0 then
    local price=reward.exadd_cost and reward.exadd_cost[extra]
    if not price then return nil,"DISPATCH_INVALID" end
    local costs=shared.rewards.append({price})
    local paid,err=shared.wallet.apply(p,costs,{},shared,allocate,now)
    if not paid then return nil,err end
    state.cost=costs[1]
  end
  d.groups[key]=state
  p.dispatch=d
  return {groups=dispatch(p).groups}
end

local function finishDispatch(p,req,shared,allocate,now,cancel)
  local d,key=p.dispatch,tostring(req.groupId)
  local state=d and d.groups[key]
  if not state or p.actor.level<30 then return nil,"DISPATCH_INVALID" end
  local row=cfg("BaseDispatchReward",state.rewardId)
  local out={}
  if cancel then
    if state.overStamp<=now then return nil,"DISPATCH_INVALID" end
    if state.cost then
      local items,err=shared.rewards.apply(p,{}, {state.cost},shared,allocate,now)
      if not items then return nil,err end
      out.returnItem=items[1]
    end
  else
    if state.overStamp>now then return nil,"DISPATCH_EARLY" end
    local grants=shared.rewards.append(row.reward)
    if state.isExtra then shared.rewards.append(row.exadd_reward,grants) end
    local items,err=shared.rewards.apply(p,{},grants,shared,allocate,now)
    if not items then return nil,err end
    out.drops=drops(items,shared.json)
    for _,v in ipairs(grants) do
      if v.itemId==21000022 then d.exp=d.exp+v.count end
    end
    while cfg("BaseDispatchLevel",70074001+d.level) do
      local n=cfg("BaseDispatchLevel",70074000+d.level).next_exp
      if not n or n<=0 or n>d.exp then break end
      d.level,d.exp=d.level+1,d.exp-n
    end
    out.level,out.exp=d.level,d.exp
  end
  d.groups[key]=nil
  out.groups=dispatch(p).groups
  return out
end

function Trials.arena(p,a,clock,now)
  local saved=p.arena or {}
  local s=saved.season==a.curSeason and saved or {}
  local rank=s.rank or 3000
  a.matchInfo.rank=rank
  a.highRank=rank
  a.historyHighRank=math.min(rank,saved.best or 3000)
  a.nextFightTime=0
  a.fightNum=s.day==clock:day(now) and s.left or 5
  a.rewardList=s.rewards or {}
  for i,op in ipairs(a.matchInfo.opponents) do
    local step=math.max(1,rank//20)
    local n=math.max(1,rank-step*i-((clock:day(now)+i+(s.refresh or 0)*7)%step))
    while n==rank or n<10 and contains(a.matchInfo.opponentRanks,n) do n=n+1 end
    op.rank,op.info.uin,op.info.name=n,n,"训练队 "..n
    a.matchInfo.opponentRanks[i]=n
  end
  return a
end

local function arenaState(p,shared,now)
  local a=shared.activities.arena(p,shared.clock,now)
  local s=p.arena
  if not s or s.season~=a.curSeason then
    s={season=a.curSeason,best=a.historyHighRank,rank=3000,rewards=shared.json.array()}
  end
  s.day,s.left=shared.clock:day(now),a.fightNum
  p.arena=s
  return s,a
end

function Trials.boss(p,b,clock,now)
  b.fighterCount,b.challengeCount=3,3
  local state=p.raid
  if state and state.season==b.season then
    b.curStage=state.stage
    b.isStart=state.started
    b.rewardStages=state.claimed
    b.highScore=state.highScore
    if state.day==clock:day(now) then
      b.fighterCount,b.challengeCount=math.max(0,3-state.count),math.max(0,3-(state.hard or 0))
    end
  end
  return b
end

local function raidState(p,shared,now)
  local b=shared.activities.boss(p,shared.clock,now)
  if not p.raid or p.raid.season~=b.season then
    p.raid={season=b.season,stage=b.curStage,started=false,claimed=shared.json.array(),
      finished=shared.json.array(),count=0,highScore=0}
  end
  if p.raid.day~=shared.clock:day(now) then
    p.raid.day,p.raid.count,p.raid.hard=shared.clock:day(now),0,0
  end
  return p.raid
end

function Trials.stage(p,session,shared,now)
  local op=session.arenaOpponent
  local a=shared.activities.arena(p,shared.clock,now)
  if not op or p.actor.level<17 or a.fightNum<=0 or a.seasonStat~=2 or
      not contains(a.matchInfo.opponentRanks,op.rank) then return nil,"ARENA_INVALID" end
  local map=cfg("BaseArenaMap",op.formation.mapId)
  return {id=op.rank,chapter_type=5,type=1,map_id=map.map_id,monster_group_list={0},limit_frame=5400}
end

function Trials.finish(p,stage,row,active,shared,now)
  if stage.chapter_type==5 then
    local s,a=arenaState(p,shared,now)
    if not active.opponent or a.fightNum<=0 or not contains(a.matchInfo.opponentRanks,active.opponent.rank) then
      return nil,"ARENA_INVALID"
    end
    s.left=s.left-1
    if row.win then
      s.rank=math.min(s.rank,active.opponent.rank)
      s.best=math.min(s.best,s.rank)
    end
    row.refreshArena=true
  else
    local s=raidState(p,shared,now)
    if s.stage~=stage.id then return nil,"ACTIVITY_LOCKED" end
    local key=stage.next and "count" or "hard"
    if s[key]>=3 then return nil,"TRIAL_LIMIT" end
    s[key],s.started=s[key]+1,false
    if row.win then
      if not contains(s.finished,stage.id) then s.finished[#s.finished+1]=stage.id end
      if stage.next then s.stage=stage.next[1] or stage.id end
      row.firstPass=true
    end
    row.refreshRaid=true
  end
  return true
end

-- The raid result is already committed when the D415 client opens the
-- victory panel. If its transition gets lost during a burst, retry only
-- presentation. Never dispatch another stage request or apply rewards.
function Trials.watchVictory(session,result)
  local init=result.battleData and result.battleData.initData
  if not init or init.sceneType~=7 or not result.win or not UpdateManager then return end
  local start=CS.UnityEngine.Time.realtimeSinceStartup
  local retried=false
  local function check()
    if not session:isCurrent() or not BattleData or BattleData.battleUid~=init.seqId
        or BattleData.stageId~=init.stageId or BattleData.stageType~=7 or BattleData.simulate
        or BattleMgr.isPlayback or not BattleControl.isOver
        or not UIMgr:IsWindowOpen(WinResConfig.BattleUIWindow.name) then return true end
    local elapsed=CS.UnityEngine.Time.realtimeSinceStartup-start
    local panel=WinResConfig.BattleFinishWindow.name
    if elapsed>=12 then
      -- A panel can also be registered without ever reaching OnShown.
      -- Use the normal exit path for a completed fight in that case.
      if UIMgr:IsWindowOpen(panel) then UIMgr:CloseWindow(panel) end
      BattleMgr.CloseBattle()
      BattleData.Clear()
      FloatTipsUtil.ShowWarnTips("首领战胜利已保存，可在关卡页面领取奖励")
      return true
    end
    if elapsed>=4 and not retried and not UIMgr:IsWindowOpen(panel) then
      retried=true
      pcall(BattleMgr.OpenFinishWindow,result)
    end
  end
  local function poll()
    local ok,done=pcall(check)
    if not ok or done then UpdateManager.RemoveUpdateHandler(poll) end
  end
  UpdateManager.AddUpdateHandler(poll)
end

-- In D415 BattleControl reads the cached arena result exactly once as
-- the simulation stops. Resolve from the live scene at that point, never
-- from the request's placeholder win flag or a replay.
local arenaReader
function Trials.beginArena(req,ctx,shared)
  local session=ctx.session
  local active=session and session.mainBattle
  local init=active and active.init
  local data=req.battleData and req.battleData.initData
  if not init or init.sceneType~=5 or not data or data.seqId~=init.seqId or req.seqId~=init.seqId
      or req.stageId~=init.stageId or not ArenaData or not ArenaData.GetChallengeStageRsp
      or not active.opponent or not session:isCurrent() then return nil,"ARENA_INVALID" end
  arenaReader=arenaReader or ArenaData.GetChallengeStageRsp
  ArenaData.GetChallengeStageRsp=function()
    local row=arenaReader()
    if not row or not row.battleData or not row.battleData.initData or row.battleData.initData.seqId~=init.seqId
        or not session:isCurrent() or session.mainBattle~=active or not BattleData
        or BattleData.battleUid~=init.seqId or BattleData.stageType~=5 or BattleMgr.isPlayback then return row end
    ArenaData.GetChallengeStageRsp=arenaReader
    session.mainBattle=nil
    row.win=BattleScene.IsBattleOver() and BattleScene.IsBattleWin()==true or false
    local saved=session:transact("arena:"..init.seqId,{seqId=init.seqId},function(draft)
      local result={win=row.win,seqId=init.seqId}
      local ok,why=Trials.finish(draft,{chapter_type=5},result,active,shared,shared.clock:now())
      if not ok then return nil,why end
      return result
    end)
    if not saved then
      FloatTipsUtil.ShowWarnTips("本场排名未结算，请重新挑战")
    elseif ArenaService and ArenaService.ArenaGetAllReq then ArenaService.ArenaGetAllReq() end
    return row
  end
  return {stageId=init.stageId,sceneType=5,win=false,firstPass=false,
    battleData={initData=shared.battle.expand(init)},itemDrops={},FirstItemDrops={},activityDrops={}}
end

function Trials.bind(r,p,write,json,shared)
  local clock=shared.clock
  r.GetDispatchInfoReq=function() return dispatch(p) end
  write("StartDispatchInfoReq",function(d,q,_,alloc,now)
    return startDispatch(d,q,shared,alloc,now)
  end)
  for _,name in ipairs({"CancelDispatchInfoReq","RewardDispatchInfoReq"}) do
    write(name,function(d,q,_,alloc,now)
      return finishDispatch(d,q,shared,alloc,now,name=="CancelDispatchInfoReq")
    end)
  end
  write("StartBossChallengeReq",function(d,q,_,alloc,now)
    if d.actor.level<20 then return nil,"ACTIVITY_LOCKED" end
    local state=raidState(d,shared,now)
    local current=cfg("BaseStage",state.stage)
    if (current.next and state.count or state.hard)>=3 then return nil,"TRIAL_LIMIT" end
    state.started=true
    return {}
  end)
  write("GiveupBossChallengeReq",function(d,q,session,alloc,now)
    if d.actor.level<20 then return nil,"ACTIVITY_LOCKED" end
    local state=raidState(d,shared,now)
    if q.stage and q.stage~=0 and q.stage~=state.stage then return nil,"ACTIVITY_LOCKED" end
    state.started=false
    return {}
  end)
  write("RewardBossChallengeReq",function(d,q,_,alloc,now)
    local state=raidState(d,shared,now)
    local stage=cfg("BaseStage",q.stage)
    if d.actor.level<20 or not stage or not stage.first_reward or not contains(state.finished,q.stage)
      or contains(state.claimed,q.stage) then return nil,"CHAPTER_REWARD_LOCKED" end
    local items,err=shared.rewards.apply(d,{},shared.rewards.append(stage.first_reward),shared,alloc,now)
    if not items then return nil,err end
    state.claimed[#state.claimed+1]=q.stage
    return {rewards=drops(items,json),rewardStages=state.claimed}
  end)
  r.ArenaRefreshFightCDReq=function()
    if p.actor.level<17 then return nil,"ACTIVITY_LOCKED" end
    return {nextFightTime=0}
  end
  r.ArenaUpdateActorMirrorReq=function() return {} end
  local match=r.ArenaGetMatchReq
  write("ArenaGetMatchReq",function(d,q,_,allocate,now)
    if d.actor.level<17 then return nil,"ACTIVITY_LOCKED" end
    local state=arenaState(d,shared,now)
    state.refresh=(state.refresh or 0)+1
    local a=shared.activities.arena(d,clock,now)
    return {matchInfo=a.matchInfo,seasonStat=a.seasonStat,nextSettleTime=a.nextSettleTime,seasonZone=100004}
  end)
  local refresh=r.ArenaGetMatchReq
  r.ArenaGetMatchReq=function(q,ctx)
    if q.isRefresh then return refresh(q,ctx) end
    return match(q,ctx)
  end
  local defaultDefense=r.ArenaGetAllDefenseReq
  r.ArenaGetAllDefenseReq=function(q,ctx)
    if not p.arenaDefense or (q.formationType or 0)~=0 then return defaultDefense(q,ctx) end
    local d=p.arenaDefense
    local cards={}
    for uid,pos in pairs(d.cardUid2Pos) do cards[tonumber(uid)]=pos end
    return {formationType=0,defenseFormation={level=1,arenaMapId=d.arenaMapId,cardUid2Pos=cards,
      buildUid2Pos={},leaderCardId=d.leaderCardId,burstOrderSetting=d.burstOrderSetting,formationType=0}}
  end
  write("ArenaSetDefenseReq",function(d,q)
    local f=q.defenseFormation
    local map=f and cfg("BaseArenaMap",f.arenaMapId)
    local rank=d.arena and d.arena.best or 3000
    if d.actor.level<17 or not map or (f.formationType or 0)~=0
        or (map.use_rank or 0)>0 and rank>map.use_rank then return nil,"INVALID_FORMATION" end
    local temp={actor=d.actor,cards=d.cards}
    local input={prepareStoreSceneType=ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON,
      cardUid2Pos=f.cardUid2Pos,buildUid2Pos=f.buildUid2Pos,leaderCardId=f.leaderCardId,
      burstOrderSetting=f.burstOrderSetting}
    local ok,err=shared.teams.formation(temp,input,{prepareMap=map.map_id},json)
    if not ok then return nil,err end
    d.arenaDefense=temp.commonFormation
    d.arenaDefense.arenaMapId=map.id
    return {}
  end)
  local opponent=r.ArenaGetOpponentFormationReq
  r.ArenaGetOpponentFormationReq=function(q,ctx)
    local result,err=opponent(q,ctx)
    if ctx.session then
      ctx.session.arenaOpponent=result and not result.isChange and
        {rank=result.opponentRank,uin=result.fightUin,formation=result.formation} or nil
    end
    return result,err
  end
  write("ArenaGetRankRewardReq",function(d,q,_,alloc,now)
    local state,a=arenaState(d,shared,now)
    local reward=cfg("BaseArenaRankReward",q.rewardId)
    if d.actor.level<17 or not reward or reward.type~=2 or reward.phase~=a.rewardPhase or reward.type~=q.rewardType
        or not state.rank or state.rank>reward.rank_low or state.rank<reward.rank_high
        or contains(state.rewards,reward.id) then return nil,"CHAPTER_REWARD_LOCKED" end
    local items,err=shared.rewards.apply(d,{},shared.rewards.append(reward.reward),shared,alloc,now)
    if not items then return nil,err end
    state.rewards[#state.rewards+1]=reward.id
    return {goods=items,rewardList=state.rewards}
  end)
end

return Trials
