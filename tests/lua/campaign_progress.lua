-- All 25 chapters on a normal seed. The clock and combat outcome are the
-- controlled inputs. No level, currency or chapter grants are injected.
package.path = arg[1] .. "/?.lua;runtime/?.lua"
TableData, Proto = require("TableData"), require("Proto")
local json, boot = require("StandaloneJson"), require("StandaloneBootstrap")
local clock = require("StandaloneClock")
local campaign, daily = require("StandaloneMainline"), require("StandaloneDailyTasks")
local energy = require("StandaloneEnergy")
local shared = {json=json, items=require("StandaloneItems"), rewards=require("StandaloneRewards"),
  teams=require("StandaloneTeams"), wallet=require("StandaloneWallet"), badges=require("StandaloneBadges"),
  clockModule=clock, clock=clock.new(), dailyTasks=daily, mainline=campaign, stagePassed=boot.stagePassed,
  energy=energy, limits={[21000004]=energy.overflow}, story=require("StandaloneStory"),
  battle=require("StandaloneGuildBattle")}
local f = assert(io.open("config/local-seed.json","rb"))
local p = json.decode(f:read("a"))
f:close()
assert(p.actor.level==1 and p.actor.exp==0 and p.scenes[1].currentStage==50110101)
local now, uid, serial, session = 1797282000, 1000, 0, {}
local function allocate() uid=uid+1 return uid end
-- The separate catalog test exercises the original unit construction. Here
-- keep one real owned instance and control the stopped scene at its final frame.
shared.card = function(profile,id)
  assert(id==profile.cards[1].cardId)
  return {cardUid=1,cardId=id,skill2Level={},level=1,quality=0,grade=0},
    {[ProtoEnum.ATTR_ID.MAX_HP]=100}
end
BATTLE_CAMP_FLAG={LEFT=1,RIGHT=2}
BattleControl={curFixedFrame=73}
BattleMgr={}
local deployed
BattleScene={IsBattleOver=function()return true end, IsBattleWin=function()return true end,
  GetAllUnit=function() return {deployed} end}
local function newDay()
  now=now+86400
  assert(clock.settle(p,shared.clock,now))
  assert(energy.settle(p,shared,allocate,now))
  daily.settle(p,shared,now)
end
function session:transact(_,req,apply)
  local draft=json.decode(json.encode(p))
  local result,code=apply(draft,allocate)
  if not result then return nil,code end
  p=draft
  return {profile=p,receipt={result=result}}
end
local function call(name,req,deny)
  local replies={}
  serial=serial+1
  boot.bind(replies,{profile=p,session=1},json,{shared.teams,shared.story,campaign,daily},shared)
  local old=p
  local result,code=replies[name](req,{sequence=serial,now=now,session=session})
  if deny then assert(not result and code and old==p, name)
  else assert(result and not code,name.." "..tostring(code)) end
  return result
end
local function count(id) return shared.items.count(p.items,id,now) end
local function plot(stage)
  local part=stage.story_id
  while part do
    call("FinishPlotReq",{plotId=part})
    part=TableData.GetConfig(part,"BasePlotPart").next_part
  end
  return {stageId=stage.id,sceneType=1,win=true}
end
local function fight(stage)
  local req={stageId=stage.id,sceneType=1,prepareStoreSceneType=10000}
  call("GetStagePrepareInfoReq",req)
  local map=TableData.GetConfig(stage.map_id,"BaseMap")
  local job=TableData.GetConfig(p.cards[1].cardId,"BaseCard").type
  for i,pos in ipairs(map.role_site) do
    if (map.role_site_type[i] & (1 << (job-1))) ~= 0 then req.cardUid2Pos={[1]=pos} break end
  end
  local init=call("PrepareBattleReq",req).initData
  assert(init.actorLeft.burstId==1001 and not init.actorRight.burstId)
  local left=init.actorLeft.unitList[1]
  deployed={camp=1,uid=left.uid,originId=left.id,damageRecord=21}
  BattleData={savedInitData=init,battleUid=init.seqId,stageType=1,stageId=stage.id}
  return {seqId=init.seqId,stageId=stage.id,sceneType=1,win=true,
    battleData={initData=init,totalFrame=73}}
