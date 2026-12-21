-- One receipt per tap. The client supplies a mode, never prices, odds or rewards.
local Gacha = {}
local recordLimit, hardPity, tenPullPity = 50, 70, 10
local beginner, regular, choice = "beginner", "regular", "choice"
local collab21, collab22 = "collab21", "collab22"
local groups = {beginner, regular, choice, "special", "collection", collab21, collab22}
local legacyKey={novice=beginner,standard=regular,special="special",collection="collection"}
local collabPools = {[collab21]=24000021, [collab22]=24000022}
local collabByPool = {[24000021]=collab21, [24000022]=collab22}
local collabModes = {
  [24001211]=collab21, [24001212]=collab21,
  [24001221]=collab22, [24001222]=collab22,
}
local function limit(key)
  return (key=="special" or key=="collection") and 100 or recordLimit
end

local function integer(n, low, high)
  return math.type(n) == "integer" and n >= low and n <= (high or 2147483647)
end

local function includes(values, id)
  for _,v in ipairs(values) do if v == id then return true end end
  return false
end

local function config(name,id) return TableData.GetConfig(id, name, true) end

local function blank(json)
  local state = {schema=1, chosen=0, extra=0, modes={}}
  for _,key in ipairs(groups) do
    state[key] = {count=0, miss5=0, miss4=0, guaranteed=false, records=json.array()}
  end
  return state
end

-- Slots written before the rotation and collaboration groups stay readable;
-- return a view and commit the upgrade only from writable().
local groupTemplate = '{"count":0,"miss5":0,"miss4":0,"guaranteed":false,"records":[]}'
local function withRotations(source,json)
  for _,key in ipairs({"special","collection",collab21,collab22}) do
    if source[key]==nil then
      local state={}
      for k,v in pairs(source) do state[k]=v end
      for _,name in ipairs({"special","collection",collab21,collab22}) do
        if state[name]==nil then state[name]=json.decode(groupTemplate) end
      end
      return state
    end
  end
  return source
end

