-- Offline D415 activity projections. Rank, opponent and season data are
-- generated locally. A schedule read never claims a reward or simulates a win.
local Activities={}
local function cfg(t,id) return TableData.GetConfig(id,t,true) end
local function coordinate(site)
  local row=site and cfg("BaseManorGrid",site)
  return row and row.coordinate and row.coordinate[1]
end

local function position(v)
  if type(v)~="string" or #v>15 then return false end
  local x,y=v:match("^(-?%d+):(-?%d+)$")
  return x and math.abs(tonumber(x))<=512 and math.abs(tonumber(y))<=512
end

local function manor(p)
  local m=p.exploration or {}
  local id=m.mapId or 75000001
  local map=cfg("BaseManorMap",id)
  local level=1
  for _,v in pairs(TableData.GetTable("BaseManorLevelUp")) do
    local range=v.level_range
    if p.actor.level>=range[1] and p.actor.level<(range[2] or 999) then level=v.level end
  end
  return {uin=p.actor.uin,mapId=id,mapLevel=level,actCoordinates={},
    coordinate=m.coordinate or coordinate(map.first_site[1]),
    rookieFinished=m.rookieFinished or false,rookieReward=m.rookieReward or false}
end

local function schedule(clock,now)
  local week=clock:start("week",now)
  local rows={}
  for _,kind in ipairs({4,15}) do
    rows[#rows+1]={eventType=kind,open=true,startTime=week,endTime=week+604799}
  end
  return rows
end

local function event(p,row,clock,now)
  if not row or row.map_id~=75000001 or not row.site then return end
  if row.type==3 or row.type==7 or row.type==8 or row.type==10 then return end
  local done=(p.exploration or {}).done or {}
  -- Older offline profiles can have the rookie flag but no portal record.
  -- The client checks the gate again when it reaches a resource or a
  -- dungeon. Supply both gate records in its view only. Keep the actual
  -- rookie battle available once its prerequisites are complete.
  local rookie=(p.exploration or {}).rookieFinished
  local veteran=rookie or p.actor.level>=25
  local shortcut=false
  for _,pre in ipairs(row.open_pre or {}) do
    local id=tostring(pre):match("^%d+")
    if id and not done[id] and not (veteran and id=="76201021") then
      if not veteran or row.id~=76201021 then return end
      shortcut=true
    end
  end
  local pos=coordinate(row.site)
  if not pos then return end
  local stamp=done[tostring(row.id)]
  if not stamp and (veteran and row.id==76201022 or row.id==76201021 and (shortcut or rookie)) then
    stamp=math.max(1,p.actor.createStamp or 1)
  end
  local reset=clock:start("day",now)
  if row.reset_type==2 and stamp and stamp<reset then stamp=nil end
  local param=tostring(row.parameter or "")
  if row.type==1 and row.sub_type==1 and param:find("|",1,true) then
    local choices={}
    for stage in param:gmatch("%d+") do choices[#choices+1]=stage end
    param=choices[manor(p).mapLevel] or choices[1]
  end
  return {uin=p.actor.uin,eventId=row.id,mapId=row.map_id,gridId=row.site,
    coordinate=pos,eventType=row.type,parameter=param,
    resetStamp=row.reset_type==2 and reset or 0,nextResetStamp=row.reset_type==2 and reset+86400 or 0,
    finishStamp=stamp or 0,processTimes=stamp and 1 or 0}
end

local function mapData(p,clock,now)
  local data={manorInfo=manor(p),featureSchedules=schedule(clock,now),allEvents={}}
  for _,row in pairs(TableData.GetTable("BaseManorEvent")) do
    local item=event(p,row,clock,now)
    if item then data.allEvents[#data.allEvents+1]=item end
  end
  table.sort(data.allEvents,function(a,b)return a.eventId<b.eventId end)
  return data
end

local chapter
local function boss(p,clock,now)
  if not chapter then
    for id,row in pairs(TableData.GetTable("BaseChapter")) do
      if row.type==7 and row.show_type and row.stages and #row.stages>0
          and (not chapter or chapter.id<id) then
        local ok=true
        for _,stage in ipairs(row.stages) do if not cfg("BaseStage",stage) then ok=false end end
        if ok then chapter=row end
      end
    end
  end
  local week=clock:start("week",now)
  local hp=10000000
  return {curChapter=chapter.id,curStage=chapter.stages[1],phase=chapter.id-50003000,
    season=math.max(1,1+(week-1795986000)//604800),endStamp=week+604800,nextStartStamp=week+604800,
    bossHpMax=hp,bossHpCur=hp,challenge={},rewardStages={},isStart=false}
end

local function arena(p,clock,now)
  local duration=21*86400
  local idx=math.max(0,(now-1776546000)//duration)
  local start=1776546000+idx*duration
  local finish=start+duration-27000
  local settlement=clock:start("day",now)+59400
  if settlement<=now then settlement=settlement+86400 end
  local match={rank=3000,level=1,opponents={},opponentRanks={},seasonId=idx+1}
  local config=cfg("BaseArenaLevel",50300101)
  for i,id in ipairs(config.card_list) do
    if i>3 then break end
    local card=cfg("BaseCard",id)
    local rank=3000-i*100-(clock:day(now)+i)%71
    local info={uin=rank,fightScore=1800+200*i,level=6,faceId=card.fashion_id,
      actorHead={fashionId=card.fashion_id},name="训练队 "..rank}
    match.opponents[i]={rank=rank,info=info}
    match.opponentRanks[i]=rank
  end
  return {curSeason=idx+1,seasonStartTime=start,seasonEndTime=finish,seasonEndStartTime=start+duration,
    nextSettleTime=settlement,nextFightTime=0,fightNum=5,
    highRank=3000,historyHighRank=3000,matchInfo=match,seasonStat=now<finish and 2 or 3,
    rewardPhase=1,rewardList={}}
end

local function item(id,amount)
  return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=id,count=amount}
end
local function collect(p,ids,shared,allocate,now,mode)
  if p.actor.level<10 or type(ids)~="table" or #ids==0 or #ids>100 then return nil,"ACTIVITY_MAP" end
  local map=manor(p)
  p.exploration=p.exploration or {mapId=map.mapId}
  local data=p.exploration
  data.done=data.done or shared.json.decode("{}")
  local result=shared.json.array()
  for _,id in ipairs(ids) do
    local row=cfg("BaseManorEvent",id)
    local active=event(p,row,shared.clock,now)
    if not active or active.finishStamp>0 then return nil,"ACTIVITY_MAP" end
    local transit=row.type==14 and mode=="single"
    if not transit and (row.type~=1 or not (row.sub_type==3 and (not mode or mode=="single")
        or row.sub_type==2 and (mode=="story" or mode=="single")
        or row.sub_type==4 and mode=="single" or row.sub_type==1 and mode=="battle")) then
      return nil,"ACTIVITY_MAP"
    end
    local raw=row.reward
    if not raw and row.reward_pool then
      for _,v in pairs(TableData.GetTable("BaseManorReward")) do
        if row.reward_pool==v.group_id and map.mapLevel>=v.level[1] and map.mapLevel<=v.level[2] then
          raw=v.reward; break
        end
      end
    end
    local items,err=shared.json.array()
    if raw then
      local grants={}
      for _,spec in ipairs(raw) do
        local kind,goods,n=spec:match("^(%d+):(%d+):(%d+)$")
        if not kind then return nil,"ACTIVITY_MAP" end
        grants[#grants+1]={tupleType=tonumber(kind),itemId=tonumber(goods),count=tonumber(n)}
      end
      items,err=shared.rewards.apply(p,{},grants,shared,allocate,now)
      if not items then return nil,err end
    elseif row.sub_type==3 then return nil,"ACTIVITY_MAP" end
    if transit then data.coordinate=coordinate(row.end_move_site) end
    if id==76201021 then data.rookieFinished=true end
    if p.abyssWeek then
      if row.sub_type==3 then p.abyssWeek.materials=p.abyssWeek.materials+1
      elseif row.sub_type==2 or row.sub_type==4 then p.abyssWeek.events=p.abyssWeek.events+1 end
    end
    data.done[tostring(id)]=now
    shared.dailyTasks.progress(p,now,600,1,1000+(row.sub_type or 0))
    result[#result+1]={event=event(p,row,shared.clock,now),rewards=items}
  end
  return {eventRewards=result}
end

local dailyFeatures={[11]=10501,[12]=10502,[13]=10505,[14]=10503,[15]=10504}
local function cleared(p,row)
  if p.supplyClears and p.supplyClears[tostring(row.id)] then return true end
  for _,scene in ipairs(p.scenes) do
    if scene.sceneType==row.chapter_type and scene.inOpenTime and scene.unlocked then
      return row.chapter_id<scene.currentChapter and not scene.parallel or row.chapter_id==scene.currentChapter
          and (scene.currentStage==0 or row.id<scene.currentStage)
    end
  end
  return false
end

local function sweep(p,req,shared,allocate,now,first)
  local row=cfg("BaseStage",req.stageId)
  if row and shared.depths and shared.depths.handles(row.chapter_type) then
    return shared.depths.sweep(p,row,shared,allocate,now)
  end
  local feature=row and dailyFeatures[row.chapter_type]
  if not feature or row.sweep_type~=1 or row.challenge_num~=-1 or not (first or cleared(p,row))
      or p.actor.level<cfg("BaseFeature",feature).level then return nil,"SWEEP_LOCKED" end
  local cost=row.cost and #row.cost==1 and tonumber(row.cost[1]:match("^1:21000004:(%d+)$"))
  if not cost or cost<1 then return nil,"SWEEP_LOCKED" end
  -- Only ordinary, displayed items, never the first-clear bonus. Offline
  -- fallback quantities are explicit because the live drop tables are absent.
  local grants={}
  for _,spec in ipairs(row.reward_show or {}) do
    local id=tonumber(spec:match("^2:1:(%d+):%d+$"))
    if id then
      local n=1
      if id==21000003 then n=cost*(row.chapter_type==11 and 500 or 50)
      elseif id==21010001 then n=cost*500 end
      grants[#grants+1]=item(id,n)
    end
  end
  if #grants==0 then return nil,"SWEEP_LOCKED" end
  grants[#grants+1]=item(21000005,cost)
  local award,err=shared.dailyTasks.grant(p,grants,shared,allocate,now,{item(21000004,cost)})
  if not award then return nil,err end
  shared.dailyTasks.progress(p,now,202,1)
  local items=shared.json.array()
  for _,drop in ipairs(award.goods) do
    if drop.item.itemId~=21000005 then items[#items+1]=drop.item end
  end
  return {stageId=req.stageId,rewards=items,activityDrops=shared.json.array(),level=p.actor.level,exp=p.actor.exp}
end

-- BaseFixed 70011701..06 defines the production interval, cap and the
-- two optional fast-collection prices. Reads never move the payout cursor.
local function fixed(k) return cfg("BaseFixed",70011700+k) end
local function values(text,scale)
  local items={}
  for id,n in text:gmatch("1:(%d+):(%d+)") do items[#items+1]=item(tonumber(id),tonumber(n)*scale) end
  return items
end
local roots={[2]=50000201,[11]=50000301,[12]=50000401,[13]=50000501,[14]=50000601,[15]=50000701}
local function scene(p,kind)
  for _,row in ipairs(p.scenes) do if row.sceneType==kind then return row end end
end
function Activities.settle(p,clock,now)
  if p.scenes and p.scenes[1] and p.scenes[1].sceneType==1 then
    for _,kind in ipairs({2,11,12,13,14,15}) do
      local c=cfg("BaseChapter",roots[kind])
      if c and c.stages and not scene(p,kind) and p.actor.level>=(tonumber((c.open_condition or ""):match("70020100:(%d+)")) or 1) then
        p.scenes[#p.scenes+1]={sceneType=kind,unlocked=true,inOpenTime=true,currentChapter=c.id,
          currentStage=c.stages[1],currentStageOpen=true,rewardedChapter=0,totalPassed=0}
      end
    end
  end
  -- A chapter can end before the next chapter's team level is met.
  -- Unlock it after a later level-up, without replaying the final stage.
  for _,s in ipairs(p.scenes or {}) do
    if (s.sceneType==1 or s.sceneType==2) and s.currentStage==0 and s.unlocked then
      local c=cfg("BaseChapter",s.currentChapter)
      local following=c and (c.next or 0)>0 and cfg("BaseChapter",c.next)
      if following and following.type==s.sceneType and following.pre==c.id
          and p.actor.level>=(tonumber((following.open_condition or ""):match("70020100:(%d+)")) or 1) then
        s.currentChapter,s.currentStage,s.currentStageOpen=following.id,following.stages[1],true
        s.curChapterInfo=nil
      end
    end
  end
  if p.actor.level<40 then return end
  local s=p.mountain or {since=now,level=1,exp=0,up=now,reset=0}
  if s.reset<=now then
    s.reset=clock:nextBoundary("day",now)
    s.left=fixed(4).int_value
  end
  p.mountain=s
end
local function mountain(p,now)
  local s=p.mountain
  if not s then return nil,"ACTIVITY_LOCKED" end
  local start=math.max(now-fixed(3).int_value,s.since)
  local n=math.max(0,(now-start)//fixed(1).int_value)
  local stage=cfg("BaseStage",s.current and s.current>0 and s.current or s.passed or 50150011)
  return {uin=p.actor.uin,hookLevel=s.level,hookExp=s.exp,produceStartTime=s.since,
    fastCollectCnt=s.left,hookRewards=n>0 and values(fixed(2).array_value,n) or {},
    resetStamp=s.reset,currentChapter=stage.chapter_id,currentStage=s.current or stage.id,passedStage=s.passed,usedCards={},
    hookLevelupTime=s.up,lastProduceTime=s.since},start+n*fixed(1).int_value
end
local function harvest(p,req,shared,allocate,now)
  if p.actor.level<40 then return nil,"ACTIVITY_LOCKED" end
  Activities.settle(p,shared.clock,now)
  local info,stamp=mountain(p,now)
  local costs,gains,s={},info.hookRewards,p.mountain
  if req.fastCollect then
    local choices={}
    for spec in fixed(6).array_value:gmatch("[^|]+") do choices[#choices+1]=spec end
    if s.left<=0 or not choices[req.consumeType] then return nil,"HOOK_EMPTY" end
    costs=values(choices[req.consumeType],1)
    if #costs==0 then return nil,"HOOK_EMPTY" end
    gains=values(fixed(5).array_value,1)
    s.left=s.left-1
  else s.since=stamp end
  if #gains==0 then return nil,"HOOK_EMPTY" end
  local rewards,err=shared.rewards.apply(p,costs,gains,shared,allocate,now)
  if not rewards then return nil,err end
  for _,gain in ipairs(gains) do
    if gain.itemId==21000030 then
      s.exp=s.exp+gain.count
      local levels=TableData.GetTable("BaseSealOnHookLevel")
      while levels[21000030001+s.level] do
        local need=levels[21000030000+s.level].next_exp
        if not need or need<=0 or s.exp<need then break end
        s.exp,s.level,s.up=s.exp-need,s.level+1,now
      end
    end
  end
  return {info=mountain(p,now),rewards=rewards}
end

local function encounter(p,id,stage,shared,now)
  local row=id and cfg("BaseManorEvent",id)
  local ev=event(p,row,shared.clock,now)
  return p.actor.level>=10 and ev and row.type==1 and row.sub_type==1
      and ev.finishStamp==0 and tonumber(ev.parameter)==stage.id
end

function Activities.checkStage(p,req,stage,session,shared,now)
  if stage.chapter_type==9 and shared.rogue then return shared.rogue.check(p,stage) end
  if shared.depths and shared.depths.handles(stage.chapter_type) then return shared.depths.check(p,stage,shared,now) end
  if stage.chapter_type>=21 and stage.chapter_type<=23 and shared.festivals then
    return shared.festivals.check(p,stage,shared,now)
  end
  if stage.chapter_type==31 then
    local id=tonumber(tostring(req.extData or ""):match("^(%d+)")) or session.manorEvent
    if (not session.manorEvent or id==session.manorEvent) and encounter(p,id,stage,shared,now) then
      session.manorEvent=id
      return stage
    end
    return nil,"ACTIVITY_MAP"
  end
  if stage.chapter_type==7 and p.actor.level>=20 then
    local state=Activities.boss(p,shared.clock,now)
    if state.curStage==stage.id and state.isStart and (stage.next and state.fighterCount or state.challengeCount)>0 then return stage end
  end
  local feature=dailyFeatures[stage.chapter_type]
  if feature and p.actor.level>=cfg("BaseFeature",feature).level
      and p.actor.level>=(tonumber((stage.open_condition or ""):match("70020100:(%d+)")) or 1)
      and scene(p,stage.chapter_type) and (not stage.pre or stage.pre==0 or cleared(p,cfg("BaseStage",stage.pre))) then
    return stage
  end
  return nil,"BATTLE_UNAVAILABLE"
end

function Activities.finishStage(p,stage,row,active,shared,allocate,now)
  if stage.chapter_type==9 and shared.rogue then return shared.rogue.finish(p,stage,row) end
  if shared.depths and shared.depths.handles(stage.chapter_type) then return shared.depths.finish(p,stage,row,shared,allocate,now) end
  if stage.chapter_type>=21 and stage.chapter_type<=23 and shared.festivals then
    return shared.festivals.finish(p,stage,row,shared,allocate,now)
  end
  if stage.chapter_type==7 or stage.chapter_type==5 then
    return shared.trials.finish(p,stage,row,active,shared,now)
  end
  if not row.win then return true end
  if stage.chapter_type==31 then
    if not encounter(p,active.eventId,stage,shared,now) then return nil,"ACTIVITY_MAP" end
    local result,err=collect(p,{active.eventId},shared,allocate,now,"battle")
    if not result then return nil,err end
    row.manorId,row.itemDrops=active.eventId,result.eventRewards[1].rewards
    return true
  end
  if not dailyFeatures[stage.chapter_type] then return nil,"BATTLE_UNAVAILABLE" end
  local s=scene(p,stage.chapter_type)
  local first=not cleared(p,stage)
  local drops,code=sweep(p,{stageId=stage.id},shared,allocate,now,first)
  if not drops then return nil,code end
  row.itemDrops=drops.rewards
  if first then
    local items,err=shared.rewards.applyTeam(p,{},shared.rewards.append(stage.first_reward),shared,allocate,now)
    if not items then return nil,err end
    row.firstPass,row.FirstItemDrops=true,items
    p.supplyClears=p.supplyClears or {}
    p.supplyClears[tostring(stage.id)]=true
    s.totalPassed=(s.totalPassed or 0)+1
    s.parallel=true
    if stage.chapter_id>=s.currentChapter then
      s.currentChapter,s.currentStage=stage.chapter_id,stage.next and stage.next[1] or 0
      s.currentStageOpen=s.currentStage~=0
      local chapter=cfg("BaseChapter",stage.chapter_id)
      local log={chapterId=stage.chapter_id,stageOpenProgress=stage.id,stages=shared.json.array()}
      for _,id in ipairs(chapter.stages) do
        if p.supplyClears[tostring(id)] then
          log.stages[#log.stages+1]={uin=p.actor.uin,stageId=id,sceneType=stage.chapter_type,chapterId=chapter.id}
        end
      end
      s.curChapterInfo=log
    end
  end
  row.info={uin=p.actor.uin,stageId=stage.id,sceneType=stage.chapter_type,chapterId=stage.chapter_id,
    challengeCount=1,challengeStamp=now}
  return true
end

function Activities.notify(name,saved,push,shared)
  local r=saved.receipt.result
  if shared.depths then shared.depths.notify(saved,push,shared) end
  if r.refreshRaid then push("GetBossInfoRsp",Activities.boss(saved.profile,shared.clock,saved.profile.clock.seen)) end
  if r.refreshArena then push("ArenaGetAllRsp",Activities.arena(saved.profile,shared.clock,saved.profile.clock.seen)) end
  local id=r.manorId or (name=="ManorProcessEventReq" or name=="ManorJumpStoryEventReq") and r.event.eventId
  if not id and name~="ManorBatchProcessEventReq" then return end
  local p=saved.profile
  local data=mapData(p,shared.clock,p.clock.seen)
  local list={}
  for _,v in ipairs(data.allEvents) do
    local config=cfg("BaseManorEvent",v.eventId)
    local added=id and v.eventId==id and name=="ChallengeStageReq"
    for _,pre in ipairs(config.open_pre or {}) do
      if tonumber(pre)==id or name=="ManorBatchProcessEventReq" then added=true end
    end
    if added then list[#list+1]=v end
  end
  if #list>0 then push("ManorEventUpdateNotify",{events=list,deleteEventIds={}}) end
  if id==76201021 or id==76201022 then push("ManorInfoUpdateNotify",{manorInfo=data.manorInfo}) end
end

function Activities.recover(name,session)
  if not session or not (name:match("^Manor") or session.prepareScene==31 and
      (name=="GetStagePrepareInfoReq" or name=="PrepareBattleReq" or name=="ExitStagePrepareReq")) then return end
  if AbyssExploreMgr and AbyssExploreMgr.Exists and AbyssExploreMgr.Exists() then
    AbyssExploreMgr.SetPause(false)
    AbyssExploreMgr.PauseUpdate(false)
    AbyssExploreMgr.EnableGestureOp(true)
  end
end

function Activities.bind(r,p,write,json,shared)
  local clock=shared.clock
  local function localArena(p,clock,now)
    local a=arena(p,clock,now)
    return shared.trials and shared.trials.arena(p,a,clock,now) or a
  end
  local function localBoss(p,clock,now)
    local b=boss(p,clock,now)
    return shared.trials and shared.trials.boss(p,b,clock,now) or b
  end
  Activities.arena,Activities.boss=localArena,localBoss
  local prepare=r.GetStagePrepareInfoReq
  r.GetStagePrepareInfoReq=function(req,ctx)
    local session=ctx.session
    if session then
      session.prepareScene=req.sceneType
      session.manorEvent=nil
    end
    if req.sceneType==5 and session and session.arenaOpponent then
      local stage,reason=shared.trials.stage(p,session,shared,ctx.now)
      if not stage then return nil,reason end
      session.prepareMap,session.prepareStage,session.mainBattle,session.guildPrepare=stage.map_id,stage.id,nil,nil
      return {extData=req.extData}
    end
    if req.sceneType==31 then
      local stage=cfg("BaseStage",req.stageId)
      if not session or not stage or stage.chapter_type~=31 then return nil,"ACTIVITY_MAP" end
      local id=tonumber(tostring(req.extData or ""):match("^(%d+)"))
      if not id then
        -- D415 only supplies the event ID at battle start. Several monsters
        -- share the same stage outside the tutorial region.
        local matches=0
        for key,row in pairs(TableData.GetTable("BaseManorEvent")) do
          if row.type==1 and row.sub_type==1 and encounter(p,key,stage,shared,ctx.now) then
            id,matches=key,matches+1
          end
        end
        if matches==0 then return nil,"ACTIVITY_MAP" end
        if matches>1 then id=nil end
      elseif not encounter(p,id,stage,shared,ctx.now) then return nil,"ACTIVITY_MAP" end
      session.manorEvent=id
    end
    return prepare(req,ctx)
  end
  local function gated(level,f)
    return function(req,ctx)
      if p.actor.level<level then return nil,"ACTIVITY_LOCKED" end
      return f(req,ctx)
    end
  end
  r.ActivityGetStageDropMultiReq=function(req)return {stageId=req.stageId,dropMultis={}} end
  write("SweepStageReq",function(draft,req,_,allocate,now)
    return sweep(draft,req,shared,allocate,now)
  end)
  write("ManorBatchProcessEventReq",function(draft,req,_,allocate,now)
    return collect(draft,req.eventIds,shared,allocate,now)
  end)
  local function process(mode)
    return function(draft,req,_,allocate,now)
    local result,why=collect(draft,{req.eventId},shared,allocate,now,mode)
    if not result then return nil,why end
    local row=result.eventRewards[1]
    local rewards=json.array()
    for i,item in ipairs(row.rewards) do rewards[i]={item=item,changeItem=json.array()} end
    return {rewards=rewards,event=row.event}
    end
  end
  write("ManorProcessEventReq",process("single"))
  write("ManorJumpStoryEventReq",process("story"))
  r.ManorFinishStoryReq=gated(10,function(req,ctx)
    local row=cfg("BaseManorEvent",req.eventId)
    local ev=event(p,row,clock,ctx.now)
    if not ev or ev.finishStamp>0 or row.type~=1 or row.sub_type~=2 then return nil,"ACTIVITY_MAP" end
    return {eventId=req.eventId,storyId=req.storyId,optionIndexes={}}
  end)
  r.ManorReportEventPositionReq=gated(10,function(req,ctx)
    if not position(req.coordinate) or not event(p,cfg("BaseManorEvent",req.eventId),clock,ctx.now) then
      return nil,"ACTIVITY_MAP"
    end
    return {}
  end)
  write("ManorFetchRookieRewardReq",function(draft,req,_,allocate,now)
    local m=draft.exploration
    if not m or not m.rookieFinished or m.rookieReward then return nil,"ACTIVITY_MAP" end
    local grants=values(cfg("BaseFixed",70010824).array_value,1)
    local rewards,err=shared.rewards.apply(draft,{},grants,shared,allocate,now)
    if not rewards then return nil,err end
    m.rookieReward=true
    return {manorInfo=manor(draft),rewards=rewards}
  end)
  r.ManorTriggerEventReq=gated(10,function(req,ctx)
    local row=event(p,cfg("BaseManorEvent",req.eventId),clock,ctx.now)
    if not row then return nil,"ACTIVITY_MAP" end
    return {event=row,actionValueRecoverStamp=ctx.now,plotValueRecoverStamp=ctx.now}
  end)
  r.GetLimitChallengeInfoReq=function()return {activityId=0,passStages={},tasks={}} end
  r.GetMultiDropActivityReq=function()return {infos={}} end
  r.GetCycleTaskInfoReq=function(_,ctx)return {taskList={},weeklyRewards={},refreshStamp=clock:nextBoundary("week",ctx.now)} end
  r.GetSceneRankReq=function(req)return {sceneType=req.sceneType,startIndex=req.startIndex,members={},totalRank=0} end
  r.GetManorInfoSimpleReq=gated(10,function()return {manorInfo=manor(p)} end)
  r.GetManorInfoReq=gated(10,function(req,ctx)
    if (req.mapId or 0)~=0 and req.mapId~=75000001 then return nil,"ACTIVITY_MAP" end
    return mapData(p,clock,ctx.now)
  end)
  r.GetManorFeatureScheduleReq=gated(10,function(_,ctx)return {featureSchedules=schedule(clock,ctx.now)} end)
  write("ManorReportPositionReq",function(draft,req)
    if draft.actor.level<10 or not position(req.coordinate) or (req.mapId or 0)~=0 and req.mapId~=75000001 then
      return nil,"ACTIVITY_MAP"
    end
    draft.exploration=draft.exploration or {mapId=75000001}
    draft.exploration.coordinate=req.coordinate
    return {}
  end)
  local report=r.ManorReportPositionReq
  r.ManorReportPositionReq=function(req,ctx)
    -- Repeated taps on an occupied tile do not need a full save-file rewrite.
    if p.actor.level>=10 and p.exploration and req.coordinate==p.exploration.coordinate
        and position(req.coordinate) and ((req.mapId or 0)==0 or req.mapId==75000001) then return {} end
    return report(req,ctx)
  end
  r.GetBossInfoReq=gated(20,function(_,ctx)return localBoss(p,clock,ctx.now) end)
  r.GetBossTopRankReq=gated(20,function(req)return {rank=0,rankList={},index=req.index or 0,rankCount=0} end)
  r.ArenaGetAllReq=gated(17,function(_,ctx)return localArena(p,clock,ctx.now) end)
  r.ArenaGetRecordReq=gated(17,function()return {records={}} end)
  r.ArenaGetMatchReq=gated(17,function(_,ctx)
    local a=localArena(p,clock,ctx.now)
    return {matchInfo=a.matchInfo,seasonStat=a.seasonStat,nextSettleTime=a.nextSettleTime,seasonZone=100004}
  end)
  r.ArenaGetTopRankReq=gated(17,function(_,ctx)
    local a=localArena(p,clock,ctx.now)
    local top={}
    for i=1,10 do
      local o=a.matchInfo.opponents[(i-1)%3+1].info
      top[i]={rank=i,info={uin=80000+i,level=60,faceId=o.faceId,
        actorHead={fashionId=o.faceId},name="训练队 "..i,fightScore=35000-190*i}}
    end
    return {rank=a.matchInfo.rank,rankList=top}
  end)
  r.ArenaGetOpponentFormationReq=gated(17,function(req,ctx)
    local a=localArena(p,clock,ctx.now)
    local row=cfg("BaseArenaLevel",50300101)
    for _,op in ipairs(a.matchInfo.opponents) do
      if op.rank==req.opponentRank then
        local team={cardList={},burstId=cfg("BaseFixed",70010029).int_value,mapId=row.arena_map_id,leaderCardId=row.card_list[1]}
        for i,id in ipairs(row.card_list) do
          local base=cfg("BaseCard",id)
          local unit={uid=10000+i,uin=op.info.uin,id=id,pos=tonumber(row.card_site[i]),level=6,
            hp=base.max_hp,maxHp=base.max_hp,fashionId=base.fashion_id,skillLevels={}}
          for _,k in ipairs({"normal_skill","special_skill","burst_skill"}) do
            if (base[k] or 0)>0 then unit.skillLevels[#unit.skillLevels+1]={skillId=base[k],level=1} end
          end
          team.cardList[i]=unit
        end
        return {formation=team,opponentRank=op.rank,fightUin=op.info.uin,isChange=false,matchInfo=a.matchInfo}
      end
    end
    return {isChange=true,matchInfo=a.matchInfo}
  end)
  r.ArenaGetAllDefenseReq=gated(17,function(req)
    return {formationType=req.formationType,defenseFormation={level=1,cardUid2Pos={},buildUid2Pos={},
      arenaMapId=50301101,formationType=req.formationType}}
  end)
  r.SyncMessageReq=function()return {msgList={},senderInfos={},syncKey=0} end
  r.BuffStageGetInfoReq=function() return {stages={},buffList={},openStages={},highScore={}} end
  -- Test hosts may omit the optional trials module.
  r.GetDispatchInfoReq=function() return {groups={},level=1,exp=0} end
  r.GetRogueInfoReq=function()
    local theme=50800001
    local top=1
    for _,v in pairs(TableData.GetTable("BaseRogueLevel")) do top=math.max(top,v.level) end
    return {themeInfo={uin=p.actor.uin,themeId=theme,level=1,talentIds={},treasureIds={},holyIds={},cardIds={}},
      themeUnlockLevel=top,trendInfos={},initialRecruitCount=4,initialTreasureCount=1,
      allCards=r.GetAllCardsReq().cardList,cardBadges={}}
  end
  r.GetSealBigHookInfoReq=gated(40,function(_,ctx) return {info=mountain(p,ctx.now)} end)
  r.QuitSealBigHookChallengeReq=r.GetSealBigHookInfoReq
  write("FetchSealBigHookRewardReq",function(draft,req,_,allocate,now)
    return harvest(draft,req,shared,allocate,now)
  end)
  if shared.trials then shared.trials.bind(r,p,write,json,shared) end
  r.GetFeatureScheduleReq=function(req,ctx)
    local result={supplyInfo=r.GetSupplyInfoReq({},ctx),stageActInfo={stageAct={}}}
    local level=p.actor.level
    if level>=8 then result.dailyTask=r.GetCommonTaskInfoReq({},ctx) end
    if level>=10 then
      -- D415 counts only post-tutorial chests towards the denominator.
      -- Keep story supplies on the map where they are meant to be found.
      result.manor={manorInfo=manor(p),featureSchedules=schedule(clock,ctx.now),allEvents={}}
      for id,row in pairs(TableData.GetTable("BaseManorEvent")) do
        if id>=76201099 and row.type==1 and row.sub_type==3 then
          local treasure=event(p,row,clock,ctx.now)
          if treasure then table.insert(result.manor.allEvents,treasure) end
        end
      end
      result.manorScene={sceneInfos={}}
      result.buffStage=r.BuffStageGetInfoReq({},ctx)
      if level>=30 then result.dispatch=r.GetDispatchInfoReq() end
    end
    if level>=17 then result.arena=localArena(p,clock,ctx.now) end
    if level>=20 then result.bossInfo=localBoss(p,clock,ctx.now) end
    if level>=40 then result.sealBigHookInfo=mountain(p,ctx.now) end
    if level>=24 then result.rogueWeekTask=r.GetCycleTaskInfoReq({},ctx) end
    return result
  end
end
return Activities
