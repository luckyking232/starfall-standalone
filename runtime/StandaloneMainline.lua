-- First chapter, first two one-time nodes. Advance only from the cursor of
-- the current slot. Opening the map, formation or a story replay pays nothing.
local Mainline = {}
local PLOT, FIGHT = 50110101, 50110102
local INVALID = "MAINLINE_INVALID"

local function current(p, req, now)
  if req.sceneType ~= ProtoEnum.SCENE_TYPE.MAIN_LINE or (req.stageId ~= PLOT and req.stageId ~= FIGHT) then
    return nil, "BATTLE_UNAVAILABLE"
  end
  local scene = p.scenes[1]
  local stage = TableData.GetConfig(req.stageId, "BaseStage", true)
  if not stage or stage.chapter_id ~= scene.currentChapter or stage.chapter_type ~= scene.sceneType
      or stage.id ~= scene.currentStage or not scene.unlocked or not scene.currentStageOpen
      or scene.inOpenTime == false or (p.clock and now < p.clock.seen) then return nil, INVALID end
  return stage
end

local function finished(p, stage)
  local done, seen = {}, {}
  for _, id in ipairs(p.plotIdLst or {}) do done[id] = true end
  local id = stage.story_id
  if not id then return false end
  while id do
    if seen[id] or not done[id] then return false end
    seen[id] = true
    local part = TableData.GetConfig(id, "BasePlotPart", true)
    if not part then return false end
    id = part.next_part
  end
  return true
end

local function start(p, req, session, allocate, now, shared, json)
  local stage, code = current(p, req, now)
  if not stage then return nil, code end
  if stage.id ~= FIGHT or req.simulate or req.quickBattle or session.guildPrepare
      or session.prepareStage ~= stage.id or session.prepareMap ~= stage.map_id
      or not stage.monster_group_list or #stage.monster_group_list ~= 1 then return nil, INVALID end
  if not shared.wallet.check(p, shared.rewards.append(stage.cost), shared, now) then
    return nil, "ITEM_NOT_ENOUGH"
  end
  local valid, reason = shared.teams.formation(p, req, session, json)
  if not valid then return nil, reason end
  local init = shared.battle.initialize(p, p.cards, p.commonFormation, stage, req.sceneType,
    false, allocate, shared, json)
  if not init then return nil, INVALID end
  return {init=init, stamp=now}
end

local function advance(p, stage, row, allocate, now, shared, json)
  local scene = p.scenes[1]
  local chapter = TableData.GetConfig(scene.currentChapter, "BaseChapter")
  local index = stage.id == PLOT and 1 or 2
  local nextId = chapter.stages[index+1]
  if chapter.stages[index] ~= stage.id or not nextId or stage.next[1] ~= nextId then return nil, INVALID end
  local history = scene.curChapterInfo or {chapterId=chapter.id, stages=json.array()}
  if history.chapterId ~= chapter.id or #history.stages >= index then return nil, INVALID end
  local function entry(id)
    return {uin=p.actor.uin, stageId=id, sceneType=scene.sceneType, chapterId=chapter.id}
  end
  -- Older progress-only slots may have the cursor but no per-stage history.
  -- Preserve the previous identity without granting any retroactive drops.
  if index == 2 then
    history.stages[1] = history.stages[1] or entry(PLOT)
    if history.stages[1].stageId ~= PLOT then return nil, INVALID end
  end
  local drops, reason = shared.rewards.applyTeam(p, shared.rewards.append(stage.cost),
    shared.rewards.append(stage.first_reward), shared, allocate, now)
  if not drops then return nil, reason end
  local info = entry(stage.id)
  info.challengeCount, info.challengeStamp = 1, now
  history.stages[index], history.stageOpenProgress = info, nextId
  scene.curChapterInfo, scene.currentStage, scene.totalPassed = history, nextId, index
  row.info, row.firstPass, row.FirstItemDrops = info, true, drops
  return true
end

function Mainline.bind(replies, profile, write, json, shared)
  write("PrepareBattleReq", function(p, req, session, allocate, now)
    return start(p, req, session, allocate, now, shared, json)
  end, nil, function(r) return {initData=shared.battle.expand(r.init), initMd5=""} end)
  local prepare = replies.PrepareBattleReq
  replies.PrepareBattleReq = function(req, ctx)
    local response, code, after, saved = prepare(req, ctx)
    -- Only a new, committed preparation owns a live scene. A restart or an
    -- old retransmission must not arm a stale battle for settlement.
    if response and not saved.replayed then ctx.session.mainBattle = saved.receipt.result end
    return response, code, after, saved
  end

  -- Use the same synchronous receipt boundary as guild battles. The live
  -- object graph is never part of a JSON request or a source of rewards.
  local incoming
  write("ChallengeStageReq", function(p, key, session, allocate, now)
    local stage, reason = current(p, key, now)
    if not stage then return nil, reason end
    local row = {sceneType=key.sceneType, stageId=stage.id, currentChapter=stage.chapter_id}
    if stage.id == PLOT then
      if not key.win or key.abort or key.seqId or incoming.battleData or not finished(p, stage) then
        return nil, INVALID
      end
      row.win = true
    else
      local active = session.mainBattle
      if not active or active.stamp > now or active.init.seqId ~= key.seqId
          or active.init.stageId ~= stage.id or BattleMgr and BattleMgr.isPlotBattle then return nil, INVALID end
      local result, won = shared.battle.resolve(active, incoming, json)
      if not result then return nil, INVALID end
      row.win, row.init, row.data = won, active.init, {}
      for k,v in pairs(incoming.battleData) do if k ~= "initData" then row.data[k] = v end end
    end
    if row.win then
      local ok, failure = advance(p, stage, row, allocate, now, shared, json)
      if not ok then return nil, failure end
    end
    row.level, row.exp = p.actor.level, p.actor.exp
    return row
  end, nil, function(r)
    return {stageId=r.stageId, sceneType=r.sceneType, win=r.win, firstPass=r.firstPass or false,
      info=r.info, currentChapter=r.currentChapter, level=r.level, exp=r.exp,
      FirstItemDrops=r.FirstItemDrops or {}, itemDrops={}, activityDrops={},
      battleData=r.init and shared.battle.complete(r) or nil}
  end)
  local finish = replies.ChallengeStageReq
  replies.ChallengeStageReq = function(req, ctx)
    if req.abort ~= nil and type(req.abort) ~= "boolean" or type(req.win) ~= "boolean" then return nil, INVALID end
    incoming = req
    local response, code, after, saved = finish({seqId=req.seqId, sceneType=req.sceneType,
      stageId=req.stageId, abort=req.abort == true, win=req.win}, ctx)
    incoming = nil
    if response and not saved.replayed then ctx.session.mainBattle = nil end
    return response, code, after, saved
  end
end

return Mainline
