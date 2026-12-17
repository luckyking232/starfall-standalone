-- T20 公会委托. Daily training and the initial sign-in have separate clocks,
-- reward ledgers and client messages. This event has no configured expiry.
local Carnival={}
local DAYS,STAGE,TARGET,POINTS=10,70070700,70070800,21000008
local LOCKED="CARNIVAL_LOCKED"
local function config(name,id) return TableData.GetConfig(id,name,true) end
local function task(id) return config("BaseTask",id) end
local function stage(day) return config("BaseActivityCarnival",STAGE+day) end
local function integer(n,min,max) return math.type(n)=="integer" and n>=min and (not max or n<=max) end
local function touch(s,now) s.stamp=math.max(now,s.stamp+1) end

-- Keep condition 600 and its producer separate from the offline alternative.
-- The original client looks up BaseTask.name and go_to_id in all three views
-- (home, commission list, details). Replace only these two presentation fields
-- on a copy of each affected row in the active table cache.
local installed
local function showAssignments()
  local rows=TableData.GetTable("BaseTask")
  if installed==rows then return end
  installed=rows
  for day=1,DAYS do
    for _,id in ipairs(stage(day).task_list) do
      local row=rows[id]
      if row.task_condition==600 and row.task_parameter[2]==1003 then
        local copy={}
        for k,v in pairs(row) do copy[k]=v end
        local message="单机改派：物资补给中收集"..row.task_parameter[1].."件突破或技能材料"
        copy.name=function() return message end
        copy.go_to_id=10306
        rows[id]=copy
      end
    end
  end
end

