-- Resource-free CI: use the frozen numeric snapshots with the public module API.
package.path="runtime/?.lua;"..package.path
local json=require("StandaloneJson")
local catalog=require("StandaloneGachaCatalog")
local gacha=require("StandaloneGacha")
local function read(file)
  local f=assert(io.open("tools/"..file,"rb"))
  local data=json.decode(f:read("a"))
  f:close()
  return data
end
local data=read("gacha_pools_extracted.json")
data.BaseGachaBottomPool=read("bottom_pool_extracted.json")
data.BaseCardStar["10000154"]=3 -- D415 playable, not in the old regular roster
local tables={BaseActivity={},BaseFeature={[10103]={level=3}},BaseCard={}}
tables.BaseFixed={[70010005]={array_value="24001021:10000153"}}
-- Minimal pass fixture. Packed tests separately check all 28 D415 phases.
tables.BaseFeature[10111]={level=3}
tables.BaseBattlePassport={{id=70040120,group_id=1,day_task={},week_task={},period_task={70050351,70050352}}}
tables.BaseTask={
  [70050351]={id=70050351,task_condition=400,task_parameter={3000,21000004}},
  [70050352]={id=70050352,task_condition=504,task_parameter={30}}}
for id,star in pairs(data.BaseCardStar) do tables.BaseCard[tonumber(id)]={star=star} end
for _,key in ipairs({"BaseGacha","BaseGachaMode","BaseGachaBottomPool","BaseGachaBottomUp"}) do
  tables[key]={}
  for _,v in ipairs(data[key]) do tables[key][v.id]=v end
end
TableData={GetTable=function(name) return tables[name] end, GetConfig=function(id,name) return tables[name][id] end}
ProtoEnum={TUPLE_TYPE={ITEM=1,CARD=2}}
local profile={actor={level=2,uin=10001},items={}}
local shared={json=json,gachaCatalog=catalog,clock=require("StandaloneClock").new(),
  items={count=function()return 0 end},wallet={apply=function(_,costs)
    assert(#costs==1 and costs[1].itemId==21000001 and costs[1].count==300)
    return true
  end},rewards={apply=function(_,_,grants)return grants end}}
shared.passport=require("StandalonePassport")
shared.passport.install(nil,shared)
local handlers={}
local now=1700000000
local function write(name,apply,_,project)
  handlers[name]=function(request)
    local r,code=apply(profile,request,nil,nil,now)
    if project and r then return project(r,profile,request,shared) end
    return r,code
  end
end
gacha.bind(handlers,profile,write,json,shared)
local function info()return handlers.GetGachaInfoReq({},{now=now}) end
assert(#info().poolList==0 and not handlers.DoGachaReq({gachaMode=24001021}))
profile.actor.level=3
LotteryData={Info=info()}
assert(#info().poolList==6 and not profile.recruitment)
local act, regular = catalog.activity,catalog.regular
local choices=tables.BaseActivity[act].parameter
local unique,n={},0
for token in choices:gmatch("%d+") do
  local id=tonumber(token)
  local p=tables.BaseGacha[id]
  local up=p.main_card_ids[1]
  assert(p.id==catalog.first+n and not unique[up] and tables.BaseCard[up].star==5)
  unique[up],n=true,n+1
  assert(p.gacha_mode[1]==24002021+(n-1)*10 and p.gacha_mode[2]==p.gacha_mode[1]+1)
  local all,m={},0
  for key in p.content[3]:gmatch("%d+") do
    assert(tables.BaseCard[tonumber(key)].star==5 and not all[key])
    all[key]=true
    m=m+1
  end
  assert(m==55 and p.content[3]:match("^%d+")==tostring(up))
  assert(handlers.ChooseActGachaReq({actId=act,choosePool=id}).poolInfo.poolId==id)
end
assert(n==55 and not profile.passport)
local function draw(r)
  math.random=function(limit) if limit then return 1 end return r end
  local msg=handlers.DoGachaReq({gachaMode=24001021})
  assert(LotteryData.Info.poolList[1].poolId==regular)
  return msg.poolInfo[1].floorCount,tables.BaseCard[msg.drops[1].item.itemId].star
end
for i=1,60 do
  assert(draw(0.999)==i)
  assert(profile.passport.tasks["70050352"].value==math.min(i,30))
  assert(not profile.passport.tasks["70050351"])
end
assert(draw(0.071)==61)
local miss,star=draw(0.119)
assert(miss==0 and star==5)
for i=1,69 do
  local floor,quality=draw(0.999)
  assert(floor==i and quality==(i%10==0 and 4 or 2))
end
miss,star=draw(0.999)
assert(miss==0 and star==5)
local records=handlers.GetGachaRecordsReq({poolId=regular}).records
assert(#records==50 and records[1].index==132 and records[50].index==83)
assert(info().dailyGachaCount[24001021]==132)
now=now+86400
assert(not info().dailyGachaCount[24001021] and info().totalGachaCount[24001021]==132)
assert(draw(0.99)==1 and info().dailyGachaCount[24001021]==1)
assert(profile.passport.tasks["70050352"].value==30)
now=profile.passport.start+shared.passport.periodDays*86400
draw(0.99)
assert(profile.passport.tasks["70050352"].value==1)
assert(shared.passport.valid(profile,json))
local reloaded=json.decode(json.encode(profile))
assert(gacha.valid(reloaded,json,catalog))
reloaded.recruitment.regular.miss5=70
assert(not gacha.valid(reloaded,json,catalog))

-- The last nine choices have no original event banner. At the exact 50%
-- boundary a miss must survive a switch to a different featured unit.
local last = catalog.first+n-1
local function selectTarget(id)
  return assert(handlers.ChooseActGachaReq({actId=act,choosePool=id})).poolInfo
end
local function five(id, chance)
  local turn=0
  math.random=function(limit)
    if limit then return 1 end
    turn=turn+1
    return turn==1 and 0.019999 or chance
  end
  local g=tables.BaseGacha[id]
  local msg=assert(handlers.DoActGachaReq({actId=act,gachaMode=g.gacha_mode[1]}))
  assert(msg.poolInfo[1].floorCount==0 and msg.poolId==id)
  return msg.drops[1].item.itemId==g.main_card_ids[1],msg.poolInfo[1].isReach
end
assert(selectTarget(last).gachaCount==0)
local win,guaranteed=five(last,0.499999)
assert(win and not guaranteed)
win,guaranteed=five(last,0.5)
assert(not win and guaranteed)
assert(selectTarget(last-1).isReach)
assert(not handlers.DoActGachaReq({actId=act,gachaMode=tables.BaseGacha[last].gacha_mode[1]}))
assert(not handlers.ChooseActGachaReq({actId=act,choosePool=last+1}))
win,guaranteed=five(last-1,0.9999)
assert(win and not guaranteed)
assert(profile.recruitment.choice.count==3 and profile.recruitment.regular.count==134)
assert(gacha.valid(json.decode(json.encode(profile)),json,catalog))
local previous=json.decode(json.encode(profile))
previous.recruitment.collection,previous.recruitment.special=nil,nil
assert(gacha.valid(previous,json,catalog))
assert(not previous.recruitment.collection and not previous.recruitment.special)
previous.recruitment.regular=nil
assert(not gacha.valid(previous,json,catalog))
