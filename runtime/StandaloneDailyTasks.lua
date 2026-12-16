-- D415 daily training. The five slots are stable for the client, which
-- merges task updates by index. Replacing a slot starts a new counter.
local Daily = {}
local MERIT, TOTAL, XP = 21000015, 21000012, 21000005
local GOLD, FEATURE = 21000003, 11102
local function config(name,id) return TableData.GetConfig(id,name,true) end
local function int(n,min,max) return math.type(n)=="integer" and n>=min and n<=max end
local function object(t,json) return type(t)=="table" and t~=json.null and not json.isArray(t) end
local function unlocked(p) return p.actor.level>=config("BaseFeature",FEATURE).level end
local function has(list,id)
  for _,v in ipairs(list) do if v==id then return true end end
  return false
end

-- Slot inspection runs before the resource tables are available.
local initial={70053010,70053002,70053005,70053009,70053101}
local function validIds(ids,low,high)
  local prev=low-1
  for _,id in ipairs(ids) do
    if not int(id,prev+1,high) then return false end
    if low==70071101 and not int(id%100,1,18) then return false end
    prev=id
  end
  return true
end

function Daily.valid(p,json)
  local s=p.dailyTasks
  if s==nil then return true end
  if not object(s,json) or s.schema~=1 or not object(p.clock,json) or s.day~=p.clock.day
      or not int(s.day,0,0x7fffffff)
      or not int(s.stamp,1,0x7ffffffffffffff) or not json.isArray(s.slots) or #s.slots~=5
      or not json.isArray(s.daily) or not validIds(s.daily,70071001,70071005)
      or not json.isArray(s.total) or not validIds(s.total,70071101,70071318) then return false end
  local active={}
  for i,t in ipairs(s.slots) do
    if not object(t,json) or not int(t.start,1,s.stamp) or type(t.claimed)~="boolean"
        or (t.id~=initial[i] and t.id~=70053002 and t.id~=70053009) then return false end
    local goal=t.id==70053002 and 20000 or 1
    if not int(t.value,0,goal) or (t.claimed and t.value<goal) then return false end
    if not t.claimed then
      if active[t.id] then return false end
      active[t.id]=true
    end
  end
  return true
end

local function definition(i) return config("BaseTaskCommon",70053200+i) end
local function task(id) return config("BaseTask",id) end
-- Existing permanent merit stacks from test mail must not qualify for a
-- fresh set of daily rewards every morning. Cap both views at today's paid
-- slot rewards. Do not rewrite, expire or debit the older inventory.
local function earned(index)
  for _,spec in ipairs(definition(index).reward) do
    local id,n=spec:match("^1:(%d+):(%d+)$")
    if tonumber(id)==MERIT then return tonumber(n) end
  end
  return 0
end

local installed
local function installMeritView()
  local data=DailyTaskData
  if not data or not data.GetDailyItem or installed==data.GetDailyItem then return end
  local original=data.GetDailyItem
  installed=function()
    local held,id=original()
    if held==0 then return held,id end
    local amount=0
    for _,slot in ipairs(data.GetTaskList()) do
      if slot.task.state==ProtoEnum.TASK_STATE.REWARD then amount=amount+earned(slot.index) end
    end
    return math.min(amount,held),id
  end
  data.GetDailyItem=installed
end

local function touch(s,now)
  s.stamp=math.max(s.stamp+1,now)
end

function Daily.settle(p,shared,now)
  if not unlocked(p) then return end
  local old=p.dailyTasks
  if old and old.day>=p.clock.day then return end
  local json=shared.json
  local s={schema=1,day=p.clock.day,stamp=old and old.stamp or 0,slots=json.array(),
    daily=json.array(),total=old and old.total or json.array()}
  touch(s,math.max(now,p.clock.seen))
  for i=1,5 do
    local id=definition(i).initial_task
    s.slots[i]={id=id,value=task(id).task_condition==500 and 1 or 0,claimed=false,start=s.stamp}
  end
  p.dailyTasks=s
end

-- Called by the actual debit and member-level producers before commit.
-- Never award progress by inspecting a request or comparing balances.
function Daily.progress(p,now,condition,amount,itemId)
  local s=p.dailyTasks
  if not s or (condition==400 and itemId~=GOLD) then return end
  for _,t in ipairs(s.slots) do
    local row=task(t.id)
    local goal,source=table.unpack(row.task_parameter)
    if row.task_condition==condition and source==itemId and not t.claimed and t.value<goal then
      t.value=t.value+math.min(amount,goal-t.value)
      touch(s,now)
    end
  end
end

local function view(p,json)
  local result={taskList=json.array(),dailyRewards=json.array(),totalRewards=json.array(),refreshStamp=0}
  local s=p.dailyTasks
  if not s or not unlocked(p) then return result end
  local state=ProtoEnum.TASK_STATE
  result.dailyRewards,result.totalRewards,result.refreshStamp=s.daily,s.total,s.stamp
  for i,t in ipairs(s.slots) do
    local ready=t.value>=task(t.id).task_parameter[1]
    result.taskList[i]={index=i,task={uin=p.actor.uin,uid=t.start*10+i,taskId=t.id,value=t.value,
      startStamp=t.start,state=t.claimed and state.REWARD or ready and state.FINISHED or state.NORMAL}}
  end
  return result
end