-- Validation runs during slot inspection, before the D415 tables load.
function Carnival.valid(p,json)
  local s=p.carnival
  if s==nil then return true end
  if not json.isObject(s) or s.schema~=1 or not integer(s.startDay,0) or not integer(s.stamp,1)
      or not integer(s.badgeLevels,0,60) or not integer(s.target,0,20)
      or not json.isArray(s.days) or not integer(#s.days,1,DAYS) then return false end
  if not json.isObject(p.clock) or not integer(p.clock.day,s.startDay)
      or #s.days~=math.min(DAYS,p.clock.day-s.startDay+1) then return false end
  local claims=0
  for i,d in ipairs(s.days) do
    if not json.isObject(d) or not integer(d.runs,0,3) or not integer(d.explore,0,7)
        or not integer(d.materials,0,7) or not integer(d.claimed,0,63) then return false end
    for n=0,5 do if (d.claimed & (1<<n))~=0 then claims=claims+1 end end
  end
  return s.target*3<=claims
end

local function unlocked(p) return p.actor.level>=config("BaseFeature",10114).level end
function Carnival.settle(p,shared,now)
  if not unlocked(p) then return end
  local day=p.clock.day
  if not p.carnival then
    local levels=0
    for _,b in ipairs(p.badges) do levels=levels+b.level end
    p.carnival={schema=1,startDay=day,stamp=0,badgeLevels=math.min(60,levels),
      days=shared.json.array(),target=0}
  end
  local s=p.carnival
  local n=math.min(DAYS,day-s.startDay+1)
  if #s.days>=n then return end
  for i=#s.days+1,n do s.days[i]={runs=0,explore=0,materials=0,claimed=0} end
  touch(s,math.max(now,p.clock.seen))
end

local function current(p,shared,now)
  if not p.carnival or now<p.clock.seen or shared.clock:day(now)<p.clock.day then return end
  return p.carnival
end
-- Repeated activities count only for commissions already open. A later
-- unlock cannot recycle an earlier sweep. Unfinished older days stay active.
local function add(s,field,amount,max)
  if not integer(amount,1) then return false end
  local changed=false
  for _,d in ipairs(s.days) do
    if d[field]<max then
      d[field]=math.min(max,d[field]+amount)
      changed=true
    end
  end
  return changed
end
function Carnival.explore(p,shared,now,kind,count)
  local s=current(p,shared,now)
  if s and kind==1003 and add(s,"explore",count,7) then touch(s,now) end
end

-- Called in the same draft as the verified producer, before the receipt is
-- committed. Ignore caller-supplied counts, reward lists and claimed victories.
function Carnival.progress(p,shared,now,name,request,result,previous)
  local s=current(p,shared,now)
  if not s then return end
  local changed=false
  if name=="LevelupBadgeReq" and result.badgeInfo then
    local b=result.badgeInfo
    for _,old in ipairs(previous.badges) do
      if old.badgeUid==b.badgeUid and b.level>old.level and s.badgeLevels<60 then
        s.badgeLevels=math.min(60,s.badgeLevels+b.level-old.level)
        changed=true
        break
      end
    end
  elseif name=="QualityUpCardReq" then
    changed=true
  elseif name=="SweepStageReq" or name=="ChallengeStageReq" and result.win then
    local base=config("BaseStage",result.stageId)
    if base and shared.dungeons.supports(base.chapter_type) then
      changed=add(s,"runs",1,3)
      local count=0
      for _,item in ipairs(result.itemDrops or result.rewards or {}) do
        local id=item.itemId
        if id>=21020001 and id<=21049999 then count=count+item.count end
      end
      changed=add(s,"materials",count,7) or changed
    elseif base and (base.chapter_type==1 or base.chapter_type==2) then
      changed=true
    end
  end
  if changed then touch(s,now) end
end

local function value(p,shared,s,d,row)
  local kind=row.task_condition
  local goal,id=table.unpack(row.task_parameter)
  local n=0
  if kind==200 then
    local base=config("BaseStage",id)
    if base.chapter_type==2 then
      if shared.towers.stageId(shared.towers.passed(p))>=id then n=1 end
    elseif shared.stagePassed(p,id) then n=1 end
  elseif kind==202 then n=d.runs
  elseif kind==600 and id==1003 then n=math.max(d.explore,d.materials)
  elseif kind==356 then n=s.badgeLevels
  elseif kind==353 then
    for _,card in ipairs(p.cards) do if card.quality>=id then n=n+1 end end
  end
  return math.min(goal,n)
end

local function view(p,shared)
  local out={stageList=shared.json.array(),rewardTragets=shared.json.array(),closedStamp=0,refreshStamp=0}
  local s=p.carnival
  if not s then return out end
  showAssignments()
  out.refreshStamp=s.stamp
  for i=1,s.target do out.rewardTragets[i]=TARGET+i end
  for day,d in ipairs(s.days) do
    local start=shared.clock:dayStartForKey(s.startDay+day-1)
    local tasks=shared.json.array()
    for index,id in ipairs(stage(day).task_list) do
      local row=task(id)
      local n=value(p,shared,s,d,row)
      local claimed=(d.claimed & (1<<(index-1)))~=0
      tasks[index]={uin=p.actor.uin,uid=start*10+index,taskId=id,startStamp=start,value=n,
        state=claimed and 2 or n==row.task_parameter[1] and 1 or 0}
    end
    out.stageList[day]={stageId=STAGE+day,taskList=tasks}
  end
  return out
end

local function award(p,rows,shared,allocate,now)
  local goods,reason=shared.rewards.apply(p,{},shared.rewards.append(rows),shared,allocate,now)
  if not goods then return nil,reason end
  for i,item in ipairs(goods) do goods[i]={item=item,isNew=false,changeItem=shared.json.array()} end
  touch(p.carnival,now)
  return {goods=goods}
end
local function claim(p,req,shared,allocate,now)
  local s=current(p,shared,now)
  if not s or not unlocked(p) then return nil,LOCKED end
  local uid,id=req.taskUid or 0,req.rewardId or 0
  if uid~=0 and id==0 then
    for i,part in ipairs(view(p,shared).stageList) do
      for j,t in ipairs(part.taskList) do
        if t.uid==uid and t.state==1 then
          local result,code=award(p,task(t.taskId).reward,shared,allocate,now)
          if not result then return nil,code end
          local d=s.days[i]
          d.claimed=d.claimed | (1<<(j-1))
          return result
        end
      end
    end
  elseif uid==0 and id==TARGET+s.target+1 and s.target<20 then
    local row=config("BaseActivityCarnivalTarget",id)
    local threshold=shared.rewards.append(row.unlock_points)[1]
    local count=0
    for _,d in ipairs(s.days) do
      for j=0,5 do if (d.claimed & (1<<j))~=0 then count=count+1 end end
    end
    if threshold.itemId~=POINTS or count*10<threshold.count
        or shared.items.count(p.items,POINTS,now)<threshold.count then return nil,LOCKED end
    local result,code=award(p,row.reward,shared,allocate,now)
    if not result then return nil,code end
    s.target=s.target+1
    return result
  end
  return nil,LOCKED
end
function Carnival.bind(replies,p,write,json,shared)
  replies.GetCarnivalInfoReq=function() return view(p,shared) end
  local other=replies.GetTaskRefreshStampReq
  replies.GetTaskRefreshStampReq=function(req,ctx)
    local stamps={}
    if other then
      for k,v in pairs(other(req,ctx).refreshStamp) do stamps[k]=v end
    end
    if p.carnival then stamps[ProtoEnum.TASK_BELONG_TYPE.TBT_CARNIVAL]=p.carnival.stamp end
    return {refreshStamp=stamps}
  end
  write("CarnivalGetRewardReq",function(draft,req,_,allocate,now)
    return claim(draft,req,shared,allocate,now)
  end,nil,function(result,profile)
    local out=view(profile,shared)
    out.goods=result.goods
    return out
  end)
end
function Carnival.refresh(replies,now,push)
  if not CarnivalData or not CarnivalData.info then return end
  push("GetCarnivalInfoRsp",replies.GetCarnivalInfoReq())
  if RedDotMgr and RED_DOT_DATA_TYPE then RedDotMgr.UpdateNode(RED_DOT_DATA_TYPE.TASK) end
end
function Carnival.sync(saved,name,push,replies)
  local s=saved.profile.carnival
  if not s or saved.replayed or not CarnivalData or not CarnivalData.GetRefreshStamp then return end
  if CarnivalData.GetRefreshStamp()~=s.stamp then Carnival.refresh(replies,saved.profile.clock.seen,push) end
end
return Carnival
