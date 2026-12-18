-- Fulfil configured goods inside the caller's slot transaction. Never accept
-- prices or reward lists from the purchase request. A failed draft is discarded.
local Rewards = {}

local function positive(n)
  return math.type(n) == "integer" and n > 0
end

local function config(name, id)
  if positive(id) then return TableData.GetConfig(id, name, true) end
end

function Rewards.valid(profile, json)
  if profile.unboundFashions == nil then return true end
  if not json.isObject(profile.unboundFashions) then return false end
  for key, stamp in pairs(profile.unboundFashions) do
    local id = tonumber(key)
    if not positive(id) or tostring(id) ~= key or not positive(stamp) then return false end
  end
  return true
end

local function owner(profile, id)
  local f = config("BaseFashion", id)
  if f then
    for _, card in ipairs(profile.cards) do
      if card.cardId == f.card_id then return card end
    end
  end
end

function Rewards.ownsFashion(profile, id)
  local key = tostring(id)
  if profile.unboundFashions and profile.unboundFashions[key] then return true end
  local card = owner(profile, id)
  if not card then return false end
  return config("BaseCard", card.cardId).fashion_id == id
    or (card.ownFashionIds and card.ownFashionIds[key] ~= nil) or false
end

local function unlockFashion(draft, id, now)
  local f = config("BaseFashion", id)
  if not f or not config("BaseCard", f.card_id) or not positive(now) then return nil, "INVALID_FASHION" end
  if Rewards.ownsFashion(draft, id) then return nil, "FASHION_OWNED" end
  local card = owner(draft, id)
  -- An outfit may be bought before recruiting the member. Never mint a
  -- member here. Members.acquire moves these timestamps when they join.
  local target, field = card or draft, card and "ownFashionIds" or "unboundFashions"
  target[field] = target[field] or {}
  target[field][tostring(id)] = now
  return true
end

local function item(spec)
  local id, n = spec:match("^1:(%d+):(%d+)$")
  id, n = tonumber(id), tonumber(n)
  if config("BaseItem", id) and positive(n) then
    return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=id, count=n}
  end
end

function Rewards.fashionProduct(id)
  local row = config("BaseFashion", id)
  if not row or not row.buy_sort then return end
  if row.shop_type == 1 then
    if row.cost and #row.cost == 1 and item(row.cost[1]) then return row end
  elseif row.shop_type == 2 or row.shop_type == 3 then
    local product = config("BasePayProduct", row.product_id)
    if product and product.type == 11 and product.rewards and product.rewards[1] == "4:"..id..":1" then
      return row
    end
  end
end