-- Local replacement policy: only offer a repeatable objective with a
-- playable producer. A paid slot cannot be reopened. Never issue two
-- copies of the same unfinished task, or a second login task.
local function replace(p,r,now)
  local s=p.dailyTasks
  local t=s.slots[r.index]
  if not t or t.claimed or t.value>=task(t.id).task_parameter[1] or r.refreshStamp~=s.stamp then
    return nil,"DAILY_STALE"
  end
  local busy={}
  for _,v in ipairs(s.slots) do if not v.claimed then busy[v.id]=true end end
  local pool=config("BaseTaskPool",definition(r.index).pool_id)
  for key in pool.drop:gmatch("3:(%d+):%d+:%d+") do
    local id=tonumber(key)
    local row=task(id)
    if not busy[id] and (row.task_condition==300 or
        row.task_condition==400 and row.task_parameter[2]==GOLD) then
      touch(s,now)
      s.slots[r.index]={id=id,value=0,claimed=false,start=s.stamp}
      return {}
    end
  end
  return nil,"DAILY_BUSY"
end

local function append(rows,output)
  for _,spec in ipairs(rows) do
    local kind,id,n=spec:match("^(%d+):(%d+):(%d+)$")
    output[#output+1]={tupleType=tonumber(kind),itemId=tonumber(id),count=tonumber(n)}
  end
end

-- Only XP earned from these task rewards advances the team. A legacy
-- inventory stack (e.g. from development mail) never triggers a level-up.
local function apply(p,specs,shared,allocate,now)
  local grants,amount={},0
  for _,r in ipairs(specs) do
    if r.itemId==XP then amount=amount+r.count
    else
      if r.itemId==MERIT then r.expireStamp=shared.clock:dayStartForKey(p.dailyTasks.day+1) end
      grants[#grants+1]=r
    end
  end
  local actor=p.actor
  if amount>0 then
    local exp=actor.exp+amount
    while actor.level<60 do
      local level=config("BasePlayerLevelUp",actor.level)
      if exp<level.next_exp then break end
      exp=exp-level.next_exp
      actor.level=actor.level+1
      append(level.reward,grants)
    end
    actor.exp=actor.level==60 and 0 or exp
  end
  local items,reason=shared.rewards.apply(p,{},grants,shared,allocate,now)
  if not items then return nil,reason end
  if amount>0 then
    items[#items+1]={tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=XP,count=amount}
  end
  local goods=shared.json.array()
  for i,item in ipairs(items) do goods[i]={item=item,changeItem=shared.json.array()} end
  return {goods=goods}
end

local function availablePhase(s,phase)
  for _,target in pairs(TableData.GetTable("BaseTaskTarget")) do
    if target.type==2 and target.phase<phase and not has(s.total,target.id) then return false end
  end
  return true
end

local function claim(p,r,shared,allocate,now)
  local s,kind,id=p.dailyTasks,r.rewardType,r.rewardId
  local grants={}
  if kind==0 then
    local t=s.slots[id]
    if not t or t.claimed or t.value<task(t.id).task_parameter[1] then return nil,"DAILY_EMPTY" end
    append(definition(id).reward,grants)
    t.claimed=true
  elseif kind==3 and id==0 then
    local amount=0
    for i,t in ipairs(s.slots) do if t.claimed then amount=amount+earned(i) end end
    local points=math.min(amount,shared.items.count(p.items,MERIT,now))
    for index=1,5 do
      local target=config("BaseTaskTarget",70071000+index)
      if points>=target.unlock_points and not has(s.daily,target.id) then
        append(target.reward,grants)
        s.daily[#s.daily+1]=target.id
      end
    end
    if #grants==0 then return nil,"DAILY_EMPTY" end
  elseif kind==2 and int(id,70071101,70071318) then
    local target=config("BaseTaskTarget",id)
    if not target or target.type~=2 or has(s.total,id) or not availablePhase(s,target.phase)
        or shared.items.count(p.items,TOTAL,now)<target.unlock_points then return nil,"DAILY_EMPTY" end
    append(target.reward,grants)
    s.total[#s.total+1]=id
    table.sort(s.total)
  else return nil,"DAILY_EMPTY" end
  touch(s,now)
  return apply(p,grants,shared,allocate,now)
end

function Daily.bind(replies,p,write,json,shared)
  replies.GetCommonTaskInfoReq=function()
    installMeritView()
    return view(p,json)
  end
  local other=replies.GetTaskRefreshStampReq
  replies.GetTaskRefreshStampReq=function(request,context)
    local stamps={}
    if other then
      for k,v in pairs(other(request,context).refreshStamp) do stamps[k]=v end
    end
    if p.dailyTasks then stamps[ProtoEnum.TASK_BELONG_TYPE.TBT_COMMON]=p.dailyTasks.stamp end
    return {refreshStamp=stamps}
  end
  local function allowed(draft,now)
    local s=draft.dailyTasks
    return s and unlocked(draft) and s.day==shared.clock:day(now)
  end
  write("CommonTaskRewardReq",function(draft,r,_,allocate,now)
    if not allowed(draft,now) then return nil,"DAILY_LOCKED" end
    return claim(draft,r,shared,allocate,now)
  end,nil,function(result,current)
    local reply=view(current,json)
    reply.goods=result.goods
    return reply
  end)
  write("CommonTaskReplaceReq",function(draft,r,_,_,now)
    if not allowed(draft,now) then return nil,"DAILY_LOCKED" end
    return replace(draft,r,now)
  end,nil,function(_,current)
    local reply=view(current,json)
    return {taskList=reply.taskList,refreshStamp=reply.refreshStamp}
  end)
end

return Daily
