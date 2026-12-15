-- Local recruitment: every configured BaseGacha pool stays open in the offline
-- build, so the limited banners and the standard banner share one code path.
--
-- 5星基础 2%：连续 60 抽未出 5星后下一抽提升到 7%，其后每抽再 +5%，第 70 抽
-- 必定 5星，出 5星后概率与累计次数重置。4星基础 10%，连续 9 抽没有 4星及以上
-- 时下一抽强制 4星，从而保证每 10 抽至少一位 4星或 5星角色。3星固定 30%，其余
-- 58% 由 2星及以下角色均分（与客户端概率说明一致）。保底计数在所有卡池间共用，
-- 每个卡池的抽数与招募记录单独保存到 profile.gacha。
local Gacha = {}

local baseFiveStarChance, softPity, softPityChance, softPityStep = 0.02, 60, 0.07, 0.05
local hardPity, baseFourStarChance, tenPullPity = 70, 0.10, 10
local baseThreeStarChance = 0.30
local recordLimit, welcomeGrant = 50, 999999
local upChance = 0.5

-- ProtoEnum belongs to the client globals, which are installed after the
-- packed runtime. Resolve the tuple types on use instead of at load time.
local function tupleType(name, fallback)
  local enum = rawget(_G, "ProtoEnum")
  local types = type(enum) == "table" and enum.TUPLE_TYPE
  return type(types) == "table" and types[name] or fallback
end

local function tupleCard() return tupleType("CARD", 2) end
local function tupleItem() return tupleType("ITEM", 1) end

local function integer(value, minimum)
  return math.type(value) == "integer" and value >= minimum
end

local function pools()
  local config = TableData.GetTable("BaseGacha")
  if type(config) ~= "table" then return {} end
  return config
end

