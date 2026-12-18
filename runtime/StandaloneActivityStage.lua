-- Jp1 activity stage (show_id 101, BaseActivityStageConfig 70440081).
-- The catalog rows already exist in the packaged CN tables; only the protocol,
-- battle routing, reward policy and window registration are local additions.
local ActivityStage = {}

local ACTIVITY_ID = 70060581
local CONFIG_ID = 70440081
local SHOW_ID = 101
local TOKEN_ID = 21001101
local MINI_GAME_ID = 70441015
local DAY = 86400
local DURATION = 30 * DAY
local INIT_OFFSET = 10 * DAY
-- Keep numeric protocol values so the module can be composed before the
-- client's ProtoEnum global is populated by the login scripts.
local SCENE_NORMAL = 21 -- ACTIVITY_NORAML
local SCENE_CREAM = 22
local SCENE_BOSS = 23
local TASK_NORMAL, TASK_FINISHED, TASK_REWARD = 0, 1, 2
local TUPLE_ITEM = 1
local COMMON = 10000 -- PREPARE_STORE_COMMON
local BEFORE = TASK_NORMAL

-- The client tables name the drop groups but do not carry the server drop
-- quantities. Match the configured reward previews and the token budget of
-- the shop (finite stock costs 28800; sign/task/stage grants plus 17 days of
-- three material runs at 150 token reach the stock exactly).
local CREAM_DROPS = {
  [22060067] = { { item = 21000003, count = 5000 }, { item = TOKEN_ID, count = 150 } },
  [22060068] = { { item = 21010001, count = 3000 }, { item = TOKEN_ID, count = 150 } },
  [22060069] = { { item = 21040002, count = 3 }, { item = TOKEN_ID, count = 150 } },
  [22060070] = { { item = 21010102, count = 2 }, { item = TOKEN_ID, count = 150 } },
}

local function positive(value)
  return math.type(value) == "integer" and value > 0
end

local function isActivityScene(scene)
  return scene == SCENE_NORMAL or scene == SCENE_CREAM or scene == SCENE_BOSS
end

local function config(name, id)
  if not positive(id) then return nil end
  return TableData.GetConfig(id, name, true)
end

local function contains(list, id)
  for _, value in ipairs(list or {}) do if value == id then return true end end
  return false
end

local function validStageId(id)
  return math.type(id) == "integer" and (
    (id >= 50506701 and id <= 50506715) or
    (id >= 50506801 and id <= 50506815) or
    (id >= 50506901 and id <= 50506904) or
    (id >= 50507001 and id <= 50507010))
end

local function validGridId(id)
  return math.type(id) == "integer" and (
    (id >= 70438101 and id <= 70438103) or
    (id >= 70438111 and id <= 70438131))
end

local function validTaskId(id)
  return math.type(id) == "integer" and id >= 70418101 and id <= 70418142
end

local function validMiniTaskId(id)
  return math.type(id) == "integer" and id >= 70468101 and id <= 70468112
end

local function parseSpec(spec)
  if type(spec) ~= "string" then return nil end
  local kind, id, count = spec:match("^(%d+):(%d+):(%d+)$")
  kind, id, count = tonumber(kind), tonumber(id), tonumber(count)
  if not positive(kind) or not positive(id) or not positive(count) then return nil end
  return kind, id, count
end

-- Structural validation may run while listing slots, before the game tables
-- are loaded. Keep it independent of TableData and ProtoEnum.
function ActivityStage.valid(profile, json)
  local state = profile.activityStage
  if state == nil then return true end
  if not json.isObject(state) then return false end
  if state.schema ~= 1 or not positive(state.startStamp)
      or math.type(state.endStamp) ~= "integer" or state.endStamp <= state.startStamp then
    return false
  end
  if not json.isArray(state.finishStages) then return false end
  local seenStages = {}
  for _, id in ipairs(state.finishStages) do
    if not validStageId(id) or seenStages[id] then return false end
    seenStages[id] = true
  end
  if not json.isObject(state.boughtItem) then return false end
  for key, count in pairs(state.boughtItem) do
    local id = tonumber(key)
    if type(key) ~= "string" or tostring(id) ~= key or not validGridId(id)
        or math.type(count) ~= "integer" or count < 0 or count > 1000000000 then
      return false
    end
  end
  if not json.isObject(state.taskClaimed) then return false end
  for key, value in pairs(state.taskClaimed) do
    local id = tonumber(key)
    if type(key) ~= "string" or tostring(id) ~= key or not validTaskId(id) or value ~= true then
      return false
    end
  end
  if math.type(state.creamDay) ~= "integer" or state.creamDay < 0
      or math.type(state.creamCount) ~= "integer" or state.creamCount < 0 or state.creamCount > 3
      or math.type(state.creamRuns) ~= "integer" or state.creamRuns < 0 or state.creamRuns > 1000000000
      or math.type(state.spentToken) ~= "integer" or state.spentToken < 0 or state.spentToken > 1000000000000000
      or not json.isArray(state.signDay) then
    return false
  end
  local seenDays = {}
  for _, day in ipairs(state.signDay) do
    if math.type(day) ~= "integer" or day < 1 or day > 10 or seenDays[day] then return false end
    seenDays[day] = true
  end
  if state.mini ~= nil then
    local mini = state.mini
    if not json.isObject(mini)
        or math.type(mini.score) ~= "integer" or mini.score < 0 or mini.score > 0x7fffffff
        or math.type(mini.highScore) ~= "integer" or mini.highScore < 0 or mini.highScore > 0x7fffffff
        or math.type(mini.day) ~= "integer" or mini.day < 0
        or math.type(mini.dailyScore) ~= "integer" or mini.dailyScore < 0 or mini.dailyScore > 0x7fffffff
        or math.type(mini.dailyNum) ~= "integer" or mini.dailyNum < 0 or mini.dailyNum > 0x7fffffff
        or math.type(mini.dailyStat) ~= "integer" or mini.dailyStat < 0 or mini.dailyStat > 2
        or math.type(mini.level) ~= "integer" or mini.level < 0 or mini.level > 1000000
        or not json.isObject(mini.taskClaimed) or not json.isArray(mini.records) then
      return false
    end
    for key, value in pairs(mini.taskClaimed) do
      local id = tonumber(key)
      if type(key) ~= "string" or tostring(id) ~= key or not validMiniTaskId(id) or value ~= true then
        return false
      end
    end
    if #mini.records > 50 then return false end
    for _, record in ipairs(mini.records) do
      if not json.isObject(record)
          or math.type(record.level) ~= "integer" or record.level < 0 or record.level > 1000000
          or math.type(record.point) ~= "integer" or record.point < 0 or record.point > 0x7fffffff
          or math.type(record.stamp) ~= "integer" or record.stamp < 0 then
        return false
      end
    end
  end
  return true
end

local function effectiveNow(profile, shared, now)
  if now == nil then now = shared.clock:now() end
  local seen = profile.clock and profile.clock.seen or 0
  if math.type(seen) == "integer" and seen > now then return seen end
  return now
end

local function defaultMini(shared, now)
  return {
    score = 0, highScore = 0, day = shared.clock:day(now),
    dailyScore = 0, dailyNum = 0, dailyStat = TASK_NORMAL,
    level = 0, taskClaimed = {}, records = shared.json.array(),
  }
end

