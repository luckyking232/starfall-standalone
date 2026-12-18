-- The D415 home window uses group 1. Dungeon passports have separate schedules.
local Passport = {}
-- The phase table contains no dates. Replay the latest regular phase first,
-- then the older ones in descending order. Both endpoints are local policy.
Passport.replayFrom = 1796072400 -- 2026-12-01 05:00 UTC+8
Passport.periodDays = 42
local clock, phases
local cycles = {
  {field="dailyTask", ids="day_task", kind="day"},
  {field="weeklyTask", ids="week_task", kind="week"},
  {field="totalTask", ids="period_task"},
}
-- Group 2 passports are bound to the Jp1 activity stage (show_id=101).
-- They live in their own state slot so old saves and the regular phase
-- snapshot keep their exact schema.
local jpPassIds = {70041810, 70041813}
local jpPassSet = {["70041810"]=true, ["70041813"]=true}
local jpActivityId = 70060581
local jpGameId = 70441015
local jpConfigs

local function isJpPhase(id)
  return jpPassSet[tostring(id)] == true
end

local function jpPassConfigs()
  if jpConfigs then return jpConfigs end
  jpConfigs = {}
  for _, id in ipairs(jpPassIds) do
    local row = TableData.GetConfig(id, "BaseBattlePassport")
    if row then jpConfigs[#jpConfigs+1] = row end
  end
  return jpConfigs
end

function Passport.install(_, shared)
  clock = shared.clock
end

local function integer(n, low, high)
  return math.type(n) == "integer" and n >= low and n <= (high or math.maxinteger)
end

-- Validation must also work before Lua tables are loaded on the slot screen.
-- All 28 regular D415 phases have 51 rewards per track (including level 0).
function Passport.valid(profile, codec)
  local state = profile.passport
  if state == nil then return true end
  local function object(t)
    return type(t) == "table" and t ~= codec.null and not codec.isArray(t)
  end
  if not object(state) or not integer(state.schema, 1, 1) or not integer(state.start, 0)
      or not integer(state.id, 70040010, 70040280) or state.id % 10 ~= 0
      or not integer(state.tier, 0, 2) or not integer(state.level, 0, 50)
      or not integer(state.exp, 0, 29) or (state.level == 50 and state.exp ~= 0)
      or not integer(state.week, 0) or not integer(state.weekExp, 0, 500)
      or not object(state.tasks) then return false end
  local mask = (1 << (state.level + 1)) - 1
  if not integer(state.free, 0, mask) or not integer(state.paid, 0, state.tier > 0 and mask or 0) then
    return false
  end
  for key, task in pairs(state.tasks) do
    if type(key) ~= "string" or not key:match("^%d%d%d%d%d%d%d%d$") or not object(task)
        or not integer(task.stamp, state.start) or not integer(task.value, 0, 0x7fffffff)
        or type(task.claimed) ~= "boolean" then return false end
  end
  local jp = profile.passportJp
  if jp ~= nil then
    if not object(jp) or not integer(jp.schema, 1, 1) or not object(jp.passes) then return false end
    for key, pass in pairs(jp.passes) do
      if type(key) ~= "string" or not jpPassSet[key] or not object(pass)
          or not integer(pass.level, 0, 10) or not integer(pass.exp, 0, 499)
          or (pass.level == 10 and pass.exp ~= 0)
          or not integer(pass.tier, 0, 1) or not integer(pass.day, 0)
          or not object(pass.tasks) then return false end
      local jpMask = (1 << (pass.level + 1)) - 1
      if not integer(pass.free, 0, jpMask) or not integer(pass.paid, 0, jpMask) then
        return false
      end
      for taskKey, task in pairs(pass.tasks) do
        local taskId = tonumber(taskKey)
        if type(taskKey) ~= "string" or not taskId or taskId < 70458101 or taskId > 70458110
            or tostring(taskId) ~= taskKey or not object(task)
            or not integer(task.stamp, 0) or not integer(task.value, 0, 0x7fffffff)
            or type(task.claimed) ~= "boolean" then return false end
      end
    end
  end
  return true
end

local function effective(profile, now)
  return math.max(now, profile.clock and profile.clock.seen or 0)
end

local function unlocked(profile)
  return profile.actor.level >= TableData.GetConfig(10111, "BaseFeature").level -- HOME_TASK
end

function Passport.period(profile, now)
  local duration = Passport.periodDays * 86400
  local index = (effective(profile, now) - Passport.replayFrom) // duration
  local start = Passport.replayFrom + index * duration
  return start, start + duration, index
end

local function phase(profile, now)
  if not phases then
    phases = {}
    for _, row in pairs(TableData.GetTable("BaseBattlePassport")) do
      if row.group_id == 1 then phases[#phases+1] = row end
    end
    table.sort(phases, function(a, b) return a.id > b.id end)
  end
  local start, finish, index = Passport.period(profile, now)
  return phases[index % #phases + 1], start, finish
end

function Passport.periodFor(profile, now, id)
  if isJpPhase(id) then
    local activity = profile.activityStage
    if not activity then return nil end
    return activity.startStamp, activity.endStamp, 0
  end
  return Passport.period(profile, now)
end

function Passport.isActive(id, profile, now)
  if isJpPhase(id) then
    local activity = profile.activityStage
    if not activity then return false end
    now = effective(profile, now)
    return now >= activity.startStamp and now < activity.endStamp
  end
  return unlocked(profile) and phase(profile, now).id == id
end

-- A read never initializes or rolls over the stored snapshot. The next
-- committed operation persists the new cycle only in that slot.
local function current(profile, now, write)
  now = effective(profile, now)
  local config, start, finish = phase(profile, now)
  local week = clock:start("week", now)
  local state = profile.passport
  if not state or state.id ~= config.id or state.start ~= start then
    state = {schema=1, id=config.id, start=start, tier=0, level=0, exp=0, free=0, paid=0,
      week=week, weekExp=0, tasks={}}
  end
  if write then
    if state.week ~= week then state.week, state.weekExp = week, 0 end
    profile.passport = state
  end
  return state, config, finish
end

local function tasks(state, config, now, visit)
  for _, group in ipairs(cycles) do
    local stamp = group.kind and math.max(state.start, clock:start(group.kind, now)) or state.start
    for _, id in ipairs(config[group.ids]) do
      local row = TableData.GetConfig(id, "BaseTask")
      local key = tostring(id)
      local task = state.tasks[key]
      if not task or task.stamp ~= stamp then
        -- The active session has logged in on this game day. No backfill.
        task = {stamp=stamp, value=row.task_condition == 500 and 1 or 0, claimed=false}
      end
      local uid = clock:day(stamp) * 100000000 + id
      visit(row, task, key, uid, group.field)
    end
  end
end

local function advance(state, row, task, key, amount)
  local target = row.task_parameter[1]
  if task.claimed or task.value >= target then return end
  task.value = task.value + math.min(target - task.value, amount)
  state.tasks[key] = task
end

-- Group 2 (Jp1 activity passport) state. Daily tasks reset at the shared
-- 05:00 boundary and only track events in the current session day.
local function jpDayStamp(now) return clock:start("day", now) end

local function jpResetValue(row)
  return row and row.task_condition == 500 and 1 or 0
end

local function jpNewPass(config, dayStamp)
  local tasks = {}
  for _, id in ipairs(config.day_task or {}) do
    local row = TableData.GetConfig(id, "BaseTask")
    tasks[tostring(id)] = {stamp=dayStamp, value=jpResetValue(row), claimed=false}
  end
  return {level=0, exp=0, free=0, paid=0, tier=0, day=dayStamp, tasks=tasks}
end

local function jpCopyPass(stored, config, dayStamp)
  local copy = {level=stored.level, exp=stored.exp, free=stored.free, paid=stored.paid,
    tier=stored.tier or 0, day=dayStamp, tasks={}}
  local rollover = stored.day ~= dayStamp
  for _, id in ipairs(config.day_task or {}) do
    local key, row = tostring(id), TableData.GetConfig(id, "BaseTask")
    local task = stored.tasks[key]
    if rollover then
      copy.tasks[key] = {stamp=dayStamp, value=jpResetValue(row), claimed=false}
    elseif task then
      copy.tasks[key] = {stamp=task.stamp, value=task.value, claimed=task.claimed}
    else
      copy.tasks[key] = {stamp=dayStamp, value=jpResetValue(row), claimed=false}
    end
  end
  return copy
end

-- Read-only snapshot used by GetBattlePassInfoReq (must never mutate a slot).
local function jpSnapshot(profile, now)
  local activity = profile.activityStage
  if not activity then return nil end
  now = effective(profile, now)
  local dayStamp = jpDayStamp(now)
  local source = profile.passportJp
  local passes = {}
  for _, config in ipairs(jpPassConfigs()) do
    local key = tostring(config.id)
    local stored = source and source.passes and source.passes[key]
    passes[key] = stored and jpCopyPass(stored, config, dayStamp)
      or jpNewPass(config, dayStamp)
  end
  return {schema=1, passes=passes}
end

local function jpWritable(draft, now)
  if not draft.activityStage then return nil end
  now = effective(draft, now)
  local dayStamp = jpDayStamp(now)
  local state = draft.passportJp
  if not state or state.schema ~= 1 or type(state.passes) ~= "table" then
    state = {schema=1, passes={}}
    draft.passportJp = state
  end
  for _, config in ipairs(jpPassConfigs()) do
    local key = tostring(config.id)
    local pass = state.passes[key]
    if not pass then
      state.passes[key] = jpNewPass(config, dayStamp)
    else
      if type(pass.tasks) ~= "table" then pass.tasks = {} end
      if pass.day ~= dayStamp then
        for _, id in ipairs(config.day_task or {}) do
          local row = TableData.GetConfig(id, "BaseTask")
          pass.tasks[tostring(id)] = {stamp=dayStamp, value=jpResetValue(row), claimed=false}
        end
        pass.day = dayStamp
      end
      for _, id in ipairs(config.day_task or {}) do
        local taskKey = tostring(id)
        if not pass.tasks[taskKey] then
          local row = TableData.GetConfig(id, "BaseTask")
          pass.tasks[taskKey] = {stamp=dayStamp, value=jpResetValue(row), claimed=false}
        end
      end
    end
  end
  return state
end

local function jpAdvance(pass, row, amount)
  local task = pass and pass.tasks[tostring(row.id)]
  local target = row.task_parameter and row.task_parameter[1] or 0
  if not task or task.claimed or task.value >= target or amount <= 0 then return end
  task.value = math.min(target, task.value + amount)
  pass.tasks[tostring(row.id)] = task
end

function Passport.settle(profile, shared, now)
  if not profile.activityStage then return end
  jpWritable(profile, now)
end

function Passport.progressJp(draft, now, condition, activityId, target, amount)
  if not unlocked(draft) or amount == nil or amount <= 0 then return true end
  now = effective(draft, now)
  local activity = draft.activityStage
  if not activity or now >= activity.endStamp then return true end
  local state = jpWritable(draft, now)
  for _, config in ipairs(jpPassConfigs()) do
    local pass = state.passes[tostring(config.id)]
    for _, id in ipairs(config.day_task or {}) do
      local row = TableData.GetConfig(id, "BaseTask")
      local p = row and row.task_parameter or {}
      if row and row.task_condition == condition and p[2] == activityId
          and (p[3] == nil or p[3] == 0 or p[3] == target) then
        jpAdvance(pass, row, amount)
      end
    end
  end
  return true
end

function Passport.activityScene(draft, now, activityId, scene, amount)
  return Passport.progressJp(draft, now, 264, activityId, scene, amount)
end

function Passport.miniGame(draft, now, activityId, gameId, amount)
  return Passport.progressJp(draft, now, 267, activityId, gameId, amount)
end

local function jpTrack(draft, now, spent)
  if not unlocked(draft) then return end
  local activity = draft.activityStage
  if not activity or now >= activity.endStamp then return end
  local state = jpWritable(draft, now)
  for _, config in ipairs(jpPassConfigs()) do
    local pass = state.passes[tostring(config.id)]
    for _, id in ipairs(config.day_task or {}) do
      local row = TableData.GetConfig(id, "BaseTask")
      if row and row.task_condition == 400 then
        local total, item = 0, row.task_parameter[2]
        for _, change in ipairs(spent) do
          if change.itemId == item then total = total + change.count end
        end
        jpAdvance(pass, row, total)
      end
    end
  end
end

-- Record only the results of a successful pool draw. Tickets, opal payments,
-- duplicate conversions and member grants are not reliable draw counters.
function Passport.recordDraws(draft, now, amount)
  if not unlocked(draft) then return end
  now = effective(draft, now)
  local state, config = current(draft, now, true)
  tasks(state, config, now, function(row, task, key)
    if row.task_condition == 504 then advance(state, row, task, key, amount) end
  end)
end

-- Called after actual reservations and grants, in the same draft.
function Passport.track(draft, now, spent, granted)
  local function relevant(list, id)
    for _, change in ipairs(list) do if change.itemId == id then return true end end
  end
  if not (relevant(spent, 21000004) or relevant(spent, 21000003) or relevant(granted, 21000015)) then
    return true
  end
  if not unlocked(draft) then return true end
  now = effective(draft, now)
  local state, config = current(draft, now, true)
  tasks(state, config, now, function(row, task, key)
    local source = row.task_condition == 400 and spent or row.task_condition == 401 and granted
    if not source then return end
    local id = row.task_parameter[2]
    for _, change in ipairs(source) do
      if change.itemId == id then advance(state, row, task, key, change.count) end
    end
  end)
  jpTrack(draft, now, spent)
  return true
end

local function tracks(config, state)
  local list = {}
  for _, id in ipairs(config.pass_ids) do
    local open = TableData.GetConfig(id, "BaseBattlePass").open
    if open or state.tier > 0 then
      list[#list+1] = {id=id, field=open and "free" or "paid"}
    end
  end
  return list
end

local function info(profile, now, codec)
  now = effective(profile, now)
  local state, config, finish = current(profile, now)
  local result = {passPortId=config.id, endStamp=finish, isUnLock=state.tier > 0,
    lv=state.level, exp=state.exp, expLimit=state.week == clock:start("week", now) and state.weekExp or 0,
    openList=codec.array(), rewards=codec.array(),
    dailyTask=codec.array(), weeklyTask=codec.array(), totalTask=codec.array()}
  for i, track in ipairs(tracks(config, state)) do
    local levels = codec.array()
    for level = 0, state.level do
      if state[track.field] & (1 << level) ~= 0 then levels[#levels+1] = level end
    end
    result.openList[i] = track.id
    result.rewards[i] = {passId=track.id, rewardLvs=levels}
  end
  local status = ProtoEnum.TASK_STATE
  tasks(state, config, now, function(row, task, _, uid, field)
    local completed = task.value >= row.task_parameter[1]
    result[field][#result[field]+1] = {uin=profile.actor.uin, uid=uid, taskId=row.id,
      value=task.value, startStamp=task.stamp,
      state=task.claimed and status.REWARD or completed and status.FINISHED or status.NORMAL}
  end)
  return result
end

local function levels(config)
  local rows = {}
  for _, row in pairs(TableData.GetTable("BaseBattlePassLevel")) do
    if row.type == config.grow_model_id then rows[row.level] = row end
  end
  return rows
end

local function addExp(state, config, amount)
  local rows, left = levels(config), amount
  while state.level < config.level_max and left > 0 do
    local need = rows[state.level].next_exp - state.exp
    if left < need then
      state.exp, left = state.exp + left, 0
    else
      state.level, state.exp, left = state.level + 1, 0, left - need
    end
  end
  return amount - left
end

local function jpShowInfo(profile, pass, config, activity, codec)
  local result = {passPortId=config.id, endStamp=activity.endStamp, isUnLock=pass.tier > 0,
    lv=pass.level, exp=pass.exp, expLimit=0,
    openList=codec.array(), rewards=codec.array(),
    dailyTask=codec.array(), weeklyTask=codec.array(), totalTask=codec.array()}
  for i, track in ipairs(tracks(config, pass)) do
    local levels = codec.array()
    for level = 0, pass.level do
      if pass[track.field] & (1 << level) ~= 0 then levels[#levels+1] = level end
    end
    result.openList[i] = track.id
    result.rewards[i] = {passId=track.id, rewardLvs=levels}
  end
  local status = ProtoEnum.TASK_STATE
  for _, id in ipairs(config.day_task or {}) do
    local row = TableData.GetConfig(id, "BaseTask")
    local task = pass.tasks[tostring(id)]
    if row and task then
      local target = row.task_parameter[1] or 0
      local uid = clock:day(task.stamp) * 100000000 + id
      result.dailyTask[#result.dailyTask+1] = {uin=profile.actor.uin, uid=uid, taskId=row.id,
        value=task.value, startStamp=task.stamp,
        state=task.claimed and status.REWARD or task.value >= target and status.FINISHED or status.NORMAL}
    end
  end
  return result
end

local function jpInfoList(profile, now, codec)
  local activity = profile.activityStage
  if not activity then return nil end
  now = effective(profile, now)
  if now >= activity.endStamp then return nil end
  local snapshot = jpSnapshot(profile, now)
  local list = codec.array()
  for _, config in ipairs(jpPassConfigs()) do
    list[#list+1] = jpShowInfo(profile, snapshot.passes[tostring(config.id)], config, activity, codec)
  end
  return list
end

-- The local purchase module checks the catalog and handles all other grants.
-- Only the black tier and its upgrade include 21000007, worth ten levels.
function Passport.activate(draft, product, now)
  if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
  if isJpPhase(product.passport_id) then
    local activity = draft.activityStage
    if not activity then return nil, "PASSPORT_LOCKED" end
    local stamp = effective(draft, now)
    if stamp < activity.startStamp or stamp >= activity.endStamp then
      return nil, "PASSPORT_EXPIRED"
    end
    local config = TableData.GetConfig(product.passport_id, "BaseBattlePassport")
    if not config or config.group_id ~= 2 then return nil, "PASSPORT_EXPIRED" end
    local jpState = jpWritable(draft, stamp)
    if not jpState then return nil, "PASSPORT_LOCKED" end
    local pass = jpState.passes[tostring(config.id)]
    if not pass then return nil, "PASSPORT_EXPIRED" end
    local kind = product.type
    if kind == 4 and pass.tier == 0 then
      pass.tier = 1
    elseif (kind == 6 and pass.tier == 0) or (kind == 7 and pass.tier == 1) then
      for _, raw in ipairs(product.rewards or {}) do
        local amount = raw:match("^1:21000007:(%d+)$")
        if amount then addExp(pass, config, tonumber(amount)) end
      end
      pass.tier = 2
    else
      return nil, "PASSPORT_LOCKED"
    end
    return true
  end
  local state, config = current(draft, now, true)
  if product.passport_id ~= config.id then return nil, "PASSPORT_EXPIRED" end
  local kind = product.type
  if kind == 4 and state.tier == 0 then
    state.tier = 1
  elseif (kind == 6 and state.tier == 0) or (kind == 7 and state.tier == 1) then
    for _, raw in ipairs(product.rewards) do
      local amount = raw:match("^1:21000007:(%d+)$")
      if amount then addExp(state, config, tonumber(amount)) end
    end
    state.tier = 2
  else
    return nil, "PASSPORT_LOCKED"
  end
  return true
end

local function appendItems(out, raw)
  for _, tuple in ipairs(raw) do
    local item, count = tuple:match("^1:(%d+):(%d+)$")
    if not item then return false end
    out[#out+1] = {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=tonumber(item), count=tonumber(count)}
  end
  return #raw > 0
end

-- GetBattlePassInfoRsp updates the home cache and red dots. An open window
-- also holds a separate selected row. Its cross-day handler refreshes the
-- task renderer, but cannot resolve an expired phase in the new list.
function Passport.refresh(replies, now, push)
  if not PassportData then return end
  local selected = PassportData.info
  local response = replies.GetBattlePassInfoReq({}, {now=now})
  push("GetBattlePassInfoRsp", response)
  local window = WinResConfig and WinResConfig.PassportWindow
  if not selected or not window or not UIMgr:IsWindowOpen(window.name) then return end
  local nextPhase = response.info[1]
  if nextPhase and nextPhase.passPortId == selected.passPortId and nextPhase.endStamp == selected.endStamp then
    PassportData.info = PassportData.GetPassInfo(selected.passPortId)
    UIMgr:SendWindowMessage(window.name, WindowMsgEnum.Common.E_MSG_CROSS_DAY)
    return
  end
  for _, name in ipairs({"PassportLevelUpTipsWindow", "PassportBuyLevelWindow", "PassportBuyWindow", "PassportWindow"}) do
    local entry = WinResConfig[name]
    if entry and UIMgr:IsWindowOpen(entry.name) then UIMgr:CloseWindow(entry.name) end
  end
  FloatTipsUtil.ShowWarnTips("本期凭证已结束，请重新进入")
end

function Passport.bind(replies, profile, write, codec, shared)
  clock = shared.clock
  replies.GetBattlePassInfoReq = function(_, context)
    local now = context and context.now or clock:now()
    local list = codec.array()
    if unlocked(profile) then list[#list+1] = info(profile, now, codec) end
    local jp = jpInfoList(profile, now, codec)
    if jp then
      for _, row in ipairs(jp) do list[#list+1] = row end
    end
    return {info=list}
  end

  write("BattlePassTaskRewardReq", function(draft, request, _, _, now)
    if isJpPhase(request.phaseId) then
      if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
      now = effective(draft, now)
      local activity = draft.activityStage
      if not activity or now >= activity.endStamp then return nil, "PASSPORT_EXPIRED" end
      local config = TableData.GetConfig(request.phaseId, "BaseBattlePassport")
      local state = jpWritable(draft, now)
      local pass = config and state and state.passes[tostring(config.id)]
      if not pass then return nil, "PASSPORT_EXPIRED" end
      local wanted = request.taskUid or 0
      if math.type(wanted) ~= "integer" or wanted < 0 then return nil, "PASSPORT_EMPTY" end
      local gained, shown = 0, 0
      for _, id in ipairs(config.day_task or {}) do
        local row = TableData.GetConfig(id, "BaseTask")
        local task = row and pass.tasks[tostring(id)]
        if row and task then
          local uid = clock:day(task.stamp) * 100000000 + id
          local target = row.task_parameter[1] or 0
          if (wanted == 0 or wanted == uid) and not task.claimed and task.value >= target then
            local amount = 0
            if pass.level < config.level_max then
              amount = addExp(pass, config, math.min(row.passport_exp or 0, 500))
            end
            task.claimed = true
            pass.tasks[tostring(id)] = task
            gained, shown = gained + amount, shown + 1
          end
        end
      end
      if shown == 0 then return nil, "PASSPORT_EMPTY" end
      return {exp=gained, info=jpShowInfo(draft, pass, config, activity, codec)}
    end
    if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
    now = effective(draft, now)
    local state, config = current(draft, now, true)
    if request.phaseId ~= config.id then return nil, "PASSPORT_EXPIRED" end
    if state.level >= config.level_max or state.weekExp >= config.exp_max then return nil, "PASSPORT_LIMIT" end
    local gained = 0
    tasks(state, config, now, function(row, task, key, uid)
      if (request.taskUid == 0 or request.taskUid == uid)
          and not task.claimed and task.value >= row.task_parameter[1] then
        local amount = addExp(state, config, math.min(row.passport_exp, config.exp_max - state.weekExp))
        if amount > 0 then
          gained, state.weekExp = gained + amount, state.weekExp + amount
          task.claimed, state.tasks[key] = true, task
        end
      end
    end)
    if gained == 0 then return nil, "PASSPORT_EMPTY" end
    return {exp=gained, info=info(draft, now, codec)}
  end)

  write("BattlePassBuyLevelReq", function(draft, request, _, allocate, now)
    if isJpPhase(request.phaseId) then
      if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
      now = effective(draft, now)
      local activity = draft.activityStage
      if not activity or now >= activity.endStamp then return nil, "PASSPORT_EXPIRED" end
      local config = TableData.GetConfig(request.phaseId, "BaseBattlePassport")
      local state = jpWritable(draft, now)
      local pass = config and state and state.passes[tostring(config.id)]
      if not pass then return nil, "PASSPORT_EXPIRED" end
      if not integer(request.buyLevel, 1, config.level_max - pass.level) then return nil, "PASSPORT_LIMIT" end
      local costs, rows, target = {}, levels(config), pass.level + request.buyLevel
      for level = pass.level + 1, target do
        local row = rows[level]
        if not row or not appendItems(costs, row.next_cost) then return nil, "INVALID_ITEM" end
      end
      local batch, code = shared.wallet.apply(draft, costs, {}, shared, allocate, now)
      if not batch then return nil, code end
      pass.level = target
      if target == config.level_max then pass.exp = 0 end
      return {phaseId=config.id, level=target}
    end
    if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
    local state, config = current(draft, now, true)
    if request.phaseId ~= config.id then return nil, "PASSPORT_EXPIRED" end
    if not integer(request.buyLevel, 1, config.level_max - state.level) then return nil, "PASSPORT_LIMIT" end
    local costs, rows, target = {}, levels(config), state.level + request.buyLevel
    -- The original preview prices destination rows, including level 50.
    for level = state.level + 1, target do
      if not appendItems(costs, rows[level].next_cost) then return nil, "INVALID_ITEM" end
    end
    local batch, code = shared.wallet.apply(draft, costs, {}, shared, allocate, now)
    if not batch then return nil, code end
    state.level = target
    if target == config.level_max then state.exp = 0 end
    return {phaseId=config.id, level=target}
  end)

  write("BattlePassGetRewardReq", function(draft, request, _, allocate, now)
    if isJpPhase(request.phaseId) then
      if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
      now = effective(draft, now)
      local activity = draft.activityStage
      if not activity or now >= activity.endStamp then return nil, "PASSPORT_EXPIRED" end
      local config = TableData.GetConfig(request.phaseId, "BaseBattlePassport")
      local state = jpWritable(draft, now)
      local pass = config and state and state.passes[tostring(config.id)]
      if not pass then return nil, "PASSPORT_EXPIRED" end
      local all = request.rewardAll == true
      local grants, allowed = {}, false
      local function claimTrack(track, onlyLevel)
        local rows = {}
        for _, row in pairs(TableData.GetTable("BaseBattlePassReward")) do
          if row.pass_id == track.id then rows[row.level] = row end
        end
        if onlyLevel ~= nil then
          local row = rows[onlyLevel]
          if not row or not row.reward or #row.reward == 0 then return nil, "PASSPORT_EMPTY" end
          local bit = 1 << onlyLevel
          if pass[track.field] & bit ~= 0 then return nil, "PASSPORT_EMPTY" end
          if not appendItems(grants, row.reward) then return nil, "INVALID_ITEM" end
          pass[track.field] = pass[track.field] | bit
          return true
        end
        local found = false
        for level = 1, pass.level do
          local row = rows[level]
          if row and row.reward and #row.reward > 0 then
            local bit = 1 << level
            if pass[track.field] & bit == 0 then
              if not appendItems(grants, row.reward) then return nil, "INVALID_ITEM" end
              pass[track.field] = pass[track.field] | bit
              found = true
            end
          end
        end
        return true, found
      end
      if all then
        for _, track in ipairs(tracks(config, pass)) do
          allowed = true
          local ok, reason = claimTrack(track, nil)
          if not ok then return nil, reason end
        end
      else
        if not integer(request.rewardLv, 0, pass.level) then return nil, "PASSPORT_EMPTY" end
        for _, track in ipairs(tracks(config, pass)) do
          if request.passId == track.id then
            allowed = true
            local ok, reason = claimTrack(track, request.rewardLv)
            if not ok then return nil, reason end
          end
        end
      end
      if not allowed then return nil, "PASSPORT_LOCKED" end
      if #grants == 0 then return nil, "PASSPORT_EMPTY" end
      local batch, reason = shared.wallet.apply(draft, {}, grants, shared, allocate, now)
      if not batch then return nil, reason end
      local goods, code = shared.wallet.rewardTuples(batch)
      if not goods then return nil, code end
      return {goods=goods, info=jpShowInfo(draft, pass, config, activity, codec)}
    end
    if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
    local state, config = current(draft, now, true)
    if request.phaseId ~= config.id then return nil, "PASSPORT_EXPIRED" end
    local all = request.rewardAll == true
    if not all and not integer(request.rewardLv, 0, state.level) then return nil, "PASSPORT_EMPTY" end
    local grants, allowed = {}, false
    for _, track in ipairs(tracks(config, state)) do
      if all or request.passId == track.id then
        allowed = true
        local rows = {}
        for _, row in pairs(TableData.GetTable("BaseBattlePassReward")) do
          if row.pass_id == track.id then rows[row.level] = row end
        end
        for level = 0, state.level do
          local bit = 1 << level
          if (all or level == request.rewardLv) and state[track.field] & bit == 0 then
            if not rows[level] or not appendItems(grants, rows[level].reward) then return nil, "INVALID_ITEM" end
            state[track.field] = state[track.field] | bit
          end
        end
      end
    end
    if not allowed then return nil, "PASSPORT_LOCKED" end
    if #grants == 0 then return nil, "PASSPORT_EMPTY" end
    local batch, reason = shared.wallet.apply(draft, {}, grants, shared, allocate, now)
    if not batch then return nil, reason end
    local goods, code = shared.wallet.rewardTuples(batch)
    if not goods then return nil, code end
    return {goods=goods, info=info(draft, now, codec)}
  end)
end

return Passport
