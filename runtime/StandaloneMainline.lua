-- Only the ordered, linked chapters in BaseChapter form the journey. Standalone
-- BaseStage rows beyond the final chapter must never become playable.
local Mainline = {}
local INVALID = "MAINLINE_INVALID"
local FIRST = 50000101

local function chapter(id)
  if math.type(id) ~= "integer" or id <= 0 then return end
  local row = TableData.GetConfig(id, "BaseChapter", true)
  if row and row.type == ProtoEnum.SCENE_TYPE.MAIN_LINE then return row end
end

local function eligible(p, row)
  if not row or not row.open_condition then return false end
  for condition in row.open_condition:gmatch("[^|]+") do
    local kind, value = condition:match("^(%d+):(%d+)$")
    value = tonumber(value)
    if kind == "70020100" then
      if p.actor.level < value then return false end
    elseif kind == "70020200" then
      local previous = chapter(row.pre)
      if not previous or previous.stages[#previous.stages] ~= value
          or previous.next ~= row.id or p.scenes[1].currentChapter < previous.id then return false end
      local scene = p.scenes[1]
      if scene.currentChapter == previous.id and scene.currentStage ~= 0 then return false end
    else
      return false
    end
  end
  return true
end

local function entry(p, row, id)
  return {uin=p.actor.uin, stageId=id, sceneType=row.type, chapterId=row.id}
end

-- Older saves may contain only a cursor. Rebuild identities from the table,
-- never grant drops from read requests or infer openness from a numeric gap.
local function progress(p, row, cursor, json)
  local stages = json.array()
  for i, id in ipairs(row.stages) do
    if cursor == id then break end
    stages[i] = entry(p, row, id)
  end
  return {chapterId=row.id, stages=stages,
    stageOpenProgress=cursor == 0 and row.stages[#row.stages] or cursor}
end

-- Level gates are independent of chapter reward claims. Called after any
-- potential source of team XP, including daily training and slot restoration.
function Mainline.settle(p, json)
  local scene = p.scenes[1]
  if scene.currentStage ~= 0 or not scene.unlocked or scene.inOpenTime == false then return end
  local old = chapter(scene.currentChapter)
  local nextRow = old and chapter(old.next)
  if not nextRow or nextRow.pre ~= old.id or not eligible(p, nextRow) then return end
  scene.currentChapter, scene.currentStage = nextRow.id, nextRow.stages[1]
  scene.currentStageOpen = true
  scene.curChapterInfo = progress(p, nextRow, scene.currentStage, json)
end

-- The two standard PvE modes share live battle setup, validation and replay
-- protection. Their progression and reward policies remain separate.
local function current(p, req, now, shared, session)
  if shared.towers and shared.towers.supports(req.sceneType) then
    return shared.towers.current(p,req,now,shared)
  end
  if shared.dungeons and shared.dungeons.supports(req.sceneType) then
    return shared.dungeons.current(p, req, now)
  end
  if shared.activities and shared.activities.supports(req.sceneType) then
    local id=req.stageId
    local stage=math.type(id)=="integer" and id>0 and TableData.GetConfig(id,"BaseStage",true)
    if not stage or stage.chapter_type~=req.sceneType or (p.clock and now<p.clock.seen) then
      return nil,INVALID
    end
    return shared.activities.checkStage(p,req,stage,session,shared,now)
  end
  if req.sceneType ~= ProtoEnum.SCENE_TYPE.MAIN_LINE then return nil, "BATTLE_UNAVAILABLE" end
  local scene = p.scenes[1]
  if req.stageId ~= scene.currentStage or scene.currentStage == 0 or not scene.unlocked
      or not scene.currentStageOpen or scene.inOpenTime == false or (p.clock and now < p.clock.seen) then
    return nil, INVALID
  end
  local row = chapter(scene.currentChapter)
  local stage = TableData.GetConfig(req.stageId, "BaseStage", true)
  if not stage or stage.chapter_id ~= scene.currentChapter or stage.chapter_type ~= scene.sceneType
      or not eligible(p, row) then return nil, INVALID end
  for index, id in ipairs(row.stages) do
    if stage.id == id then
      local prev = index == 1 and chapter(row.pre)
      local expected = prev and prev.stages[#prev.stages] or row.stages[index-1]
      if stage.pre ~= expected then return nil, INVALID end
      return stage, nil, row, index
    end
  end
  return nil, INVALID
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
  local stage, code = current(p, req, now, shared, session)
  if not stage then return nil, code end
  if req.sceneType==10 and shared.towers then
    return shared.towers.start(p,req,session,allocate,now,shared,json)
  end
  if stage.type ~= 1 or req.simulate or req.quickBattle or session.guildPrepare
      or session.prepareStage ~= stage.id or session.prepareMap ~= stage.map_id
      or not stage.monster_group_list or #stage.monster_group_list ~= 1 then return nil, INVALID end
  local freeTower = (req.sceneType == 2 or shared.activities and shared.activities.supports(req.sceneType)) and not stage.cost
  if not freeTower and not shared.wallet.check(p, shared.rewards.append(stage.cost or {}), shared, now) then
    return nil, "ITEM_NOT_ENOUGH"
  end
  local valid, reason = shared.teams.formation(p, req, session, json)
  if not valid then return nil, reason end
  local formation=p.commonFormation
  if stage.chapter_type==9 then formation=p.rogue.run.formation end
  local init = shared.battle.initialize(p, p.cards, formation, stage, req.sceneType,
    false, allocate, shared, json)
  if not init then return nil, INVALID end
  -- The recorded mainline preparations all select BaseBurst[1001] for the
  -- player. A missing ID leaves the original scene without a burst meter.
  init.actorLeft.burstId = init.actorLeft.burstId or 1001
  if stage.chapter_type==9 and not shared.rogue.init(p,init) then return nil,"ROGUE_INVALID" end
  local eventId=stage.chapter_type==31 and session.manorEvent or nil
  if eventId then init.extData=req.extData or tostring(eventId) end
  return {init=init, stamp=now, eventId=eventId}
end

local function advance(p, stage, row, index, result, allocate, now, shared, json)
  local scene = p.scenes[1]
  local nextId = row.stages[index+1]
  if (stage.next and stage.next[1]) ~= nextId then return nil, INVALID end
  local history = scene.curChapterInfo
  if history and history.chapterId == row.id and #history.stages >= index then return nil, INVALID end
  local configured = shared.rewards.append(stage.first_reward)
  local items, reason = shared.rewards.applyTeam(p, shared.rewards.append(stage.cost),
    configured, shared, allocate, now)
  if not items then return nil, reason end

  -- The captured first-clear response lists only the stage drops. Team XP
  -- goes to level/exp. Level-up goods arrive through inventory sync.
  local drops = json.array()
  for _, item in ipairs(configured) do
    if item.tupleType ~= ProtoEnum.TUPLE_TYPE.ITEM or item.itemId ~= 21000005 then
      drops[#drops+1] = item
    end
  end
  result.info, result.firstPass, result.FirstItemDrops = entry(p, row, stage.id), true, drops
  scene.currentStage, scene.currentStageOpen = nextId or 0, nextId ~= nil
  scene.curChapterInfo = progress(p, row, scene.currentStage, json)
  local total, prev = index, chapter(row.pre)
  while prev do
    total, prev = total + #prev.stages, chapter(prev.pre)
  end
  scene.totalPassed = total
  Mainline.settle(p, json)
  result.currentChapter = scene.currentChapter
  return true
end

local function claim(p, req, allocate, now, shared)
  local scene, row = p.scenes[1], chapter(req.chapterId)
  local last = scene.rewardedChapter or 0
  local previous = chapter(last)
  local wanted = last == 0 and FIRST or previous and previous.next
  if not row or row.id ~= wanted or req.sceneType ~= scene.sceneType or not scene.unlocked
      or not row.chapter_reward or not shared.stagePassed(p, row.chapter_reward_stage)
      or (p.clock and now < p.clock.seen) then return nil, "MAINLINE_REWARD_LOCKED" end
  local goods, reason = shared.rewards.apply(p, {}, shared.rewards.append(row.chapter_reward),
    shared, allocate, now)
  if not goods then return nil, reason end
  scene.rewardedChapter = row.id
  return {sceneType=scene.sceneType, rewardedChapter=row.id, rewards=goods}
end

function Mainline.bind(replies, profile, write, json, shared)
  write("FetchSceneChapterRewardReq", function(p, req, _, allocate, now)
    return claim(p, req, allocate, now, shared)
  end)
  replies.GetOpenStagesReq = function(req)
    local scene, ids = profile.scenes[1], {}
    for _, id in ipairs(req.stageIds or {}) do
      if math.type(id) == "integer" and id > 0 and (shared.stagePassed(profile, id)
          or (scene.currentStage == id and scene.currentStageOpen and scene.unlocked)) then
        ids[#ids+1] = id
      end
    end
    return {openStageIds=ids}
  end
  local readScenes = replies.GetSceneInfoReq
  replies.GetSceneInfoReq = function(req)
    local data = readScenes(req)
    for i, scene in ipairs(data.sceneInfos) do
      if scene.sceneType == ProtoEnum.SCENE_TYPE.MAIN_LINE and not scene.curChapterInfo then
        local row = chapter(scene.currentChapter)
        if row then
          local copy = {}
          for k,v in pairs(scene) do copy[k] = v end
          copy.curChapterInfo = progress(profile, row, scene.currentStage, json)
          data.sceneInfos[i] = copy
        end
      end
    end
    return data
  end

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
    local stage, reason, base, index = current(p, key, now, shared, session)
    if not stage then return nil, reason end
    local row = {sceneType=key.sceneType, stageId=stage.id, currentChapter=stage.chapter_id}
    if stage.type == 3 then
      if not key.win or key.abort or key.seqId or incoming.battleData or not finished(p, stage) then
        return nil, INVALID
      end
      row.win = true
    else
      local active = stage.type == 1 and session.mainBattle
      if not active or active.init.simulate or active.stamp > now or active.init.seqId ~= key.seqId
          or active.init.stageId ~= stage.id or active.init.sceneType ~= key.sceneType or BattleMgr and BattleMgr.isPlotBattle then return nil, INVALID end
      local result, won = shared.battle.resolve(active, incoming, json)
      if not result then return nil, INVALID end
      if key.sceneType==10 and shared.towers then
        local ok,err=shared.towers.finish(p,active,result,won,key.abort,now,shared)
        if not ok then return nil,err end
      end
      row.win, row.init, row.data = won, active.init, {}
      row.aborted=key.abort
      row.rogueHp=result.rogueHp
      if stage.chapter_type==8 and not key.abort then
        row.frostScore=math.floor((BattleData.totalKillScore or 0)+(BattleData.totalDamageScore or 0))
        row.frostLayer=math.floor(BattleData.addBuffTotalCount or 0)
      end
      for k,v in pairs(incoming.battleData) do if k ~= "initData" then row.data[k] = v end end
    end
    if shared.activities and shared.activities.supports(key.sceneType) then
      local ok,failure=shared.activities.finishStage(p,stage,row,session.mainBattle,shared,allocate,now)
      if not ok then return nil,failure end
    elseif row.win then
      local ok, failure
      if key.sceneType == ProtoEnum.SCENE_TYPE.MAIN_LINE then
        ok, failure = advance(p, stage, base, index, row, allocate, now, shared, json)
      elseif shared.towers and shared.towers.supports(key.sceneType) then
        ok, failure = shared.towers.win(p,stage,row,allocate,now,shared)
      else
        ok, failure = shared.dungeons.win(p, stage, row, allocate, now, shared)
      end
      if not ok then return nil, failure end
    end
    row.level, row.exp = p.actor.level, p.actor.exp
    return row
  end, nil, function(r,d)
    return {extData=r.rogue and shared.rogue.result(d,shared) or nil,stageId=r.stageId, sceneType=r.sceneType, win=r.win, firstPass=r.firstPass or false,
      info=r.info, currentChapter=r.currentChapter, level=r.level, exp=r.exp,
      FirstItemDrops=r.FirstItemDrops or {}, itemDrops=r.itemDrops or {}, activityDrops={},
      battleData=r.init and shared.battle.complete(r) or nil}
  end)
  local finish = replies.ChallengeStageReq
  replies.ChallengeStageReq = function(req, ctx)
    if req.abort ~= nil and type(req.abort) ~= "boolean" or type(req.win) ~= "boolean" then return nil, INVALID end
    incoming = req
    local response, code, after, saved = finish({seqId=req.seqId, sceneType=req.sceneType,
      stageId=req.stageId, abort=req.abort == true, win=req.win}, ctx)
    incoming = nil
    if response and not saved.replayed then
      ctx.session.mainBattle = nil
      if req.sceneType==10 then ctx.session.prepareMap,ctx.session.prepareStage=nil,nil end
    end
    return response, code, after, saved
  end
end

return Mainline
