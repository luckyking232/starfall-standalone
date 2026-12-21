-- Weekly dungeons project SceneInfo without inserting synthetic chapters
-- into the main story. Only a validated live result can open a new stage.
local Depths={}
local INVALID="DEPTHS_INVALID"
local base={[41]=50000901,[42]=50000911,[43]=50000921,[61]=50001001,[62]=50001002,[63]=50001003,
  [71]=50001101,[72]=50001201}
local function cfg(t,id)
  if math.type(id)=="integer" and id>0 then return TableData.GetConfig(id,t,true) end
end
local function has(t,id)
  for _,v in ipairs(t or {}) do if v==id then return true end end
end
local function hunt(kind) return kind>=61 and kind<=63 end
local function lord(kind) return kind>=41 and kind<=43 end
function Depths.handles(kind) return base[kind]~=nil or kind==8 end
local function level(kind)
  if kind==71 or kind==72 then return 40 end
  if lord(kind) then return 15 end
  return 10
end
local function data(p,clock,now,write)
  local root=p.depths or {permanent={}}
  local week=clock:start("week",now)
  if not root.period or root.period.start~=week then
    root={permanent=root.permanent,period={start=week,claims={},passed={},scores={},targets={}}}
  end
  if write then p.depths=root end
  return root
end
local function chapterId(kind,d)
  local key=base[kind]
  if lord(kind) then key=d.permanent["lord"..kind] or key end
  if kind==71 then key=d.permanent.mountain or key end
  return key
end
local function done(d,kind)
  return hunt(kind) and d.period.passed or d.permanent
