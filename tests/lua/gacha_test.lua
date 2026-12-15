local case, login, menu, drain, path, read, waiter, windows = ...
local Json = require("StandaloneJson")
local restart = case:find("restart") ~= nil
local main = path .. "profile.json"
local function doc() return Json.decode(read(main)) end
local function logs() return read(path .. "diagnostics/lua.log") end
local function clean()
  local log = logs()
  assert(not log:find("dispatch%-error") and not log:find("encode%-error")
     and not log:find("push%-unknown") and not log:find("refresh%-error")
     and #waiter.waitMsgTable == 0, log)
end
local function flush() drain(); clean() end
local function itemCount(profile, itemId)
  local total = 0
  for _, row in ipairs(profile.items) do
    if row.itemId == itemId then total = total + row.count end
  end
  return total
end
local function poolCount()
  local total = 0
  for id, row in pairs(TableData.GetTable("BaseGacha")) do
    if math.type(id) == "integer" and type(row.gacha_mode) == "table" then total = total + 1 end
  end
  return total
end
local function inPool(poolId, cardId)
  local content = TableData.GetConfig(poolId, "BaseGacha", true).content
  for _, value in pairs(content) do
    for token in tostring(value):gmatch("%d+") do
      if tonumber(token) == cardId then return true end
    end
  end
  return false
end
local info, gacha, records, added
Net.AddListener("GetGachaInfoRsp", function(msg) info = msg end)
Net.AddListener("DoGachaRsp", function(msg) gacha = msg end)
Net.AddListener("GetGachaRecordsRsp", function(msg) records = msg end)
Net.AddListener("CardUpdateNotify", function(msg)
  added = added or {}
  for _, card in ipairs(msg.addCardList or {}) do added[#added+1] = card end
end)
local function request(name, payload)
  local failure
  Net.Send(name, payload, nil, function(code) failure = code end)
  flush()
  return not failure, failure
end
login.OnShowAnimationEnd()
menu.choose()
flush()
assert(ActorMgr.necessaryInfoSuccess, logs())
local pools = poolCount()
assert(pools > 1, "the local seed must expose every configured pool")
local seeded = doc().profile
assert(type(seeded.gacha) == "table" and type(seeded.gacha.pity) == "table",
  "login must create the recruitment state")
if not restart then
  assert(itemCount(seeded, 21100001) == 999999 and itemCount(seeded, 21100004) == 999999,
    "login must grant the local recruitment currency")
end
assert(request("GetGachaInfoReq", {}))
local listed, opened = 0, 0
local seen = {}
for _, pool in ipairs(info.poolList) do
  listed = listed + 1
  seen[pool.poolId] = true
  assert(pool.floorMax == 70 and pool.floorCount >= 0 and pool.floorCount < 70)
  assert(TableData.GetConfig(pool.poolId, "BaseGacha", true), "pool list must only reference configured pools")
end
for _ in pairs(info.openList) do opened = opened + 1 end
assert(listed == pools and opened == pools,
  string.format("every pool must stay open: %d listed, %d opened, %d configured", listed, opened, pools))
assert(seen[24000002] and seen[24000003], "the standard and the first limited pool must both be listed")

local standard, limited = 24000002, 24000003
local standardSingle, standardTen = 24001021, 24001022
local limitedSingle = TableData.GetConfig(limited, "BaseGacha", true).gacha_mode[1]

if not restart then
  local before = #doc().profile.cards
  added = nil
  local ok, failure = request("DoGachaReq", {gachaMode = standardTen})
  assert(ok, tostring(failure))
  assert(gacha and gacha.poolId == standard and #gacha.drops == 10, "a ten pull must return ten drops")
  local fresh, high, starLight = 0, 0, 0
  for _, drop in ipairs(gacha.drops) do
    local tuple = drop.item
    assert(tuple.tupleType == 2 and tuple.count == 1, "card drops use the card tuple type")
    local card = TableData.GetConfig(tuple.itemId, "BaseCard", true)
    assert(card.star >= 1 and card.star <= 5, "every configured star rating can be recruited")
    if card.star >= 4 then high = high + 1 end
    assert(inPool(standard, tuple.itemId), "a drop must come from the selected pool")
    if drop.isNew then
      fresh = fresh + 1
      assert(tuple.uid and tuple.uid > 0, "new cards need an instance uid")
    else
      assert(drop.changeItem and #drop.changeItem > 0, "repeated cards convert into items")
      for _, tuple in ipairs(drop.changeItem) do
        if tuple.itemId == 21000201 then starLight = starLight + tuple.count end
      end
    end
  end
  assert(high > 0, "a ten pull guarantees at least one 4 star or above")
  local after = doc().profile
  assert(#after.cards == before + fresh, "only new cards become card seeds")
  assert(added and #added == fresh, "new cards must be pushed to the client")
  assert(itemCount(after, 21100001) == 999989, "a ten pull costs ten opals")
  assert(itemCount(after, 21000201) == itemCount(seeded, 21000201) + starLight,
    "every repeated card must actually grant its star light")
  assert(after.gacha[tostring(standard)].count == 10 and #after.gacha[tostring(standard)].records == 10)
  assert(gacha.poolInfo[1].poolId == standard and gacha.poolInfo[1].gachaCount == 10)
  assert(gacha.poolInfo[1].floorMax == 70)

  assert(request("DoGachaReq", {gachaMode = limitedSingle}))
  assert(gacha.poolId == limited and #gacha.drops == 1, "the limited banner answers its own mode")
  assert(inPool(limited, gacha.drops[1].item.itemId))
  local afterLimited = doc().profile
  assert(itemCount(afterLimited, 21100004) == 999998, "limited pulls spend the limited ticket")
  assert(afterLimited.gacha[tostring(limited)].count == 1 and #afterLimited.gacha[tostring(limited)].records == 1)

  local frozen = read(main)
  gacha = nil
  request("DoGachaReq", {gachaMode = 1})
  assert(gacha == nil, "an unknown mode must not answer with a drop list")
  assert(read(main) == frozen, "a refused pull must not touch the save")

  assert(request("GetGachaRecordsReq", {poolId = standard}))
  assert(#records.records == 10 and records.records[1].poolId == standard)
  assert(records.records[1].gachaDrop and #records.records[1].gachaDrop >= 1)

  -- Fix the roll to the bottom tier: the pool lists 2星 and 1星 cards in the
  -- same 58% bucket, so such a pull must hand out one of them.
  local realRandom = math.random
  math.random = function(limit) if limit then return limit end return 0.999 end
  local lowOk, lowFailure = request("DoGachaReq", {gachaMode = standardSingle})
  math.random = realRandom
  assert(lowOk, tostring(lowFailure))
  local lowTuple = gacha.drops[1].item
  local lowCard = TableData.GetConfig(lowTuple.itemId, "BaseCard", true)
  assert(lowCard.star <= 2, "the bottom tier recruits 2 and 1 star characters")
  assert(inPool(standard, lowTuple.itemId))
  local afterLow = doc().profile
  assert(afterLow.gacha[tostring(standard)].count == 11)
  assert(itemCount(afterLow, 21100001) == 999988)
else
  local saved = doc().profile
  assert(saved.gacha[tostring(standard)].count == 11 and #saved.gacha[tostring(standard)].records == 11,
    "the standard pool count and records must survive a restart")
  assert(saved.gacha[tostring(limited)].count == 1 and #saved.gacha[tostring(limited)].records == 1)
  assert(#saved.cards > 1, "recruited cards must survive a restart")
  assert(itemCount(saved, 21100001) == 999988 and itemCount(saved, 21100004) == 999998,
    "spent currency must not be granted twice")
  assert(saved.gacha.pity.miss5 == 69 and saved.gacha.pity.miss4 == 9, "the test seeds the pity counters")
  assert(request("GetGachaInfoReq", {}))
  assert(#info.poolList == pools and info.poolList[1].floorCount == 69, "every pool keeps reporting the shared pity")
  assert(request("DoGachaReq", {gachaMode = standardSingle}))
  local drop = gacha.drops[1]
  local card = TableData.GetConfig(drop.item.itemId, "BaseCard", true)
  assert(card.star == 5, "the seventieth pull must be a five star")
  local after = doc().profile
  assert(after.gacha.pity.miss5 == 0 and after.gacha.pity.miss4 == 0, "a five star resets the pity counters")
  assert(after.gacha[tostring(standard)].count == 12)
  assert(itemCount(after, 21100001) == 999987)
end
clean()
