package.path = "runtime/?.lua;.local/reference/?.lua;" .. package.path
local json = require("StandaloneJson")
local full, default = table.unpack(json.decode(io.read("a")))
Proto, TableData = require("Proto"), require("TableData")
local pb, protoc = dofile("tests/lua/music_host_pb.lua")(require("Protoc").new())
protoc:load(Proto.Schema)
pb.option("use_default_values")
function Split(value, separator)
  local result = {}
  for part in value:gmatch("[^"..separator.."]+") do result[#result+1]=part end
  return result
end
function MergeTable(out, other)
  for k,v in pairs(other) do
    if out[k] then
      out[k].value, out[k].valuePer = out[k].value+v.value, out[k].valuePer+v.valuePer
    else out[k]=v end
  end
end
function SimpleCopy(t)
  local result = {}
  for k,v in pairs(t) do result[k]=v end
  return result
end
GetAddAttrList = dofile("tests/lua/host_attributes.lua")
require("CardData")
local Growth, Story = require("StandaloneGrowth"), require("StandaloneStory")
local Passport, Purchase = require("StandalonePassport"), require("StandalonePurchase")
local shared = {json=json, badges=require("StandaloneBadges"), seals=require("StandaloneSeals"),
  wallet=require("StandaloneWallet"),items=require("StandaloneItems"), clock=require("StandaloneClock").new(),
  story=Story, growth=Growth, passport=Passport, rewards=require("StandaloneRewards")}
Passport.install(nil,shared)
local populate = dofile("tools/progress_roster.lua")
local function copy(source) return json.decode(json.encode(source)) end
local function balance(p,id) return shared.items.count(p.items,id) end
local function verify(p, mode)
  local before = json.encode(p)
  populate(p,json,{fashions=mode})
  assert(before == json.encode(p), "repeated QA generation changed slot")
  local ids, cards = {}, {}
  local function reserve(uid)
    assert(uid>0 and uid<=p._store.lastUid and not ids[uid])
    ids[uid]=true
  end
  for _, row in ipairs(p.cards) do
    reserve(row.cardUid)
    cards[row.cardId]=row
    assert(row.level==(row.cardId==10000220 and 30 or 1))
    assert(row.quality==0 and row.grade==0 and not row.handBookReward)
    if mode=="default" then assert(not row.ownFashionIds) end
  end
  assert(#p.cards==107 and cards[10000154] and not cards[10000199] and not cards[10000200])
  local file = assert(io.open("tools/gacha_pools_extracted.json","rb"))
  local gacha = json.decode(file:read("a"))
  file:close()
  for id in pairs(gacha.BaseCardStar) do
    assert(cards[tonumber(id)] or id=="10000199" or id=="10000200")
  end
  for _, row in ipairs(gacha.BaseGachaMode) do
    for _, cost in ipairs(row.cost) do assert(balance(p,tonumber(cost:match("^1:(%d+):")))>100) end
  end
  assert(not p.purchase and not p.passport and not p.shop and p.actor.activeHandBookGrowId==0)
  for _, row in ipairs(p.badges) do reserve(row.badgeUid) end
  assert(#p.badges==36 and #p.badges<TableData.GetConfig(70010032,"BaseFixed").int_value)
  for _, row in ipairs(p.items) do
    reserve(row.itemUid)
    assert(row.count>0 and row.count<0x7fffffff and TableData.GetConfig(row.itemId,"BaseItem"))
  end
  for id in pairs(TableData.GetTable("BaseSeal")) do assert(balance(p,id)>=2) end
  for _, row in pairs(TableData.GetTable("BaseShopPool")) do
    if row.sell_price then
      local id, cost = row.sell_price:match("^1:(%d+):(%d+)$")
      assert(balance(p,tonumber(id))>=tonumber(cost),row.sell_price)
    end
  end
  assert(#p.actor.attrItemIds==5)
  for id,row in pairs(TableData.GetTable("BaseItem")) do
    if row.type==106 or row.type==116 then assert(balance(p,id)==1) end
  end
end
verify(full,"all")
verify(default,"default")
local started = os.clock()
local cards, outfits = Growth.project(full,shared)
local warm = os.clock()
for _=1,5 do Growth.project(full,shared) end
local elapsed = os.clock()-warm
local packet = pb.encode("GetAllCardsRsp",{cardList=cards,syncKey=1})
local models=json.array()
for _, row in ipairs(pb.decode("GetAllCardsRsp",packet).cardList) do
  assert(row.power>0 and row.attributes[ProtoEnum.ATTR_ID.MAX_HP]>0)
  for id in pairs(row.ownFashionIds) do
    local cfg=assert(TableData.GetConfig(id,"BaseFashion"))
    assert(outfits[id] and cfg.card_id==row.cardId)
    models[#models+1]={cfg.show_spine,cfg.spd}
  end
end
assert(#cards==107 and #models==308 and not outfits[12002024] and not outfits[12002034])
assert(#Growth.project(default,shared)==107)
local control=copy(full)
control.actor.attrItemIds=json.array()
local _, regular = Growth.card(control,10000221,shared)
local _, boosted = Growth.card(full,10000221,shared)
assert(boosted[40000103]==regular[40000103]+20)

-- A fresh QA inventory leaves real actions to exercise with normal costs.
local draft, uid = copy(full), full._store.lastUid
local function allocate() uid=uid+1; return uid end
local now = Passport.replayFrom
local actions={}
local function write(name, apply)
  actions[name]=function(request) return assert(apply(draft,request,nil,allocate,now)) end
end
Growth.bind({},draft,write,json,shared)
Story.bind({},draft,write,json,shared)
local exp=shared.items.stack(draft.items,21010001)
local card=TableData.GetConfig(10000104,"BaseCard")
local need=TableData.GetConfig(card.grow_cost_model_id*1000+1,"BaseCardLevelUpCost").next_exp
actions.LevelupCardReq({cardId=10000104,itemUid2Count={[exp.itemUid]=need}})
assert(Growth.card(draft,10000104,shared).level==2)
actions.QualityUpCardReq({cardId=10000220})
assert(Growth.card(draft,10000220,shared).quality==1)
actions.MultiGradeUpCardReq({cardId=10000101})
assert(actions.ActivateHandBookGrowReq({handBookGrowId=24040101}).handBookGrowId==24040101)
assert(actions.FetchHandBookRewardReq({}).rewards[1].count==107*20)
actions.ClickStoryEventReportReq({eventIds={21150001,21151001}})
assert(#draft.clickedStoryEventId==2)
assert(#Growth.project(draft,shared)==107)

-- All outfits are already owned. Test both paths in each local replay period.
local straight, upgrade = copy(full),copy(full)
for i=0,27 do
  now=Passport.replayFrom+i*Passport.periodDays*86400
  local products={}
  for id,row in pairs(TableData.GetTable("BasePayProduct")) do
    if row.passport_id and Passport.isActive(row.passport_id,full,now) then products[row.type]=id end
  end
  local function purchase(p,kind)
    local result=assert(Purchase.buy(p,assert(products[kind]),shared,allocate,now))
    assert(#result.reward>0)
    for _, grant in ipairs(result.reward) do assert(grant.tupleType~=ProtoEnum.TUPLE_TYPE.T_FASHION) end
    assert(p.passport.level==(kind==4 and 0 or 10))
  end
  purchase(straight,6)
  purchase(upgrade,4)
  purchase(upgrade,7)
end
assert(json.encode(straight.cards)==json.encode(full.cards) and json.encode(upgrade.cards)==json.encode(full.cards))
io.write(json.encode({models=models,profileBytes=#json.encode(full),cardPacketBytes=#packet,
  coldMs=(warm-started)*1000, meanMs=elapsed*200}))
