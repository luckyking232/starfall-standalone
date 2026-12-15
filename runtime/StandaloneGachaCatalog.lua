-- D419 activity 70060295 reuses these D415 banners, positions and card assets.
-- Each suffix indexes an existing BaseGacha row, in the order of the selector.
local Catalog = {activity=70060295, first=24000102, beginner=24000001, regular=24000002}
local templates = {
  93,94,95,96,97,10,11,12,15,14,16,17,23,25,27,29,34,36,38,40,42,44,46,
  81,83,85,87,89,91,92,98,99,100,101,80,82,84,86,88,90,13,32,31,57,78,79,
}

function Catalog.choice(id)
  return math.type(id) == "integer" and id >= Catalog.first and id < Catalog.first + #templates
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
  assert(#ids == 55)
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
  local ids = {}
  for index, suffix in ipairs(templates) do
    local pool = copy(pools[24000000 + suffix])
    local id = Catalog.first + index - 1
    ids[index] = id
    pool.id, pool.sort, pool.limit_type, pool.effect_group_index = id, 11, 1, 3
    pool.bottom_main, pool.bottom_main_type = 2, 2
    pool.content = copy(content)
    pool.content[1] = "C,80614024,80614061:80614062:80614063:80614064:80614065:80614066:80614067"
    pool.content[3] = featured(five, pool.main_card_ids[1])
    pool.content[4] = "80614005" .. (":0"):rep(54)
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
  activities[Catalog.activity] = {
    id=Catalog.activity, type=10103, type_sub=3, parameter=table.concat(ids, "|"),
    name=function() return T(80613091) end, time_type=0, initial_condition=0,
    relative_begin_time=0, relative_end_time=0,
  }
end

return Catalog

