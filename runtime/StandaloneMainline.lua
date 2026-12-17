-- Only the current node can pay first-clear rewards. Chapters and stage
-- order come from the offline D415 tables, including non-contiguous IDs.
local Mainline = {}
local INVALID = "MAINLINE_INVALID"
local function sceneOf(p, kind)
  for _, scene in ipairs(p.scenes) do
    if scene.sceneType == kind then return scene end
  end
end

local function cfg(name,id)
  if math.type(id)=="integer" and id>0 then return TableData.GetConfig(id,name,true) end
end

local function unlocked(p,chapter,stage)
  local condition=chapter.open_condition or ""
  local minimum=tonumber(condition:match("70020100:(%d+)")) or 1
  return p.actor.level>=minimum and p.actor.level>=(stage.open_level or 1)
end

local function current(p, req, now, shared, session)
  if req.sceneType==5 and shared.trials and session.arenaOpponent and req.stageId==session.arenaOpponent.rank then
    return shared.trials.stage(p,session,shared,now)
  end
  local stage = cfg("BaseStage",req.stageId)
  if not stage or req.sceneType~=stage.chapter_type then return nil,"BATTLE_UNAVAILABLE" end
  if req.sceneType~=1 and req.sceneType~=2 then
    if shared.activities and shared.activities.checkStage then
      return shared.activities.checkStage(p,req,stage,session,shared,now)
    end
    return nil,"BATTLE_UNAVAILABLE"
  end
  local scene = sceneOf(p,req.sceneType)
  local chapter=cfg("BaseChapter",stage.chapter_id)
  if not scene or not chapter or not unlocked(p,chapter,stage) or stage.chapter_id ~= scene.currentChapter
      or stage.id ~= scene.currentStage or not scene.unlocked or not scene.currentStageOpen
      or scene.inOpenTime == false or (p.clock and now < p.clock.seen) then return nil, INVALID end
  return stage
end

local function claim(p,req,shared,allocate,now)
  local scene=sceneOf(p,req.sceneType)
  local id=req.chapterId
  local c=cfg("BaseChapter",id)
  if not scene or not c or not scene.unlocked or c.type~=req.sceneType
      or not c.chapter_reward or #c.chapter_reward==0 or not c.chapter_reward_stage
      or (scene.rewardedChapter or 0)~=(c.pre or 0) or id>scene.currentChapter
      or id==scene.currentChapter and scene.currentStage~=0 and scene.currentStage<=c.chapter_reward_stage then
    return nil,"CHAPTER_REWARD_LOCKED"
  end
  local rewards,why=shared.rewards.applyTeam(p,{},shared.rewards.append(c.chapter_reward),shared,allocate,now)
  if not rewards then return nil,why end
  scene.rewardedChapter=id
  return {sceneType=c.type,rewardedChapter=id,rewards=rewards}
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
  if stage.type ~= 1 or req.simulate or req.quickBattle or session.guildPrepare
      or session.prepareStage ~= stage.id or session.prepareMap ~= stage.map_id
      or not stage.monster_group_list or #stage.monster_group_list ~= 1 then return nil, INVALID end
  if stage.cost and #stage.cost>0 and not shared.wallet.check(p, shared.rewards.append(stage.cost), shared, now) then
    return nil, "ITEM_NOT_ENOUGH"
  end
  local input=req
  if (stage.chapter_type==5 or stage.chapter_type==7 or stage.chapter_type>=21 and stage.chapter_type<=23) and req.prepareStoreSceneType==stage.chapter_type then
    input={}
    for k,v in pairs(req) do input[k]=v end
    input.prepareStoreSceneType=ProtoEnum.SCENE_TYPE.PREPARE_STORE_COMMON
  end
  local valid, reason = shared.teams.formation(p, input, session, json)
  if not valid then return nil, reason end
  local formation=p.commonFormation
  if stage.chapter_type==9 then formation=p.rogue.run.formation end
  local init = shared.battle.initialize(p, p.cards, formation, stage, req.sceneType,
    false, allocate, shared, json)
  if not init then return nil, INVALID end
  if stage.chapter_type==9 and not shared.rogue.init(p,init) then return nil,"ROGUE_INVALID" end
  if stage.chapter_type==31 then init.extData=req.extData or tostring(session.manorEvent) end
  if stage.chapter_type==5 then
    local op=session.arenaOpponent
    if not op or req.arenaOpponentUin~=op.uin then return nil,"ARENA_INVALID" end
    init.mapId=op.formation.mapId
    init.actorRight={uin=op.uin,burstId=op.formation.burstId,unitList=op.formation.cardList,leaderCardId=op.formation.leaderCardId}
  end
  return {init=init,stamp=now,eventId=session.manorEvent,opponent=stage.chapter_type==5 and session.arenaOpponent or nil}
