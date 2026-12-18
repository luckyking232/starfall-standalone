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

-- BaseFixed 70011701..06 defines the production interval, cap and the
-- two optional fast-collection prices. Reads never move the payout cursor.
local function fixed(k) return cfg("BaseFixed",70011700+k) end
local function values(text,scale)
  local items={}
  for id,n in text:gmatch("1:(%d+):(%d+)") do items[#items+1]=item(tonumber(id),tonumber(n)*scale) end
  return items
end
function Activities.settle(p,clock,now)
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

-- The mainline dispatcher owns shared battle setup only. Arena, raid,
-- towers and material stages retain their own preparation and rewards.
function Activities.supports(kind)
  return math.type(kind)=="integer" and (kind==8 or kind==9 or kind==31 or kind>=21 and kind<=23
      or kind>=41 and kind<=43 or kind>=61 and kind<=63 or kind==71 or kind==72)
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
  return nil,"BATTLE_UNAVAILABLE"
end

function Activities.finishStage(p,stage,row,active,shared,allocate,now)
  if stage.chapter_type==9 and shared.rogue then return shared.rogue.finish(p,stage,row) end
  if shared.depths and shared.depths.handles(stage.chapter_type) then return shared.depths.finish(p,stage,row,shared,allocate,now) end
  if stage.chapter_type>=21 and stage.chapter_type<=23 and shared.festivals then
    return shared.festivals.finish(p,stage,row,shared,allocate,now)
  end
  if not row.win then return true end
  if stage.chapter_type==31 then
    if not encounter(p,active.eventId,stage,shared,now) then return nil,"ACTIVITY_MAP" end
    local result,err=collect(p,{active.eventId},shared,allocate,now,"battle")
    if not result then return nil,err end
    row.manorId,row.itemDrops=active.eventId,result.eventRewards[1].rewards
    return true
  end
  return nil,"BATTLE_UNAVAILABLE"
end

function Activities.notify(name,saved,push,shared)
  local r=saved.receipt.result
  if shared.depths then shared.depths.notify(saved,push,shared) end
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
  local prepare=r.GetStagePrepareInfoReq
  r.GetStagePrepareInfoReq=function(req,ctx)
    local session=ctx.session
    if session then
      session.manorEvent=nil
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
  local materialSweep,materialMulti=r.SweepStageReq,r.ActivityGetStageDropMultiReq
  local function abyssStage(req)
    local row=math.type(req.stageId)=="integer" and cfg("BaseStage",req.stageId)
    return row and shared.depths and shared.depths.handles(row.chapter_type) and row
  end
  r.ActivityGetStageDropMultiReq=function(req,ctx)
    if not abyssStage(req) and materialMulti then return materialMulti(req,ctx) end
    return {stageId=req.stageId,dropMultis={}}
  end
  write("SweepStageReq",function(draft,req,_,allocate,now)
    local stage=abyssStage(req)
    if not stage then return nil,"SWEEP_LOCKED" end
    return shared.depths.sweep(draft,stage,shared,allocate,now)
  end)
  local abyssSweep=r.SweepStageReq
  r.SweepStageReq=function(req,ctx)
    if not abyssStage(req) and materialSweep then return materialSweep(req,ctx) end
    return abyssSweep(req,ctx)
  end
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
  r.GetMultiDropActivityReq=function()return {infos={}} end
  r.GetCycleTaskInfoReq=function(_,ctx)return {taskList={},weeklyRewards={},refreshStamp=clock:nextBoundary("week",ctx.now)} end
  r.GetManorInfoSimpleReq=gated(10,function()return {manorInfo=manor(p)} end)
  local guildMap,guildPosition=r.GetManorInfoReq,r.ManorReportPositionReq
  r.GetManorInfoReq=gated(10,function(req,ctx)
    if (req.mapId==101 or req.mapId==75000101) and guildMap then return guildMap(req,ctx) end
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
    if (req.mapId==101 or req.mapId==75000101) and guildPosition then return guildPosition(req,ctx) end
    -- Repeated taps on an occupied tile do not need a full save-file rewrite.
    if p.actor.level>=10 and p.exploration and req.coordinate==p.exploration.coordinate
        and position(req.coordinate) and ((req.mapId or 0)==0 or req.mapId==75000001) then return {} end
    return report(req,ctx)
  end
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
    if level>=17 then result.arena=r.ArenaGetAllReq({},ctx) end
    if level>=20 then result.bossInfo=r.GetBossInfoReq({},ctx) end
    if level>=40 then result.sealBigHookInfo=mountain(p,ctx.now) end
    if level>=24 then result.rogueWeekTask=r.GetCycleTaskInfoReq({},ctx) end
    return result
  end
end
return Activities