local function ensureMini(state, shared, now)
  local day = shared.clock:day(now)
  local mini = state.mini
  if not mini then
    mini = defaultMini(shared, now)
    state.mini = mini
    return mini
  end
  if type(mini.records) ~= "table" then mini.records = shared.json.array() end
  if type(mini.taskClaimed) ~= "table" then mini.taskClaimed = {} end
  mini.score = mini.score or 0
  mini.highScore = mini.highScore or 0
  mini.dailyScore = mini.dailyScore or 0
  mini.dailyNum = mini.dailyNum or 0
  mini.dailyStat = mini.dailyStat or TASK_NORMAL
  mini.level = mini.level or 0
  if math.type(mini.day) ~= "integer" or mini.day < day then
    mini.day, mini.dailyScore, mini.dailyNum, mini.dailyStat = day, 0, 0, TASK_NORMAL
  end
  return mini
end

local function projectedMini(state, shared, now)
  local mini = state.mini
  if not mini then return defaultMini(shared, now) end
  local day = shared.clock:day(now)
  if mini.day == day then return mini end
  local copy = {}
  for key, value in pairs(mini) do copy[key] = value end
  copy.day, copy.dailyScore, copy.dailyNum, copy.dailyStat = day, 0, 0, TASK_NORMAL
  return copy
end

local function defaultState(shared, now)
  local start = now - INIT_OFFSET
  return {
    schema = 1, startStamp = start, endStamp = start + DURATION,
    finishStages = shared.json.array(), boughtItem = {}, taskClaimed = {},
    creamDay = shared.clock:day(now), creamCount = 3, creamRuns = 0,
    spentToken = 0, signDay = shared.json.array(), mini = defaultMini(shared, now),
  }
end

local function ensureState(profile, shared, now)
  local effective = effectiveNow(profile, shared, now)
  local day = shared.clock:day(effective)
  local state = profile.activityStage
  if not state then
    state = defaultState(shared, effective)
    profile.activityStage = state
  elseif state.creamDay < day then
    state.creamDay, state.creamCount = day, 3
  end
  ensureMini(state, shared, effective)
  return state, effective
end

local function readState(profile, shared, now)
  local effective = effectiveNow(profile, shared, now)
  local state = profile.activityStage or defaultState(shared, effective)
  return state, effective
end

-- Called from Bootstrap.settle on login and after every committed write.
function ActivityStage.settle(profile, shared, now)
  ensureState(profile, shared, now)
end

