-- Source-only CI. Use the checked-in stage rows and the production wallet.
package.path="runtime/?.lua;"..package.path
local json=require("StandaloneJson")
local tables=json.decode(io.read("a"))
local function list(row)
  local result={}
  for k,v in pairs(row) do result[tonumber(k)]=v end
  return result
end
for _,row in pairs(tables.BaseStage) do
  for _,field in ipairs({"next","cost","first_reward"}) do
    if row[field] then row[field]=list(row[field]) end
  end
end
for _,chapter in pairs(tables.BaseChapter) do
  chapter.stages=list(chapter.stages)
  chapter.chapter_reward=list(chapter.chapter_reward)
end
TableData={GetConfig=function(id,name)
  if name=="BaseItem" then return {id=id} end
  if name=="BasePlotPart" then return {next_part=id<10103 and id+1 or nil} end
  if name=="BasePlayerLevelUp" then return {next_exp=100,reward={"1:21000004:15"}} end
  return tables[name][tostring(id)]
end}
ProtoEnum={SCENE_TYPE={MAIN_LINE=1},TUPLE_TYPE={ITEM=1}}
local f=assert(io.open("config/local-seed.json","rb"))
local p=json.decode(f:read("a"))
f:close()
assert(p.actor.level==1 and p.actor.exp==0)
local shared={wallet=require("StandaloneWallet"),items=require("StandaloneItems"),
  rewards=require("StandaloneRewards"),json=json,limits={},
  stagePassed=require("StandaloneBootstrap").stagePassed}
local handlers,ctx,uid={},{session={}},500
local function write(name,apply,_,project)
  handlers[name]=function(req)
    local draft=json.decode(json.encode(p))
    local result,reason=apply(draft,req,ctx.session,function()uid=uid+1;return uid end,1797282000)
    if not result then return nil,reason end
    p=draft
    return project and project(result) or result,nil,nil,{receipt={result=result}}
  end
end
require("StandaloneMainline").bind(handlers,p,write,json,shared)
local function challenge(id)
  return handlers.ChallengeStageReq({sceneType=1,stageId=id,win=true},ctx)
end
local function count(id) return shared.items.count(p.items,id,1797282000) end
p.actor.exp=98
p.plotIdLst={10101,10103}
assert(not challenge(50110101))
p.plotIdLst[3]=10102
assert(not challenge(50110102))
p.scenes[1].unlocked=false
assert(not challenge(50110101))
p.scenes[1].unlocked=true
shared.limits[21000001]=function()return 1500 end
assert(not challenge(50110101))
assert(p.actor.exp==98 and count(21000004)==80 and p.scenes[1].currentStage==50110101)
shared.limits={}
local plot=assert(challenge(50110101))
assert(plot.win and plot.firstPass and plot.level==2 and plot.exp==3)
assert(count(21000004)==90 and count(21000001)==1700 and count(21000005)==0)
assert(not challenge(50110101) and not challenge(50110102))
assert(not challenge(50110103))
assert(p.scenes[1].currentStage==50110102 and p.scenes[1].totalPassed==1)
assert(count(21000004)==90 and count(21000001)==1700)

-- A completed chapter switches immediately. Only the chapter's separate
-- reward request can pay the bonus, once, even after a chapter transition.
local first={sceneType=1,chapterId=50000101}
assert(not handlers.FetchSceneChapterRewardReq(first))
p.scenes[1].currentStage=50110109
p.plotIdLst[4]=10108
local endPlot=assert(challenge(50110109))
assert(endPlot.currentChapter==50000102 and endPlot.info.chapterId==50000101)
assert(p.scenes[1].currentStage==50110201 and #p.scenes[1].curChapterInfo.stages==0)
assert(#endPlot.FirstItemDrops==3 and count(21000001)==1900)
assert(handlers.FetchSceneChapterRewardReq(first).rewardedChapter==50000101)
assert(not handlers.FetchSceneChapterRewardReq(first) and count(21000001)==2400)

-- The fourth chapter requires both the end of chapter three and team Lv12.
local settle=require("StandaloneMainline").settle
local s=p.scenes[1]
s.currentChapter,s.currentStage,p.actor.level=50000103,50110310,12
settle(p,json)
assert(s.currentChapter==50000103)
s.currentStage,s.currentStageOpen,p.actor.level=0,false,11
settle(p,json)
assert(s.currentChapter==50000103 and not s.currentStageOpen)
p.actor.level=12
settle(p,json)
assert(s.currentChapter==50000104 and s.currentStage==50110401 and s.currentStageOpen)

-- Exercise all original chapter payouts with the production wallet.
local function claim(kind,id)
  return handlers.FetchSceneChapterRewardReq({sceneType=kind,chapterId=id})
end
require("StandaloneTowers").bind(handlers,p,write,json,shared)
p.scenes[1].rewardedChapter=0
p.scenes[1].currentChapter,p.scenes[1].currentStage=50000125,0
p.scenes[2]={sceneType=2,currentChapter=50000240,currentStage=0,unlocked=true,totalPassed=200}
for k,n in ipairs({25,40}) do
  local offset=50000000+k*100
  assert(not claim(k,offset+2))
  for i=1,n do
    local ch=tables.BaseChapter[tostring(offset+i)]
    local amounts=shared.rewards.append(list(ch.chapter_reward))
    ch.chapter_reward=list(ch.chapter_reward)
    local old={}
    for _,item in ipairs(amounts) do old[item.itemId]=count(item.itemId) end
    assert(claim(k,offset+i).rewardedChapter==offset+i)
    assert(not claim(k,offset+i))
    for _,item in ipairs(amounts) do assert(count(item.itemId)==old[item.itemId]+item.count) end
  end
end

-- Exchange one token at a time, respecting the roster's star bracket.
tables.BaseCard={["10000170"]={id=10000170,star=5,convert_item=21070170}}
local config=TableData.GetConfig
TableData.GetConfig=function(id,name)
  if name=="BaseItem" then
    if id==21070003 then return {id=id,type=103,effect_value="5"} end
    if id==21070001 then return {id=id,type=103,effect_value="1|2|3"} end
    if id==21070170 then return {id=id,type=104,effect_value="10000170|1:21000202:16"} end
  end
  return config(id,name)
end
shared.rewards.bind(handlers,p,write,json,shared)
local function exchange(id,n)
  return handlers.ExchangeCardFragmentReq({itemId=id,count=n,targetItemId=21070170})
end
assert(shared.rewards.apply(p,{},{{tupleType=1,itemId=21070003,count=3},{tupleType=1,itemId=21070001,count=1}},
  shared,function()uid=uid+1;return uid end,1797282000))
assert(not exchange(21070001,1) and not exchange(21070003,0) and not exchange(21070003,4))
assert(count(21070001)==1 and count(21070003)==3 and count(21070170)==0)
assert(exchange(21070003,1).item.itemId==21070170)
assert(count(21070003)==2 and count(21070170)==1)