-- ShopTokensTipsWindow checks the current grade and the dedicated fragment
-- balance against grade_max. Count fragments already staged in this batch.
local function grantMember(draft, id, shared, allocate, now, items, goods)
  local card, fresh = shared.members.acquire(draft, id, allocate)
  if not card then return nil, fresh end
  if fresh then
    if not positive(card.cardUid) then return nil, "COUNTER_EXHAUSTED" end
    goods[#goods+1] = {tupleType=ProtoEnum.TUPLE_TYPE.CARD,itemId=id,uid=card.cardUid,count=1}
    return true
  end
  local base = config("BaseCard", id)
  if not base or not base.convert_item then return nil, "INVALID_MEMBER" end
  local owned = shared.items.count(draft.items, base.convert_item, now)
  for _, grant in ipairs(items) do
    if grant.itemId == base.convert_item then owned = owned + grant.count end
  end
  local full = card.grade >= base.grade_max or owned >= base.grade_max
  local specs = full and base.change_item_full or base.change_item
  if not specs or #specs == 0 then return nil, "INVALID_MEMBER" end
  for _, spec in ipairs(specs) do
    local grant = item(spec)
    if not grant then return nil, "INVALID_ITEM" end
    items[#items+1] = grant
  end
  return true
end

function Rewards.apply(draft, costs, grants, shared, allocate, now)
  local types, goods, items = ProtoEnum.TUPLE_TYPE, shared.json.array(), {}
  local size = 0
  for index in pairs(grants) do
    if not positive(index) or index > #grants then return nil, "INVALID_ITEM" end
    size = size + 1
  end
  if size ~= #grants or size == 0 then return nil, "INVALID_ITEM" end
  for _, grant in ipairs(grants) do
    local kind, id, n = grant.tupleType, grant.itemId, grant.count
    if not positive(id) or not positive(n) then return nil, "INVALID_ITEM" end
    if kind == types.ITEM then
      items[#items+1] = grant
    elseif kind == types.CARD and n == 1 then
      local ok, reason = grantMember(draft, id, shared, allocate, now, items, goods)
      if not ok then return nil, reason end
    elseif kind == types.BADGE then
      local added, reason
      if grant.localForge then
        added, reason = shared.mail.workshop.forge(draft, id, n, allocate, shared.json, grant.localForge)
      else
        added, reason = shared.badges.grant(draft, id, n, allocate, shared.json, shared.badgeRules)
      end
      if not added then return nil, reason end
      for _, row in ipairs(added) do
        goods[#goods+1] = {tupleType=kind, itemId=id, uid=row.badgeUid, count=1}
      end
    elseif n == 1 and (kind == types.T_FASHION or kind == types.CG or kind == types.BGM
        or kind == types.STORY_MONSTER) then
      local ok, reason
      if kind == types.T_FASHION then ok, reason = unlockFashion(draft, id, now)
      else ok, reason = shared.story.unlock(draft, kind, id) end
      if not ok then return nil, reason end
      goods[#goods+1] = {tupleType=kind, itemId=id, count=1}
    else
      return nil, "INVALID_ITEM"
    end
  end
  if #items > 0 or next(costs) then
    local batch, code = shared.wallet.apply(draft, costs, items, shared, allocate, now)
    if not batch then return nil, code end
    local tuples, reason = shared.wallet.rewardTuples(batch)
    if not tuples then return nil, reason end
    for _, tuple in ipairs(tuples) do goods[#goods+1] = tuple end
  end
  return goods
end

function Rewards.append(rows,output)
  output=output or {}
  for _,spec in ipairs(rows or {}) do
    local kind,id,n=spec:match("^(%d+):(%d+):(%d+)$")
    output[#output+1]={tupleType=tonumber(kind),itemId=tonumber(id),count=tonumber(n)}
  end
  return output
end

-- Team XP belongs to the actor only for explicit progression rewards.
-- Keep unrelated inventory stacks (e.g. development mail) untouched.
local XP = 21000005
function Rewards.applyTeam(p,costs,specs,shared,allocate,now)
  local grants,amount={},0
  for _,r in ipairs(specs) do
    if r.tupleType==ProtoEnum.TUPLE_TYPE.ITEM and r.itemId==XP then amount=amount+r.count
    else grants[#grants+1]=r end
  end
  local actor=p.actor
  if amount>0 then
    local exp=actor.exp+amount
    while actor.level<60 do
      local level=config("BasePlayerLevelUp",actor.level)
      if exp<level.next_exp then break end
      exp=exp-level.next_exp
      actor.level=actor.level+1
      Rewards.append(level.reward,grants)
    end
    actor.exp=actor.level==60 and 0 or exp
  end
  local items,reason
  if amount>0 and #grants==0 and not next(costs) then
    items=shared.json.array()
  else
    items,reason=Rewards.apply(p,costs,grants,shared,allocate,now)
  end
  if not items then return nil,reason end
  if amount>0 then
    items[#items+1]={tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=XP,count=amount}
  end
  return items
end

function Rewards.bind(replies, profile, write, json, shared)
  write("ExchangeCardFragmentReq",function(draft,req,_,allocate,now)
    local source=config("BaseItem",req.itemId)
    local target=config("BaseItem",req.targetItemId)
    if not source or source.type~=103 or not target or target.type~=104 or not positive(req.count) then
      return nil,"INVALID_GROWTH"
    end
    local card=config("BaseCard",tonumber(target.effect_value:match("^%d+")))
    if not card or card.convert_item~=target.id or not ("|"..source.effect_value.."|"):find("|"..card.star.."|",1,true) then
      return nil,"INVALID_GROWTH"
    end
    local function stack(id) return {tupleType=ProtoEnum.TUPLE_TYPE.ITEM,itemId=id,count=req.count} end
    local result,reason=Rewards.apply(draft,{stack(source.id)},{stack(target.id)},shared,allocate,now)
    if not result then return nil,reason end
    return {item=result[1]}
  end)
  write("FashionBuyReq", function(draft, request, _, allocate, now)
    local row = Rewards.fashionProduct(request.buyFashionId)
    if not row or row.shop_type ~= 1 or draft.actor.level < config("BaseFeature",10107).level then
      return nil, "SHOP_CLOSED"
    end
    local grants = {{tupleType=ProtoEnum.TUPLE_TYPE.T_FASHION, itemId=row.id, count=1}}
    local goods, reason = Rewards.apply(draft, {item(row.cost[1])}, grants, shared, allocate, now)
    if not goods then return nil, reason end
    return {buyFashionId=row.id}
  end)
end

return Rewards