local cachedInfo
local function getInfo()
  local cfg = config("BaseActivityStageConfig", CONFIG_ID)
  if not cfg then return nil end
  if cachedInfo and cachedInfo.cfg == cfg then return cachedInfo end
  local info = { cfg = cfg, normal = {}, normalOrder = {}, cream = nil, boss = nil }
  local raw = cfg.common_chapter_ids
  if type(raw) == "table" then
    for _, spec in ipairs(raw) do
      local chapterId, offset = tostring(spec):match("^(%d+):(%d+)$")
      chapterId, offset = tonumber(chapterId), tonumber(offset)
      if chapterId then
        info.normal[chapterId] = offset or 0
        info.normalOrder[#info.normalOrder + 1] = chapterId
      end
    end
  elseif type(raw) == "string" then
    for spec in raw:gmatch("[^,]+") do
      local chapterId, offset = spec:match("^(%d+):(%d+)$")
      chapterId, offset = tonumber(chapterId), tonumber(offset)
      if chapterId then
        info.normal[chapterId] = offset or 0
        info.normalOrder[#info.normalOrder + 1] = chapterId
      end
    end
  end
  local function parseChapter(value)
    if type(value) == "table" then value = value[1] or table.concat(value, ":") end
    if type(value) ~= "string" then return nil end
    local parts = {}
    for part in value:gmatch("[^:]+") do parts[#parts + 1] = tonumber(part) end
    if not positive(parts[1]) or not positive(parts[2]) then return nil end
    return { chapterId = parts[1], lockStage = parts[2], max = parts[3] }
  end
  info.cream = parseChapter(cfg.cream_chapter_ids)
  info.boss = parseChapter(cfg.boss_chapter_ids)
  info.mini = config("BaseActivityStageGame", MINI_GAME_ID)
  info.miniTasks = {}
  if info.mini and type(info.mini.game_task_id) == "table" then
    for _, id in ipairs(info.mini.game_task_id) do info.miniTasks[#info.miniTasks + 1] = id end
  else
    for index = 1, 12 do info.miniTasks[index] = 70468100 + index end
  end
  info.checkinByDay, info.checkinMax = {}, 0
  for _, row in pairs(TableData.GetTable("BaseActivityCheckIn") or {}) do
    if row.type == cfg.check_in_id then
      info.checkinByDay[row.day] = row
      if row.day > info.checkinMax then info.checkinMax = row.day end
    end
  end
  info.shop = config("BaseActivityShop", cfg.shop_id) or {}
  info.tokenId = info.shop.token_id or cfg.token_id or TOKEN_ID
  info.grids = {}
  for id, row in pairs(TableData.GetTable("BaseActivityShopGrid") or {}) do
    if row.activity_shop_id == cfg.shop_id then info.grids[id] = row end
  end
  cachedInfo = info
  return info
end

local function chapterBase(state, shared)
  return shared.clock:start("day", state.startStamp)
end

local function normalChapterTime(info, chapterId, state, shared)
  return chapterBase(state, shared) + (info.normal[chapterId] or 0) * DAY
end

local function openCondition(profile, chapter)
  local condition = chapter and chapter.open_condition
  if not condition or condition == "" then return true end
  for entry in condition:gmatch("[^|]+") do
    local kind, value = entry:match("^(%d+):(%d+)$")
    value = tonumber(value)
    if kind == "70020100" and value then
      if profile.actor.level < value then return false end
    else
      return false
    end
  end
  return true
end

local function activeWindow(state, now)
  return now >= state.startStamp and now < state.endStamp
end

local function projectedCreamCount(state, clock, now)
  local day = clock:day(now)
  if state.creamDay < day then return 3 end
  return state.creamCount
end

local function curDayAt(state, shared, now)
  local day = (now - state.startStamp) // DAY + 1
  if day < 0 then day = 0 elseif day > 30 then day = 30 end
  return day
end

-- Check chapter availability, prerequisites and the activity time window.
local function stageAllowed(profile, state, info, scene, stage, now, shared)
  if stage.chapter_type ~= scene then return false end
  local chapter = config("BaseChapter", stage.chapter_id)
  if not chapter or chapter.type ~= scene then return false end
  if not openCondition(profile, chapter) then return false end
  if not contains(chapter.stages, stage.id) then return false end
  if scene == SCENE_NORMAL then
    if not info.normal[stage.chapter_id] then return false end
    if now < normalChapterTime(info, stage.chapter_id, state, shared) then return false end
    if chapter.pre and chapter.pre ~= 0 then
      local previous = config("BaseChapter", chapter.pre)
      if not previous or not contains(state.finishStages, previous.stages[#previous.stages]) then
        return false
      end
    end
    if stage.sweep_type ~= 0 then return false end
  elseif scene == SCENE_CREAM then
    if not info.cream or info.cream.chapterId ~= stage.chapter_id then return false end
    if not contains(state.finishStages, info.cream.lockStage) then return false end
    if stage.challenge_num ~= -1 or stage.sweep_type ~= 1 then return false end
  elseif scene == SCENE_BOSS then
    if not info.boss or info.boss.chapterId ~= stage.chapter_id then return false end
    if not contains(state.finishStages, info.boss.lockStage) then return false end
    if stage.unlock_time and now < state.startStamp + stage.unlock_time then return false end
    if stage.challenge_num ~= 1 then return false end
  else
    return false
  end
  if stage.pre and stage.pre ~= 0 and not contains(state.finishStages, stage.pre) then
    return false
  end
  if scene ~= SCENE_CREAM and contains(state.finishStages, stage.id) then return false end
  return true
end

local function taskValue(profile, state, row, shared, info)
  local parameter = row.task_parameter or {}
  local target = parameter[1] or 0
  local kind = row.task_condition
  local value = 0
  if kind == 264 then
    local activityId, scene = parameter[2], parameter[3]
    if activityId ~= ACTIVITY_ID then return 0 end
    if scene == SCENE_NORMAL then
      for _, id in ipairs(state.finishStages) do
        local base = config("BaseStage", id)
        if base and base.chapter_type == SCENE_NORMAL then value = value + 1 end
      end
    elseif scene == SCENE_CREAM then
      value = state.creamRuns
    else
      return 0
    end
  elseif kind == 211 then
    if parameter[2] and contains(state.finishStages, parameter[2]) then value = 1 end
  elseif kind == 400 then
    if parameter[2] == info.tokenId then value = state.spentToken end
  else
    return 0
  end
  if value > target then value = target end
  return value
end

local function taskUid(state, index)
  return state.startStamp * 1000 + index
end

local function taskList(profile, state, shared, info, json)
  local list = json.array()
  for index, id in ipairs(info.cfg.task_group_id or {}) do
    local row = config("BaseTask", id)
    if row then
      local value = taskValue(profile, state, row, shared, info)
      local target = row.task_parameter[1]
      local claimed = state.taskClaimed[tostring(id)] == true
      local completed = value >= target
      list[#list + 1] = {
        uin = profile.actor.uin, uid = taskUid(state, index), taskId = id,
        startStamp = state.startStamp, value = value,
        state = claimed and TASK_REWARD or completed and TASK_FINISHED or BEFORE,
      }
    end
  end
  return list
end

local function miniTaskUid(state, index)
  return state.startStamp * 1000 + 100 + index
end

local function miniTaskList(profile, state, shared, info, json, mini)
  local list = json.array()
  local claimedMap = mini and mini.taskClaimed or {}
  for index, id in ipairs(info.miniTasks or {}) do
    local row = config("BaseTask", id)
    if row then
      local target = row.task_parameter and row.task_parameter[1] or 0
      local value = math.min(target, mini and mini.score or 0)
      local claimed = claimedMap[tostring(id)] == true
      local completed = value >= target
      list[#list + 1] = {
        uin = profile.actor.uin, uid = miniTaskUid(state, index), taskId = id,
        startStamp = state.startStamp, value = value,
        state = claimed and TASK_REWARD or completed and TASK_FINISHED or BEFORE,
      }
    end
  end
  return list
end

local function miniView(profile, state, shared, info, json, now)
  local mini = projectedMini(state, shared, now)
  local records = json.array()
  for i, record in ipairs(mini.records or {}) do
    records[i] = {counts = {[1] = record.level or 0}, point = record.point or 0,
      stamp = record.stamp or 0}
  end
  return {
    taskList = miniTaskList(profile, state, shared, info, json, mini),
    records = records,
    miniScore = mini.score, miniDailyStat = mini.dailyStat,
    miniDailyScore = mini.dailyScore, miniHighScore = mini.highScore,
    miniDailyNum = mini.dailyNum, extraCount = {[1] = mini.level}, gameId = MINI_GAME_ID,
  }
end

local function miniDailyReady(info, mini)
  local cfg = info.mini or {}
  local threshold = cfg.game_day_num or 0
  if threshold > 0 then return mini.dailyNum >= threshold end
  local score = cfg.game_day_score or 0
  return mini.dailyScore >= score
end

local function copyArray(json, values)
  local out = json.array()
  for i, value in ipairs(values or {}) do out[i] = value end
  return out
end

local function boughtMap(state)
  local out = {}
  for key, value in pairs(state.boughtItem) do
    local id = tonumber(key)
    if id then out[id] = value end
  end
  return out
end

local function view(profile, state, shared, info, json, now)
  local finish = copyArray(json, state.finishStages)
  local signDay = copyArray(json, state.signDay)
  table.sort(signDay)
  local normalChapter, creamChapter, bossChapter = {}, {}, {}
  for _, chapterId in ipairs(info.normalOrder) do
    normalChapter[chapterId] = normalChapterTime(info, chapterId, state, shared)
  end
  local base = chapterBase(state, shared)
  if info.cream then creamChapter[info.cream.chapterId] = base end
  if info.boss then bossChapter[info.boss.chapterId] = base end
  return {
    baseInfo = { activityId = ACTIVITY_ID, startStamp = state.startStamp, endStamp = state.endStamp },
    normalChapter = normalChapter, creamChapter = creamChapter, bossChapter = bossChapter,
    finishStages = finish, boughtItem = boughtMap(state),
    taskList = taskList(profile, state, shared, info, json),
    curDay = curDayAt(state, shared, now), signDay = signDay,
    creamCount = projectedCreamCount(state, shared.clock, now),
  }
end

local function wrapDrops(json, goods)
  local drops = json.array()
  for i, tuple in ipairs(goods or {}) do
    drops[i] = { item = tuple, changeItem = json.array(), isNew = false }
  end
  return drops
end

local function tuplesFromSpecs(specs)
  local tuples = {}
  for _, spec in ipairs(specs or {}) do
    if type(spec) == "string" then
      local kind, id, count = parseSpec(spec)
      if not kind then return nil, "INVALID_ITEM" end
      tuples[#tuples + 1] = { tupleType = kind, itemId = id, count = count }
    elseif type(spec) == "table" and positive(spec.tupleType) and positive(spec.itemId)
        and positive(spec.count) then
      tuples[#tuples + 1] = { tupleType = spec.tupleType, itemId = spec.itemId, count = spec.count }
    else
      return nil, "INVALID_ITEM"
    end
  end
  return tuples
end

local function applySpecs(draft, specs, shared, allocate, now, json)
  local tuples, reason = tuplesFromSpecs(specs)
  if not tuples then return nil, reason end
  if #tuples == 0 then return json.array() end
  local goods, code = shared.rewards.apply(draft, {}, tuples, shared, allocate, now)
  if not goods then return nil, code end
  return goods
end

local function creamSpecs(stage)
  local rules = stage.drop_reward
  local rule = rules and #rules == 1 and CREAM_DROPS[rules[1]]
  if not rule then return nil end
  local specs = {}
  for i, row in ipairs(rule) do
    specs[i] = ("1:%d:%d"):format(row.item, row.count)
  end
  return specs
end

local function stageInfo(profile, stage, now)
  return {
    uin = profile.actor.uin, stageId = stage.id, sceneType = stage.chapter_type,
    chapterId = stage.chapter_id, challengeCount = 1, challengeStamp = now,
  }
end

local function completeStage(draft, state, stage, row, allocate, now, shared, json)
  local goods, reason = applySpecs(draft, stage.first_reward, shared, allocate, now, json)
  if not goods then return nil, reason end
  if not contains(state.finishStages, stage.id) then
    state.finishStages[#state.finishStages + 1] = stage.id
  end
  row.firstPass, row.FirstItemDrops, row.itemDrops = true, goods, json.array()
  row.info = stageInfo(draft, stage, now)
  return true
end

local function completeCream(draft, state, stage, row, allocate, now, shared, json, info, effective)
  local day = shared.clock:day(effective)
  if state.creamDay < day then state.creamDay, state.creamCount = day, 3 end
  if state.creamCount < 1 then return nil, "ACTIVITY_CREAM_EMPTY" end
  local specs = creamSpecs(stage)
  if not specs then return nil, "ACTIVITY_STAGE_LOCKED" end
  local goods, reason = applySpecs(draft, specs, shared, allocate, now, json)
  if not goods then return nil, reason end
  local first = not contains(state.finishStages, stage.id)
  if first then state.finishStages[#state.finishStages + 1] = stage.id end
  state.creamCount = state.creamCount - 1
  state.creamRuns = state.creamRuns + 1
  if shared.passport and shared.passport.activityScene then
    shared.passport.activityScene(draft, now, ACTIVITY_ID, SCENE_CREAM, 1)
  end
  row.firstPass, row.FirstItemDrops, row.itemDrops = first, json.array(), goods
  row.info = stageInfo(draft, stage, now)
  return true
end

local function numbered(source)
  local out = {}
  for key, value in pairs(source or {}) do out[tonumber(key) or key] = value end
  return out
end

local function copied(source)
  local out = {}
  for key, value in pairs(source or {}) do out[key] = value end
  return out
end

local function formationInfo(profile, scene, stage, json)
  local saved = profile.commonFormation
  if not saved then return {} end
  return { info = {
    uin = profile.actor.uin, sceneType = scene, stageId = stage.id,
    cardUid2Pos = numbered(saved.cardUid2Pos), buildUid2Pos = numbered(saved.buildUid2Pos),
    leaderCardId = saved.leaderCardId or 0,
    burstOrderSetting = saved.burstOrderSetting and copied(saved.burstOrderSetting) or json.array(),
  } }
end

function ActivityStage.bind(replies, profile, write, json, shared)
  local previousGet = replies.GetActivityAllReq
  replies.GetActivityAllReq = function(request, context)
    local result = {}
    if previousGet then
      local previous = previousGet(request, context)
      for key, value in pairs(previous or {}) do result[key] = value end
    end
    local info = getInfo()
    local state, now = readState(profile, shared, context and context.now)
    local list = json.array()
    for _, entry in ipairs(result.stageAct or {}) do
      if not entry.baseInfo or entry.baseInfo.activityId ~= ACTIVITY_ID then
        list[#list + 1] = entry
      end
    end
    if info then list[#list + 1] = view(profile, state, shared, info, json, now) end
    result.stageAct = list
    return result
  end

  local previousSchedule = replies.GetFeatureScheduleReq
  replies.GetFeatureScheduleReq = function(request, context)
    local result = previousSchedule and previousSchedule(request, context) or {}
    local info = getInfo()
    if info then
      local state, now = readState(profile, shared, context and context.now)
      local stageInfo = type(result.stageActInfo) == "table" and result.stageActInfo or {}
      result.stageActInfo = stageInfo
      local list = type(stageInfo.stageAct) == "table" and stageInfo.stageAct or {}
      local merged = {}
      for _, entry in ipairs(list) do
        if not entry.baseInfo or entry.baseInfo.activityId ~= ACTIVITY_ID then
          merged[#merged + 1] = entry
        end
      end
      merged[#merged + 1] = view(profile, state, shared, info, json, now)
      stageInfo.stageAct = merged
    end
    return result
  end

  local previousPrepareInfo = replies.GetStagePrepareInfoReq
  replies.GetStagePrepareInfoReq = function(request, context)
    if not (isActivityScene(request.sceneType) and validStageId(request.stageId)) then
      if previousPrepareInfo then return previousPrepareInfo(request, context) end
      return nil, "BATTLE_UNAVAILABLE"
    end
    local info = getInfo()
    if not info or not context or not context.session then return nil, "BATTLE_UNAVAILABLE" end
    local state, now = readState(profile, shared, context.now)
    if not activeWindow(state, now) then return nil, "ACTIVITY_LOCKED" end
    local stage = config("BaseStage", request.stageId)
    if not stage or stage.chapter_type ~= request.sceneType or stage.type ~= 1 then
      return nil, "ACTIVITY_STAGE_LOCKED"
    end
    if (request.prepareStoreSceneType ~= nil and request.prepareStoreSceneType ~= COMMON)
        or request.quickBattle == true or request.simulate == true then
      return nil, "INVALID_FORMATION"
    end
    if not stageAllowed(profile, state, info, request.sceneType, stage, now, shared) then
      return nil, "ACTIVITY_STAGE_LOCKED"
    end
    if request.sceneType == SCENE_CREAM
        and projectedCreamCount(state, shared.clock, now) < 1 then
      return nil, "ACTIVITY_CREAM_EMPTY"
    end
    context.session.prepareMap, context.session.prepareStage = stage.map_id, stage.id
    return formationInfo(profile, request.sceneType, stage, json)
  end

  local previousExit = replies.ExitStagePrepareReq
  replies.ExitStagePrepareReq = function(request, context)
    if not isActivityScene(request.sceneType) then
      if previousExit then return previousExit(request, context) end
      return {}
    end
    if context and context.session then
      context.session.prepareMap, context.session.prepareStage = nil, nil
      context.session.activityStageBattle = nil
    end
    return {}
  end

  local previousPrepare = replies.PrepareBattleReq
  local activityPrepare = write("PrepareBattleReq", function(draft, request, session, allocate, now)
    local info = getInfo()
    if not info then return nil, "BATTLE_UNAVAILABLE" end
    local state, effective = ensureState(draft, shared, now)
    local scene = request.sceneType
    if not isActivityScene(scene) then return nil, "BATTLE_UNAVAILABLE" end
    if not activeWindow(state, effective) then return nil, "ACTIVITY_LOCKED" end
    local stage = config("BaseStage", request.stageId)
    if not stage or stage.chapter_type ~= scene or stage.type ~= 1 then
      return nil, "ACTIVITY_STAGE_LOCKED"
    end
    if request.simulate or request.quickBattle
        or session.prepareStage ~= stage.id or session.prepareMap ~= stage.map_id then
      return nil, "INVALID_FORMATION"
    end
    if not stage.monster_group_list or #stage.monster_group_list ~= 1 then
      return nil, "ACTIVITY_STAGE_LOCKED"
    end
    if not stageAllowed(draft, state, info, scene, stage, effective, shared) then
      return nil, "ACTIVITY_STAGE_LOCKED"
    end
    if scene == SCENE_CREAM and projectedCreamCount(state, shared.clock, effective) < 1 then
      return nil, "ACTIVITY_CREAM_EMPTY"
    end
    local valid, reason = shared.teams.formation(draft, request, { prepareMap = stage.map_id }, json)
    if not valid then return nil, reason end
    local init, failure = shared.battle.initialize(draft, draft.cards, draft.commonFormation,
      stage, scene, false, allocate, shared, json)
    if not init then return nil, failure or "ACTIVITY_BATTLE_INVALID" end
    init.actorLeft.burstId = 1001
    return { init = init, stamp = now }
  end, nil, function(row)
    return { initData = shared.battle.expand(row.init), initMd5 = "" }
  end)
  replies.PrepareBattleReq = function(request, context)
    if isActivityScene(request.sceneType) and validStageId(request.stageId) then
      local response, reason, after, saved = activityPrepare(request, context)
      if response and saved and not saved.replayed then
        context.session.activityStageBattle = saved.receipt.result
      end
      return response, reason, after, saved
    end
    if previousPrepare then return previousPrepare(request, context) end
    return nil, "BATTLE_UNAVAILABLE"
  end

  -- The live battle verdict is still read from the frozen Unity objects, just
  -- like mainline and guild battles. Only the reward policy is local.
  local incoming
  local previousChallenge = replies.ChallengeStageReq
  local activityChallenge = write("ChallengeStageReq", function(draft, key, session, allocate, now)
    local info = getInfo()
    if not info then return nil, "BATTLE_UNAVAILABLE" end
    local state, effective = ensureState(draft, shared, now)
    local stage = config("BaseStage", key.stageId)
    local scene = key.sceneType
    if not stage or not isActivityScene(scene) or stage.chapter_type ~= scene then
      return nil, "ACTIVITY_BATTLE_INVALID"
    end
    if not activeWindow(state, effective) then return nil, "ACTIVITY_LOCKED" end
    if not stageAllowed(draft, state, info, scene, stage, effective, shared) then
      return nil, "ACTIVITY_STAGE_LOCKED"
    end
    local row = { sceneType = scene, stageId = stage.id, currentChapter = stage.chapter_id }
    if stage.type == 3 then
      if scene ~= SCENE_NORMAL or key.win ~= true or key.abort
          or (key.seqId and key.seqId ~= 0) or (incoming and incoming.battleData) then
        return nil, "ACTIVITY_BATTLE_INVALID"
      end
      local ok, failure = completeStage(draft, state, stage, row, allocate, now, shared, json)
      if not ok then return nil, failure end
      row.win = true
    else
      if stage.type ~= 1 then return nil, "ACTIVITY_STAGE_LOCKED" end
      local active = session.activityStageBattle
      if not active or active.stamp > now or active.init.simulate or active.init.quickBattle
          or active.init.seqId ~= key.seqId or active.init.stageId ~= stage.id
          or active.init.sceneType ~= scene
          or (BattleMgr and BattleMgr.isPlotBattle) then
        return nil, "ACTIVITY_BATTLE_INVALID"
      end
      local result, won = shared.battle.resolve(active, incoming, json)
      if not result then return nil, "ACTIVITY_BATTLE_INVALID" end
      row.win, row.init, row.data = won, active.init, {}
      for name, value in pairs(incoming.battleData or {}) do
        if name ~= "initData" then row.data[name] = value end
      end
      if won then
        local ok, failure
        if scene == SCENE_CREAM then
          ok, failure = completeCream(draft, state, stage, row, allocate, now, shared,
            json, info, effective)
        else
          ok, failure = completeStage(draft, state, stage, row, allocate, now, shared, json)
        end
        if not ok then return nil, failure end
      end
    end
    row.level, row.exp = draft.actor.level, draft.actor.exp
    return row
  end, nil, function(row)
    return {
      stageId = row.stageId, sceneType = row.sceneType, win = row.win,
      firstPass = row.firstPass or false, info = row.info, currentChapter = row.currentChapter,
      level = row.level, exp = row.exp,
      FirstItemDrops = row.FirstItemDrops or json.array(),
      itemDrops = row.itemDrops or json.array(), activityDrops = json.array(),
      battleData = row.init and shared.battle.complete(row) or nil,
    }
  end)
  replies.ChallengeStageReq = function(request, context)
    if isActivityScene(request.sceneType) and validStageId(request.stageId) then
      if (request.abort ~= nil and type(request.abort) ~= "boolean")
          or type(request.win) ~= "boolean" then
        return nil, "ACTIVITY_BATTLE_INVALID"
      end
      incoming = request
      local response, reason, after, saved = activityChallenge({
        seqId = request.seqId, sceneType = request.sceneType, stageId = request.stageId,
        abort = request.abort == true, win = request.win,
      }, context)
      incoming = nil
      if response and saved and not saved.replayed then
        context.session.activityStageBattle = nil
        context.session.prepareMap, context.session.prepareStage = nil, nil
      end
      return response, reason, after, saved
    end
    if previousChallenge then return previousChallenge(request, context) end
    return nil, "BATTLE_UNAVAILABLE"
  end

  local previousSweep = replies.SweepStageReq
  local activitySweep = write("SweepStageReq", function(draft, request, _, allocate, now)
    local info = getInfo()
    if not info then return nil, "DUNGEON_SWEEP_LOCKED" end
    local state, effective = ensureState(draft, shared, now)
    local stage = config("BaseStage", request.stageId)
    if not stage or stage.chapter_type ~= SCENE_CREAM or stage.type ~= 1
        or stage.sweep_type ~= 1 then
      return nil, "DUNGEON_SWEEP_LOCKED"
    end
    if not activeWindow(state, effective) then return nil, "ACTIVITY_LOCKED" end
    if not info.cream or info.cream.chapterId ~= stage.chapter_id
        or not contains(state.finishStages, info.cream.lockStage)
        or not contains(state.finishStages, stage.id) then
      return nil, "DUNGEON_SWEEP_LOCKED"
    end
    if state.creamCount < 1 then return nil, "ACTIVITY_CREAM_EMPTY" end
    local specs = creamSpecs(stage)
    if not specs then return nil, "DUNGEON_SWEEP_LOCKED" end
    local goods, reason = applySpecs(draft, specs, shared, allocate, now, json)
    if not goods then return nil, reason end
    state.creamCount = state.creamCount - 1
    state.creamRuns = state.creamRuns + 1
    if shared.passport and shared.passport.activityScene then
      shared.passport.activityScene(draft, now, ACTIVITY_ID, SCENE_CREAM, 1)
    end
    return {
      stageId = stage.id, rewards = goods, level = draft.actor.level,
      exp = draft.actor.exp, activityDrops = json.array(),
    }
  end)
  replies.SweepStageReq = function(request, context)
    local stage = config("BaseStage", request.stageId)
    if stage and stage.chapter_type == SCENE_CREAM and validStageId(stage.id) then
      return activitySweep(request, context)
    end
    if previousSweep then return previousSweep(request, context) end
    return nil, "DUNGEON_SWEEP_LOCKED"
  end

  local previousMiniGet = replies.ActivityGetMiniGameReq
  replies.ActivityGetMiniGameReq = function(request, context)
    if request.activityId ~= ACTIVITY_ID then
      if previousMiniGet then return previousMiniGet(request, context) end
      return nil, "ACTIVITY_LOCKED"
    end
    local info = getInfo()
    if not info or not info.mini then return nil, "ACTIVITY_LOCKED" end
    if request.gameId ~= MINI_GAME_ID then
      return nil, "ACTIVITY_LOCKED"
    end
    local state, now = readState(profile, shared, context and context.now)
    if not activeWindow(state, now) then return nil, "ACTIVITY_LOCKED" end
    return miniView(profile, state, shared, info, json, now)
  end

  local previousMiniPlay = replies.ActivityPlayMiniGameReq
  local miniPlayHandler = write("ActivityPlayMiniGameReq", function(draft, request, _, allocate, now)
    local info = getInfo()
    if not info or not info.mini then return nil, "ACTIVITY_LOCKED" end
    if request.activityId ~= ACTIVITY_ID or request.gameId ~= MINI_GAME_ID then
      return nil, "ACTIVITY_LOCKED"
    end
    local state, effective = ensureState(draft, shared, now)
    if not activeWindow(state, effective) then return nil, "ACTIVITY_LOCKED" end
    local records = request.records
    if type(records) ~= "table" then return nil, "INVALID_MINI" end
    local point = records.point
    if point == nil then point = 0 end
    if math.type(point) ~= "integer" or point < 0 or point > 0x7fffffff then
      return nil, "INVALID_MINI"
    end
    local counts = records.counts
    if counts == nil then counts = {} end
    if type(counts) ~= "table" then return nil, "INVALID_MINI" end
    local level = 0
    for key, value in pairs(counts) do
      local id = tonumber(key)
      if math.type(id) ~= "integer" then return nil, "INVALID_MINI" end
      if not positive(id) or id > 1000 or math.type(value) ~= "integer"
          or value < 0 or value > 1000000 then
        return nil, "INVALID_MINI"
      end
      if id == 1 and value > level then level = value end
    end
    local playSec = request.playSec
    if playSec == nil then playSec = 0 end
    if math.type(playSec) ~= "integer" or playSec < 0 or playSec > 86400 then
      return nil, "INVALID_MINI"
    end
    local recordStamp = records.stamp
    if recordStamp == nil then recordStamp = 0 end
    if math.type(recordStamp) ~= "integer" or recordStamp < 0 then
      return nil, "INVALID_MINI"
    end
    local mini = ensureMini(state, shared, effective)
    if level > mini.level then mini.level = level end
    mini.score = math.min(0x7fffffff, mini.score + point)
    if point > mini.highScore then mini.highScore = point end
    mini.dailyScore = math.min(0x7fffffff, mini.dailyScore + point)
    if mini.dailyNum < 0x7fffffff then mini.dailyNum = mini.dailyNum + 1 end
    if mini.dailyStat == TASK_NORMAL and miniDailyReady(info, mini) then
      mini.dailyStat = TASK_FINISHED
    end
    mini.records[#mini.records + 1] = {
      level = level, point = point, stamp = recordStamp > 0 and recordStamp or effective,
    }
    if #mini.records > 50 then table.remove(mini.records, 1) end
    if shared.passport and shared.passport.miniGame then
      shared.passport.miniGame(draft, now, ACTIVITY_ID, MINI_GAME_ID, 1)
    end
    return {}
  end)
  replies.ActivityPlayMiniGameReq = function(request, context)
    if request.activityId ~= ACTIVITY_ID then
      if previousMiniPlay then return previousMiniPlay(request, context) end
      return nil, "ACTIVITY_LOCKED"
    end
    return miniPlayHandler(request, context)
  end

  local previousMiniReward = replies.ActivityRewardMiniGameReq
  local miniRewardHandler = write("ActivityRewardMiniGameReq", function(draft, request, _, allocate, now)
    local info = getInfo()
    if not info or not info.mini then return nil, "ACTIVITY_LOCKED" end
    if request.activityId ~= ACTIVITY_ID or request.gameId ~= MINI_GAME_ID then
      return nil, "ACTIVITY_LOCKED"
    end
    local state, effective = ensureState(draft, shared, now)
    if not activeWindow(state, effective) then return nil, "ACTIVITY_LOCKED" end
    local mini = ensureMini(state, shared, effective)
    if mini.dailyStat >= TASK_REWARD then return nil, "ACTIVITY_TASK_CLAIMED" end
    if mini.dailyStat < TASK_FINISHED then return nil, "ACTIVITY_TASK_LOCKED" end
    local goods, reason = applySpecs(draft, info.mini.game_day_reward, shared, allocate, now, json)
    if not goods then return nil, reason end
    mini.dailyStat = TASK_REWARD
    return {
      gameId = MINI_GAME_ID, rewards = wrapDrops(json, goods),
      miniDailyStat = mini.dailyStat, extraCount = {[1] = mini.level},
    }
  end)
  replies.ActivityRewardMiniGameReq = function(request, context)
    if request.activityId ~= ACTIVITY_ID then
      if previousMiniReward then return previousMiniReward(request, context) end
      return nil, "ACTIVITY_LOCKED"
    end
    return miniRewardHandler(request, context)
  end

  local previousSignIn = replies.ActivityStageSignInReq
  local signInHandler = write("ActivityStageSignInReq", function(draft, request, _, allocate, now)
    local info = getInfo()
    if not info or request.activityId ~= ACTIVITY_ID then return nil, "SIGN_LOCKED" end
    local state, effective = ensureState(draft, shared, now)
    if not activeWindow(state, effective) then return nil, "SIGN_LOCKED" end
    local curDay = curDayAt(state, shared, effective)
    local available = math.min(curDay, info.checkinMax)
    local requested = request.signDay
    if requested == nil then requested = 0 end
    if math.type(requested) ~= "integer" or requested < 0 then return nil, "SIGN_LOCKED" end
    if available < 1 then return nil, "SIGN_LOCKED" end
    local claimed = {}
    for _, day in ipairs(state.signDay) do claimed[day] = true end
    local targets = {}
    if requested == 0 then
      for day = 1, available do
        if info.checkinByDay[day] and not claimed[day] then targets[#targets + 1] = day end
      end
      if #targets == 0 then return nil, "SIGN_CLAIMED" end
    else
      if requested > available or not info.checkinByDay[requested] then return nil, "SIGN_LOCKED" end
      if claimed[requested] then return nil, "SIGN_CLAIMED" end
      targets[1] = requested
    end
    local grants = {}
    for _, day in ipairs(targets) do
      local tuples, reason = tuplesFromSpecs(info.checkinByDay[day].reward)
      if not tuples then return nil, reason end
      for _, tuple in ipairs(tuples) do
        grants[#grants + 1] = tuple
      end
    end
    local goods, reason = applySpecs(draft, grants, shared, allocate, now, json)
    if not goods then return nil, reason end
    for _, day in ipairs(targets) do
      claimed[day] = true
      state.signDay[#state.signDay + 1] = day
    end
    table.sort(state.signDay)
    return {
      activityId = ACTIVITY_ID, rewards = wrapDrops(json, goods), curDay = curDay,
      signDay = copyArray(json, state.signDay),
    }
  end)
  replies.ActivityStageSignInReq = function(request, context)
    if request.activityId ~= ACTIVITY_ID then
      if previousSignIn then return previousSignIn(request, context) end
      return nil, "SIGN_LOCKED"
    end
    return signInHandler(request, context)
  end

  local previousShopBuy = replies.ActivityStageShopBuyReq
  local shopBuyHandler = write("ActivityStageShopBuyReq", function(draft, request, _, allocate, now)
    local info = getInfo()
    if not info then return nil, "SHOP_CLOSED" end
    local state, effective = ensureState(draft, shared, now)
    if not activeWindow(state, effective) then return nil, "SHOP_CLOSED" end
    local gridId, count = request.gridId, request.buyCount
    if not positive(gridId) or not positive(count) or count > 1000000000 then
      return nil, "INVALID_SHOP"
    end
    local grid = info.grids[gridId]
    if not grid then return nil, "INVALID_SHOP" end
    local bought = state.boughtItem[tostring(gridId)] or 0
    local limit = grid.sell_limit_time
    if limit == nil or (limit >= 0 and bought + count > limit) then return nil, "SHOP_LIMIT" end
    if type(grid.sell_price) ~= "table" or #grid.sell_price ~= 1
        or type(grid.item) ~= "table" or #grid.item == 0 then
      return nil, "INVALID_SHOP"
    end
    local priceKind, priceId, price = parseSpec(grid.sell_price[1])
    if priceKind ~= TUPLE_ITEM or not positive(priceId) or not positive(price)
        or price > 0x7fffffff // count then
      return nil, "INVALID_SHOP"
    end
    local totalPrice = price * count
    local costs = { { tupleType = priceKind, itemId = priceId, count = totalPrice } }
    local grants = {}
    for _, spec in ipairs(grid.item) do
      local grantKind, grantId, grantCount = parseSpec(spec)
      if not grantKind then return nil, "INVALID_SHOP" end
      if grantKind == TUPLE_ITEM then
        if grantCount > 0x7fffffff // count then return nil, "ITEM_OVERFLOW" end
        grants[#grants + 1] = { tupleType = grantKind, itemId = grantId, count = grantCount * count }
      else
        if count ~= 1 then return nil, "INVALID_SHOP" end
        grants[#grants + 1] = { tupleType = grantKind, itemId = grantId, count = grantCount }
      end
    end
    if not shared.wallet.check(draft, costs, shared, now) then return nil, "ITEM_NOT_ENOUGH" end
    local goods, reason = shared.rewards.apply(draft, costs, grants, shared, allocate, now)
    if not goods then return nil, reason end
    state.boughtItem[tostring(gridId)] = bought + count
    if priceId == info.tokenId then state.spentToken = state.spentToken + totalPrice end
    return { rewards = wrapDrops(json, goods), boughtItem = boughtMap(state) }
  end)
  replies.ActivityStageShopBuyReq = function(request, context)
    local grid = config("BaseActivityShopGrid", request.gridId)
    local stageConfig = config("BaseActivityStageConfig", CONFIG_ID)
    if grid and stageConfig and grid.activity_shop_id ~= stageConfig.shop_id and previousShopBuy then
      return previousShopBuy(request, context)
    end
    return shopBuyHandler(request, context)
  end

  local previousTaskReward = replies.ActivityStageTaskRewardReq
  local taskRewardHandler = write("ActivityStageTaskRewardReq", function(draft, request, _, allocate, now)
    local info = getInfo()
    if not info or request.activityId ~= ACTIVITY_ID then return nil, "ACTIVITY_TASK_LOCKED" end
    local state, effective = ensureState(draft, shared, now)
    if not activeWindow(state, effective) then return nil, "ACTIVITY_LOCKED" end
    local wanted = request.taskUid
    if wanted == nil then wanted = 0 end
    if math.type(wanted) ~= "integer" or wanted < 0 then return nil, "ACTIVITY_TASK_LOCKED" end
    local list = taskList(draft, state, shared, info, json)
    local chosen = {}
    if wanted == 0 then
      for _, task in ipairs(list) do
        if task.state == TASK_FINISHED then chosen[#chosen + 1] = task end
      end
      if #chosen == 0 then
        for _, task in ipairs(list) do
          if task.state == TASK_REWARD then return nil, "ACTIVITY_TASK_CLAIMED" end
        end
        return nil, "ACTIVITY_TASK_LOCKED"
      end
    else
      local found
      for _, task in ipairs(list) do
        if task.uid == wanted then found = task break end
      end
      if not found then
        local miniTasks = miniTaskList(draft, state, shared, info, json, state.mini)
        local miniTask
        for _, task in ipairs(miniTasks) do
          if task.uid == wanted then miniTask = task break end
        end
        if not miniTask then return nil, "ACTIVITY_TASK_LOCKED" end
        if miniTask.state == TASK_REWARD then return nil, "ACTIVITY_TASK_CLAIMED" end
        if miniTask.state ~= TASK_FINISHED then return nil, "ACTIVITY_TASK_LOCKED" end
        local row = config("BaseTask", miniTask.taskId)
        if not row then return nil, "INVALID_ITEM" end
        local goods, reason = applySpecs(draft, row.reward, shared, allocate, now, json)
        if not goods then return nil, reason end
        local mini = ensureMini(state, shared, effective)
        mini.taskClaimed[tostring(miniTask.taskId)] = true
        local change = json.array()
        change[1] = {
          uin = miniTask.uin, uid = miniTask.uid, taskId = miniTask.taskId,
          startStamp = miniTask.startStamp, value = miniTask.value,
          state = TASK_REWARD,
        }
        return { rewards = wrapDrops(json, goods), changeTask = change }
      end
      if found.state == TASK_REWARD then return nil, "ACTIVITY_TASK_CLAIMED" end
      if found.state ~= TASK_FINISHED then return nil, "ACTIVITY_TASK_LOCKED" end
      chosen[1] = found
    end
    local grants = {}
    for _, task in ipairs(chosen) do
      local row = config("BaseTask", task.taskId)
      if not row then return nil, "INVALID_ITEM" end
      local tuples, reason = tuplesFromSpecs(row.reward)
      if not tuples then return nil, reason end
      for _, tuple in ipairs(tuples) do
        grants[#grants + 1] = tuple
      end
    end
    local goods, reason = applySpecs(draft, grants, shared, allocate, now, json)
    if not goods then return nil, reason end
    local change = json.array()
    for _, task in ipairs(chosen) do
      state.taskClaimed[tostring(task.taskId)] = true
      change[#change + 1] = {
        uin = task.uin, uid = task.uid, taskId = task.taskId,
        startStamp = task.startStamp, value = task.value,
        state = TASK_REWARD,
      }
    end
    return { rewards = wrapDrops(json, goods), changeTask = change }
  end)
  replies.ActivityStageTaskRewardReq = function(request, context)
    if request.activityId ~= ACTIVITY_ID then
      if previousTaskReward then return previousTaskReward(request, context) end
      return nil, "ACTIVITY_TASK_LOCKED"
    end
    return taskRewardHandler(request, context)
  end
end

-- Push the full activity projection after the direct response was handled.
-- DungeonInfoWindow decrements its cached creamCount in the response callback;
-- replacing the cache afterwards with the authoritative server projection
-- keeps the final value correct (pushing earlier would double-decrement).
function ActivityStage.afterDispatch(saved, name, push, replies)
  if not saved or saved.replayed then return end
  if name ~= "SweepStageReq" and name ~= "ActivityStageSignInReq"
      and name ~= "ActivityStageShopBuyReq" and name ~= "ActivityStageTaskRewardReq" then
    return
  end
  if name == "SweepStageReq" then
    local result = saved.receipt and saved.receipt.result
    local stage = result and config("BaseStage", result.stageId)
    if not stage or stage.chapter_type ~= SCENE_CREAM then return end
  end
  local profile = saved.profile
  if not profile.activityStage or not replies or not replies.GetActivityAllReq then return end
  local now = profile.clock and profile.clock.seen or nil
  local payload = replies.GetActivityAllReq(nil, { now = now })
  push("GetActivityAllRsp", payload)
end

-- Add the JP-only window entries to the CN WinResConfig and route show_id=101.
-- The CN script cache also lacks the Jp1 plot type constant and shop refresh.
function ActivityStage.installClient(trace)
  local function log(message)
    if trace then trace(message) end
  end
  pcall(require, "PlotPlayData")
  local plotTypes = rawget(_G, "PLOT_PLAY_TYPE")
  if type(plotTypes) == "table" and plotTypes.ACTIVITY_NORAML == nil then
    plotTypes.ACTIVITY_NORAML = plotTypes.ACTIVE or 3
  end
  pcall(require, "ActivityDungeonData")
  pcall(require, "ActivityDungeonMgr")
  pcall(require, "ActivityDungeonService")
  pcall(require, "RedDot_ActivityDungeon")
  local ok, failure = pcall(function()
    local winRes = rawget(_G, "WinResConfig")
    if type(winRes) ~= "table" then
      log("activity-client-no-winres")
      return
    end
    local defs = {
      ActivityJp1DungeonWindow = { name = "ActivityJp1DungeonWindow", package = "ActivityDungeon0001",
        comName = "ActivityDungeonWindow", belowWindowOpr = "close" },
      ActivityJp1BossBattleWindow = { name = "ActivityJp1BossBattleWindow", package = "ActivityDungeon0001",
        comName = "BossBattleWindow" },
      ActivityJp1ChallengeWindow = { name = "ActivityJp1ChallengeWindow", package = "ActivityDungeon0001",
        comName = "ChallengeWindow" },
      ActivityJp1MaterialWindow = { name = "ActivityJp1MaterialWindow", package = "ActivityDungeon0001",
        comName = "MaterialWindow" },
      ActivityJp1PassportWindow = { name = "ActivityJp1PassportWindow", package = "ActivityDungeon0001",
        comName = "PassportWindow", belowWindowOpr = "close" },
      ActivityJp1PlotWindow = { name = "ActivityJp1PlotWindow", package = "ActivityDungeon0001",
        comName = "PlotWindow", belowWindowOpr = "close" },
      ActivityJp1ShopWindow = { name = "ActivityJp1ShopWindow", package = "ActivityDungeon0001",
        comName = "ShopWindow" },
      ActivityJp1SignWindow = { name = "ActivityJp1SignWindow", package = "ActivityDungeon0001",
        comName = "SignWindow" },
      ActivityJp1TaskWindow = { name = "ActivityJp1TaskWindow", package = "ActivityDungeon0001",
        comName = "TaskWindow" },
      ActivityJp1BuyLevelDesWindow = { name = "ActivityJp1BuyLevelDesWindow", package = "ActivityDungeon0001",
        comName = "BuyLevelDesWindow", notReopen = true },
      ActivityJp1PassportLevelUpTipsWindow = { name = "ActivityJp1PassportLevelUpTipsWindow",
        package = "ActivityDungeon0001", comName = "PassportUp_LevelUpTipsWindow", notReopen = true },
      ActivityPlayingScrewMiniGameWindow = { name = "ActivityPlayingScrewMiniGameWindow",
        package = "ActivityDungeon0001", comName = "MiniGameStartWindow", belowWindowOpr = "close" },
      ActivityPlayingScrewMiniGameTaskWindow = { name = "ActivityPlayingScrewMiniGameTaskWindow",
        package = "ActivityDungeon0001", comName = "MiniTaskWindow", belowWindowOpr = "hide" },
      ActivityPlayingScrewMiniGameMainWindow = { name = "ActivityPlayingScrewMiniGameMainWindow",
        package = "ActivityDungeon0001", comName = "MiniGameWindow", belowWindowOpr = "hide" },
      ActivityPlayingScrewMiniGameExplainWindow = { name = "ActivityPlayingScrewMiniGameExplainWindow",
        package = "ActivityDungeon0001", comName = "MiniExplainWindow", belowWindowOpr = "none" },
      ActivityPlayingScrewMiniGameStartTipsWindow = { name = "ActivityPlayingScrewMiniGameStartTipsWindow",
        package = "ActivityDungeon0001", comName = "MiniStartTipsWindow", belowWindowOpr = "none" },
      ActivityPlayingScrewMiniGameSubmitWindow = { name = "ActivityPlayingScrewMiniGameSubmitWindow",
        package = "ActivityDungeon0001", comName = "MiniStart_EndRewardWindow", belowWindowOpr = "none" },
      ActivityJp1PassportSpecialWindow = { name = "ActivityJp1PassportSpecialWindow",
        package = "ActivityDungeon0001", comName = "PassportSpecialWindow" },
    }
    for name, row in pairs(defs) do
      if winRes[name] == nil then winRes[name] = row end
    end
    local messages = rawget(_G, "WindowMsgEnum")
    if type(messages) == "table" and messages.CrossoverAct1_MiniGame == nil then
      messages.CrossoverAct1_MiniGame = {REFRESH_MINIGAME_INFO = 1, RESET = 2}
    end
    local redDot = rawget(_G, "RedDotActivityDungeon")
    if type(redDot) == "table" then
      -- The JP passport window passes its selected passId as a second argument.
      -- Keep the CN implementation untouched when only showId is supplied.
      if type(redDot.CanReward) == "function" and not redDot.standaloneJpPassReward then
        local original = redDot.CanReward
        redDot.CanReward = function(showId, passId)
          local passportData = rawget(_G, "PassportData")
          if passId ~= nil and passportData and type(passportData.GetPassInfo) == "function" then
            local info = passportData.GetPassInfo(passId)
            if info then
              local function rewardFor(id)
                for _, vv in pairs(info.rewards or {}) do
                  if vv.passId == id then return vv end
                end
              end
              local config = TableData.GetConfig(info.passPortId, "BaseBattlePassport")
              if config then
                for _, v in pairs(info.openList or {}) do
                  local reward = rewardFor(v) or {rewardLvs = {}}
                  if table.getLen(reward.rewardLvs or {}) < info.lv and config.level_max >= info.lv then
                    return true
                  end
                end
              end
            end
            return nil
          end
          return original(showId, passId)
        end
        redDot.standaloneJpPassReward = true
      end
      if type(redDot.DailyTaskComplete) == "function" and not redDot.standaloneJpPassDaily then
        local original = redDot.DailyTaskComplete
        redDot.DailyTaskComplete = function(showId, passId)
          local passportData = rawget(_G, "PassportData")
          if passId ~= nil and passportData and type(passportData.GetPassInfo) == "function" then
            local info = passportData.GetPassInfo(passId)
            if info then
              local config = TableData.GetConfig(info.passPortId, "BaseBattlePassport")
              if config and config.level_max > info.lv and config.group_id == 2 then
                for _, vv in pairs(info.dailyTask or {}) do
                  if vv.state == ProtoEnum.TASK_STATE.FINISHED then return true end
                end
              end
            end
            return false
          end
          return original(showId, passId)
        end
        redDot.standaloneJpPassDaily = true
      end
      if redDot.CrossoverAct01_TaskRewardable == nil then
        redDot.CrossoverAct01_TaskRewardable = function()
          if CrossoverAct01_MiniGameData then
            local info = CrossoverAct01_MiniGameData.GetMiniGameInfo(70441015)
            if info then
              for _, v in pairs(info.taskList) do
                if v.state == ProtoEnum.TASK_STATE.FINISHED then
                  return true
                end
              end
            end
          end
        end
      end
      if redDot.CrossoverAct01_DailyTaskRewardable == nil then
        redDot.CrossoverAct01_DailyTaskRewardable = function()
          if CrossoverAct01_MiniGameData then
            local info = CrossoverAct01_MiniGameData.GetMiniGameInfo(70441015)
            if info then
              local rewarded = info.miniDailyStat >= ProtoEnum.TASK_STATE.REWARD
              local finished = info.miniDailyStat >= ProtoEnum.TASK_STATE.FINISHED
              return finished and not rewarded
            end
          end
        end
      end
    end
    local dataModule = rawget(_G, "ActivityDungeonData")
    local mgr = rawget(_G, "ActivityDungeonMgr")
    local openWindow = rawget(_G, "OpenWindow")
    if mgr and type(mgr.OpenWindow) == "function" and not mgr.standaloneJp1Open then
      local original = mgr.OpenWindow
      mgr.OpenWindow = function(showId)
        if showId == SHOW_ID then
          if dataModule and dataModule.SaveShowId then dataModule.SaveShowId(showId) end
          local data = dataModule and dataModule.GetActivityData and dataModule.GetActivityData()
          if data and data.show_id == SHOW_ID and winRes.ActivityJp1DungeonWindow
              and type(openWindow) == "function" then
            openWindow(winRes.ActivityJp1DungeonWindow.name)
          end
          return
        end
        return original(showId)
      end
      mgr.standaloneJp1Open = true
    end
    if mgr and type(mgr.OpenActivityPlotWindow) == "function" and not mgr.standaloneJp1Review then
      local original = mgr.OpenActivityPlotWindow
      mgr.OpenActivityPlotWindow = function(showId)
        if showId == SHOW_ID then
          if dataModule and dataModule.SaveShowId then dataModule.SaveShowId(showId) end
          if winRes.ActivityJp1DungeonWindow and type(openWindow) == "function" then
            openWindow(winRes.ActivityJp1DungeonWindow.name, nil, showId)
          end
          return
        end
        return original(showId)
      end
      mgr.standaloneJp1Review = true
    end
    local net, proto = rawget(_G, "Net"), rawget(_G, "Proto")
    if net and proto and not ActivityStage._shopListener then
      local msg = proto.MsgName and proto.MsgName.ActivityStageShopBuyRsp
      if msg then
        local function refresh()
          local ui = rawget(_G, "UIMgr")
          local messages = rawget(_G, "WindowMsgEnum")
          if ui and messages and messages.ActivityDungeon
              and winRes.ActivityJp1ShopWindow then
            ui:SendWindowMessage(winRes.ActivityJp1ShopWindow.name,
              messages.ActivityDungeon.REFRESH_SHOP)
          end
        end
        net.AddListener(msg, refresh)
        ActivityStage._shopListener = refresh
      end
    end
    log("activity-client-installed")
  end)
  if not ok then log("activity-client-install-error " .. tostring(failure)) end
end

return ActivityStage