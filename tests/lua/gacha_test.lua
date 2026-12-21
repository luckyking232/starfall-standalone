local case, login, menu, drain, path, read, waiter = ...
local Json = require("StandaloneJson")
local main = path .. "profile.json"
local function profile() return Json.decode(read(main)).profile end
local function flush()
  drain()
  local log = read(path .. "diagnostics/lua.log")
  assert(not log:find("dispatch%-error") and not log:find("encode%-error")
     and not log:find("push%-unknown") and not log:find("refresh%-error")
     and #waiter.waitMsgTable == 0, log:sub(-1200))
end
local function count(id)
  local total = 0
  for _, row in ipairs(profile().items) do
    if row.itemId == id then total = total + row.count end
  end
  return total
end

local beginner, regular, act = 24000001, 24000002, 70060295
local collab21, collab22 = 24000021, 24000022
local normal, limited, opal = 21100001, 21100004, 21000001
local selected, other = 24000102, 24000147
local seen, added = {}, {}
for _, name in ipairs({"GetGachaInfo", "DoGacha", "DoActGacha", "ChooseActGacha", "GetGachaRecords", "GetGachaExtra"}) do
  Net.AddListener(name.."Rsp", function(msg) seen[name]=msg end)
end
Net.AddListener("CardUpdateNotify", function(msg)
  for _, card in ipairs(msg.addCardList or {}) do added[#added+1]=card end
end)
local function request(name, payload, reject, seq)
  local frozen, failure = read(main)
  seen[name] = nil
  Net.Send(name.."Req", payload or {}, nil, function(code) failure=code end, seq, seq ~= nil)
  flush()
  if reject then
    assert(failure and not seen[name] and read(main)==frozen, "refusal changed " .. name)
  elseif not seq then
    assert(seen[name] and not failure, name .. " " .. read(path.."diagnostics/lua.log"):sub(-750))
  end
  return seen[name]
end

login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess)
local before = read(main)
local info = request("GetGachaInfo")
assert(read(main)==before)
assert(info.openList[regular]==-1 and info.openList[act]==-1 and not info.openList[24000003])
local options = TableData.GetConfig(act,"BaseActivity").parameter
local n, featured = 0, {}
for token in options:gmatch("%d+") do
  local id=tonumber(token)
  local pool=TableData.GetConfig(id,"BaseGacha")
  assert(id==selected+n and pool.bottom_main_type==2 and not info.openList[id])
  local up=pool.main_card_ids[1]
  assert(not featured[up] and pool.content[3]:match("^%d+")==tostring(up))
  featured[up]=true
  local roster,count={},0
  for star,key in pairs({[5]=3,[4]=6,[3]=9,[2]=11}) do
    for token in pool.content[key]:gmatch("%d+") do
      local card=TableData.GetConfig(tonumber(token),"BaseCard")
      assert(not roster[token] and math.max(2,card.star)==star)
      roster[token],count=true,count+1
    end
  end
  assert(count==109 and roster["10000154"] and roster["10000199"] and roster["10000200"],count)
  assert(TableData.GetConfig(up,"BaseCard").star==5)
  for i, mode in ipairs(pool.gacha_mode) do
    assert(TableData.GetConfig(mode,"BaseGachaMode").gacha_time==({1,10})[i])
    assert(TableData.GetConfig(pool.bottom_pool[i],"BaseGachaBottomPool").bottom_num==({70,10})[i])
  end
  assert(TableData.GetConfig(pool.bottom_up,"BaseGachaBottomUp").bottom_type==201)
  n=n+1
end
assert(n==57 and TableData.GetConfig(regular,"BaseGacha").content[3]:match("^10000227:10000224:"))
local function row(id)
  for _,p in ipairs(info.poolList) do if p.actId==id or p.poolId==id then return p end end
end
local function extra(card, reject)
  return request("GetGachaExtra",{gachaId=beginner,cardId=card},reject)
end
local function choose(id, reject)
  return request("ChooseActGacha",{actId=act,choosePool=id},reject)
end
local function event(mode, reject)
  return request("DoActGacha",{actId=act,gachaMode=mode},reject)
end
local function draw(mode, reject, seq)
  return request("DoGacha",{gachaMode=mode},reject,seq)
end
local function records(poolId)
  return request("GetGachaRecords",{poolId=poolId}).records
end
local low=function(limit) if limit then return limit end return 0.999 end
local rng=math.random
math.random=low

if case=="packed-gacha-claimed" then
  assert(#info.poolList==7 and not info.openList[beginner] and row(act).poolId==other)
  assert(row(act).isReach==false and row(act).floorCount==0 and row(regular).floorCount==10)
  assert(#records(2)==3 and #records(regular)==1)
  extra(10000131,true)
  draw(24001012,true)
  math.random=rng
  return
end
assert(info.openList[beginner]==-1 and #info.poolList==8)
if case=="packed-gacha-legacy" or case=="packed-gacha-legacy-restart" then
  local old=records(24000013)
  assert(#old==3 and old[1].poolId==collab22 and old[1].index==12
    and old[2].poolId==collab21 and old[2].index==11 and #old[2].gachaDrop==10
    and old[3].poolId==24000013 and old[3].index==1)
  local collection=profile().recruitment.collection
  assert(collection.count==12 and collection.miss5==12 and collection.miss4==2 and collection.guaranteed)
  local weekly
  for _,p in ipairs(info.poolList) do
    if p.gachaCount==12 then weekly=p end
  end
  assert(weekly and weekly.floorCount==12 and weekly.isReach)
  if case=="packed-gacha-legacy" then
    assert(not profile().recruitment.collab21 and not profile().recruitment.collab22)
    assert(row(collab21).gachaCount==0 and row(collab22).gachaCount==0)
    assert(info.totalGachaCount[24001212]==1 and info.totalGachaCount[24001221]==1)
    assert(#records(2)==0 and #records(collab21)==0 and read(main)==before)
    draw(24001012,true)
    assert(read(main)==before)
    local seq=Net.msgSequence
    local ten=draw(24001212)
    assert(#ten.drops==10 and ten.poolInfo[1].gachaCount==10)
    local saved=read(main)
    draw(24001212,false,seq)
    assert(read(main)==saved)
    assert(draw(24001221).poolInfo[1].gachaCount==1)
  else
    assert(row(collab21).gachaCount==10 and row(collab21).floorCount==10)
    assert(row(collab22).gachaCount==1 and row(collab22).floorCount==1)
    assert(info.totalGachaCount[24001212]==2 and info.totalGachaCount[24001221]==2)
    assert(info.dailyGachaCount[24001212]==1 and info.dailyGachaCount[24001221]==1)
    assert(#records(2)==2 and #records(collab21)==1 and #records(collab22)==1)
    assert(count(limited)==1 and count(opal)==1500)
    local pool=TableData.GetConfig(weekly.poolId,"BaseGacha")
    local nextDraw=draw(pool.gacha_mode[1])
    assert(nextDraw.poolInfo[1].gachaCount==13 and nextDraw.poolInfo[1].floorCount==13
      and nextDraw.poolInfo[1].isReach and #records(24000013)==4 and #records(2)==2)
    -- Exercise the original history button with SetPage's window-local IDs.
    package.loaded.Lottery_LotteryWindowByName=true
    WinResConfig.LotteryRecordWindow={name="LotteryRecordWindow"}
    require("LotteryService")
    local click=require("LotteryWindow").FunctionListClick
    local function history(id)
      assert(debug.setupvalue(click,2,id)=="curId")
      assert(debug.setupvalue(click,3,id)=="curPoolId")
      seen.GetGachaRecords=nil
      click(0)
      flush()
      return seen.GetGachaRecords.records
    end
    assert(#history(weekly.poolId)==4,"weekly history routed to selector")
    assert(#history(collab21)==2 and #history(collab22)==2)
  end
  math.random=rng
  return
end
if case=="packed-gacha-restart" then
  assert(row(act).poolId==other and row(act).isReach and info.totalGachaCount[24001012]==3)
  assert(row(regular).floorCount==10 and row(act).floorCount==0)
  assert(#records(2)==2 and records(2)[1].poolId==selected)
  assert(#records(regular)[1].gachaDrop==10)
  draw(24001012,true)
  extra(10000170,true)
  local reward=extra(10000131)
  assert(reward.poolInfo.poolId==beginner and reward.reward.item.itemId==10000131)
  extra(10000132,true)
  assert(not request("GetGachaInfo").openList[beginner])
  math.random=function(limit) if limit then return 2 end return 0.001 end
  local result=event(24002471)
  assert(result.drops[1].item.itemId==10000219 and not result.poolInfo[1].isReach)
  assert(count(limited)==0 and count(opal)==1200)
  math.random=rng
  return
end
if case=="packed-gacha-collab-restart" then
  assert(row(collab21).poolId==collab21 and row(collab22).poolId==collab22)
  assert(row(collab21).gachaCount==2 and row(collab21).floorCount==0 and not row(collab21).isReach)
  assert(row(collab22).gachaCount==10 and row(collab22).floorCount==10 and not row(collab22).isReach)
  local kept=records(2)
  assert(#kept==3)
  local counts={}
  for i,rec in ipairs(kept) do
    assert(rec.poolId==collab21 or rec.poolId==collab22)
    if i>1 then assert(rec.timestamp<=kept[i-1].timestamp) end
    counts[rec.poolId]=(counts[rec.poolId] or 0)+1
  end
  assert(counts[collab21]==2 and counts[collab22]==1)
  assert(count(limited)==8 and count(opal)==1500)
  math.random=function(limit) if limit then return 1 end return 0.999 end
  local more=draw(24001221)
  assert(more.poolInfo[1].poolId==collab22 and more.poolInfo[1].floorCount==11
    and more.poolInfo[1].gachaCount==11 and count(limited)==7)
  kept, counts = records(2), {}
  local latest=nil
  for i,rec in ipairs(kept) do
    if i>1 then assert(rec.timestamp<=kept[i-1].timestamp) end
    counts[rec.poolId]=(counts[rec.poolId] or 0)+1
    if rec.poolId==collab22 and rec.index==11 then latest=rec end
  end
  assert(#kept==4 and counts[collab21]==2 and counts[collab22]==2
    and latest and #latest.gachaDrop==1)
  math.random=rng
  return
end
assert(row(act).poolId==0 and not profile().recruitment)
event(24002021,true)
choose(regular,true)
draw(24001031,true)
draw(24002021,true)
extra(10000131,true)
assert(#records(2)==0 and read(main)==before)
if case=="packed-gacha-collab" then
  assert(info.openList[collab21]==-1 and info.openList[collab22]==-1)
  assert(not info.openList[70060219] and not info.openList[70060220])
  assert(count(normal)==0 and count(limited)==20 and count(opal)==1500)
  local r21, r22 = row(collab21), row(collab22)
  assert(r21.poolId==collab21 and r21.actId==0 and r21.floorMax==70
    and r21.floorCount==0 and not r21.isReach and r21.gachaCount==0)
  assert(r22.poolId==collab22 and r22.actId==0 and r22.floorMax==70
    and r22.floorCount==0 and not r22.isReach and r22.gachaCount==0)
  local p21, p22 = TableData.GetConfig(collab21,"BaseGacha"), TableData.GetConfig(collab22,"BaseGacha")
  assert(p21.main_card_ids[1]==10000199 and p21.content[3]:match("^10000199:") and p21.limit_type==1)
  assert(p22.main_card_ids[1]==10000200 and p22.content[3]:match("^10000200:") and p22.limit_type==1)
  local turns=0
  math.random=function(limit)
    if limit then return 1 end
    turns=turns+1
    return turns==1 and 0 or 0.99
  end
  local lost=draw(24001211)
  assert(lost.poolId==collab21 and lost.poolInfo[1].poolId==collab21
    and lost.poolInfo[1].isReach and lost.poolInfo[1].floorCount==0)
  local off=lost.drops[1].item.itemId
  assert(off~=10000199 and TableData.GetConfig(off,"BaseCard").star==5 and count(limited)==19)
  turns=0
  local won=draw(24001211)
  assert(won.drops[1].item.itemId==10000199 and not won.poolInfo[1].isReach
    and won.poolInfo[1].gachaCount==2 and count(limited)==18)
  math.random=function(limit) if limit then return 1 end return 0.999 end
  local ten=draw(24001222)
  assert(#ten.drops==10 and ten.poolId==collab22 and ten.poolInfo[1].poolId==collab22
    and ten.poolInfo[1].gachaCount==10 and ten.poolInfo[1].floorCount==10
    and not ten.poolInfo[1].isReach and count(limited)==8)
  local high=false
  for _,drop in ipairs(ten.drops) do
    if TableData.GetConfig(drop.item.itemId,"BaseCard").star>=4 then high=true end
  end
  assert(high)
  info=request("GetGachaInfo")
  assert(row(collab21).floorCount==0 and row(collab22).floorCount==10)
  assert(info.totalGachaCount[24001211]==2 and info.totalGachaCount[24001222]==1
    and info.dailyGachaCount[24001211]==2 and info.dailyGachaCount[24001222]==1)
  local merged=records(2)
  assert(#merged==3)
  local collabCounts={}
  for i,rec in ipairs(merged) do
    if i>1 then assert(rec.timestamp<=merged[i-1].timestamp) end
    assert(rec.poolId==collab21 or rec.poolId==collab22)
    collabCounts[rec.poolId]=(collabCounts[rec.poolId] or 0)+1
    assert(#rec.gachaDrop==(rec.poolId==collab22 and 10 or 1))
  end
  assert(collabCounts[collab21]==2 and collabCounts[collab22]==1)
  assert(#records(collab21)==2 and #records(collab22)==1)
  math.random=rng
  return
end
if case=="packed-gacha-fresh" then
  assert(count(normal)==0 and count(limited)==0 and count(opal)==1500)
  draw(24001012,true)
  local seq=Net.msgSequence
  local opening=draw(24001021)
  assert(opening.drops[1].item.itemId==10000153 and opening.drops[1].isNew)
  assert(count(opal)==1200 and opening.poolInfo[1].poolId==regular and opening.poolInfo[1].floorCount==1)
  draw(24001021,false,seq)
  assert(#records(regular)==1 and count(opal)==1200)
  for i=2,5 do
    local nextDraw=draw(24001021)
    assert(#nextDraw.drops==1 and count(opal)==1500-300*i)
    assert(nextDraw.drops[1].item.itemId~=10000153)
  end
  draw(24001021,true)
  assert(#records(regular)==5)
  math.random=rng
  return
end

local initial=#profile().cards
local seq=Net.msgSequence
local ten=draw(24001022)
assert(#ten.drops==10 and count(normal)==23 and count(opal)==1500)
local frozen=read(main)
draw(24001022,false,seq)
assert(read(main)==frozen)
local high, fresh, light=0,0,0
for _,drop in ipairs(ten.drops) do
  local tuple=drop.item
  local card=TableData.GetConfig(tuple.itemId,"BaseCard")
  assert(tuple.tupleType==2 and tuple.count==1)
  if card.star>=4 then high=high+1 end
  if drop.isNew then
    assert(tuple.uid>0)
    fresh=fresh+1
  else
    assert(#drop.changeItem>0)
    for _,item in ipairs(drop.changeItem) do if item.itemId==21000201 then light=light+item.count end end
  end
end
assert(high==1 and light>0 and count(21000201)==light)
assert(#profile().cards==initial+fresh and #added==fresh and #ActorData.GetCardList()==initial+fresh)
for i=1,3 do
  local result=draw(24001012)
  assert(result.totalGachaCount[24001012]==i and result.dailyGachaCount[24001012]==i)
  assert(result.poolInfo[1].gachaCount==i*10)
end
assert(count(normal)==0 and count(opal)==1200)
draw(24001012,true)
assert(choose(selected).poolInfo.poolId==selected)
event(24002471,true)
request("DoActGacha",{actId=act+1,gachaMode=24002021},true)
assert(event(24002021).poolInfo[1].floorCount==1)
local turns=0
math.random=function(limit)
  if limit then return 1 end
  turns=turns+1
  return turns==1 and 0 or 0.99
end
local lost=event(24002021)
local off=lost.drops[1].item.itemId
assert(off~=10000170 and TableData.GetConfig(off,"BaseCard").star==5 and lost.poolInfo[1].isReach)
assert(choose(other).poolInfo.isReach and count(limited)==1)
event(24002021,true)
event(24002472,true)
assert(count(opal)==1200 and count(limited)==1)
math.random=rng