end

local function advance(p, stage, row, allocate, now, shared, json)
  local scene = sceneOf(p,stage.chapter_type)
  local chapter = cfg("BaseChapter",scene.currentChapter)
  local index
  for i,id in ipairs(chapter.stages) do if id==stage.id then index=i;break end end
  if not index then return nil,INVALID end
  local nextId = chapter.stages[index+1]
  if nextId and (not stage.next or stage.next[1]~=nextId) then return nil,INVALID end
  local history = scene.curChapterInfo or {chapterId=chapter.id, stages=json.array()}
  if history.chapterId ~= chapter.id or #history.stages >= index then return nil, INVALID end
  local function entry(id)
    return {uin=p.actor.uin, stageId=id, sceneType=scene.sceneType, chapterId=chapter.id}
  end
  for k=1,index-1 do
    history.stages[k]=history.stages[k] or entry(chapter.stages[k])
    if history.stages[k].stageId~=chapter.stages[k] then return nil,INVALID end
  end
  local drops, reason = shared.rewards.applyTeam(p, shared.rewards.append(stage.cost or {}),
    shared.rewards.append(stage.first_reward), shared, allocate, now)
  if not drops then return nil, reason end
  local info = entry(stage.id)
  info.challengeCount, info.challengeStamp = 1, now
  history.stages[index], history.stageOpenProgress = info, nextId or stage.id
  scene.totalPassed = math.max((scene.totalPassed or 0)+1,index)
  if not nextId and (chapter.next or 0)>0 then
    local following=cfg("BaseChapter",chapter.next)
    if not following or following.type~=chapter.type or following.pre~=chapter.id then return nil,INVALID end
    if unlocked(p,following,cfg("BaseStage",following.stages[1])) then
      nextId=following.stages[1]
      scene.currentChapter=following.id
      history={chapterId=following.id,stages=json.array(),stageOpenProgress=nextId}
    end
  end
  scene.curChapterInfo,scene.currentStage,scene.currentStageOpen=history,nextId or 0,nextId~=nil
  row.currentChapter=scene.currentChapter
  if shared.dailyTasks then shared.dailyTasks.progress(p,now,202,1) end
  row.info, row.firstPass, row.FirstItemDrops = info, true, drops
  return true
end

function Mainline.bind(replies, profile, write, json, shared)
  write("FetchSceneChapterRewardReq",function(p,req,_,allocate,now)
    return claim(p,req,shared,allocate,now)
  end)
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
    local stage, reason = current(p, key, now, shared, session)
    if not stage then return nil, reason end
    local row = {sceneType=key.sceneType, stageId=stage.id, currentChapter=stage.chapter_id}
    if stage.type == 3 then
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
      row.aborted=key.abort
      row.rogueHp=result.rogueHp
      if stage.chapter_type==8 and not key.abort then
        row.frostScore=math.floor((BattleData.totalKillScore or 0)+(BattleData.totalDamageScore or 0))
        row.frostLayer=math.floor(BattleData.addBuffTotalCount or 0)
      end
      for k,v in pairs(incoming.battleData) do if k ~= "initData" then row.data[k] = v end end
    end
    if stage.chapter_type~=1 and stage.chapter_type~=2 then
      local ok,failure=shared.activities.finishStage(p,stage,row,session.mainBattle,shared,allocate,now)
      if not ok then return nil,failure end
    elseif row.win then
      local ok, failure = advance(p, stage, row, allocate, now, shared, json)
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
    -- Arena sends a pre-fight request containing initData only. Its win
    -- bit is a placeholder. No debit or victory can occur until the end.
    if req.sceneType==5 and shared.trials then
      return shared.trials.beginArena(req,ctx,shared)
    end
    incoming = req
    local response, code, after, saved = finish({seqId=req.seqId, sceneType=req.sceneType,
      stageId=req.stageId, abort=req.abort == true, win=req.win}, ctx)
    incoming = nil
    if response and not saved.replayed then
      ctx.session.mainBattle = nil
      if response.sceneType==7 and response.win and shared.trials then
        after=function() shared.trials.watchVictory(ctx.session,response) end
      end
    end
    return response, code, after, saved
  end
end

return Mainline
