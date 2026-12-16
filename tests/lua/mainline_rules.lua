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
  for _,field in ipairs({"next","cost","first_reward"}) do row[field]=list(row[field]) end
end
local chapter=tables.BaseChapter["50000101"]
chapter.stages=list(chapter.stages)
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
local shared={wallet=require("StandaloneWallet"),items=require("StandaloneItems"),
  rewards=require("StandaloneRewards"),json=json,limits={}}
local handlers,ctx,uid={},{session={}},500
local function write(name,apply,_,project)
  handlers[name]=function(req)
    local draft=json.decode(json.encode(p))
    local result,reason=apply(draft,req,ctx.session,function()uid=uid+1;return uid end,1797282000)
    if not result then return nil,reason end
    p=draft
    return project(result),nil,nil,{receipt={result=result}}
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
assert(plot.win and plot.firstPass and plot.level==4 and plot.exp==3)
assert(count(21000004)==90 and count(21000001)==1700 and count(21000005)==0)
assert(not challenge(50110101) and not challenge(50110102))
assert(not challenge(50110103))
assert(p.scenes[1].currentStage==50110102 and p.scenes[1].totalPassed==1)
assert(count(21000004)==90 and count(21000001)==1700)
