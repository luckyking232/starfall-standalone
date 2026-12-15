-- D415 QA template only. This module is never part of the packed runtime.
local Members = require("StandaloneMembers")
local Items = require("StandaloneItems")
local Badges = require("StandaloneBadges")
local tableOf = TableData.GetTable

local function sorted(rows)
  local ids = {}
  for id in pairs(rows) do ids[#ids+1] = id end
  table.sort(ids)
  return ids
end

-- No model or battle prefab in D415's frozen catalogs. The other six
-- missing outfits belong to two hidden handbook rows, 10000199/10000200.
local missing = {[12002024]=true, [12002034]=true}

local function populateMembers(p, json, allocate, mode)
  local members, handbook = tableOf("BaseCard"), tableOf("BaseCardHandBook")
  local fashions, owned = tableOf("BaseFashion"), {}
  for _, id in ipairs(sorted(members)) do
    local base, entry = members[id], handbook[id]
    local face = fashions[base.fashion_id]
    if entry and entry.show_type == 1 and face and face.card_id == id and face.show_spine and face.spd
        and tableOf("BaseCardQualityUp")[id*1000] and tableOf("BaseCardLevelUp")[base.grow_model_id*1000+1] then
      local card, fresh = Members.acquire(p, id, allocate)
      assert(card, fresh)
      owned[id] = card
      -- Keep a level-one member for long presses and one ready to breach.
      -- Never reset an existing upgrade, skill, selection or reward flag.
      if id == 10000220 and card.quality == 0 and card.level == 1 and card.exp == 0 then
        card.level = tableOf("BaseCardQualityUp")[id*1000].card_level_max
      end
    end
  end
  local count = 0
  for id, row in pairs(fashions) do
    local card = owned[row.card_id]
    if card and row.show_spine and row.spd and not missing[id] then
      local default = members[row.card_id].fashion_id == id
      local key = tostring(id)
      if not default and mode == "all" then
        card.ownFashionIds = card.ownFashionIds or json.decode("{}")
        card.ownFashionIds[key] = card.ownFashionIds[key] or math.max(1, p.actor.createStamp)
      end
      if default or (card.ownFashionIds and card.ownFashionIds[key]) then count=count+1 end
    end
  end
  return count
end

local function stock(p, json, allocate)
  -- Quantities are QA budgets. Keep room for eight energy purchases and
  -- use universal tokens so duplicate members can still yield fragments.
  local wanted = {
    [21000001]=1000000, [21000002]=10000, [21000003]=300000000, [21000004]=500,
    [21010001]=120000000, [21000063]=1000, [21000023]=10000,
    [21070001]=1000, [21070002]=1000, [21070003]=1000,
    [21100001]=5000, [21100004]=5000,
  }
  local function supply(id, amount)
    wanted[id] = math.max(wanted[id] or 0, amount)
  end
  for _, row in pairs(tableOf("BaseShop")) do
    for _, id in ipairs(row.bar_res) do supply(id, 100000) end
  end
  for _, name in ipairs({"BaseCardQualityUp","BaseSkillLevelUp","BaseSealBigLevelUp","BaseSealBigQualityUp"}) do
    for _, row in pairs(tableOf(name)) do
      for _, text in ipairs(row.cost or {}) do
        local id = assert(tonumber(text:match("^1:(%d+):%d+$")), text)
        supply(id, name=="BaseSealBigLevelUp" and 2000000 or 30000)
      end
    end
  end
  for id in pairs(tableOf("BaseSeal")) do supply(id, 20) end
  for _, key in ipairs({70010031,70010041,70010042}) do
    for token in tableOf("BaseFixed")[key].array_value:gmatch("%d+") do
      supply(tonumber(token), key==70010031 and 10000 or 20)
    end
  end
  local attributes, collections = {}, 0
  for _, id in ipairs(p.actor.attrItemIds or {}) do attributes[id] = true end
  local items, badges = tableOf("BaseItem"), tableOf("BaseBadge")
  for id, row in pairs(items) do
    if row.type == 106 or row.type == 116 then
      supply(id, 1)
      collections=collections+1
      if row.type == 116 then attributes[id] = true end
    elseif (row.type==ProtoEnum.ITEM_TYPE.CHOSEN_PACKAGE or row.type==ProtoEnum.ITEM_TYPE.REGULAR_PACKAGE)
        and row.effect_value and row.effect_value:match("^3:") then
      local usable = true
      for text in row.effect_value:gmatch("[^|]+") do
        local badgeId = text:match("^3:(%d+):1$")
        if not badges[tonumber(badgeId)] then usable=false end
      end
      if usable then supply(id, 6) end
    end
  end
  p.actor.attrItemIds = json.array()
  for i, id in ipairs(sorted(attributes)) do p.actor.attrItemIds[i]=id end
  for _, id in ipairs(sorted(wanted)) do
    assert(items[id], "missing D415 item "..id)
    local row = Items.stack(p.items, id)
    local extra = wanted[id] - (row and row.count or 0)
    if extra > 0 then assert(Items.grant(p.items,id,extra,p.actor.uin,allocate)) end
  end
  return collections
end

-- Use the runtime's ordinary grant checks and exclusion logic. Choose the
-- first eligible stat for reproducible QA files without reseeding math.random.
local function firstStat(pool, excluded)
  for _, text in ipairs(pool) do
    local key = text:match("^(%d+):")
    if not excluded[key] then return tonumber(key) end
  end
  error("empty badge attribute pool")
end

return function(p, json, options)
  local mode = options and options.fashions or "all"
  assert(mode=="all" or mode=="default", "invalid roster mode")
  local uid = p._store and p._store.lastUid or 0
  local present = {}
  for _, card in ipairs(p.cards) do uid=math.max(uid,card.cardUid) end
  for _, item in ipairs(p.items) do uid=math.max(uid,item.itemUid) end
  for _, badge in ipairs(p.badges) do
    uid=math.max(uid,badge.badgeUid)
    present[badge.badgeId]=true
  end
  local function allocate()
    assert(uid < math.maxinteger, "QA slot UID exhausted")
    uid=uid+1
    return uid
  end
  local fashions = populateMembers(p,json,allocate,mode)
  local collections = stock(p,json,allocate)
  local badges = tableOf("BaseBadge")
  local rules = {excludeMain=true, select=firstStat}
  for _, id in ipairs(sorted(badges)) do
    if badges[id].star==4 and not present[id] then
      assert(Badges.grant(p,id,1,allocate,json,rules))
    end
  end
  if p._store then p._store.lastUid=uid end
  return {cards=#p.cards, fashions=fashions, badges=#p.badges, items=#p.items,
    collections=collections, lastUid=uid}
end
