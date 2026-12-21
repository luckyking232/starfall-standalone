-- D419 activity 70060295 reuses these D415 banners, positions and card assets.
-- Each suffix indexes an existing BaseGacha row, in the order of the selector.
-- The final two rows are the JP collaboration pools 24000021/24000022, so both
-- collaboration characters are selectable alongside the original 55 targets.
local Catalog = {activity=70060295, first=24000102, beginner=24000001, regular=24000002}
local templates = {
  93,94,95,96,97,10,11,12,15,14,16,17,23,25,27,29,34,36,38,40,42,44,46,
  81,83,85,87,89,91,92,98,99,100,101,80,82,84,86,88,90,13,32,31,57,78,79,
}

-- The remaining D415 five-stars have no individual event key art. Use
-- the permanent background and the original portrait/preview controls.
-- Append only: the existing 55 IDs are part of the on-disk save format.
local additions = {10000115,10000116,10000117,10000131,10000132,10000133,10000147,10000148,10000149}
-- JP collaboration pools stay open as their own banners and must not join the
-- weekly special/collection rotation.
local collab = {21, 22}
local collabSet = {[24000021]=true, [24000022]=true}
local total = #templates + #additions + #collab
local collection = {}
for _,i in ipairs({13,21,22,31,32,33,54,55,56,57,74,75,76,77,78,79}) do
  collection[24000000+i] = true
end

-- D415 save records use the original rotation even after 21 and 22
-- become independent banners. Only live scheduling excludes them.
function Catalog.legacyKind(id)
  if math.type(id) == "integer" and id >= 24000003 and id < Catalog.first then
    return collection[id] and "collection" or "special"
  end
end

function Catalog.kind(id)
  if not collabSet[id] then return Catalog.legacyKind(id) end
end

-- Only 97 of the original 99 temporary banners still rotate.
local rotation={special={},collection={}}
for id=Catalog.first-1,24000003,-1 do
  local kind=Catalog.kind(id)
  if kind then
    local list=rotation[kind]
    list[#list+1]=id
  end
end
function Catalog.week(clock,day)
  local start=clock:start("week",clock:dayStartForKey(day))
  local week=(start-1797195600)//604800
  local result={}
  for _,key in ipairs({"special","collection"}) do
    local list=rotation[key]
    local n=key=="special" and 2 or 1
    for i=0,n-1 do result[#result+1]=list[(week*n+i)%#list+1] end
  end
  return result,start+604800
end

function Catalog.choice(id)
  return math.type(id) == "integer" and id >= Catalog.first and id < Catalog.first + total
end

local function copy(t)
  local result = {}
  for k,v in pairs(t) do result[k] = v end
  return result
end

local function featured(list, card)
  local ids = {card}
  for id in list:gmatch("%d+") do
    if tonumber(id) ~= card then ids[#ids+1] = id end
  end
  assert(#ids == 57)
  return table.concat(ids, ":")
end

-- Install only in the running client's table cache. Keep the D415 sort values
-- 9/10 so that selecting the third tab opens the native picker on a new slot.
function Catalog.install()
  local pools = TableData.GetTable("BaseGacha")
  local activities = TableData.GetTable("BaseActivity")
  if activities[Catalog.activity] and pools[Catalog.first] then return end
  local modes = TableData.GetTable("BaseGachaMode")
  local bottoms = TableData.GetTable("BaseGachaBottomPool")
  local increases = TableData.GetTable("BaseGachaBottomUp")
  local regular = pools[Catalog.regular]
  local content = copy(regular.content)
  content[3] = "10000227:10000224:" .. content[3]
  content[4] = "0:0:" .. content[4]
  regular.content = content
  local five = "10000219:10000220:10000211:10000202:10000203:10000198:" .. content[3]
    .. ":10000199:10000200"
  local ids = {}
  for index=1,total do
    local suffix = templates[index]
    local card = additions[index-#templates]
    if index > #templates+#additions then
      suffix = collab[index-#templates-#additions]
      card = nil
    end
    local pool = copy(pools[24000000 + (suffix or templates[1])])
    if card then
      pool.main_card_ids, pool.card_ids = {card}, {card}
      pool.back_ground, pool.banner = regular.back_ground, regular.banner
      pool.home_banner = nil
    end
    local target=pool.main_card_ids[1]
    pool.name=function() return "自选 · " .. TableData.GetConfig(target,"BaseCard").name() end
    local id = Catalog.first + index - 1
    ids[index] = id
    pool.id, pool.sort, pool.limit_type, pool.effect_group_index = id, 11, 1, 3
    pool.bottom_main, pool.bottom_main_type = 2, 2
    pool.content = copy(content)
    pool.content[1] = "C,80614024,80614061:80614062:80614063:80614064:80614065:80614066:80614067"
    pool.content[3] = featured(five, pool.main_card_ids[1])
    -- 10000154 is playable but absent from the original regular pool.
    pool.content[9] = content[9] .. ":10000154"
    pool.content[4] = "80614005" .. (":0"):rep(56)
    local offset = (id - 24000000) * 10
    pool.drop_pool, pool.gacha_mode, pool.bottom_pool = {}, {}, {}
    for tier, rate in ipairs({200, 1000, 3000, 5800}) do
      pool.drop_pool[tier] = (22500000 + offset + tier) .. ":" .. rate
    end
    for i, cost in ipairs({1, 10}) do
      local mode = copy(modes[regular.gacha_mode[i]])
      mode.id = 24001000 + offset + i
      mode.cost, mode.cost_change = {"1:21100004:" .. cost}, {"21100004:21000001:300"}
      modes[mode.id], pool.gacha_mode[i] = mode, mode.id
      local bottom = copy(bottoms[regular.bottom_pool[i]])
      bottom.id, bottom.bottom_type = 24002000 + offset + i, 10 + i
      bottom.drop_pool = 22500000 + offset + i
      bottoms[bottom.id], pool.bottom_pool[i] = bottom, bottom.id
    end
    local up = copy(increases[regular.bottom_up])
    up.id, up.bottom_type, up.up_pool = 24003001 + offset, 201, 22500001 + offset
    increases[up.id], pool.bottom_up = up, up.id
    pools[id] = pool
  end
  -- LotteryWindow.FunctionListClick sends bottom_main_type or the actual
  -- pool ID. Reserve 2 for selector/JP history and let weekly collections
  -- send their own ID. The window keeps its selected pool in a local.
  for _,id in ipairs(rotation.collection) do
    local pool=copy(pools[id])
    pool.bottom_main_type=nil
    pools[id]=pool
  end
  activities[Catalog.activity] = {
    id=Catalog.activity, type=10103, type_sub=3, parameter=table.concat(ids, "|"),
    name=function() return "五星自选招募" end, time_type=0, initial_condition=0,
    relative_begin_time=0, relative_end_time=0,
  }
end

return Catalog
