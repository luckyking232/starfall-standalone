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
  assert(count==107 and roster["10000154"],count)
  assert(TableData.GetConfig(up,"BaseCard").star==5)
  for i, mode in ipairs(pool.gacha_mode) do
    assert(TableData.GetConfig(mode,"BaseGachaMode").gacha_time==({1,10})[i])
    assert(TableData.GetConfig(pool.bottom_pool[i],"BaseGachaBottomPool").bottom_num==({70,10})[i])
  end
  assert(TableData.GetConfig(pool.bottom_up,"BaseGachaBottomUp").bottom_type==201)
  n=n+1
end
assert(n==55 and TableData.GetConfig(regular,"BaseGacha").content[3]:match("^10000227:10000224:"))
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
  assert(#info.poolList==5 and not info.openList[beginner] and row(act).poolId==other)
  assert(row(act).isReach==false and row(act).floorCount==0 and row(regular).floorCount==10)
  assert(#records(2)==3 and #records(regular)==1)
  extra(10000131,true)
  draw(24001012,true)
  math.random=rng
  return
end
assert(info.openList[beginner]==-1 and #info.poolList==6)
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
assert(row(act).poolId==0 and not profile().recruitment)
event(24002021,true)
choose(regular,true)
draw(24001031,true)
draw(24002021,true)
extra(10000131,true)
assert(#records(2)==0 and read(main)==before)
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
