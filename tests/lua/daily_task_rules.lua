-- Resource-free D415-shaped fixture. Keep the real wallet and transaction
-- draft boundary so a refused grant cannot leave a reward marked as paid.
package.path="runtime/?.lua;"..package.path
local daily=require("StandaloneDailyTasks")
local json=require("StandaloneJson")
local clock=require("StandaloneClock")
local now=1797282000
local shared={json=json,clock=clock.new(),dailyTasks=daily,items=require("StandaloneItems"),
  wallet=require("StandaloneWallet"),rewards=require("StandaloneRewards"),limits={}}
local config={BaseFeature={[11102]={level=8}},BaseTaskCommon={},BaseTask={},BaseTaskTarget={},
  BaseItem={},BasePlayerLevelUp={},BaseTaskPool={[1]={drop="3:70053002:1:10|3:70053009:1:10"}}}
TableData={GetConfig=function(id,name)return config[name][id]end,
  GetTable=function(name)return config[name]end}
ProtoEnum={TUPLE_TYPE={ITEM=1,BADGE=3},TASK_STATE={NORMAL=0,FINISHED=1,REWARD=2},
  TASK_BELONG_TYPE={TBT_COMMON=1}}
for _,id in ipairs({21000001,21000003,21000004,21000005,21000012,21000015,21000016}) do
  config.BaseItem[id]={id=id}
end
for i,id in ipairs({70053010,70053002,70053005,70053009,70053101}) do
  config.BaseTaskCommon[70053200+i]={initial_task=id,pool_id=1,
    reward={"1:21000015:20","1:21000005:80","1:21000012:20","1:21000016:20"}}
  config.BaseTask[id]={task_condition=({500,400,202,300,600})[i],
    task_parameter=i==2 and {20000,21000003} or {1}}
  config.BaseTaskTarget[70071000+i]={id=70071000+i,type=3,unlock_points=i*20,
    reward={"1:21000001:20","1:21000005:20"}}
end
for level=8,13 do
  config.BasePlayerLevelUp[level]={next_exp=100,reward={"1:21000004:35"}}
end
for phase=1,3 do
  for index=1,18 do
    local id=70071000+100*phase+index
    config.BaseTaskTarget[id]={id=id,phase=phase,type=2,unlock_points=1,reward={"1:21000001:1"}}
  end
end

local function clone(p)return json.decode(json.encode(p))end
local function create(level)
  local p={actor={uin=10001,level=level,exp=0},items=json.array()}
  p.items[1]={itemId=21000003,itemUid=1,count=40000}
  assert(clock.settle(p,shared.clock,now))
  daily.settle(p,shared,now)
  assert(daily.valid(p,json))
  return p
end
local p=create(8)
local replies={}
local nextUid=10
local function allocate() nextUid=nextUid+1;return nextUid end
local function write(name,apply,_,project)
  replies[name]=function(req)
    local draft=clone(p)
    local result,reason=apply(draft,req,nil,allocate,now)
    if not result then return reason end
    assert(daily.valid(draft,json))
    p=draft
    return project(result,p)
  end
end
daily.bind(replies,p,write,json,shared)
local function take(kind,id)return replies.CommonTaskRewardReq({rewardType=kind,rewardId=id})end
local function swap(index)
  return replies.CommonTaskReplaceReq({index=index,refreshStamp=p.dailyTasks.stamp})
end
local function pay(id,n)
  return shared.wallet.apply(p,{{tupleType=1,itemId=id,count=n}},{},shared,allocate,now)
end
local function count(id)return shared.items.count(p.items,id,now)end
assert(not create(3).dailyTasks)
assert(swap(3)=="DAILY_BUSY")
assert(not pay(21000003,40001) and p.dailyTasks.slots[2].value==0)
assert(pay(21000003,19999) and take(0,2)=="DAILY_EMPTY")
assert(pay(21000003,1) and take(0,2).goods)
assert(swap(3).taskList[3].task.taskId==70053002)
assert(take(0,3)=="DAILY_EMPTY" and pay(21000003,20000))
shared.limits[21000004]=function()return 34 end
local before=json.encode(p)
assert(take(0,3)=="ITEM_OVERFLOW" and before==json.encode(p))
shared.limits[21000004]=nil
assert(take(0,3).goods and take(0,1).goods)
daily.progress(p,now,300,3)
assert(take(0,4).goods)
assert(swap(5).taskList[5].task.taskId==70053002)
assert(swap(5).taskList[5].task.taskId==70053009)
assert(take(0,5)=="DAILY_EMPTY")
daily.progress(p,now,300,1)
assert(take(0,5).goods and count(21000015)==100 and count(21000012)==100)
assert(p.actor.level==12 and p.actor.exp==0 and count(21000004)==140)
local batch=take(3,0)
assert(#batch.dailyRewards==5 and #batch.goods==3 and count(21000001)==100)
assert(p.actor.level==13 and p.actor.exp==0 and count(21000004)==175)
assert(take(3,0)=="DAILY_EMPTY" and take(2,70071201)=="DAILY_EMPTY")
for phase=1,3 do
  for index=18,1,-1 do assert(take(2,70071000+100*phase+index).goods) end
end
assert(count(21000001)==154 and #p.dailyTasks.total==54)
local copy=clone(p)
assert(daily.valid(copy,json))
copy.dailyTasks.total[2]=copy.dailyTasks.total[1]
assert(not daily.valid(copy,json))
copy=clone(p)
copy.dailyTasks.slots[1].value=0
assert(not daily.valid(copy,json))
p=create(60)
assert(take(0,1).goods and p.actor.exp==0 and p.actor.level==60 and count(21000004)==0)
