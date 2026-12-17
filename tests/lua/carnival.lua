package.path=arg[1].."/?.lua;runtime/?.lua"
local json=require("StandaloneJson")
TableData,Proto=require("TableData"),require("Proto")
local ok,c=pcall(require,"StandaloneCarnival")
assert(ok,c)
local shared={json=json,clock=require("StandaloneClock").new(),rewards=require("StandaloneRewards"),
  wallet=require("StandaloneWallet"),items=require("StandaloneItems"),dungeons=require("StandaloneDungeons"),
  towers=require("StandaloneTowers"),stagePassed=require("StandaloneBootstrap").stagePassed}
local now,seq=1800000000,50
local function allocate() seq=seq+1 return seq end
local p={actor={uin=10001,level=1,exp=0},cards={},badges={},items=json.array(),
  scenes={{sceneType=1,currentChapter=50000101,currentStage=50110101}}}
local function settle()
  p.clock={day=shared.clock:day(now),seen=now}
  c.settle(p,shared,now)
end
local function bind()
  local r={GetTaskRefreshStampReq=function() return {refreshStamp={[4]=123}} end}
  c.bind(r,p,function(name,fn,after,project)
    r[name]=function(req)
      local result,reason=fn(p,req,{},allocate,now)
      if not result then return nil,reason end
      if project then return project(result,p,req,shared) end
      return result
    end
  end,json,shared)
  return r
end
settle()
local r=bind()
local function view() return r.GetCarnivalInfoReq({},{now=now}) end
local function tasks(day) return view().stageList[day].taskList end
local function claim(id) return r.CarnivalGetRewardReq({taskUid=id}) end
local function target(id) return r.CarnivalGetRewardReq({rewardId=id}) end
local function restart()
  p=json.decode(json.encode(p))
  assert(c.valid(p,json))
  r=bind()
end
assert(#view().stageList==1 and #tasks(1)==6 and view().closedStamp==0)
assert(not target(70070801) and not claim(tasks(1)[1].uid))
local stamps=r.GetTaskRefreshStampReq().refreshStamp
assert(stamps[2]==view().refreshStamp and stamps[4]==123)
local alt=TableData.GetConfig(70051004,"BaseTask")
assert(alt.task_condition==600 and alt.go_to_id==10306 and alt.name():find("单机改派"))
assert(tasks(1)[3].value==0)
c.progress(p,shared,now,"ChallengeStageReq",{},{win=false,sceneType=13},p)
assert(tasks(1)[3].value==0)
p.scenes[1].currentChapter=50000111
p.towers={count=200}
for i=1,8 do p.cards[i]={cardUid=i,quality=3} end
p.badges={{badgeUid=7,level=0}}
settle()
assert(tasks(1)[1].state==1 and tasks(1)[2].state==1 and tasks(1)[6].state==1)
assert(not r.CarnivalGetRewardReq({taskUid=tasks(1)[1].uid,rewardId=70070801}))
now=now-1
assert(not claim(tasks(1)[1].uid))
now=now+1
assert(not target(70070820))
local bad=json.decode(json.encode(p))
bad.carnival.startDay=bad.clock.day+5
assert(not c.valid(bad,json))
local first=assert(claim(tasks(1)[1].uid))
assert(first.goods[1].item.itemId==21000003 and not claim(tasks(1)[1].uid))
assert(shared.items.count(p.items,21000008,now)==10)
assert(not target(70070801))
for day=1,10 do
  if day>1 then now=now+86400 settle() end
  assert(#view().stageList==day and tasks(day)[3].value==0 and tasks(day)[4].value==0)
  local before={badges={{badgeUid=7,level=p.badges[1].level}}}
  p.badges[1].level=day*6
  c.progress(p,shared,now,"LevelupBadgeReq",{badgeUid=7},{badgeInfo=p.badges[1]},before)
  for i=1,4 do
    local s=TableData.GetConfig(50130303,"BaseStage")
    local drops=assert(shared.dungeons.drops(s))
    if i==1 then
      c.progress(p,shared,now,"ChallengeStageReq",{},{win=true,sceneType=13,stageId=s.id,itemDrops=drops},p)
    else
      c.progress(p,shared,now,"SweepStageReq",{},{stageId=s.id,rewards=drops},p)
    end
  end
  settle()
  restart()
  for i,row in ipairs(tasks(day)) do
    if day>1 or i>1 then
      assert(row.state==1 and row.value==TableData.GetConfig(row.taskId,"BaseTask").task_parameter[1],row.taskId)
      assert(claim(row.uid) and not claim(row.uid))
    end
  end
  assert(shared.items.count(p.items,21000008,now)==day*60)
  local id=70070800+day*2
  assert(not target(id) and target(id-1) and target(id) and not target(id))
  restart()
end
assert(#view().rewardTragets==20)
now=now+86400*100
settle()
assert(#view().stageList==10 and not target(70070820))
p.carnival.stamp=-1
assert(not c.valid(p,json))