-- Read older shop/gacha saves without touching them. Convert only inside a
-- successful transaction. Group ten entries by their original batch ID.
local function current(profile,shared)
  local old=profile.gacha
  if profile.recruitment then return withRotations(profile.recruitment,shared.json) end
  local state=blank(shared.json)
  if not old or old.schema~=1 or not old.pools then return state end
  local catalog=shared.gachaCatalog
  state.extra,state.modes=old.choice or 0,old.modes
  for k,v in pairs(old.pity) do
    local g=state[legacyKey[k]]
    if g then
      g.miss4,g.miss5,g.guaranteed=v.miss4,v.miss5,v.featured
      if k=="novice" then g.miss5=0 end
    end
  end
  for id,v in pairs(old.pools) do
    local pid=tonumber(id)
    local key=catalog.legacyKind(pid) or (pid==catalog.beginner and beginner or regular)
    local g=state[key]
    g.count=g.count+v.count
    local last,batch
    for _,row in ipairs(v.records) do
      if not last or not row.batch or batch~=row.batch then
        last={poolId=pid,ids=shared.json.array(),timestamp=row.timestamp,index=row.index}
        g.records[#g.records+1]=last
        batch=row.batch
      end
      last.ids[#last.ids+1]=row.gachaDrop[1].itemId
    end
  end
  for _,key in ipairs(groups) do
    local g=state[key]
    table.sort(g.records,function(a,b)
      if a.timestamp~=b.timestamp then return a.timestamp<b.timestamp end
      if a.poolId~=b.poolId then return a.poolId<b.poolId end
      return a.index<b.index
    end)
    local tail=g.count
    for i=#g.records,1,-1 do
      local r=g.records[i]
      r.index,tail=tail,tail-#r.ids
    end
    while #g.records>limit(key) do table.remove(g.records,1) end
    if tail>0 then g.truncated=true end
  end
  return state
end

local function beforeCollab(state)
  return not state or (state[collab21]==nil and state[collab22]==nil)
end

local function writable(draft, shared)
  local state=current(draft,shared)
  -- Freeze the old batch totals once, before the first new draw. Keep the
  -- original shared pity, indices and history, even if the log rolled over.
  if beforeCollab(draft.recruitment) then
    for id in pairs(collabModes) do
      local stats=state.modes[tostring(id)]
      if stats then stats.collectionTotal=stats.total end
    end
  end
  if draft.gacha and draft.gacha.schema==1 and draft.gacha.pools then draft.gacha=nil end
  draft.recruitment=state
  return state
end

local function belongs(catalog, key, id)
  if key == choice then return catalog.choice(id) end
  if collabPools[key] then return id == collabPools[key] end
  if key == "collection" then return catalog.legacyKind(id)==key end
  return id == catalog[key] or key==catalog.kind(id)
end

function Gacha.valid(profile, json, catalog)
  local state = profile.recruitment
  if state == nil then return true end
  if not json.isObject(state) or state.schema ~= 1 or not json.isObject(state.modes)
      or (state.chosen ~= 0 and not catalog.choice(state.chosen))
      or not integer(state.extra,0) then return false end
  local legacy=beforeCollab(state)
  local oldDraws={[collab21]=0,[collab22]=0}
  state=withRotations(state,json)
  local counts = {}
  for _,key in ipairs(groups) do counts[key] = 0 end
  for k,v in pairs(state.modes) do
    local id = tonumber(k)
    if not integer(id,1) or tostring(id) ~= k or not json.isObject(v)
        or not integer(v.total,1) or not integer(v.day,0) or not integer(v.daily,1,v.total) then return false end
    local key
    if id == 24001012 then key = beginner
    elseif id == 24001021 or id == 24001022 then key = regular
    elseif collabModes[id] then key = collabModes[id]
    elseif catalog.choice(24000000 + (id - 24001000) // 10) and (id%10 == 1 or id%10 == 2) then
      key = choice
    elseif (id%10==1 or id%10==2) then key=catalog.kind(24000000+(id-24001000)//10)
    end
    if not key then return false end
    local size=id%10 == 1 and 1 or 10
    local old=0
    if v.collectionTotal~=nil then
      if legacy or not collabModes[id] or not integer(v.collectionTotal,1,v.total) then return false end
      old=v.collectionTotal
    elseif legacy and collabModes[id] then
      old=v.total
    end
    if old>0 then
      oldDraws[key]=oldDraws[key]+old*size
      counts.collection=counts.collection+old*size
    end
    counts[key] = counts[key] + (v.total-old)*size
  end
  if counts.beginner > 30 or (state.extra ~= 0 and (counts.beginner ~= 30
      or not includes({10000131,10000132,10000117,10000148}, state.extra)))
      or (state.chosen == 0 and counts.choice > 0) then return false end
  for _,key in ipairs(groups) do
    local g = state[key]
    if not json.isObject(g) or not integer(g.count,0) or g.count ~= counts[key]
        or not integer(g.miss5,0,math.min(hardPity-1,g.count))
        or not integer(g.miss4,0,math.min(tenPullPity-1,g.count))
        or type(g.guaranteed) ~= "boolean" or ((key==beginner or key==regular) and g.guaranteed)
        or not json.isArray(g.records) or #g.records > limit(key) then return false end
    local tail = g.count
    for i=#g.records,1,-1 do
      local r = g.records[i]
      if not json.isObject(r) or not belongs(catalog,key,r.poolId) or not integer(r.timestamp,0,math.maxinteger)
          or r.index ~= tail or not json.isArray(r.ids) or (#r.ids < 1 or #r.ids > 10) then return false end
      for _,id in ipairs(r.ids) do if not integer(id,10000001,10999999) then return false end end
      local banner=key=="collection" and collabByPool[r.poolId]
      if banner then
        oldDraws[banner]=oldDraws[banner]-#r.ids
        if oldDraws[banner]<0 then return false end
      end
      tail = tail - #r.ids
    end
    if key=="collection" and oldDraws[collab21]+oldDraws[collab22]>tail then return false end
    if tail < 0 or (#g.records < limit(key) and tail ~= 0 and not g.truncated) then return false end
  end
  return true
end

local function available(profile)
  return profile.actor.level >= config("BaseFeature",10103).level
end

local function poolShow(state, key, catalog, id)
  local group = state[key]
  local poolId = key==choice and state.chosen or collabPools[key] or id or catalog[key]
  return {poolId=poolId, actId=key==choice and catalog.activity or 0,
    gachaCount=group.count, floorMax=key==beginner and 0 or hardPity, floorCount=group.miss5,
    isReach=group.guaranteed, extraRewarded=key==beginner and state.extra or 0, point=0, exchangeList={}}
end

local function info(profile, day, shared)
  local catalog = shared.gachaCatalog
  local result = {openList={}, poolList={}, dailyGachaCount={}, totalGachaCount={}, dailyFreeCount={}}
  if not available(profile) then return result end
  catalog.install()
  local state = current(profile,shared)
  for _,key in ipairs(groups) do
    if key==regular or key==choice or (key==beginner and state.extra==0) or collabPools[key] then
      local poolId = key==choice and catalog.activity or collabPools[key] or catalog[key]
      result.openList[poolId] = -1
      result.poolList[#result.poolList+1] = poolShow(state,key,catalog)
    end
  end
  local open,expires=catalog.week(shared.clock, day)
  for _,id in ipairs(open) do
    result.openList[id]=expires
    result.poolList[#result.poolList+1]=poolShow(state,catalog.kind(id),catalog,id)
  end
  for id,stats in pairs(state.modes) do
    result.totalGachaCount[tonumber(id)] = stats.total
    if stats.day == day then result.dailyGachaCount[tonumber(id)] = stats.daily end
  end
  return result
end

-- The four lists are the same ones consumed by LotteryProbabilityWindow.
-- Keep the featured card out of the off-banner bucket for an exact 50/50.
local cache = {}
local function buckets(pool)
  if cache[pool.id] then return cache[pool.id] end
  local result = {up={}}
  -- The two event tiers may carry different featured flags.
  for star,index in pairs({[5]=4,[4]=7}) do
    local flags={}
    for flag in pool.content[index]:gmatch("%d+") do flags[#flags+1]=flag end
    local n=0
    result.up[star]={}
    for token in pool.content[index-1]:gmatch("%d+") do
      n=n+1
      if flags[n]=="80614005" then table.insert(result.up[star],tonumber(token)) end
    end
  end
  for star,index in pairs({[5]=3,[4]=6,[3]=9,[2]=11}) do
    local list = {}
    for token in pool.content[index]:gmatch("%d+") do
      local id = tonumber(token)
      local card = config("BaseCard",id)
      if not card or math.max(2,card.star) ~= star then return nil end
      if not includes(result.up[star] or {},id) then list[#list+1] = id end
    end
    if #list == 0 then return nil end
    result[star] = list
  end
  cache[pool.id] = result
  return result
end

-- BaseWord_cn 80614041-45 and 80614061-67. miss5 counts prior misses.
local function roll(group, list)
  local chance = 0.02
  if group.miss5 >= hardPity-1 then chance = 1
  elseif group.miss5 >= 60 then chance = chance + (group.miss5-59)*0.05 end
  local value = math.random()
  local star
  if value < chance then star = 5
  elseif group.miss4 >= tenPullPity-1 or value < chance+0.10 then star = 4
  elseif value < chance+0.40 then star = 3
  else star = 2 end
  group.miss5 = star == 5 and 0 or group.miss5+1
  group.miss4 = star >= 4 and 0 or group.miss4+1
  local featured=list.up[star]
  if featured and #featured>0 then
    local won = (star==5 and group.guaranteed) or math.random() < 0.5
    if star==5 then group.guaranteed = not won end
    if won then return featured[#featured==1 and 1 or math.random(#featured)] end
  end
  return list[star][math.random(#list[star])]
end

local function grant(draft, id, shared, allocate, now)
  local item = {tupleType=ProtoEnum.TUPLE_TYPE.CARD, itemId=id, count=1}
  local goods, reason = shared.rewards.apply(draft, {}, {item}, shared, allocate, now)
  if not goods then return nil, reason end
  if goods[1].tupleType == item.tupleType then return {item=goods[1], isNew=true} end
  return {item=item, isNew=false, changeItem=goods}
end

local function pay(draft, mode, shared, allocate, now)
  local ticket, amount = mode.cost[1]:match("^1:(%d+):(%d+)$")
  local source, item, price = mode.cost_change[1]:match("^(%d+):(%d+):(%d+)$")
  if not source or ticket ~= source then return nil, "INVALID_GACHA" end
  ticket, amount = tonumber(ticket), tonumber(amount)
  local used = math.min(shared.items.count(draft.items,ticket,now),amount)
  local costs = {}
  local function add(id,n)
    if n>0 then costs[#costs+1] = {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=id, count=n} end
  end
  add(ticket,used)
  add(tonumber(item),(amount-used)*tonumber(price))
  return shared.wallet.apply(draft,costs,{},shared,allocate,now)
end

local function draw(draft, request, allocate, now, shared, activity)
  if not available(draft) then return nil,"INVALID_GACHA" end
  local catalog, id = shared.gachaCatalog, request.gachaMode
  catalog.install()
  local state = writable(draft,shared)
  local key, poolId
  if activity then
    if request.actId ~= catalog.activity or state.chosen == 0 then return nil,"GACHA_CHOICE" end
    key,poolId = choice,state.chosen
  elseif includes(config("BaseGacha",catalog.regular).gacha_mode,id) then
    key,poolId = regular,catalog.regular
  elseif collabModes[id] then
    key,poolId = collabModes[id],collabPools[collabModes[id]]
  elseif state.extra==0 and includes(config("BaseGacha",catalog.beginner).gacha_mode,id) then
    key,poolId=beginner,catalog.beginner
  else
    for _,pid in ipairs(catalog.week(shared.clock,shared.clock:day(now))) do
      if includes(config("BaseGacha",pid).gacha_mode,id) then key,poolId=catalog.kind(pid),pid; break end
    end
    if not key then return nil,"INVALID_GACHA" end
  end
  local pool = config("BaseGacha",poolId)
  if not includes(pool.gacha_mode,id) then return nil,activity and "GACHA_CHOICE" or "INVALID_GACHA" end
  local mode = config("BaseGachaMode",id)
  local day, group = shared.clock:day(now), state[key]
  local stats = state.modes[tostring(id)] or {total=0,daily=0,day=day}
  if stats.day ~= day then stats.daily,stats.day = 0,day end
  if mode.max_num >= 0 and stats.total >= mode.max_num
      or mode.day_limit_num >= 0 and stats.daily >= mode.day_limit_num then return nil,"INVALID_GACHA" end
  local list = buckets(pool)
  if not list then return nil,"INVALID_GACHA" end
  -- The tutorial spends one ordinary draw after 1-5. Apply its configured
  -- member only when this slot opens the regular pool with that single mode.
  -- Ten-pulls, subsequent singles and the other two pools retain normal rolls.
  local tutorial
  if key == regular and group.count == 0 and mode.gacha_time == 1 then
    local fixed = config("BaseFixed",70010005)
    local opening, unit = fixed.array_value:match("^(%d+):(%d+)$")
    if tonumber(opening) == id then
      tutorial = tonumber(unit)
      if not tutorial or not includes(list[2],tutorial) then return nil,"INVALID_GACHA" end
    end
  end
  local paid, code = pay(draft,mode,shared,allocate,now)
  if not paid then return nil,code end
  local drops, ids = {}, {}
  for i=1,mode.gacha_time do
    local cardId = tutorial or roll(group,list)
    if tutorial then
      group.miss4,group.miss5 = group.miss4+1,group.miss5+1
    end
    local drop, reason = grant(draft,cardId,shared,allocate,now)
    if not drop then return nil,reason end
    drops[i],ids[i] = drop,cardId
  end
  group.count = group.count + #drops
  if shared.passport then shared.passport.recordDraws(draft,now,#drops) end
  stats.total,stats.daily = stats.total+1,stats.daily+1
  state.modes[tostring(id)] = stats
  local records = group.records
  records[#records+1] = {poolId=poolId, ids=ids, index=group.count, timestamp=now}
  if #records > limit(key) then table.remove(records,1) end
  return {drops=drops, poolId=poolId, poolInfo={poolShow(state,key,catalog,poolId)}, day=day}
end

local function drawResult(result, profile, _, shared)
  local view = info(profile,result.day,shared)
  view.drops,view.poolId,view.poolInfo = result.drops,result.poolId,result.poolInfo
  -- Original SavePoint appends once for every nonmatching row preceding
  -- the target. Reorder only its cache. Banner order is set by BaseGacha.sort.
  local data = rawget(_G,"LotteryData")
  local list = data and data.Info and data.Info.poolList
  for i,row in ipairs(list or {}) do
    if row.poolId == result.poolId then list[1],list[i] = row,list[1]; break end
  end
  return view
end

function Gacha.bind(replies, profile, write, json, shared)
  local catalog = shared.gachaCatalog
  replies.GetGachaInfoReq = function(_, context)
    return info(profile,shared.clock:day(context.now),shared)
  end
  replies.GetGachaRecordsReq = function(request)
    local id, result = request.poolId,{records={}}
    -- Weekly collections send their own ID, even though their original
    -- bottom_main_type matches the selector and collaboration banners.
    local keys
    if id==2 then keys={choice, collab21, collab22}
    elseif id==1 then keys={"special"}
    elseif id==catalog.regular then keys={regular}
    elseif id==catalog.beginner then keys={beginner}
    elseif catalog.kind(id) then keys={catalog.kind(id)}
    elseif collabByPool[id] then keys={collabByPool[id]}
    elseif catalog.choice(id) then keys={choice}
    end
    if not keys or not available(profile) then return nil,"INVALID_GACHA" end
    if not profile.recruitment and not profile.gacha then return result end
    catalog.install()
    local state = current(profile,shared)
    local function push(record)
      local items = {}
      for j,cardId in ipairs(record.ids) do
        items[j] = {tupleType=ProtoEnum.TUPLE_TYPE.CARD,itemId=cardId,count=1}
      end
      result.records[#result.records+1] = {poolId=record.poolId, timestamp=record.timestamp,
        gachaDrop=items, uin=profile.actor.uin, index=record.index, recordId=record.index}
    end
    if #keys==1 then
      local records = state[keys[1]].records
      for i=#records,1,-1 do push(records[i]) end
    else
      -- bottom_main_type=2 sends poolId=2 for the selector and the two JP
      -- collaboration banners; each record keeps its own poolId.
      local rows, order = {}, 0
      for _,key in ipairs(keys) do
        local records = state[key].records
        for i=#records,1,-1 do
          order = order + 1
          rows[#rows+1] = {record=records[i], order=order}
        end
      end
      table.sort(rows, function(a,b)
        if a.record.timestamp ~= b.record.timestamp then
          return a.record.timestamp > b.record.timestamp
        end
        return a.order < b.order
      end)
      for _,row in ipairs(rows) do push(row.record) end
    end
    return result
  end
  write("ChooseActGachaReq", function(draft, request)
    if not available(draft) or request.actId ~= catalog.activity or not catalog.choice(request.choosePool) then
      return nil,"GACHA_CHOICE"
    end
    catalog.install()
    local state = writable(draft,shared)
    state.chosen = request.choosePool
    return {poolInfo=poolShow(state,choice,catalog)}
  end)
  write("DoGachaReq", function(draft, request, _, allocate, now)
    return draw(draft,request,allocate,now,shared,false)
  end, nil, drawResult)
  write("DoActGachaReq", function(draft, request, _, allocate, now)
    return draw(draft,request,allocate,now,shared,true)
  end, nil, drawResult)
  write("GetGachaExtraReq", function(draft, request, _, allocate, now)
    local state = writable(draft,shared)
    local pool = config("BaseGacha",catalog.beginner)
    if not available(draft) or not state or state.extra ~= 0 or state.beginner.count ~= pool.extra_time
        or request.gachaId ~= catalog.beginner or not includes(pool.extra_card_ids,request.cardId) then
      return nil,"GACHA_EXTRA"
    end
    local reward, reason = grant(draft,request.cardId,shared,allocate,now)
    if not reward then return nil,reason end
    state.extra = request.cardId
    return {poolInfo=poolShow(state,beginner,catalog), reward=reward}
  end)
end

return Gacha
