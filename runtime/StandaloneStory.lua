-- The handbook shares the current slot's cards and inventory. A replay, a
-- discovered collectible and a dismissed NEW marker are three different facts.
local Story = {}
local FIRST_NODE, DEFAULT_ALBUM, DEFAULT_TRACK = 24040101, 70150001, 70160002

local MAX_ID = 0x7fffffffffff

local function id(value)
  return math.type(value) == "integer" and value > 0 and value <= MAX_ID
end

local function config(key, name)
  if not id(key) then return nil end
  local row = TableData.GetConfig(key, name, true)
  if row and row.id == key then return row end
end

local function index(list, value)
  for i, entry in ipairs(list or {}) do
    if entry == value then return i end
  end
end

local function append(profile, key, value)
  local list = profile[key] or {}
  if index(list, value) then return false end
  list[#list+1] = value
  profile[key] = list
  return true
end

local function listOfIds(list)
  if type(list) ~= "table" then return false end
  local size, seen = 0, {}
  for key, value in pairs(list) do
    if not id(key) or not id(value) or seen[value] then return false end
    seen[value] = true
    size = size + 1
  end
  return size == #list
end

local function only(request, allowed)
  for name in pairs(request) do
    if not allowed[name] then return false end
  end
  return true
end

-- IDs jump between groups. Walk pre/next, charging each node once, and
-- never infer the next row from arithmetic on the ID.
local function growth(profile, wanted)
  local active = profile.actor.activeHandBookGrowId or 0
  local seen, budget = {}, 0
  for _, card in ipairs(profile.cards) do
    if seen[card.cardId] or math.type(card.grade) ~= "integer" or card.grade < 0
        or card.grade > 0x7fffffff then return nil end
    seen[card.cardId] = true
    budget = budget + card.grade
  end
  local previous, key, reached = 0, FIRST_NODE, active == 0
  while key do
    if reached and wanted ~= 0 and wanted ~= key then return nil end
    local row = config(key, "BaseCardHandBookGrow")
    if not row or key <= previous or (row.pre or 0) ~= previous or not id(row.star_cost) then return nil end
    if budget < row.star_cost then break end
    budget = budget - row.star_cost
    previous, key = key, row.next
    if reached and wanted ~= 0 then return previous end
    if previous == active then
      if wanted == nil then return previous end
      reached = true
    end
  end
  if reached and previous > active then return previous end
end

local function activate(draft, request)
  local wanted = request.handBookGrowId
  if not only(request, {handBookGrowId=true}) or math.type(wanted) ~= "integer" or wanted < 0 then
    return nil, "INVALID_HANDBOOK"
  end
  local node = growth(draft, wanted)
  if not node then return nil, "INVALID_HANDBOOK" end
  draft.actor.activeHandBookGrowId = node
  return {handBookGrowId=node}
end

local function addRewards(grants, entries)
  if type(entries) ~= "table" or #entries == 0 then return false end
  for _, text in ipairs(entries) do
    if type(text) ~= "string" then return false end
    local item, count = text:match("^1:(%d+):(%d+)$")
    item, count = tonumber(item), tonumber(count)
    if not id(item) or not id(count) then return false end
    grants[#grants+1] = {tupleType=ProtoEnum.TUPLE_TYPE.ITEM, itemId=item, count=count}
  end
  return true
end

local function pay(draft, grants, shared, allocate, now)
  local batch, reason = shared.wallet.apply(draft, {}, grants, shared, allocate, now)
  if not batch then return nil, reason end
  return shared.wallet.rewardTuples(batch)
end

-- Two rows in the frozen handbook have rewards but no show_type. They
-- cannot be clicked. Suppress their red dots without marking them paid.
function Story.rewardFlag(card)
  if card.handBookReward == true then return true end
  local row = config(card.cardId, "BaseCardHandBook")
  return not row or row.show_type ~= 1
end

local function claim(draft, request, shared, allocate, now)
  if next(request) then return nil, "INVALID_HANDBOOK" end
  local grants, seen, payable = {}, {}, {}
  for _, card in ipairs(draft.cards) do
    if seen[card.cardId] then return nil, "INVALID_HANDBOOK" end
    seen[card.cardId] = true
    if not card.handBookReward then
      local row = config(card.cardId, "BaseCardHandBook")
      if row and row.show_type == 1 and (not row.show_time or now >= row.show_time) then
        if not addRewards(grants, row.first_reward) then return nil, "INVALID_HANDBOOK" end
        payable[#payable+1] = card
      end
    end
  end
  if #grants == 0 then return nil, "NO_HANDBOOK_REWARD" end
  local rewards, reason = pay(draft, grants, shared, allocate, now)
  if not rewards then return nil, reason end
  for _, card in ipairs(payable) do card.handBookReward = true end
  return {rewards=rewards}
end

-- Only a trusted reward source can call this, inside its own transaction.
-- The second result distinguishes a new discovery from a repeated grant.
function Story.unlock(draft, tupleType, value)
  local kind = ProtoEnum.TUPLE_TYPE
  local names = {[kind.CG]="BaseStoryCg", [kind.BGM]="BaseSound", [kind.STORY_MONSTER]="BaseStoryMonster"}
  local name = names[tupleType]
  if not name or not config(value, name) then return nil, "INVALID_STORY" end
  local field = tupleType == kind.STORY_MONSTER and "storyMonsterIds" or "storyList"
  return true, append(draft, field, value)
end

-- Older saves can already be past a CG stage. Match AdventureData.IsStagePassed
-- for MAIN_LINE. Recover only gallery access, never replay a stage payout.
local galleryStages
local function gallery(profile)
  if not galleryStages then
    local stages = {}
    for _, stage in pairs(TableData.GetTable("BaseStage")) do
      if stage.chapter_type == 1 then
        for _, reward in ipairs(stage.first_reward or {}) do
          local cg = tonumber(reward:match("^5:(%d+):1$"))
          if cg and config(cg, "BaseStoryCg") then
            stages[#stages+1] = {chapter=stage.chapter_id, stage=stage.id, cg=cg}
          end
        end
      end
    end
    table.sort(stages, function(a, b) return a.stage < b.stage end)
    galleryStages = stages
  end
  local list, scene = {}, profile.scenes[1]
  for i, value in ipairs(profile.storyList) do list[i] = value end
  for _, entry in ipairs(galleryStages) do
    if entry.chapter < scene.currentChapter or (entry.chapter == scene.currentChapter
        and (scene.currentStage == 0 or entry.stage < scene.currentStage)) then
      if not index(list, entry.cg) then list[#list+1] = entry.cg end
    end
  end
  return list
end

local function playable(profile, sound)
  if not config(sound, "BaseSound") then return false end
  if sound == DEFAULT_TRACK then
    local album = config(DEFAULT_ALBUM, "BaseSoundChapter")
    return album and index(album.child_ids, sound)
  end
  if not index(profile.storyList, sound) then return false end
  for _, album in pairs(TableData.GetTable("BaseSoundChapter")) do
    if index(album.child_ids, sound) then return true end
  end
end

function Story.valid(profile, json)
  for _, field in ipairs({"storyList", "storyMonsterIds", "clickedStoryEventId", "staredSoundLst",
      "soundPlaylist", "plotIdLst", "plotRewardSteps", "plotSkipRequests"}) do
    local list = profile[field]
    if list ~= nil and (not json.isArray(list) or not listOfIds(list)) then return false end
  end
  for _, field in ipairs({"staredSoundLst", "soundPlaylist"}) do
    for _, sound in ipairs(profile[field] or {}) do
      if not playable(profile, sound) then return false end
    end
  end
  for _, card in ipairs(profile.cards) do
    if card.handBookReward ~= nil and type(card.handBookReward) ~= "boolean" then return false end
  end
  local active = profile.actor.activeHandBookGrowId
  return active == nil or (math.type(active) == "integer" and
    (active == 0 or (id(active) and growth(profile) == active)))
end

local function music(field, json)
  local playlist = field == "soundPlaylist"
  return function(draft, request)
    local sound, op = request.soundId, request.opType
    if not only(request, {soundId=true, opType=true}) or not id(op) or op > (playlist and 4 or 2)
        or not playable(draft, sound) then return nil, "INVALID_PLAYLIST" end
    local list = draft[field] or json.array()
    local n = index(list, sound)
    if op == 1 then
      if not n then list[#list+1] = sound end
    elseif op == 2 then
      if n and playlist and #list == 1 then return nil, "INVALID_PLAYLIST" end
      if n then table.remove(list, n) end
    else
      if not n then return nil, "INVALID_PLAYLIST" end
      local target = n + (op == 3 and -1 or 1)
      if list[target] then list[n], list[target] = list[target], list[n] end
    end
    draft[field] = list
    return {[field]=list}
  end
end

local function readEvents(draft, request, shared, now)
  if not only(request, {eventIds=true}) or not listOfIds(request.eventIds) or #request.eventIds == 0 then
    return nil, "INVALID_STORY"
  end
  local unlocked = gallery(draft)
  for _, value in ipairs(request.eventIds) do
    local item = config(value, "BaseItem")
    local known = (index(draft.storyMonsterIds, value) and config(value, "BaseStoryMonster"))
      or (index(unlocked, value) and (config(value, "BaseStoryCg") or config(value, "BaseSound")))
      or (item and (item.type == 106 or item.type == 116) and shared.items.count(draft.items, value, now) > 0)
    if not known then return nil, "INVALID_STORY" end
  end
  for _, value in ipairs(request.eventIds) do append(draft, "clickedStoryEventId", value) end
  return {}
end

-- Activity plot parts belong to Jp1's normal stages (chapters listed in the
-- activity table, chapter_type 21). The client asks for them through the same
-- FinishPlotReq endpoint as the main story. Resolve the associated stage from
-- the table cache so both playthrough and the activity review window share
-- one validation rule.
local ACTIVITY_CONFIG = 70440081
local activityStageTable, activityStageMap
local function jp1Chapters()
  local allowed = {}
  local cfg = config(ACTIVITY_CONFIG, "BaseActivityStageConfig")
  local raw = cfg and cfg.common_chapter_ids
  if type(raw) == "table" then
    for _, spec in ipairs(raw) do
      local chapterId = tostring(spec):match("^(%d+):")
      if chapterId then allowed[tonumber(chapterId)] = true end
    end
  elseif type(raw) == "string" then
    for spec in raw:gmatch("[^,]+") do
      local chapterId = spec:match("^(%d+):")
      if chapterId then allowed[tonumber(chapterId)] = true end
    end
  end
  return allowed
end

local function activityStageForPart(partId)
  if not id(partId) then return nil end
  local stages = TableData.GetTable("BaseStage")
  if activityStageTable ~= stages then
    activityStageTable, activityStageMap = stages, {}
    if type(stages) == "table" then
      local allowed = jp1Chapters()
      for _, row in pairs(stages) do
        if row.chapter_type == 21 and row.type == 3 and allowed[row.chapter_id]
            and id(row.story_id) then
          activityStageMap[row.story_id] = row
        end
      end
    end
  end
  return activityStageMap and activityStageMap[partId]
end

local function activityChapterAllowed(profile, stage, now)
  local state = profile.activityStage
  if not state or not state.finishStages then return false end
  if now and (now < state.startStamp or now >= state.endStamp) then return false end
  local chapter = config(stage.chapter_id, "BaseChapter")
  if not chapter or chapter.type ~= 21 or not index(chapter.stages, stage.id) then return false end
  local condition = chapter.open_condition
  if condition and condition ~= "" then
    for entry in condition:gmatch("[^|]+") do
      local kind, value = entry:match("^(%d+):(%d+)$")
      value = tonumber(value)
      if kind == "70020100" and value then
        if profile.actor.level < value then return false end
      else
        return false
      end
    end
  end
  local finish = state.finishStages
  if chapter.pre and chapter.pre ~= 0 then
    local previous = config(chapter.pre, "BaseChapter")
    if not previous or #previous.stages == 0
        or not index(finish, previous.stages[#previous.stages]) then return false end
  end
  if stage.pre and stage.pre ~= 0 and not index(finish, stage.pre) then return false end
  return true
end

-- Only the current story stage, its completed predecessors in the part chain
-- and the configured prologue can start a normal local playthrough. Fixed
-- replays use forcePlay and never need this endpoint.
local function currentPart(profile, wanted, shared, now)
  local intro = config(70010018, "BaseFixed")
  if intro and wanted == intro.int_value then return config(wanted, "BasePlotPart") end
  local activityStage = activityStageForPart(wanted)
  if activityStage then
    local part = config(wanted, "BasePlotPart")
    if not part then return nil end
    if index(profile.plotIdLst or {}, wanted)
        or activityChapterAllowed(profile, activityStage, now or (profile.clock and profile.clock.seen)) then
      return part
    end
    return nil
  end
  local scene = profile.scenes[1]
  local stage = config(scene.currentStage, "BaseStage")
  local function findPart(node)
    local key, seen = node and node.story_id, {}
    while key and not seen[key] do
      local part = config(key, "BasePlotPart")
      if key == wanted then return part end
      if not part or not index(profile.plotIdLst, key) then return nil end
      seen[key], key = true, part.next_part
    end
  end
  if stage and stage.chapter_type == 1 and stage.chapter_id == scene.currentChapter
      and scene.currentStageOpen ~= false and scene.unlocked ~= false then
    local part = findPart(stage)
    if part then return part end
  end
  if shared and shared.festivals then return findPart(shared.festivals.plot(profile)) end
end

local function hasDialog(part, value)
  if part and id(value) then
    for _, sectionId in ipairs(part.section_ids or {}) do
      local section = config(sectionId, "BasePlotSection")
      if section and index(section.dialog_ids, value) then return true end
    end
  end
end

local function validStoryRequest(profile, request, shared, now)
  local partStage = activityStageForPart(request.storyId)
  if request.storyType == 1 then
    if partStage then return false end
  elseif request.storyType == 3 then
    if not partStage then return false end
  else
    return false
  end
  return hasDialog(currentPart(profile, request.storyId, shared, now), request.dialogId)
end

local function finish(draft, request, shared, allocate, now)
  local partId, steps, skip = request.plotId, request.stepIds, request.skip
  if not only(request, {plotId=true, stepIds=true, skip=true})
      or (skip ~= nil and type(skip) ~= "boolean") or (steps ~= nil and not listOfIds(steps)) then
    return nil, "INVALID_PLOT"
  end
  if id(partId) then
    if skip or (steps and #steps ~= 0) or not currentPart(draft, partId, shared, now) then
      return nil, "INVALID_PLOT"
    end
    local added = append(draft, "plotIdLst", partId)
    return {plotId=added and partId or 0, rewards={}}
  end
  if (partId ~= nil and (math.type(partId) ~= "integer" or partId ~= 0)) or not steps or #steps == 0 then
    return nil, "INVALID_PLOT"
  end
  local grants = {}
  for _, step in ipairs(steps) do
    -- Dialog numbers include a two-digit section and a three-digit line.
    -- Check actual section membership, not only the numeric prefix.
    local key = step // 100000
    local part = currentPart(draft, key, shared, now)
    local row = config(step, "BasePlotReward")
    if not part or not hasDialog(part, step) then return nil, "INVALID_PLOT" end
    if row then
      if not index(draft.plotRewardSteps, step) and not index(draft.plotIdLst, key)
          and not addRewards(grants, row.reward) then return nil, "INVALID_PLOT" end
    elseif not activityStageForPart(key) then
      return nil, "INVALID_PLOT"
    end
  end
  local rewards, reason = {}
  if #grants > 0 then
    rewards, reason = pay(draft, grants, shared, allocate, now)
    if not rewards then return nil, reason end
    for _, step in ipairs(steps) do append(draft, "plotRewardSteps", step) end
  end
  return {stepIds=steps, skip=skip == true, rewards=rewards}
end

local function restoreCardSync(_, _, saved)
  -- StoryWindow calls UpdateCard without a syncKey after receiving all rewards.
  if ActorData and ActorData.GetCardSyncKey() == nil then ActorData.SetCardSyncKey(saved.revision) end
end

-- D415's first tab is selected on entry. Its OpenMainPlot returns nothing
-- when GetPlotData finds no cleared stages, so the tab cannot even be
-- selected again after leaving it. Render a locked cover in that case only.
-- Never add the preview to mainData, ActorData or the slot's unlock list.
local installed
function Story.install(trace)
  local ok, window = pcall(require, "StoryWindow")
  if not ok or type(window) ~= "table" or type(GetStory_StoryWindowUis) ~= "function" then
    if trace then trace("story-window-unavailable") end
    return false
  end
  if installed == window then return true end
  local controls, open, init = GetStory_StoryWindowUis, window.OpenMainPlot, window.InitBtn
  -- StoryWindow owns the controls until OnClose. Do not keep a disposed
  -- FairyGUI tree (or its previous slot's callbacks) alive after closing.
  local view = setmetatable({}, {__mode="v"})
  GetStory_StoryWindowUis = function(parent)
    local ui = controls(parent)
    view.main = ui.Main
    return ui
  end
  local function explain()
    FloatTipsUtil.ShowWarnTips("通关主线 1-1 后可回看剧情")
  end
  window.InitBtn = function()
    init()
    -- The renderer already selected the book automatically. Add feedback
    -- after that first selection, leaving its normal tab switch intact.
    local chapters = StoryMgr.plotData.mainData
    if view.main and (not chapters or #chapters == 0) then
      local tabs = view.main.TabRegion.TabList
      if tabs.numChildren > 0 then tabs:GetChildAt(0).onClick:Add(explain) end
    end
  end
  window.OpenMainPlot = function()
    local main = StoryMgr.plotData.mainData
    if main and #main > 0 then return open() end
    local chapter = config(70110001, "BaseStoryChapter")
    if not view.main or not chapter then return end
    local panel = view.main.MainPlotReview
    local preview = {name=chapter.name, name_english=function() return "通关 1-1 后解锁" end}
    StoryMgr.InitTab({preview}, panel.Tab1Region.TabBtnList, function()
      panel.c1Ctr.selectedIndex = 0
      panel.MainPlotPic.PicLoader.url = UIUtil.GetResUrl(chapter.icon)
      panel.MainPlotPic.WordTxt.text = "通关 1-1 后解锁"
      panel.MainPlotPic.root.onClick:Set(explain)
    end, 0)
    return true
  end
  installed = window
  return true
end

function Story.bind(replies, profile, write, json, shared)
  replies.GetStoryListReq = function(_, context)
    -- ActorData only appends IDs on this response. A slot switch must also
    -- discard the last slot's playback cursor and derived review entries.
    if context and context.session and shared.storySession ~= context.session then
      shared.storySession = context.session
      local cache = ActorData and ActorData.GetStoryList()
      if cache then
        for key in pairs(cache) do cache[key] = nil end
        if StoryMgr then StoryMgr.storyList = cache end
      end
      if MusicPlaybackData then MusicPlaybackData.Clear() end
    end
    return {storyList=gallery(profile), staredSoundLst=profile.staredSoundLst or {},
      soundPlaylist=profile.soundPlaylist or {}}
  end
  replies.GetStoryMonsterListReq = function()
    -- StoryService appends to this cache, even after switching slots.
    if StoryMgr then StoryMgr.clickedStoryEventId = {} end
    return {storyMonsterIds=profile.storyMonsterIds or {}, clickedStoryEventId=profile.clickedStoryEventId or {}}
  end
  replies.GetAllFinishedPlotsReq = function() return {plotIdLst=profile.plotIdLst or {}} end
  write("OperateStarSoundReq", music("staredSoundLst", json))
  write("OperateSoundPlayListReq", music("soundPlaylist", json))
  write("ClickStoryEventReportReq", function(draft, request, _, _, now)
    return readEvents(draft, request, shared, now)
  end)
  write("FetchHandBookRewardReq", function(draft, request, _, allocate, now)
    return claim(draft, request, shared, allocate, now)
  end, restoreCardSync)
  write("ActivateHandBookGrowReq", activate, nil, function(_, saved)
    return {info=saved.actor}
  end)
  write("FinishPlotReq", function(draft, request, _, allocate, now)
    return finish(draft, request, shared, allocate, now)
  end)
  -- Ordinary per-line telemetry must not generate a full save and a permanent
  -- receipt per subtitle. A skip request is distinct from finishing the part.
  write("StoryOperateReportReq", function(draft, request, _, _, now)
    if not validStoryRequest(draft, request, shared, now) then return nil, "INVALID_PLOT" end
    append(draft, "plotSkipRequests", request.storyId)
    return {}
  end)
  local skip = replies.StoryOperateReportReq
  replies.StoryOperateReportReq = function(request, context)
    if request.jump == 1 then return skip(request, context) end
    if (request.jump ~= nil and request.jump ~= 0) or not validStoryRequest(profile, request, shared,
        context and context.now or (shared.clock and shared.clock:now())) then
      return nil, "INVALID_PLOT"
    end
    return {}
  end
end

return Story
