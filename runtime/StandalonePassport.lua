-- The D415 home window uses group 1. Dungeon passports have separate schedules.
local Passport = {}
-- The phase table contains no dates. Replay the latest regular phase first,
-- then the older ones in descending order. Both endpoints are local policy.
Passport.replayFrom = 1796072400 -- 2026-12-01 05:00 UTC+8
Passport.periodDays = 42
local clock, phases, byId
local cycles = {
  {field="dailyTask", ids="day_task", kind="day"},
  {field="weeklyTask", ids="week_task", kind="week"},
  {field="totalTask", ids="period_task"},
}
-- These two group 2 passports are bound to the Jp1 activity stage (show_id=101).
-- They live in their own state slot so old saves and the regular phase
-- snapshot keep their exact schema.
local jpPassIds = {70041810, 70041813}
-- Slot validation runs before TableData is available. Each pass has five
-- distinct daily task IDs and tracks rewards for levels 1 through 10.
local jpFirstTask = {["70041810"]=70458101, ["70041813"]=70458106}
local function isJpPhase(id)
  return math.type(id) == "integer" and jpFirstTask[tostring(id)] ~= nil
end

function Passport.install(_, shared)
  clock = shared.clock
end

local function integer(n, low, high)
  return math.type(n) == "integer" and n >= low and n <= (high or math.maxinteger)
end

-- Validation must also work before Lua tables are loaded on the slot screen.
local function validEvents(profile, codec)
  local function object(t)
    return type(t) == "table" and t ~= codec.null and not codec.isArray(t)
  end
  if profile.eventPassports ~= nil then
    if not object(profile.eventPassports) then return false end
    for key, pass in pairs(profile.eventPassports) do
      if not object(pass) or not integer(pass.id, 70041010, 70041400) or pass.id % 10 ~= 0
          or tostring(pass.id) ~= key or pass.tier ~= 1 or pass.start ~= 0
          or not integer(pass.level, 0, 10) or not integer(pass.exp, 0, 499)
          or not integer(pass.weekExp, 0, 5000) or (pass.level == 10 and pass.exp ~= 0)
          or not object(pass.tasks) then return false end
      local mask = (1 << (pass.level + 1)) - 1
      if not integer(pass.free, 0, mask) or not integer(pass.paid, 0, mask) then return false end
      for id, task in pairs(pass.tasks) do
        if type(id) ~= "string" or not id:match("^%d%d%d%d%d%d%d%d$") or not object(task)
            or not integer(task.stamp, 0) or not integer(task.value, 0, 0x7fffffff)
            or type(task.claimed) ~= "boolean" then return false end
      end
    end
  end
  return true
end

-- All 28 regular D415 phases have 51 rewards per track (including level 0).
local function validState(state, codec)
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
  return true
end

local function validJp(jp, codec)
  if jp == nil then return true end
  local function object(t)
    return type(t) == "table" and t ~= codec.null and not codec.isArray(t)
  end
  if not object(jp) or not integer(jp.schema, 1, 1) or not object(jp.passes) then return false end
  for key, pass in pairs(jp.passes) do
    local first = jpFirstTask[key]
    if not first or not object(pass) or not integer(pass.level, 0, 10)
        or not integer(pass.exp, 0, 499) or (pass.level == 10 and pass.exp ~= 0)
        or not integer(pass.tier, 0, 1) or not integer(pass.day, 0)
        or not object(pass.tasks) then return false end
    local mask = (1 << (pass.level + 1)) - 2
    if not integer(pass.free, 0, mask) or not integer(pass.paid, 0, pass.tier == 1 and mask or 0)
        or (pass.free | pass.paid) & 1 ~= 0 then return false end
    for taskKey, task in pairs(pass.tasks) do
      local id = tonumber(taskKey)
      if not integer(id, first, first+4) or tostring(id) ~= taskKey or not object(task)
          or not integer(task.stamp, pass.day, pass.day) or not integer(task.value, 0, 0x7fffffff)
          or type(task.claimed) ~= "boolean" then return false end
    end
  end
  return true
end

