-- One UseItemReq route for the two exchange windows and D415's bag.
-- Only the stack UID, quantity and one-based selection come from the client.
local Packages = {}
local maxCount = 0x7fffffff

local function positive(n)
  return math.type(n)=="integer" and n>0
end

local function entry(spec)
  if type(spec)~="string" then return end
  local kind,id,n=spec:match("^(%d+):(%d+):(%d+)$")
  kind,id,n=tonumber(kind),tonumber(id),tonumber(n)
  if not positive(id) or not positive(n) or n>maxCount then return end
  local types=ProtoEnum.TUPLE_TYPE
  if kind==types.ITEM then
    if not TableData.GetConfig(id,"BaseItem",true) then return end
  elseif kind==types.CARD then
    if n~=1 or not TableData.GetConfig(id,"BaseCard",true) then return end
  else return end
  return {tupleType=kind,itemId=id,count=n}
end

local function choose(base,raw)
  local index=type(raw)=="string" and tonumber(raw)
  if not positive(index) or tostring(index)~=raw then return end
  local options={}
  if base.type==ProtoEnum.ITEM_TYPE.PROFESSION_PACKAGE then
    -- ItemTipsWindow.GetBreachGiftItemData splits professions first.
    for group in (base.effect_value.."&"):gmatch("([^&]*)&") do
      local items={}
      for spec in (group.."|"):gmatch("([^|]*)|") do
        local reward=entry(spec)
        if not reward or reward.tupleType~=ProtoEnum.TUPLE_TYPE.ITEM then return end
        items[#items+1]=reward
      end
      options[#options+1]=items
    end
  else
    -- The card picker sorts unowned entries ahead of owned ones but sends
    -- the original view_item index. Reject any preview/config mismatch.
    if not base.view_item or table.concat(base.view_item,"|")~=base.effect_value then return end
    for i,spec in ipairs(base.view_item) do
      local reward=entry(spec)
      if not reward or reward.itemId==base.id then return end
      options[i]={reward}
    end
  end
  return options[index]
end

local function addItem(draft,grant,grants,shared,now)
  local base=TableData.GetConfig(grant.itemId,"BaseItem")
  if base.type~=ProtoEnum.ITEM_TYPE.SAME_NAME_CARD then
    grants[#grants+1]=grant
    return true
  end
  -- ItemTipsWindow.SelectItem compares inventory to the remaining awakenings.
  -- In a batch, keep just the missing tokens and convert only the excess.
  if type(base.effect_value)~="string" then return nil,"INVALID_ITEM" end
  local card,spec=base.effect_value:match("^(%d+)|([^|]+)$")
  local id=tonumber(card)
  local config=id and TableData.GetConfig(id,"BaseCard",true)
  local exchange=entry(spec)
  if not config or config.convert_item~=grant.itemId or not exchange
      or exchange.tupleType~=ProtoEnum.TUPLE_TYPE.ITEM then return nil,"INVALID_ITEM" end
  local grade=0
  for _,row in ipairs(draft.cards) do if row.cardId==id then grade=row.grade; break end end
  local owned=shared.items.count(draft.items,grant.itemId,now)
  local keep=math.min(grant.count,math.max(0,config.grade_max-grade-owned))
  local extra=grant.count-keep
  if keep>0 then
    grant.count=keep
    grants[#grants+1]=grant
  end
  if extra>0 then
    if extra>maxCount//exchange.count then return nil,"ITEM_OVERFLOW" end
    exchange.count=extra*exchange.count
    grants[#grants+1]=exchange
  end
  return true
end

-- D415 text 89090101 promises a random level-one seal. Its view_item
-- shows four levels of a single seal, so draw from actual level-one rows.
local function firstLevelSeals()
  local pool={}
  for _,seal in pairs(TableData.GetTable("BaseSeal")) do
    if seal.level==1 then pool[#pool+1]="1:"..seal.id..":1" end
  end
  table.sort(pool)
  return pool
end

-- D415 exposes previews without drop weights. Sample each unit uniformly.
local function openPool(draft,row,base,request,shared,allocate,now,json)
  local n,params=request.count,request.params
  if params~=nil and params~="" and params~="nil" then return nil,"INVALID_ITEM" end
  if n>row.count then return nil,"ITEM_NOT_ENOUGH" end
  local unit=1
  if base.type==ProtoEnum.ITEM_TYPE.FIX_COUNT_PACKAGE then
    unit=tonumber(base.effect_value:match("^(%d+)|%d+$"))
    if not positive(unit) or n%unit~=0 then return nil,"INVALID_ITEM" end
  end
  local specs=base.view_item
  if base.id==21090101 then specs=firstLevelSeals() end
  if base.id==21070004 and unit==60 then specs={"1:21070003:1"} end
  if type(specs)~="table" or #specs==0 then return nil,"PACKAGE_DROP_UNKNOWN" end
  local pool={}
  for i,spec in ipairs(specs) do
    local v=entry(spec)
    if not v or v.itemId==row.itemId then return nil,"INVALID_ITEM" end
    pool[i]=v
  end
  local rolls=n//unit
  local types=ProtoEnum.TUPLE_TYPE
  local cost={tupleType=types.ITEM,itemId=row.itemId,count=n,uid=row.itemUid}
  local drops=json.array()
  if pool[1].tupleType==types.CARD then
    -- Preserve each draw and its own duplicate conversion. All calls are on
    -- the same transaction draft; a failed grant rolls back the whole batch.
    if rolls>1000 then return nil,"ITEM_OVERFLOW" end
    for i=1,rolls do
      local v=pool[math.random(#pool)]
      if v.tupleType~=types.CARD then return nil,"INVALID_ITEM" end
      local goods,reason=shared.rewards.apply(draft,i==1 and {cost} or {},{v},shared,allocate,now)
      if not goods then return nil,reason end
      local fresh=goods[1].tupleType==types.CARD
      drops[i]={item=fresh and goods[1] or v,isNew=fresh,changeItem=fresh and json.array() or goods}
    end
  else
    local grants,counts={},{}
    if #pool==1 then counts[1]=rolls
    else
      if rolls>100000 then return nil,"ITEM_OVERFLOW" end
      for i=1,rolls do
        local index=math.random(#pool)
        counts[index]=(counts[index] or 0)+1
      end
    end
    for i,v in ipairs(pool) do
      if v.tupleType~=types.ITEM then return nil,"INVALID_ITEM" end
      if counts[i] then
        if counts[i]>maxCount//v.count then return nil,"ITEM_OVERFLOW" end
        v.count=v.count*counts[i]
        if v.itemId==21000004 and v.count>TableData.GetConfig(70010003,"BaseFixed").int_value
            -shared.items.count(draft.items,21000004,now) then return nil,"ENERGY_OVERFLOW" end
        grants[#grants+1]=v
      end
    end
    local goods,reason=shared.rewards.apply(draft,{cost},grants,shared,allocate,now)
    if not goods then return nil,reason end
    for i,v in ipairs(goods) do drops[i]={item=v,isNew=false,changeItem=json.array()} end
  end
  return {items=drops}
end

function Packages.useItem(draft,request,shared,allocate,now,json)
  if not positive(request.itemUid) or not positive(request.count) then return nil,"INVALID_ITEM" end
  local row=shared.items.find(draft.items,request.itemUid)
  if not row or not shared.items.available(row,now) then return nil,"ITEM_NOT_EXIST" end
  if row.itemId==21000002 then
    return shared.wallet.exchangeCrystal(draft,request,shared,allocate,now,json)
  end
  local base=TableData.GetConfig(row.itemId,"BaseItem",true)
  local kinds,types=ProtoEnum.ITEM_TYPE,ProtoEnum.TUPLE_TYPE
  if not base or not positive(base.type) or type(base.effect_value)~="string"
      or draft.actor.level<(base.useLevel or 0) then
    return nil,"INVALID_ITEM"
  end
  if base.type==kinds.REGULAR_PACKAGE or (base.type==kinds.CHOSEN_PACKAGE
      and base.effect_value:match("^3:")) then
    return shared.badges.useItem(draft,request,shared,allocate,now,json)
  end
  if base.type==kinds.RANDOM_PACKAGE or base.type==kinds.FIX_COUNT_PACKAGE then
    return openPool(draft,row,base,request,shared,allocate,now,json)
  end
  if base.type~=kinds.CHOSEN_PACKAGE and base.type~=kinds.PROFESSION_PACKAGE then
    return nil,"INVALID_ITEM"
  end
  local selected=choose(base,request.params)
  if not selected or #selected==0 then return nil,"INVALID_ITEM" end
  local grants,invite={},nil
  for _,reward in ipairs(selected) do
    if reward.tupleType==types.CARD then
      if #selected~=1 or request.count~=1 then return nil,"INVALID_ITEM" end
      invite=reward
      grants[1]=reward
    else
      if request.count>maxCount//reward.count then return nil,"ITEM_OVERFLOW" end
      reward.count=reward.count*request.count
      local ok,code=addItem(draft,reward,grants,shared,now)
      if not ok then return nil,code end
    end
  end
  local cost={tupleType=types.ITEM,itemId=row.itemId,count=request.count,uid=row.itemUid}
  local goods,reason=shared.rewards.apply(draft,{cost},grants,shared,allocate,now)
  if not goods then return nil,reason end
  local drops=json.array()
  if invite and goods[1].tupleType~=types.CARD then
    -- Show the original character with its conversion list. The wallet has
    -- already credited the replacements, so do not emit a second material drop.
    drops[1]={item=invite,isNew=false,changeItem=goods}
  else
    for i,item in ipairs(goods) do
      drops[i]={item=item,isNew=item.tupleType==types.CARD,changeItem=json.array()}
    end
  end
  return {items=drops}
end

function Packages.bind(replies,profile,write,json,shared)
  write("SaleItemReq",function(draft,q,_,allocate,now)
    if not positive(q.itemUid) or not positive(q.count) then return nil,"INVALID_ITEM" end
    local row=shared.items.find(draft.items,q.itemUid)
    if not row or not shared.items.available(row,now) then return nil,"ITEM_NOT_EXIST" end
    local base=TableData.GetConfig(row.itemId,"BaseItem",true)
    -- No D415 bag item has a salePrice. Manor sales have separate rules.
    if not base or not positive(base.salePrice) then return nil,"PACKAGE_NOT_SALEABLE" end
    if q.count>maxCount//base.salePrice then return nil,"ITEM_OVERFLOW" end
    local item=ProtoEnum.TUPLE_TYPE.ITEM
    local cost={tupleType=item,itemId=row.itemId,uid=row.itemUid,count=q.count}
    local gain={tupleType=item,itemId=21000003,count=q.count*base.salePrice}
    local goods,reason=shared.rewards.apply(draft,{cost},{gain},shared,allocate,now)
    if not goods then return nil,reason end
    return {item=goods[1]}
  end)
  write("UseItemReq",function(draft,request,_,allocate,now)
    return Packages.useItem(draft,request,shared,allocate,now,json)
  end)
end

return Packages
