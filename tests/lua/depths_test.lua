-- D415 abyss state machines with JSON round trips and the original wire schema.
package.path="runtime/?.lua;.local/reference/?.lua;"..package.path
local json=require("StandaloneJson")
local pb,protoc=dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
package.loaded.Protoc,package.loaded.pb=protoc,pb
Proto=require("Proto")
protoc:load(Proto.Schema)
pb.option("use_default_values")
TableData=require("TableData")
local function seed()
  local f=assert(io.open("config/local-seed.json","rb"))
  local p=json.decode(f:read("a"))
  f:close()
  return p
end
local p=seed()
local clock=require("StandaloneClock").new()
local rogue,depths=require("StandaloneRogue"),require("StandaloneDepths")
local shared={badges=require('StandaloneBadges'),json=json,clock=clock,limits={},items=require("StandaloneItems"),rewards=require("StandaloneRewards"),
  wallet=require("StandaloneWallet"),members=require("StandaloneMembers"),rogue=rogue,depths=depths}
local now=1797402000
p.actor.createStamp=now-15*86400
p.actor.level=60
local ctx={now=now}
local i=100000
local function allocate() i=i+1;return i end
local r={GetSceneInfoReq=function()return {sceneInfos={}} end,GetChapterStageReq=function() return {sceneChapters={}} end,
  GetRogueInfoReq=function()return {} end,GetFeatureScheduleReq=function()return {} end}
local function write(name,apply,_,project)
  r[name]=function(q)
    local copy=json.decode(json.encode(p))
    local row,reason=apply(copy,q,{},allocate,ctx.now)
    if not row then return nil,reason end
    row=json.decode(json.encode(row))
    for k,v in pairs(copy) do p[k]=v end
    return project and project(row,p) or row
  end
end
shared.card=function(_,id)
  return {cardId=id,attributes={[40000102]=30000,[40000101]=30000}},{[40000102]=30000}
end
shared.dailyTasks=require("StandaloneDailyTasks")
require("StandaloneActivities").bind(r,p,write,json,shared)
require("StandaloneTrials").bind(r,p,write,json,shared)
rogue.bind(r,p,write,json,shared)
depths.bind(r,p,write,json,shared)
local function check(name,q)
  local result,code=r[name.."Req"](q or {},ctx)
  assert(result,name.." "..tostring(code).." "..json.encode(q or {}))
  return pb.decode(name.."Rsp",pb.encode(name.."Rsp",result))