local poolIds
local function openPools()
  if not poolIds then
    local ids = {}
    for id, row in pairs(pools()) do
      if integer(id, 1) and type(row) == "table" and type(row.gacha_mode) == "table" then ids[#ids+1] = id end
    end
    table.sort(ids)
    poolIds = ids
  end
  return poolIds
end

-- profile.gacha holds the shared pity counters plus one state per pool. Keys are
-- pool ids as strings, so the document stays a JSON object after a reload.
function Gacha.state(profile)
  local stored = profile.gacha
  if type(stored) ~= "table" then stored = {}; profile.gacha = stored end
  local pity = stored.pity
  if type(pity) ~= "table" then pity = {}; stored.pity = pity end
  if not integer(pity.miss5, 0) then pity.miss5 = 0 end
  if not integer(pity.miss4, 0) then pity.miss4 = 0 end
  return stored, pity
end

local function poolState(profile, poolId)
  local stored = Gacha.state(profile)
  local key = tostring(poolId)
  local state = stored[key]
  if type(state) ~= "table" then state = {}; stored[key] = state end
  if not integer(state.count, 0) then state.count = 0 end
  if not integer(state.index, 0) then state.index = 0 end
  if type(state.records) ~= "table" then state.records = {} end
  return state
end

-- A pool stores its cards as token strings inside content. Card ids live in the
-- 10000000 range; the other tokens are banner words and artwork references.
local bucketCache = {}
local function poolBuckets(poolId)
  local cached = bucketCache[poolId]
  if cached then return cached end
  local config = pools()[poolId] or {}
  local result, seen = {stars = {}, up = {}}, {}
  local function collect(text)
    if type(text) ~= "string" then return end
    for token in text:gmatch("%d+") do
      local cardId = math.tointeger(tonumber(token))
      if cardId and cardId >= 10000000 and cardId < 11000000 and not seen[cardId] then
        seen[cardId] = true
        local loaded, card = pcall(TableData.GetConfig, cardId, "BaseCard", true)
        if loaded and type(card) == "table" then
          local star = integer(card.star, 1) and card.star or 3
          local bucket = result.stars[star]
          if not bucket then bucket = {}; result.stars[star] = bucket end
          bucket[#bucket+1] = cardId
        end
      end
    end
  end
  local content = config.content
  if type(content) == "table" then
    for _, value in pairs(content) do collect(value) end
  elseif type(content) == "string" then
    collect(content)
  end
  for _, cardId in ipairs(config.main_card_ids or {}) do
    if seen[cardId] then result.up[#result.up+1] = cardId end
  end
  bucketCache[poolId] = result
  return result
end

local function fiveStarChance(miss5)
  if miss5 >= hardPity - 1 then return 1.0 end
  if miss5 >= softPity then return softPityChance + softPityStep * (miss5 - softPity) end
  return baseFiveStarChance
end

local function rollStar(pity)
  local roll = math.random()
  local chance = fiveStarChance(pity.miss5)
  if roll < chance then return 5 end
  if pity.miss4 >= tenPullPity - 1 or roll < chance + baseFourStarChance then return 4 end
  -- 3星固定 30%，最后 58% 属于「2星及以下」这一档。
  if roll < chance + baseFourStarChance + baseThreeStarChance then return 3 end
  return 2
end

-- `star == 2` is the shared bottom tier: the pool lists 2星 and 1星 cards in one
-- bucket, so both are drawn uniformly from it.
local function pickCard(buckets, star)
  local function bucket(candidate)
    local value = buckets.stars[candidate]
    if type(value) == "table" and #value > 0 then return value end
  end
  local chosen
  if star == 2 then
    local low = {}
    for _, candidate in ipairs({2, 1}) do
      for _, cardId in ipairs(bucket(candidate) or {}) do low[#low+1] = cardId end
    end
    if #low > 0 then chosen = low end
  else
    chosen = bucket(star)
  end
  if not chosen then
    for offset = 1, 4 do
      chosen = bucket(star + offset) or bucket(star - offset)
      if chosen then break end
    end
  end
  if not chosen then return nil end
  -- Limited banners keep the featured character weighed at half of the 5星 rate.
  if star == 5 and #buckets.up > 0 and math.random() < upChance then
    local featured = buckets.up[math.random(#buckets.up)]
    for _, cardId in ipairs(chosen) do
      if cardId == featured then return featured end
    end
  end
  return chosen[math.random(#chosen)]
end

local function modeConfig(modeId)
  local modes = TableData.GetTable("BaseGachaMode")
  if type(modes) ~= "table" then return nil end
  return modes[modeId]
end

local function poolOfMode(modeId)
  for _, poolId in ipairs(openPools()) do
    for _, value in pairs(pools()[poolId].gacha_mode) do
      if value == modeId then return poolId end
    end
  end
end

local function parseCost(cost)
  if type(cost) ~= "table" or #cost == 0 then return nil end
  local tuples = {}
  for index, text in ipairs(cost) do
    local itemId, count = tostring(text):match("^1:(%d+):(%d+)$")
    if not itemId then return nil end
    itemId, count = math.tointeger(tonumber(itemId)), math.tointeger(tonumber(count))
    if not itemId or not count then return nil end
    tuples[index] = {tupleType=tupleItem(), itemId=itemId, count=count}
  end
  return tuples
end

-- Repeated pulls are converted with the card's own change_item list; a card at
-- grade_max uses change_item_full instead, exactly like the online server.
local function dupeGrants(cardId, seed)
  local loaded, card = pcall(TableData.GetConfig, cardId, "BaseCard", true)
  if not loaded or type(card) ~= "table" then return nil end
  local texts = card.change_item
  if integer(card.grade_max, 1) and integer(seed.grade, 0) and seed.grade >= card.grade_max then
    texts = card.change_item_full or texts
  end
  local grants = {}
  for _, text in ipairs(texts or {}) do
    local itemId, count = tostring(text):match("^1:(%d+):(%d+)$")
    if itemId then
      itemId, count = math.tointeger(tonumber(itemId)), math.tointeger(tonumber(count))
      if itemId and count and count > 0 then
        grants[#grants+1] = {tupleType=tupleItem(), itemId=itemId, count=count}
      end
    end
  end
  if #grants == 0 then return nil end
  return grants
end

local function poolShow(profile, poolId)
  local _, pity = Gacha.state(profile)
  return {poolId=poolId, gachaCount=poolState(profile, poolId).count, floorMax=hardPity,
    floorCount=pity.miss5, isReach=pity.miss5 >= hardPity - 1}
end

-- Unlimited pools report -1, the value the client renders as "no end date".
local function openList()
  local list = {}
  for _, poolId in ipairs(openPools()) do list[poolId] = -1 end
  return list
end

-- Draws one batch inside the caller's transaction. New cards become seeds in
-- draft.cards; repeated cards are converted into their change_item rewards.
local function draw(draft, poolId, pulls, shared, allocate, now)
  local _, pity = Gacha.state(draft)
  local state = poolState(draft, poolId)
  local buckets = poolBuckets(poolId)
  local owned, drops = {}, {}
  for _, seed in ipairs(draft.cards) do owned[seed.cardId] = seed end
  for _ = 1, pulls do
    local star = rollStar(pity)
    local cardId = pickCard(buckets, star)
    if not cardId then return nil, "INVALID_GACHA" end
    local tuple = {tupleType=tupleCard(), itemId=cardId, count=1}
    local drop = {item=tuple}
    local seed = owned[cardId]
    if seed then
      drop.isNew = false
      local grants = dupeGrants(cardId, seed)
      if grants then
        local batch, code = shared.wallet.apply(draft, {}, grants, shared, allocate, now)
        if not batch then return nil, code end
        local change, failure = shared.wallet.rewardTuples(batch)
        if not change then return nil, failure or "INVALID_ITEM" end
        drop.changeItem = change
      end
    else
      local uid = allocate()
      if not integer(uid, 1) then return nil, "ITEM_UID_EXHAUSTED" end
      seed = {cardUid=uid, cardId=cardId, level=1, grade=0, quality=0, exp=0, focus=false}
      draft.cards[#draft.cards+1] = seed
      owned[cardId] = seed
      tuple.uid = uid
      drop.isNew = true
    end
    drops[#drops+1] = drop
    if star >= 5 then pity.miss5 = 0 else pity.miss5 = pity.miss5 + 1 end
    if star >= 4 then pity.miss4 = 0 else pity.miss4 = pity.miss4 + 1 end
  end
  -- 招募记录按单抽保存，保留每池最近 recordLimit 条。
  for _, drop in ipairs(drops) do
    state.index = state.index + 1
    local record = {poolId=poolId, gachaDrop={drop.item}, timestamp=now, uin=draft.actor.uin,
      index=state.index, recordId=state.index}
    for _, item in ipairs(drop.changeItem or {}) do record.gachaDrop[#record.gachaDrop+1] = item end
    state.records[#state.records+1] = record
    while #state.records > recordLimit do table.remove(state.records, 1) end
  end
  state.count = state.count + pulls
  return drops
end

-- One-time local welcome: the ticket kinds used by the configured gacha modes
-- are granted so every banner can be tried without an online shop.
function Gacha.migrate(profile, shared)
  if type(profile.gacha) == "table" then return false end
  if type(profile.items) ~= "table" or not shared or not shared.items then return false end
  Gacha.state(profile)
  local uin = profile.actor and profile.actor.uin
  local nextUid = 1
  for _, row in ipairs(profile.items) do
    local uid = row.itemUid or row[1]
    if math.type(uid) == "integer" and uid >= nextUid then nextUid = uid + 1 end
  end
  local function allocate()
    local uid = nextUid
    nextUid = nextUid + 1
    return uid
  end
  local granted = {}
  for _, mode in pairs(TableData.GetTable("BaseGachaMode") or {}) do
    for _, text in ipairs(mode.cost or {}) do
      local itemId = tonumber(tostring(text):match("^1:(%d+):%d+$"))
      if itemId and not granted[itemId] and TableData.GetConfig(itemId, "BaseItem", true) then
        granted[itemId] = true
        shared.items.grant(profile.items, itemId, welcomeGrant, uin, allocate)
      end
    end
  end
  return true
end

function Gacha.valid(profile, json)
  local stored = profile.gacha
  if stored == nil then return true end
  if not json.isObject(stored) then return false end
  local pity = stored.pity
  if pity ~= nil and (not json.isObject(pity) or not integer(pity.miss5, 0)
      or not integer(pity.miss4, 0)) then return false end
  for key, state in pairs(stored) do
    if key ~= "pity" then
      if type(key) ~= "string" or not key:match("^%d+$") or not json.isObject(state)
          or not integer(state.count, 0) or not integer(state.index, 0) then return false end
      local records = state.records
      if records ~= nil then
        if type(records) ~= "table" then return false end
        local total = 0
        for index, record in pairs(records) do
          if not integer(index, 1) or type(record) ~= "table" then return false end
          total = total + 1
        end
        if total ~= #records then return false end
      end
    end
  end
  return true
end

function Gacha.bind(replies, profile, write, json, shared)
  replies.GetGachaInfoReq = function()
    local result = {openList=openList(), poolList={}, dailyGachaCount={}, totalGachaCount={}, dailyFreeCount={}}
    for _, poolId in ipairs(openPools()) do result.poolList[#result.poolList+1] = poolShow(profile, poolId) end
    return result
  end
  replies.GetGachaRecordsReq = function(request)
    local records = {}
    local poolId = math.tointeger(tonumber(request.poolId or 0))
    if poolId then
      local state = poolState(profile, poolId)
      for index = #state.records, 1, -1 do records[#records+1] = state.records[index] end
    end
    return {records=records}
  end
  write("DoGachaReq", function(draft, request, session, allocate, now)
    local modeId = math.tointeger(tonumber(request.gachaMode or 0))
    if not modeId then return nil, "INVALID_GACHA" end
    local mode = modeConfig(modeId)
    local poolId = poolOfMode(modeId)
    if type(mode) ~= "table" or not poolId then return nil, "INVALID_GACHA" end
    local pulls = mode.gacha_time
    if not integer(pulls, 1) or pulls > 10 then return nil, "INVALID_GACHA" end
    local costs = parseCost(mode.cost)
    if not costs then return nil, "INVALID_GACHA" end
    local paid, code = shared.wallet.apply(draft, costs, {}, shared, allocate, now)
    if not paid then return nil, code end
    local drops, reason = draw(draft, poolId, pulls, shared, allocate, now)
    if not drops then return nil, reason end
    return {drops=drops, poolInfo={poolShow(draft, poolId)}, poolId=poolId}
  end, nil, function(result)
    -- Receipts are stored as JSON, where map keys are strings. The open list is
    -- rebuilt here so the encoded response keeps the integer pool ids.
    if type(result) ~= "table" then return result end
    result.openList = openList()
    return result
  end)
end

return Gacha