function Passport.valid(profile, codec)
  if not validEvents(profile, codec) or not validJp(profile.passportJp, codec) then return false end
  local state = profile.passport
  if state ~= nil and not validState(state, codec) then return false end
  local archive = profile.passportArchive
  if archive == nil then return true end
  if type(archive) ~= "table" or archive == codec.null or codec.isArray(archive) then return false end
  for key, saved in pairs(archive) do
    if type(key) ~= "string" or not key:match("^%d%d%d%d%d%d%d%d$") then return false end
    if not validState(saved, codec) or tostring(saved.id) ~= key then return false end
    -- The active phase owns its snapshot. Keeping a copy in the archive would
    -- let a stale rollback revive an older level or claim bitmap.
    if state and state.id == saved.id then return false end
  end
  return true
end

local function effective(profile, now)
  return math.max(now, profile.clock and profile.clock.seen or 0)
end

-- Every regular phase lives in the same group 1 table. The automatic rotation
-- and the player's manual pick both read this one list, newest first.
local function allPhases()
  if not phases then
    phases = {}
    for _, row in pairs(TableData.GetTable("BaseBattlePassport")) do
      if row.group_id == 1 then phases[#phases+1] = row end
    end
    table.sort(phases, function(a, b) return a.id > b.id end)
  end
  return phases
end

local function phaseById(id)
  if not byId then
    byId = {}
    for _, row in ipairs(allPhases()) do byId[row.id] = row end
  end
  return math.type(id) == "integer" and byId[id] or nil
end

function Passport.unlocked(profile)
  return profile.actor.level >= TableData.GetConfig(10111, "BaseFeature").level -- HOME_TASK
end

local unlocked = Passport.unlocked

-- A stored snapshot stays in charge for 42 days from its own start. Past that
-- the automatic rotation resumes, so an untouched save keeps the old behavior.
local function alive(state, at, duration)
  if type(state) ~= "table" or math.type(state.start) ~= "integer" then return false end
  if not phaseById(state.id) then return false end
  return state.start <= at and at < state.start + duration
end

-- Resolve the automatic target through the archive as well. Until the next
-- commit, a live archived phase is the source for all reads, including shop
-- dates and claim masks. An expired snapshot never extends its own season.
local function phase(profile, now)
  local duration = Passport.periodDays * 86400
  local at = effective(profile, now)
  local state = profile.passport
  if alive(state, at, duration) then
    return phaseById(state.id), state.start, state.start + duration, state
  end
  local index = (at - Passport.replayFrom) // duration
  local list = allPhases()
  local config = list[index % #list + 1]
  local saved = profile.passportArchive and profile.passportArchive[tostring(config.id)]
  if alive(saved, at, duration) and saved.id == config.id then
    return config, saved.start, saved.start + duration, saved
  end
  local start = Passport.replayFrom + index * duration
  return config, start, start + duration, nil, index
end

function Passport.period(profile, now)
  local _, start, finish, _, index = phase(profile, now)
  return start, finish, index
end

-- The JP passes use the activity's exact window, independently of regular
-- phase selection. The stored high-water mark prevents reopening expired sales.
local function jpWindow(profile, now)
  local stage = profile.activityStage
  now = effective(profile, now)
  if stage and now >= stage.startStamp and now < stage.endStamp then return stage end
end

function Passport.periodFor(profile, now, id)
  if not isJpPhase(id) then return Passport.period(profile, now) end
  local stage = jpWindow(profile, now)
  if stage then return stage.startStamp, stage.endStamp end
end

function Passport.isActive(id, profile, now)
  if not unlocked(profile) then return false end
  if isJpPhase(id) then return jpWindow(profile, now) ~= nil end
  return phase(profile, now).id == id
end

-- A read never initializes or rolls over the stored snapshot. The next
-- committed operation persists the new cycle only in that slot.
-- Archived events share the activity clock. A replay keeps its earned levels
-- and claims, but daily tasks roll independently. Both tracks are free offline.
local function eventPass(profile, now, write, shared, requested)
  local events = shared and shared.festivals
  local item = events and events.current(profile)
  local id = item and item.config.pass_port_id
  if not id or (requested and requested ~= id) then return end
  local config = TableData.GetConfig(id, "BaseBattlePassport")
  if not config or config.group_id ~= 2 then return end
  -- Keep the native progress bar and purchase preview in sync with D415's
  -- last reward. The first event advertises 15, but both tracks end at 10.
  if config.level_max > 10 then config.level_max = 10 end
  local key = tostring(id)
  local state = profile.eventPassports and profile.eventPassports[key]
  if not state then
    state = {id=id, start=0, tier=1, level=0, exp=0, free=0, paid=0, weekExp=0, tasks={}}
    if write then
      profile.eventPassports = profile.eventPassports or {}
      profile.eventPassports[key] = state
    end
  end
  local _, finish = events.period(profile, clock, now)
  return state, config, finish, item.id
end

-- JP passes share the group-2 reward and task tables with CN events, but
-- have separate purchase flags, no weekly cap and a single daily task cycle.
local function jpPass(profile, now, write, id)
  local stage = jpWindow(profile, now)
  if not stage then return end
  local config = TableData.GetConfig(id, "BaseBattlePassport")
  if not config or config.group_id ~= 2 then return end
  local jp = profile.passportJp or {schema=1, passes={}}
  local key, day = tostring(id), clock:start("day", now)
  local pass = jp.passes[key] or {level=0, exp=0, free=0, paid=0, tier=0, day=day, tasks={}}
  if write then
    if pass.day ~= day then pass.day, pass.tasks = day, {} end
    jp.passes[key], profile.passportJp = pass, jp
  end
  return pass, config, stage.endStamp
end

local function current(profile, now, write, shared, requested)
  now = effective(profile, now)
  if isJpPhase(requested) then return jpPass(profile, now, write, requested) end
  if integer(requested, 70041010, 70041400) then
    local state, config, finish = eventPass(profile, now, write, shared, requested)
    if state then return state, config, finish end
  end
  local config, start, finish, state = phase(profile, now)
  local week = clock:start("week", now)
  if not state then
    state = {schema=1, id=config.id, start=start, tier=0, level=0, exp=0, free=0, paid=0,
      week=week, weekExp=0, tasks={}}
  end
  if write then
    local archive = profile.passportArchive
    if archive then
      archive[tostring(config.id)] = nil
      if not next(archive) then profile.passportArchive = nil end
    end
    if state.week ~= week then state.week, state.weekExp = week, 0 end
    profile.passport = state
  end
  return state, config, finish
end

-- The picker lists every regular phase. A snapshot keeps its own level, claims
-- and tasks until its 42 days run out; only live phases stay in the archive.
local function fashionName(id)
  local row = math.type(id) == "integer" and TableData.GetConfig(id, "BaseFashion", true)
  if not row then return nil end
  local ok, name = pcall(row.name)
  if ok and type(name) == "string" and #name > 0 then return name end
end

function Passport.catalog(profile, now)
  local duration = Passport.periodDays * 86400
  local at = effective(profile, now)
  -- A save without a snapshot still has an automatic phase. Mark that row as
  -- current and use its schedule so the picker matches GetBattlePassInfoRsp.
  local config, _, activeFinish, active = phase(profile, now)
  local activeId = config and config.id or nil
  local archive = profile.passportArchive or {}
  local list = {}
  for _, row in ipairs(allPhases()) do
    local level, finish
    if row.id == activeId then
      finish = activeFinish
      if active then level = active.level end
    else
      local state = archive[tostring(row.id)]
      if state and alive(state, at, duration) and state.id == row.id then
        level, finish = state.level, state.start + duration
      end
    end
    list[#list+1] = {id=row.id, name=fashionName(row.fashion_id and row.fashion_id[1]) or ("期号 " .. row.id),
      active=row.id == activeId, level=level, finish=finish}
  end
  return list
end

-- Switching never resets progress: the current snapshot moves into the archive
-- and the target either comes back from it or starts at today's 05:00.
function Passport.select(draft, phaseId, now)
  if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
  if not phaseById(phaseId) then return nil, "INVALID_PASSPORT_PHASE" end
  local at = effective(draft, now)
  local duration = Passport.periodDays * 86400
  local active = draft.passport
  if active and active.id == phaseId and alive(active, at, duration) then
    current(draft, now, true)
    return {phaseId=phaseId}
  end
  local archive = draft.passportArchive
  if archive then
    for key, saved in pairs(archive) do
      if not alive(saved, at, duration) then archive[key] = nil end
    end
  end
  if active and alive(active, at, duration) then
    archive = archive or {}
    archive[tostring(active.id)] = active
  end
  local key = tostring(phaseId)
  local restored = archive and archive[key]
  if restored and restored.id == phaseId and alive(restored, at, duration) then
    archive[key] = nil
    draft.passport = restored
  else
    if archive then archive[key] = nil end
    draft.passport = {schema=1, id=phaseId, start=clock:start("day", at), tier=0, level=0,
      exp=0, free=0, paid=0, week=clock:start("week", at), weekExp=0, tasks={}}
  end
  if archive and next(archive) == nil then archive = nil end
  draft.passportArchive = archive
  current(draft, now, true)
  return {phaseId=phaseId}
end

-- After a manual switch the client still holds the previous phase in
-- PassportData and ShopData. Close the passport windows without the expiry
-- warning, then replay both reads so banner, products and red dots follow.
function Passport.announce(replies, now, push)
  if WinResConfig and UIMgr and UIMgr.IsWindowOpen then
    for _, name in ipairs({"PassportLevelUpTipsWindow", "PassportBuyLevelWindow", "PassportBuyWindow", "PassportWindow"}) do
      local entry = WinResConfig[name]
      if entry and UIMgr:IsWindowOpen(entry.name) then UIMgr:CloseWindow(entry.name) end
    end
  end
  if not (push and replies) then return end
  if replies.GetBattlePassInfoReq and PassportData then
    local ok, response = pcall(replies.GetBattlePassInfoReq, {}, {now=now})
    if ok and response then
      push("GetBattlePassInfoRsp", response)
      if response.info and response.info[1] then
        PassportData.info = response.info[1]
        PassportData.tabIndex = 0
        PassportData.index = 0
      end
    end
  end
  if replies.GetAllRecommendImgReq and ShopData then
    local ok, response = pcall(replies.GetAllRecommendImgReq, {}, {now=now})
    if ok and response then push("GetAllRecommendImgRsp", response) end
  end
end

local function tasks(state, config, now, visit)
  for _, group in ipairs(cycles) do
    local stamp = group.kind and math.max(state.start or 0, clock:start(group.kind, now)) or state.start
    for _, id in ipairs(config[group.ids] or {}) do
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

local function eachJpPass(draft, now, visit)
  if not draft.activityStage then return end
  now = effective(draft, now)
  for _, id in ipairs(jpPassIds) do
    local state, config = jpPass(draft, now, true, id)
    if state then visit(state, config, now) end
  end
end

function Passport.settle(profile, shared, now)
  eachJpPass(profile, now, function(state, config, at)
    tasks(state, config, at, function(_, task, key) state.tasks[key] = task end)
  end)
end

function Passport.progressJp(draft, now, condition, activityId, target, amount)
  if not unlocked(draft) or not amount or amount <= 0 then return true end
  eachJpPass(draft, now, function(state, config, at)
    tasks(state, config, at, function(row, task, key)
      local p = row.task_parameter
      if row.task_condition == condition and p[2] == activityId
          and (p[3] == nil or p[3] == 0 or p[3] == target) then
        advance(state, row, task, key, amount)
      end
    end)
  end)
  return true
end

function Passport.activityScene(draft, now, activityId, scene, amount)
  return Passport.progressJp(draft, now, 264, activityId, scene, amount)
end

function Passport.miniGame(draft, now, activityId, gameId, amount)
  return Passport.progressJp(draft, now, 267, activityId, gameId, amount)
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
function Passport.track(draft, now, spent, granted, shared)
  local function relevant(list, id)
    for _, change in ipairs(list) do if change.itemId == id then return true end end
  end
  if not (relevant(spent, 21000004) or relevant(spent, 21000003) or relevant(granted, 21000015)) then
    return true
  end
  if not unlocked(draft) then return true end
  now = effective(draft, now)
  local function progress(state, config)
    tasks(state, config, now, function(row, task, key)
      local source = row.task_condition == 400 and spent or row.task_condition == 401 and granted
      if not source then return end
      local id = row.task_parameter[2]
      for _, change in ipairs(source) do
        if change.itemId == id then advance(state, row, task, key, change.count) end
      end
    end)
  end
  progress(current(draft, now, true))
  if relevant(spent, 21000004) then
    local state, config = eventPass(draft, now, true, shared)
    if state then progress(state, config) end
    eachJpPass(draft, now, progress)
  end
  return true
end

function Passport.recordEvent(draft, shared, now, scene, game)
  if not unlocked(draft) then return end
  now = effective(draft, now)
  local state, config, _, activity = eventPass(draft, now, true, shared)
  if not state then return end
  tasks(state, config, now, function(row, task, key)
    local kind, arg = row.task_condition, row.task_parameter
    if (kind == 256 and scene and arg[2] == scene)
        or (kind == 264 and scene and arg[2] == activity and arg[3] == scene)
        -- D415 uses zero for either of an event's two games. Festivals
        -- verifies membership in this activity before recording the play.
        or (kind == 267 and game and arg[2] == activity and (arg[3] == 0 or arg[3] == game)) then
      advance(state, row, task, key, 1)
    end
  end)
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

local function info(profile, now, codec, shared, id)
  now = effective(profile, now)
  local state, config, finish = current(profile, now, false, shared, id)
  if not state then return end
  local result = {passPortId=config.id, endStamp=finish, isUnLock=state.tier > 0,
    lv=state.level, exp=state.exp, expLimit=state.week == clock:start("week", now) and state.weekExp or 0,
    openList=codec.array(), rewards=codec.array(),
    dailyTask=codec.array(), weeklyTask=codec.array(), totalTask=codec.array()}
  for i, track in ipairs(tracks(config, state)) do
    local levels = codec.array()
    for level = config.group_id == 2 and 1 or 0, state.level do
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

-- The local purchase module checks the catalog and handles all other grants.
-- Only the black tier and its upgrade include 21000007, worth ten levels.
function Passport.activate(draft, product, now)
  if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
  local id = product.passport_id
  local state, config = current(draft, now, true, nil, id)
  if not config or id ~= config.id then return nil, "PASSPORT_EXPIRED" end
  if isJpPhase(id) and product.type ~= 4 then return nil, "PASSPORT_LOCKED" end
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
  -- The shop overlay reads the latest slot through this reference. Rebinding
  -- after every commit keeps it on the same table the handlers use.
  Passport.profile = profile
  replies.GetBattlePassInfoReq = function(_, context)
    local now = effective(profile, context and context.now or clock:now())
    local result = codec.array()
    if unlocked(profile) then
      result[1] = info(profile, now, codec)
      local _, event = eventPass(profile, now, false, shared)
      if event then result[2] = info(profile, now, codec, shared, event.id) end
    end
    for _, id in ipairs(jpPassIds) do
      local jp = info(profile, now, codec, shared, id)
      if jp then result[#result+1] = jp end
    end
    return {info=result}
  end

  -- Pure local request: the picker reaches it through shared.localRequest,
  -- so no wire command or protobuf field is added to the original protocol.
  write("PassportSelectPhase", function(draft, request, _, _, now)
    return Passport.select(draft, request.phaseId, now)
  end)

  write("BattlePassTaskRewardReq", function(draft, request, _, _, now)
    if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
    now = effective(draft, now)
    local state, config = current(draft, now, true, shared, request.phaseId)
    if not config or request.phaseId ~= config.id then return nil, "PASSPORT_EXPIRED" end
    local jp = isJpPhase(config.id)
    local limit = config.exp_max < 0 and math.maxinteger or config.exp_max
    local used = state.weekExp or 0
    if not jp and (state.level >= config.level_max or used >= limit) then return nil, "PASSPORT_LIMIT" end
    local gained, claimed = 0, false
    local wanted = request.taskUid
    if jp and wanted == nil then wanted = 0 end
    if not integer(wanted, 0) then return nil, "PASSPORT_EMPTY" end
    tasks(state, config, now, function(row, task, key, uid)
      if (wanted == 0 or wanted == uid) and not task.claimed and task.value >= row.task_parameter[1] then
        local amount = addExp(state, config, math.min(row.passport_exp, limit - used))
        -- JP tasks can still be marked claimed at max level.
        if amount > 0 or jp then
          gained, used = gained + amount, used + amount
          claimed, task.claimed, state.tasks[key] = true, true, task
        end
      end
    end)
    if not claimed then return nil, "PASSPORT_EMPTY" end
    if not jp then state.weekExp = used end
    return {exp=gained, info=info(draft, now, codec, shared, config.id)}
  end)

  write("BattlePassBuyLevelReq", function(draft, request, _, allocate, now)
    if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
    local state, config = current(draft, now, true, shared, request.phaseId)
    if not config or request.phaseId ~= config.id then return nil, "PASSPORT_EXPIRED" end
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
    if not unlocked(draft) then return nil, "PASSPORT_LOCKED" end
    local state, config = current(draft, now, true, shared, request.phaseId)
    if not config or request.phaseId ~= config.id then return nil, "PASSPORT_EXPIRED" end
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
        for level = config.group_id == 2 and 1 or 0, state.level do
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
    return {goods=goods, info=info(draft, now, codec, shared, config.id)}
  end)
end

return Passport