end
local function scene(p,kind,d,id)
  local current=chapterId(kind,d)
  local c=cfg("BaseChapter",id or current)
  if not c or c.type~=kind then return end
  local start=d.period.start
  local open=p.actor.level>=level(kind)
  local list={chapterId=c.id,stages={},stageOpenProgress=0}
  local out={sceneType=kind,currentChapter=c.id,unlocked=open,inOpenTime=open,
    totalPassed=0,sceneOpenStamp=start,sceneCloseStamp=start+604799,currentStageOpen=open,
    curChapterInfo=list,rewardedStages={}}
  for _,sid in ipairs(c.stages) do
    local row=done(d,kind)[tostring(sid)]
    if row then
      list.stages[#list.stages+1]=row
      list.stageOpenProgress=sid
      out.totalPassed=out.totalPassed+1
      out.maxStageId=sid
    elseif not out.currentStage then out.currentStage=sid end
    if d.period.claims[tostring(sid)] then out.rewardedStages[#out.rewardedStages+1]=sid end
  end
  if not out.currentStage then out.currentStage=0;out.currentStageOpen=false end
  return out
end
local function frost(p,d)
  local s=d.period
  local c=cfg("BaseChapter",50004001)
  local out={chapterId=c.id,endStamp=s.start+604799,stages={},buffList={},highScore={},openStages={}}
  local all=true
  local open=true
  for i,id in ipairs(c.stages) do
    local key=tostring(id)
    local score=s.scores[key]
    local row={stageId=id,buffLayer=s.layers and s.layers[key] or 0,score=score or 0,
      openStamp=s.start,isUnLock=open,targets={}}
    for _,k in ipairs(cfg("BaseStage",id).challenge_condition) do
      local cond=cfg("BaseStageChallenge",k)
      local min=tonumber(cond.condition[1]:match("^11:(%d+)"))
      row.targets[k]=s.targets[tostring(k)] and 2 or (score and min and score>=min) and 1 or 0
    end
    if not score or score<3000 then all=false end
    if open then out.openStages[#out.openStages+1]=id end
    out.stages[i]=row
    out.highScore[id]=d.permanent["score"..key] or 0
    open=score~=nil
  end
  out.chapterTarget=s.targets["1201"] and 2 or all and 1 or 0
  return out
end
function Depths.check(p,stage,shared,now)
  local kind=stage.chapter_type
  if not Depths.handles(kind) or p.actor.level<level(kind) then return nil,"ACTIVITY_LOCKED" end
  local d=data(p,shared.clock,now)
  if kind==8 then
    if has(frost(p,d).openStages,stage.id) then return stage end
  else
    if lord(kind) and stage.chapter_id~=base[kind] and stage.chapter_id~=base[kind]+1 then
      return nil,INVALID
    end
    local view=scene(p,kind,d,lord(kind) and stage.chapter_id or nil)
    if view and view.currentChapter==stage.chapter_id and (view.currentStage==stage.id or
        (lord(kind) or kind==72) and done(d,kind)[tostring(stage.id)])
        and p.actor.level>=(tonumber((stage.open_condition or ""):match("70020100:(%d+)")) or 1) then return stage end
  end
  return nil,INVALID
end
local function pay(p,stage,d,row,shared,alloc,now)
  local spec={}
  local kind=stage.chapter_type
  if lord(kind) then
    local options=stage.reward_show
    local id=tonumber(options[(row.info.challengeCount-1)%#options+1]:match("^3:3:(%d+):"))
    if not id then return nil,INVALID end
    spec[1]={tupleType=ProtoEnum.TUPLE_TYPE.BADGE,itemId=id,count=1}
  elseif kind==72 then
    for _,v in ipairs(stage.reward_show) do
      local id=v:match("^2:1:(%d+):")
      if id then spec[#spec+1]={tupleType=1,itemId=tonumber(id),count=1} end
    end
  end
  if row.firstPass and not hunt(kind) then shared.rewards.append(stage.first_reward,spec) end
  if #spec==0 then return true end
  local goods,code=shared.rewards.applyTeam(p,shared.rewards.append(stage.cost),spec,shared,alloc,now)
  if not goods then return nil,code end
  if row.firstPass then row.FirstItemDrops=goods else row.itemDrops=goods end
  return true
end
function Depths.finish(p,stage,row,shared,alloc,now)
  if not Depths.check(p,stage,shared,now) then return nil,INVALID end
  local d=data(p,shared.clock,now,true)
  local kind,key=stage.chapter_type,tostring(stage.id)
  row.info={uin=p.actor.uin,stageId=stage.id,sceneType=kind,chapterId=stage.chapter_id,
    challengeCount=1,challengeStamp=now}
  if p.abyssWeek and (hunt(kind) or kind==8) and not row.aborted then p.abyssWeek.challenge=true end
  if kind==8 then
    if not row.frostScore then return true end
    local s=d.period
    local score=row.frostScore or 0
    s.scores[key]=math.max(s.scores[key] or 0,score)
    s.layers=s.layers or {}
    s.layers[key]=math.max(s.layers[key] or 0,row.frostLayer or 0)
    d.permanent["score"..key]=math.max(d.permanent["score"..key] or 0,score)
    row.refreshDepth=8
    return true
  end
  if not row.win then return true end
  local seen=done(d,kind)
  local old=seen[key]
  row.firstPass=not old
  row.info.challengeCount=(old and old.challengeCount or 0)+1
  seen[key]=row.info
  if lord(kind) then d.permanent["lord"..kind]=stage.chapter_id end
  if kind==71 then
    local c=cfg("BaseChapter",stage.chapter_id)
    if c.stages[#c.stages]==stage.id and c.next and c.next>0 then d.permanent.mountain=c.next end
    p.mountain.passed=stage.id
    p.mountain.current=scene(p,kind,d).currentStage
  end
  row.refreshDepth=kind
  return pay(p,stage,d,row,shared,alloc,now)
end
-- The client offers one sweep per request, only for a previously won stage.
function Depths.sweep(p,stage,shared,alloc,now)
  if not (lord(stage.chapter_type) or stage.chapter_type==72) or stage.sweep_type~=1
      or stage.challenge_num~=-1 or not data(p,shared.clock,now).permanent[tostring(stage.id)] then
    return nil,"SWEEP_LOCKED"
  end
  local row={win=true}
  local ok,code=Depths.finish(p,stage,row,shared,alloc,now)
  if not ok then return nil,code end
  return {stageId=stage.id,rewards=row.itemDrops,activityDrops=shared.json.array(),level=p.actor.level,exp=p.actor.exp}
end
-- Abyss week starts Monday at the same 05:00 boundary as supplies.
function Depths.settle(p,clock,now)
  if p.actor.level<25 then return end
  local week=clock:start("week",now)
  local s=p.abyssWeek
  if not s or s.start~=week then
    if s then
      for i=#p.items,1,-1 do
        if p.items[i].itemId==21000020 then table.remove(p.items,i) end
      end
    end
    s={start=week,days={},claims={},materials=0,events=0}
    p.abyssWeek=s
    if p.rogue then p.rogue.sweeps=0 end
  end
  s.days[tostring(clock:day(now))]=true
end
local function weekInfo(p,clock,now)
  local s=p.abyssWeek
  local out={taskList={},weeklyRewards={},refreshStamp=clock:nextBoundary("week",now)}
  if not s or s.start~=clock:start("week",now) then return out end
  local days=0
  for _ in pairs(s.days) do days=days+1 end
  local values={days,s.materials,s.events,s.challenge and 1 or 0,s.explored and 1 or 0}
  local status=ProtoEnum.TASK_STATE
  for i,v in ipairs(values) do
    local id=70054000+i
    local goal=tonumber(cfg("BaseTask",id).task_parameter[1])
    out.taskList[i]={uin=p.actor.uin,taskId=id,uid=id,startStamp=s.start,value=math.min(v,goal),
      state=s.claims[tostring(id)] and status.REWARD or v>=goal and status.FINISHED or status.NORMAL}
  end
  for key in pairs(s.claims) do
    if tonumber(key)>=70071011 then table.insert(out.weeklyRewards,tonumber(key)) end
  end
  table.sort(out.weeklyRewards)
  return out
end
local function weekReward(d,q,shared,alloc,now)
  local s=d.abyssWeek
  local info=weekInfo(d,shared.clock,now)
  local id=q.rewardId
  local target
  if not s or s.start~=shared.clock:start("week",now) or s.claims[tostring(id)] then return nil,INVALID end
  if q.rewardType==0 then
    for _,row in ipairs(info.taskList) do
      if row.taskId==id and row.state==ProtoEnum.TASK_STATE.FINISHED then target=cfg("BaseTask",id) end
    end
  elseif q.rewardType==4 then
    local c=cfg("BaseTaskTarget",id)
    local earned=0
    for _,row in ipairs(info.taskList) do if row.state==ProtoEnum.TASK_STATE.REWARD then earned=earned+20 end end
    if c and c.type==4 and earned>=c.unlock_points then target=c end
  end
  if not target then return nil,INVALID end
  local awards,err=shared.rewards.apply(d,{},shared.rewards.append(target.reward),shared,alloc,now)
  if not awards then return nil,err end
  s.claims[tostring(id)]=true
  local goods=shared.json.array()
  for i,item in ipairs(awards) do goods[i]={item=item,changeItem=shared.json.array()} end
  return {goods=goods,weeklyRewards=weekInfo(d,shared.clock,now).weeklyRewards}
end
function Depths.bind(api,p,write,json,shared)
  local clock=shared.clock
  api.GetCycleTaskInfoReq=function(_,ctx) return weekInfo(p,clock,ctx.now) end
  write("CycleTaskRewardReq",function(d,q,_,alloc,now) return weekReward(d,q,shared,alloc,now) end)
  local get,chapters=api.GetSceneInfoReq,api.GetChapterStageReq
  api.GetSceneInfoReq=function(q,ctx)
    local result=get(q,ctx)
    local d=data(p,clock,ctx and ctx.now or clock:now())
    local seen={}
    for _,s in ipairs(result.sceneInfos) do seen[s.sceneType]=true end
    for _,kind in ipairs(q.sceneTypes or {}) do
      if base[kind] and not seen[kind] then
        table.insert(result.sceneInfos,scene(p,kind,d))
        seen[kind]=true
      end
    end
    return result
  end
  api.GetChapterStageReq=function(q,ctx)
    local result=chapters(q,ctx)
    local d=data(p,clock,ctx and ctx.now or clock:now())
    for _,id in ipairs(q.chapterIds or {}) do
      local c=cfg("BaseChapter",id)
      if c and base[c.type] then
        table.insert(result.sceneChapters,scene(p,c.type,d,id).curChapterInfo)
      end
    end
    return result
  end
  local schedule=api.GetFeatureScheduleReq
  api.GetFeatureScheduleReq=function(q,ctx)
    local out=schedule(q,ctx)
    if p.actor.level>=10 then
      out.manorScene=api.GetSceneInfoReq({sceneTypes={61,62,63}},ctx)
    end
    return out
  end
  api.BuffStageGetInfoReq=function(_,ctx)
    return frost(p,data(p,clock,ctx and ctx.now or clock:now()))
  end
  write("FetchSceneStageRewardReq",function(d,q,_,allocate,now)
    local s=data(d,clock,now,true).period
    local list=(q.stageId or 0)>0 and {q.stageId} or q.stageIdLst
    if not list or #list==0 then return nil,INVALID end
    local grants={}
    for _,id in ipairs(list) do
      local key=tostring(id)
      if not s.passed[key] or s.claims[key] then return nil,INVALID end
      local stage=cfg("BaseStage",id)
      if not stage or not hunt(stage.chapter_type) then return nil,INVALID end
      shared.rewards.append(stage.first_reward,grants)
      s.claims[key]=true
    end
    local items,code=shared.rewards.apply(d,{},grants,shared,allocate,now)
    if not items then return nil,code end
    local rewarded=json.array()
    for id in pairs(s.claims) do rewarded[#rewarded+1]=tonumber(id) end
    table.sort(rewarded)
    return {stageId=q.stageId or 0,rewardedStages=rewarded,rewards=items}
  end)
  write("BuffStageRewardReq",function(d,q,_,allocate,now)
    local x=data(d,clock,now,true)
    local info=frost(d,x)
    local index
    if q.rewardId==1201 and info.chapterTarget==1 then index=1
    else
      for i,row in ipairs(info.stages) do
        if row.stageId==q.rewardStage and row.targets[q.rewardId]==1 then index=i end
      end
    end
    if not index then return nil,INVALID end
    local c=cfg("BaseStageChallenge",q.rewardId)
    local items,code=shared.rewards.apply(d,{},shared.rewards.append(c.reward),shared,allocate,now)
    if not items then return nil,code end
    x.period.targets[tostring(q.rewardId)]=true
    local drops=json.array()
    for i,v in ipairs(items) do drops[i]={item=v,changeItem=json.array()} end
    return {rewards=drops,index=index,stamp=now}
  end,nil,function(row,d)
    local info=frost(d,data(d,clock,row.stamp))
    return {rewards=row.rewards,stage=info.stages[row.index],chapterTarget=info.chapterTarget}
  end)
end
function Depths.notify(saved,push,shared)
  local p=saved.profile
  local kind=saved.receipt.result.refreshDepth
  if not kind then return end
  local d=data(p,shared.clock,p.clock.seen)
  if kind==8 then push("BuffStageGetInfoRsp",frost(p,d))
  else push("GetSceneInfoRsp",{sceneInfos={scene(p,kind,d)}}) end
end
return Depths