end
local function start()
  local start=check("StartRogueGame",{difficultyLevel=0})
  assert(not r.StartRogueGameReq({difficultyLevel=0}))
  assert(not r.ChooseRogueInitialTreasureReq({treasureIds={0}}))
  check("ChooseRogueInitialTreasure",{treasureIds={start.themeInfo.initTreasureIds[1]}})
  local ids={}
  for k=1,math.min(4,#p.cards) do ids[k]=p.cards[k].cardId end
  assert(not r.RecruitRogueInitialCardReq({cardIds={}}))
  check("RecruitRogueInitialCard",{cardIds=ids})
end
local main=json.encode(p.scenes)
local seen={}
for round=1,6 do
  start()
  -- Supply prior ending/story flags directly to exercise conditional bosses.
  if round==4 then p.rogue.run.stories={140003403} end
  if round==5 then p.rogue.run.stories={140002305} end
  if round==6 then p.rogue.run.stories={140002305,140004905} end
  local count=0
  while p.rogue.run do
    count=count+1
    assert(count<85)
    local run=p.rogue.run
    local options={}
    for k in pairs(run.pools)do options[#options+1]=tonumber(k)end
    table.sort(options)
    assert(#options>0,run.chapter)
    local key=options[1+(round-1)%#options]
    local node=TableData.GetConfig(key,"BaseRogueNode")
    seen[node.type]=(seen[node.type] or 0)+1
    local v=check("EnterRogueNode",{nodeId=key}).chapterInfo.curNode
    assert(not r.EnterRogueNodeReq({nodeId=key}))
    assert(check("GetRogueStateInfo").chapterInfo.curNode.nodeId==key)
    if node.type<=3 then
      local stage=TableData.GetConfig(v.stageId,"BaseStage")
      assert(rogue.check(p,stage))
      local init={actorLeft={unitList={{id=run.cards[1],maxHp=30000}}}}
      assert(rogue.init(p,init))
      local total=0
      for _,v in ipairs(init.rogueData.aliveCardCounts) do total=total+v.value end
      assert(total==#run.cards)
      assert(rogue.finish(p,stage,{win=false}))
      assert(not r.ExitRogueNodeReq({nodeId=key}))
      assert(rogue.finish(p,stage,{win=true}))
      assert(not rogue.check(p,stage))
      assert(pb.decode("RogueNodeBattleResult",rogue.result(p,shared)).chapterInfo.curNode.jobDone)
      for _,id in ipairs(v.rewardOptions)do
        if id~=50841001 then
          check("FetchRogueNodeReward",{rewardId=id})
          assert(not r.FetchRogueNodeRewardReq({rewardId=id}))
        end
      end
    elseif node.type==12 then
      check("FinishRogueEventStory",{eventId=v.eventId})
    elseif node.type==11 then
      local item,cost=next(v.shopTreasure2Prices)
      if item and (p.rogue.run.money["21160003"] or 0)>=cost then
        check("BuyRogueNodeShopTreasure",{itemId=item})
        assert(not r.BuyRogueNodeShopTreasureReq({itemId=item}))
      end
    end
    local out=check("ExitRogueNode",{nodeId=key})
    assert(not r.ExitRogueNodeReq({nodeId=key}))
    if not p.rogue.run then
      assert(out.settleInfo.record.allPass and out.settleInfo.record.score>0 and out.settleInfo.endingId==50806100+math.max(1,round-2))
      assert(not out.settleInfo.themeInfo.running and #out.settleInfo.themeInfo.cardIds>0)
      assert(out.settleInfo.themeInfo.chapterId==out.settleInfo.record.chapterId)
      assert(out.settleInfo.record.layerIndex==(round==6 and 6 or 5))
    end
  end
end
print("nodes",json.encode(seen))
start()
assert(not check("QuitRogueGame").settleInfo.record.allPass)
assert(not r.QuitRogueGameReq({}))
assert(check("GetRogueTopScoreRecord").record.score>0)
assert(json.encode(p.scenes)==main)
local function stage(id) return TableData.GetConfig(id,"BaseStage") end
local function clear(id,score)
  assert(depths.check(p,stage(id),shared,ctx.now))
  local row={win=true,frostScore=score,frostLayer=score and 10}
  local ok,code=depths.finish(p,stage(id),row,shared,allocate,ctx.now)
  assert(ok,tostring(id).." "..tostring(code))
end
depths.settle(p,clock,ctx.now)
local views=check("GetSceneInfo",{sceneTypes={41,42,43,61,62,63,71,72}}).sceneInfos
assert(#views==8)
for _,view in ipairs(views) do
  assert(view.currentStage>0 and depths.check(p,stage(view.currentStage),shared,ctx.now))
end
local stamina
for _,v in ipairs(p.items) do if v.itemId==21000004 then stamina=v.itemUid; v.count=1000 end end
local function energy()
  return shared.items.find(p.items,stamina).count
end
local badges=#p.badges
for _,c in ipairs({50000901,50000902,50000911,50000912,50000921,50000922,50001201}) do
  local id=TableData.GetConfig(c,"BaseChapter").stages[1]
  local req={stageId=id}
  assert(not r.SweepStageReq(req))
  local before=energy()
  clear(id)
  local cost=c==50001201 and 40 or 10
  assert(energy()==before-cost)
  assert(#check("SweepStage",req).rewards>0)
  assert(energy()==before-cost*2)
end
assert(#p.badges==badges+12)
assert(not depths.check(p,stage(50180002),shared,ctx.now))
assert(not r.FetchSceneStageRewardReq({stageId=50180001}))
for i=1,3 do clear(50180000+i) end
local hunt={stageIdLst={50180001,50180002,50180003}}
assert(#check("FetchSceneStageReward",hunt).rewards>0)
assert(not r.FetchSceneStageRewardReq(hunt))
local frost=check("BuffStageGetInfo")
assert(#frost.stages==5 and frost.openStages[1]==50190001)
for i=1,5 do clear(50190000+i,6200) end
assert(check("BuffStageGetInfo").chapterTarget==1)
for _,id in ipairs({1001,1101,1201}) do
  local claim={rewardStage=50190001,rewardId=id}
  assert(#check("BuffStageReward",claim).rewards>0)
  assert(not r.BuffStageRewardReq(claim))
end
local task={rewardType=0,rewardId=70054004}
assert(#check("CycleTaskReward",task).goods>0)
assert(not r.CycleTaskRewardReq(task))
local week={rewardType=4,rewardId=70071011}
assert(#check("CycleTaskReward",week).goods>0)
assert(not r.CycleTaskRewardReq(week))
ctx.now=clock:nextBoundary("week",ctx.now)
depths.settle(p,clock,ctx.now)
assert(not r.CycleTaskRewardReq(week))
assert(check("BuffStageGetInfo").chapterTarget==0)
assert(check("GetSceneInfo",{sceneTypes={61}}).sceneInfos[1].currentStage==50180001)
assert(not r.FetchSceneStageRewardReq(hunt))
assert(json.encode(p.scenes)==main)
-- End-boss reward screen: both displayed treasure grants must stack once.
start()
local prior=p.rogue.run.money
local money,honor=prior["21160003"] or 0,prior["21160004"] or 0
p.rogue.run.treasures=json.array()
p.rogue.run.node={nodeId=50915109,shopTreasure2Prices={["50811023"]=0,["50811031"]=0}}
for _,id in ipairs({50811023,50811031}) do
  assert(#check("BuyRogueNodeShopTreasure",{itemId=id}).rewards>0)
  assert(not r.BuyRogueNodeShopTreasureReq({itemId=id}))
end
assert(p.rogue.run.money["21160003"]==money+200 and p.rogue.run.money["21160004"]==honor+16)
check("QuitRogueGame")
-- Recipe 50821005 requires two different tier-one treasures of type 5.
start()
local trial=p.rogue.run
trial.treasures={50811147,50811154,50811094}
trial.node={nodeId=1,shopTreasure2Prices={["50811095"]=0}}
local shop=check("BuyRogueNodeShopTreasure",{itemId=50811095})
assert(shop.unlockHolyIds[1]==50821005 and shop.themeInfo.holyIds[1]==50821005)
check("QuitRogueGame")
p.exploration={mapId=75000001,rookieFinished=true,done={}}
local boxes={}
for _,v in ipairs(check("GetManorInfo").allEvents) do
  local c=TableData.GetConfig(v.eventId,"BaseManorEvent")
  if c.type==1 and c.sub_type==3 and c.reset_type==2 then boxes[#boxes+1]=c.id end
end
assert(#boxes==13 and not next(p.exploration.done))
local batch={eventIds=boxes}
assert(#check("ManorBatchProcessEvent",batch).eventRewards==13)
assert(not r.ManorBatchProcessEventReq(batch))
ctx.now=clock:nextBoundary("day",ctx.now)
assert(#check("ManorBatchProcessEvent",batch).eventRewards==13)
assert(#check("GetDispatchInfo").groups==0)
local req={groupId=70073301,rewardId=70075001,cards={}}
for _,job in ipairs(TableData.GetConfig(req.groupId,"BaseDispatchTeam").job_num) do
  for id,card in pairs(TableData.GetTable("BaseCard")) do
    if card.type==job then
      table.insert(p.cards,{cardId=id,level=340,quality=4})
      table.insert(req.cards,id)
      break
    end
  end
end
assert(#check("StartDispatchInfo",req).groups==1)
assert(not r.RewardDispatchInfoReq(req))
assert(#check("CancelDispatchInfo",req).groups==0)
check("StartDispatchInfo",req)
ctx.now=ctx.now+4*3600
assert(#check("RewardDispatchInfo",req).drops>0)
assert(not r.RewardDispatchInfoReq(req))
print("abyss week, scene progression, recipes, supplies, dispatch and reward checks passed")
