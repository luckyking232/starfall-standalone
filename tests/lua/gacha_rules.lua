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
local started=info()
LotteryData={Info=started}
assert(#started.poolList==8 and not profile.recruitment)
assert(started.openList[24000021]==-1 and started.openList[24000022]==-1
  and not started.openList[70060219] and not started.openList[70060220])
local act, regular = catalog.activity,catalog.regular
local collabRows={}
for _,p in ipairs(started.poolList) do collabRows[p.poolId]=p end
for _,id in ipairs({24000021,24000022}) do
  local p=collabRows[id]
  assert(p and p.poolId==id and p.actId==0 and p.gachaCount==0 and p.floorMax==70
    and p.floorCount==0 and p.isReach==false and p.extraRewarded==0)
  assert(tables.BaseGacha[id].bottom_main_type==2 and tables.BaseGacha[id].limit_type==1)
end
-- The two collaboration pools are permanent banners, not weekly rotation entries.
for _,id in ipairs({24000021,24000022}) do assert(catalog.kind(id)==nil) end
for _,id in ipairs(catalog.week(shared.clock,now)) do
  assert(id~=24000021 and id~=24000022)
end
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
  assert(m==57 and all["10000199"] and all["10000200"]
    and p.content[3]:match("^%d+")==tostring(up))
  local marks=0
  for _ in p.content[4]:gmatch("%d+") do marks=marks+1 end
  assert(marks==57)
  assert(handlers.ChooseActGachaReq({actId=act,choosePool=id}).poolInfo.poolId==id)
end
assert(n==57 and unique[10000199] and unique[10000200] and not profile.passport)
assert(tables.BaseGacha[catalog.first+55].main_card_ids[1]==10000199
  and tables.BaseGacha[catalog.first+56].main_card_ids[1]==10000200)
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
local legacyCollab=json.decode(json.encode(profile))
legacyCollab.recruitment.collab21,legacyCollab.recruitment.collab22=nil,nil
assert(gacha.valid(legacyCollab,json,catalog))
assert(not legacyCollab.recruitment.collab21 and not legacyCollab.recruitment.collab22)

-- JP collaboration pools are permanent banners with independent 50/50 UP and
-- bottom_main_type=2 merged history. The two selector additions share the
-- existing choice pity group.
local collabCalls=0
math.random=function(limit)
  if limit then return 1 end
  collabCalls=collabCalls+1
  return collabCalls==1 and 0 or 0.99
end
local lost=handlers.DoGachaReq({gachaMode=24001211})
assert(lost and lost.poolId==24000021 and lost.poolInfo[1].poolId==24000021)
assert(lost.poolInfo[1].isReach and lost.poolInfo[1].floorCount==0)
local off=lost.drops[1].item.itemId
assert(off~=10000199 and tables.BaseCard[off].star==5)
collabCalls=0
local won=handlers.DoGachaReq({gachaMode=24001211})
assert(won.drops[1].item.itemId==10000199 and not won.poolInfo[1].isReach)
math.random=function(limit) if limit then return 1 end return 0.999 end
local other=handlers.DoGachaReq({gachaMode=24001221})
assert(other and other.poolId==24000022 and other.poolInfo[1].poolId==24000022
  and other.poolInfo[1].floorCount==1 and other.poolInfo[1].isReach==false)
assert(profile.recruitment.collab21.count==2 and profile.recruitment.collab22.count==1)
local all=handlers.GetGachaRecordsReq({poolId=2}).records
local byPool={}
for _,r in ipairs(all) do byPool[r.poolId]=(byPool[r.poolId] or 0)+1 end
assert(#all==3 and byPool[24000021]==2 and byPool[24000022]==1)
assert(all[1].index==2 and all[1].poolId==24000021 and #all[1].gachaDrop==1)
assert(#handlers.GetGachaRecordsReq({poolId=24000021}).records==2)
assert(#handlers.GetGachaRecordsReq({poolId=24000022}).records==1)
assert(gacha.valid(json.decode(json.encode(profile)),json,catalog))

local function collabSingle(value)
  math.random=function(limit) if limit then return 1 end return value end
  return handlers.DoGachaReq({gachaMode=24001211})
end
for i=1,69 do
  local r=collabSingle(0.999)
  assert(r.poolInfo[1].floorCount==i and not r.poolInfo[1].isReach)
end
local pity=collabSingle(0.999)
assert(tables.BaseCard[pity.drops[1].item.itemId].star==5
  and pity.poolInfo[1].floorCount==0 and pity.poolInfo[1].isReach)
assert(gacha.valid(json.decode(json.encode(profile)),json,catalog))
local forged=json.decode(json.encode(profile))
forged.recruitment.collab21=nil
assert(not gacha.valid(forged,json,catalog))
math.random=function(limit) if limit then return 1 end return 0.999 end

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
local missingCollab=json.decode(json.encode(profile))
missingCollab.recruitment.collab21,missingCollab.recruitment.collab22=nil,nil
assert(not gacha.valid(missingCollab,json,catalog))
missingCollab.recruitment.collab21=json.decode('{"count":0,"miss5":0,"miss4":0,"guaranteed":false,"records":[]}')
missingCollab.recruitment.collab22=json.decode('{"count":0,"miss5":0,"miss4":0,"guaranteed":false,"records":[]}')
assert(not gacha.valid(missingCollab,json,catalog))

-- Before the JP banners, modes 211/212 and 221/222 spent the weekly
-- collection pity. Old records remain in that group, including ten-pulls.
profile.recruitment=nil
selectTarget(catalog.first)
local base=json.encode(profile.recruitment)
local function legacy(sequence)
  local state=json.decode(base)
  state.collab21,state.collab22=nil,nil
  local g=state.collection
  for i,mode in ipairs(sequence) do
    local id=24001000+mode
    local stats=state.modes[tostring(id)] or {total=0,day=shared.clock:day(now)}
    stats.total,stats.daily=stats.total+1,stats.total+1
    state.modes[tostring(id)]=stats
    local ids=json.array()
    for j=1,mode%10==1 and 1 or 10 do ids[j]=10000153 end
    g.count=g.count+#ids
    g.records[#g.records+1]={poolId=24000000+mode//10,index=g.count,timestamp=now-200+i,ids=ids}
    if #g.records>100 then table.remove(g.records,1) end
  end
  g.miss4,g.miss5,g.guaranteed=g.count%10,g.count%70,true
  profile.recruitment=json.decode(json.encode(state))
  local before=json.encode(profile)
  assert(gacha.valid(profile,json,catalog),table.concat(sequence,","))
  assert(info().totalGachaCount[24001211]==(state.modes["24001211"] or {}).total)
  assert(#handlers.GetGachaRecordsReq({poolId=2}).records==0)
  assert(#handlers.GetGachaRecordsReq({poolId=24000013}).records==#g.records)
  assert(json.encode(profile)==before)
  return profile.recruitment
end
for _,modes in ipairs({{}, {131}, {211}, {221}, {212}, {222}, {131,211,221}}) do legacy(modes) end
local mixed=legacy({131,211,212,221,222})
local kept=json.encode(mixed.collection)
local function history(id)
  return handlers.GetGachaRecordsReq({poolId=tables.BaseGacha[id].bottom_main_type or id}).records
end
local oldHistory=history(24000013)
assert(#oldHistory==5 and oldHistory[1].poolId==24000022 and #oldHistory[1].gachaDrop==10)
for id in pairs(tables.BaseGacha) do
  if catalog.kind(id)=="collection" then assert(#history(id)==5) end
end
assert(collabSingle(0.999).poolInfo[1].gachaCount==1)
assert(info().totalGachaCount[24001211]==2 and info().dailyGachaCount[24001211]==2)
assert(#history(24000021)==1 and #history(catalog.first)==1)
local migrated=json.decode(json.encode(profile))
assert(gacha.valid(migrated,json,catalog) and json.encode(migrated.recruitment.collection)==kept)
local stats=migrated.recruitment.modes["24001211"]
stats.total=stats.total+1
assert(not gacha.valid(migrated,json,catalog))
stats.total=stats.total-1
migrated.recruitment.collection.records[1].poolId=24000021
assert(not gacha.valid(migrated,json,catalog))

-- Both old JP rows have already rolled off the list. Do not reconstruct
-- their contribution from the remaining records or count it a second time.
local sequence={212,221}
for i=1,100 do sequence[#sequence+1]=131 end
local truncated=legacy(sequence)
assert(truncated.collection.count==111 and truncated.collection.records[1].index==12)
selectTarget(catalog.first+1)
assert(collabSingle(0.999).poolInfo[1].gachaCount==1)
assert(gacha.valid(json.decode(json.encode(profile)),json,catalog))
assert(profile.recruitment.collection.count==111 and profile.recruitment.collab22.count==0)

-- The earlier per-pool format also used the shared collection pity.
profile.recruitment=nil
profile.gacha={schema=1,modes={["24001222"]={total=1,day=1,daily=1}},
  pity={collection={miss4=0,miss5=10,featured=true}},
  pools={["24000022"]={count=10,records={}}}}
for i=1,10 do
  profile.gacha.pools["24000022"].records[i]={batch=1,index=i,timestamp=now,gachaDrop={{itemId=10000153}}}
end
assert(#handlers.GetGachaRecordsReq({poolId=24000013}).records[1].gachaDrop==10)
assert(profile.gacha and not profile.recruitment)
selectTarget(catalog.first)
assert(not profile.gacha and profile.recruitment.collection.guaranteed)
assert(profile.recruitment.collection.miss5==10 and profile.recruitment.regular.count==0)
assert(gacha.valid(json.decode(json.encode(profile)),json,catalog))