end

local function reward(chapter,deny)
  return call("FetchSceneChapterRewardReq",{sceneType=1,chapterId=chapter},deny)
end
local function cursor() return p.scenes[1] end
local function level(lv,xp)
  assert(p.actor.level==lv and p.actor.exp==xp,("%d + %d"):format(p.actor.level,p.actor.exp))
end
local chapter,total,days,cgs=50000101,0,0,0
newDay()
while chapter~=0 do
  local row=TableData.GetConfig(chapter,"BaseChapter")
  assert(cursor().currentChapter==chapter and cursor().currentStage==row.stages[1])
  reward(chapter,true)
  for index,id in ipairs(row.stages) do
    local stage=TableData.GetConfig(id,"BaseStage")
    assert(cursor().currentStage==id and not boot.stagePassed(p,id))
    if count(21000004)<tonumber(stage.cost[1]:match(":(%d+)$")) then newDay() end
    local request=stage.type==3 and plot(stage) or fight(stage)
    local opal=count(21000001)
    local result=call("ChallengeStageReq",request)
    assert(result.firstPass and result.win and result.info.chapterId==chapter)
    assert(result.currentChapter==cursor().currentChapter and boot.stagePassed(p,id))
    for _,drop in ipairs(result.FirstItemDrops) do
      assert(drop.itemId~=21000005)
      if drop.tupleType==5 then cgs=cgs+1 end
    end
    if total==0 then assert(#result.FirstItemDrops==3 and count(21000001)==opal+200) end
    total=total+1
    assert(cursor().totalPassed==total and count(21000005)==0)
    call("ChallengeStageReq",request,true)
    if id==50110103 then level(2,0) end
    if id==50110105 then level(3,0) end
    if id==50110106 then assert(#p.storyList==1 and p.storyList[1]==70140021) end
    if id==50110109 then level(4,5) end
    if id==50110210 then level(7,5) end
    if id==50110303 then assert(p.actor.level==8 and #p.dailyTasks.slots==5) end
    if id==50110310 then assert(cursor().currentStage==0) level(9,15) end
    if index<#row.stages then
      assert(cursor().currentStage==row.stages[index+1] and #cursor().curChapterInfo.stages==index)
    end
  end
  -- Leave chapter one unclaimed for a full chapter to verify ordering.
  if chapter==50000102 then
    reward(chapter,true)
    assert(reward(50000101).rewardedChapter==50000101)
  end
  if chapter~=50000101 then
    local opal=count(21000001)
    assert(reward(chapter).rewardedChapter==chapter and count(21000001)==opal+500)
    reward(chapter,true)
  end
  chapter=row.next
  while chapter~=0 and cursor().currentStage==0 do
    assert(not cursor().currentStageOpen and p.actor.level>=8 and days<300)
    newDay()
    -- Only the real login task and its first milestone. Other training can
    -- shorten the wait. Exercise unlocking without fabricated victory XP.
    call("CommonTaskRewardReq",{rewardType=0,rewardId=1})
    call("CommonTaskRewardReq",{rewardType=3,rewardId=0})
    days=days+1
  end
end
assert(total==287 and cgs==22 and #p.storyList==22 and days>0)
assert(cursor().currentStage==0 and not cursor().currentStageOpen and cursor().currentChapter==50000125)
assert(cursor().rewardedChapter==50000125 and not boot.stagePassed(p,50112601))
call("ChallengeStageReq",{stageId=50112601,sceneType=1,win=true},true)
reward(50000126,true)
print("CAMPAIGN_PROGRESS_OK",total,days,p.actor.level,p.actor.exp)
