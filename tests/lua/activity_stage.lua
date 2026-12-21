-- Jp1 activity stage protocol, state and client wiring unit coverage.
-- Run: lua5.4 -E tests/lua/activity_stage.lua .local/reference
local reference = assert(arg[1], "reference path required")
package.path = "runtime/?.lua;" .. reference .. "/?.lua;" .. package.path

local json = require("StandaloneJson")
TableData, Proto = require("TableData"), require("Proto")
local Clock = require("StandaloneClock")
local Items = require("StandaloneItems")
local Wallet = require("StandaloneWallet")
local Rewards = require("StandaloneRewards")
local ActivityStage = assert(loadfile("runtime/StandaloneActivityStage.lua"))()
local Story = assert(loadfile("runtime/StandaloneStory.lua"))()
local Passport = assert(loadfile("runtime/StandalonePassport.lua"))()
local Purchase = assert(loadfile("runtime/StandalonePurchase.lua"))()
local Festivals = assert(loadfile("runtime/StandaloneFestivals.lua"))()
local Growth = assert(loadfile("runtime/StandaloneGrowth.lua"))()

local ACTIVITY_ID = 70060581
local TOKEN_ID = 21001101
local DAY = 86400

local function roundtrip(value)
  return json.decode(json.encode(value))
end

local function count(profile, itemId)
  return Items.count(profile.items, itemId)
end

local function totals(rewards, wrapped)
  local sum = {}
  for _, row in ipairs(rewards or {}) do
    local tuple = wrapped and row.item or row
    assert(tuple and math.type(tuple.itemId) == "integer" and tuple.count > 0)
    sum[tuple.itemId] = (sum[tuple.itemId] or 0) + tuple.count
  end
  return sum
end

local function newEnv(options)
  options = options or {}
  local now = options.now or 1800000000
  local sequence = 1000
  local session = {prepareMap = nil, prepareStage = nil}
  local clock = Clock.new({now = function() return now end})
  local shared = {
    json = json, clock = clock, clockModule = Clock, items = Items, wallet = Wallet, rewards = Rewards,
    teams = {
      formation = function(draft, request, state, codec)
        if request.prepareStoreSceneType ~= 10000 then return nil, "INVALID_FORMATION" end
        local positions = {}
        for uid, pos in pairs(request.cardUid2Pos or {}) do positions[tostring(uid)] = pos end
        draft.commonFormation = {cardUid2Pos = positions, buildUid2Pos = {}, leaderCardId = request.leaderCardId or 0,
          burstOrderSetting = json.array()}
        return true
      end,
    },
    battle = {
      initialize = function(draft, cards, saved, stage, scene, simulate, allocate, state, codec)
        return {seqId = allocate(), stageId = stage.id, sceneType = scene, mapId = stage.map_id,
          quickBattle = false, simulate = simulate,
          actorLeft = {uin = draft.actor.uin, unitList = {{uid = 1, id = 10000101, pos = 1}}},
          actorRight = {uin = 0, monsterGroupId = stage.monster_group_list[1], unitList = json.array()}}
      end,
      expand = function(init) return init end,
      complete = function(row) return {initData = row.init} end,
      resolve = function(active, incoming, codec)
        if not incoming or not incoming.battleData then return nil end
        return {ok = true}, incoming.win
      end,
    },
  }
  local profile = roundtrip({
    schema = 1, actor = {uin = 10001, level = 60, exp = 0}, items = json.array(), cards = json.array(),
    clock = {seen = now, day = clock:day(now)},
    commonFormation = {cardUid2Pos = {["1"] = 1}, buildUid2Pos = {}, leaderCardId = 10000101,
      burstOrderSetting = json.array()},
  })
  local allocate = function()
    sequence = sequence + 1
    return sequence
  end
  local baseReplies = {
    GetActivityAllReq = function() return {stageAct = {}} end,
    GetFeatureScheduleReq = function() return {} end,
    SweepStageReq = function(request) return {fallback = true, stageId = request.stageId} end,
  }
  local env = {profile = profile, session = session, now = now, sequence = sequence,
    allocate = allocate, shared = shared, clock = clock}
  local function snapshot()
    return roundtrip(env.profile)
  end
  local function bindReplies(snap, modules)
    local replies = {}
    for key, value in pairs(baseReplies) do replies[key] = value end
    local function write(name, apply, after, project)
      local handler = function(request, context)
        local draft = roundtrip(env.profile)
        local result, reason = apply(draft, request, context.session, allocate, env.now)
        if not result then return nil, reason end
        local saved = {profile = draft, receipt = {result = result}, replayed = false}
        if after then after(draft, request, saved) end
        env.profile = roundtrip(draft)
        assert(ActivityStage.valid(env.profile, json), "committed activity state is invalid")
        local output = result
        if project then
          output, reason = project(result, env.profile, request, shared, saved)
          if not output then return nil, reason end
        end
        return output, nil, nil, saved
      end
      replies[name] = handler
      return handler
    end
    for _, module in ipairs(modules or {ActivityStage}) do
      module.bind(replies, snap, write, json, shared)
    end
    return replies
  end
  function env.call(name, request, modules)
    local replies = bindReplies(snapshot(), modules)
    local handler = assert(replies[name], "missing handler " .. tostring(name))
    local a, b, c, d = handler(request or {}, {session = session, sequence = sequence, now = env.now})
    return a, b, c, d
  end
  function env.replies(modules)
    return bindReplies(snapshot(), modules)
  end
  function env.settle()
    ActivityStage.settle(env.profile, shared, env.now)
    if shared.passport and shared.passport.settle then
      shared.passport.settle(env.profile, shared, env.now)
    end
    env.profile.clock.seen = env.now
    env.profile.clock.day = clock:day(env.now)
  end
  function env.advance(seconds)
    env.now = env.now + seconds
    env.profile.clock.seen = env.now
    env.profile.clock.day = clock:day(env.now)
  end
  function env.valid()
    return ActivityStage.valid(roundtrip(env.profile), json)
  end
  function env.reject(name, request, code, modules)
    local before = json.encode(env.profile)
    local result, reason = env.call(name, request, modules)
    assert(result == nil and reason == code,
      tostring(name) .. " expected " .. tostring(code) .. " got " .. tostring(reason))
    assert(json.encode(env.profile) == before, "rejected request changed profile")
  end
  return env
end

local function testState()
  local env = newEnv()
  env.settle()
  local state = env.profile.activityStage
  assert(state and state.schema == 1)
  assert(state.startStamp == env.now - 10 * DAY and state.endStamp == state.startStamp + 30 * DAY)
  assert(env.valid())
  local view = env.call("GetActivityAllReq", {})
  local entry = assert(view.stageAct[1])
  assert(entry.baseInfo.activityId == ACTIVITY_ID)
  assert(entry.baseInfo.startStamp == state.startStamp and entry.baseInfo.endStamp == state.endStamp)
  assert(entry.curDay == 11)
  assert(entry.creamCount == 3 and #entry.signDay == 0 and #entry.finishStages == 0)
  assert(next(entry.boughtItem) == nil)
  local base = env.clock:start("day", state.startStamp)
  assert(entry.normalChapter[50010157] == base)
  assert(entry.normalChapter[50010158] == base + 2 * DAY)
  assert(entry.creamChapter[50010159] == base and entry.bossChapter[50010160] == base)
  assert(#entry.taskList == 42)
  for i, task in ipairs(entry.taskList) do
    local row = TableData.GetConfig(70418100 + i, "BaseTask")
    assert(task.taskId == row.id and task.value == 0 and task.state == 0)
    assert(task.uid == state.startStamp * 1000 + i)
  end
  -- Repeated settle does not reset start/end or daily counts.
  env.settle()
  assert(env.profile.activityStage.startStamp == state.startStamp)
  -- Corruption checks on a decoded profile.
  local function corrupt(mutate)
    local copy = roundtrip(env.profile)
    mutate(copy.activityStage)
    assert(not ActivityStage.valid(copy, json))
  end
  corrupt(function(s) s.startStamp = -1 end)
  corrupt(function(s) s.endStamp = s.startStamp end)
  corrupt(function(s) s.finishStages = {50506701, 50506701} end)
  corrupt(function(s) s.finishStages = {50506701, 12345678} end)
  corrupt(function(s) s.boughtItem["70438104"] = 1 end)
  corrupt(function(s) s.boughtItem["70438101"] = -1 end)
  corrupt(function(s) s.taskClaimed["70418101"] = false end)
  corrupt(function(s) s.taskClaimed["70418143"] = true end)
  corrupt(function(s) s.creamCount = 4 end)
  corrupt(function(s) s.signDay = {1, 1} end)
  corrupt(function(s) s.signDay = {11} end)
  assert(ActivityStage.valid({schema = 1}, json))
end

local function testSignIn()
  local env = newEnv()
  env.settle()
  env.reject("ActivityStageSignInReq", {activityId = 1, signDay = 0}, "SIGN_LOCKED")
  local result, reason = env.call("ActivityStageSignInReq", {activityId = ACTIVITY_ID, signDay = 0})
  assert(result, reason)
  assert(result.activityId == ACTIVITY_ID and result.curDay == 11)
  assert(#result.signDay == 10)
  for i = 1, 10 do assert(result.signDay[i] == i) end
  assert(#result.rewards == 4)
  for _, drop in ipairs(result.rewards) do
    assert(drop.isNew == false and json.isArray(drop.changeItem))
    assert(drop.item.tupleType == 1 and drop.item.uid and drop.item.uid > 0)
  end
  local sum = totals(result.rewards, true)
  assert(sum[21000001] == 600 and sum[21000003] == 15000 and sum[21010001] == 15000 and sum[21110003] == 2)
  assert(count(env.profile, 21000001) == 600 and count(env.profile, 21000003) == 15000)
  assert(count(env.profile, 21010001) == 15000 and count(env.profile, 21110003) == 2)
  env.reject("ActivityStageSignInReq", {activityId = ACTIVITY_ID, signDay = 0}, "SIGN_CLAIMED")

  local single = newEnv()
  single.settle()
  local first, why = single.call("ActivityStageSignInReq", {activityId = ACTIVITY_ID, signDay = 3})
  assert(first, why)
  assert(#first.signDay == 1 and first.signDay[1] == 3)
  assert(totals(first.rewards, true)[21000001] == 100)
  single.reject("ActivityStageSignInReq", {activityId = ACTIVITY_ID, signDay = 3}, "SIGN_CLAIMED")
  single.reject("ActivityStageSignInReq", {activityId = ACTIVITY_ID, signDay = 11}, "SIGN_LOCKED")
  single.reject("ActivityStageSignInReq", {activityId = ACTIVITY_ID, signDay = -1}, "SIGN_LOCKED")
  local rest = assert(single.call("ActivityStageSignInReq", {activityId = ACTIVITY_ID, signDay = 0}))
  assert(#rest.rewards == 4)
  assert(totals(rest.rewards, true)[21000001] == 500)
  assert(count(single.profile, 21000001) == 600 and #single.profile.activityStage.signDay == 10)
end

local function testShopAndTasks()
  local poor = newEnv()
  poor.settle()
  assert(Items.grant(poor.profile.items, TOKEN_ID, 100, 10001, poor.allocate))
  poor.reject("ActivityStageShopBuyReq", {gridId = 70438111, buyCount = 1}, "ITEM_NOT_ENOUGH")
  assert(poor.profile.activityStage.spentToken == 0 and next(poor.profile.activityStage.boughtItem) == nil)

  local env = newEnv()
  env.settle()
  assert(Items.grant(env.profile.items, TOKEN_ID, 30000, 10001, env.allocate))
  env.reject("ActivityStageShopBuyReq", {gridId = 70438104, buyCount = 1}, "INVALID_SHOP")
  env.reject("ActivityStageShopBuyReq", {gridId = 70438111, buyCount = 0}, "INVALID_SHOP")
  env.reject("ActivityStageShopBuyReq", {gridId = 70438111, buyCount = 2}, "SHOP_LIMIT")
  env.reject("ActivityStageShopBuyReq", {gridId = 70438101, buyCount = 6}, "SHOP_LIMIT")

  local bought, why = env.call("ActivityStageShopBuyReq", {gridId = 70438111, buyCount = 1})
  assert(bought, why)
  assert(#bought.rewards == 1 and bought.rewards[1].item.itemId == 21181281)
  assert(bought.rewards[1].item.count == 1 and bought.boughtItem[70438111] == 1)
  assert(env.profile.activityStage.boughtItem["70438111"] == 1)
  assert(env.profile.activityStage.spentToken == 300)
  assert(count(env.profile, TOKEN_ID) == 29700 and count(env.profile, 21181281) == 1)
  env.reject("ActivityStageShopBuyReq", {gridId = 70438111, buyCount = 1}, "SHOP_LIMIT")

  local unlimited, failure = env.call("ActivityStageShopBuyReq", {gridId = 70438129, buyCount = 2})
  assert(unlimited, failure)
  assert(totals(unlimited.rewards, true)[21000003] == 640)
  assert(env.profile.activityStage.boughtItem["70438129"] == 2)
  assert(env.profile.activityStage.spentToken == 320)
  local view = env.call("GetActivityAllReq", {})
  local taskByPos = view.stageAct[1].taskList
  assert(taskByPos[31].taskId == 70418131 and taskByPos[31].value == 320 and taskByPos[31].state == 0)

  local more, err = env.call("ActivityStageShopBuyReq", {gridId = 70438129, buyCount = 200})
  assert(more, err)
  assert(env.profile.activityStage.spentToken == 2320)
  assert(count(env.profile, TOKEN_ID) == 27680)
  view = env.call("GetActivityAllReq", {})
  taskByPos = view.stageAct[1].taskList
  local task = taskByPos[31]
  assert(task.taskId == 70418131 and task.value == 2000 and task.state == 1)

  env.reject("ActivityStageTaskRewardReq", {activityId = ACTIVITY_ID, taskUid = 12345}, "ACTIVITY_TASK_LOCKED")
  env.reject("ActivityStageTaskRewardReq", {activityId = 1, taskUid = task.uid}, "ACTIVITY_TASK_LOCKED")
  local claimed, reason = env.call("ActivityStageTaskRewardReq", {activityId = ACTIVITY_ID, taskUid = task.uid})
  assert(claimed, reason)
  assert(#claimed.changeTask == 1 and claimed.changeTask[1].taskId == 70418131
    and claimed.changeTask[1].state == 2 and claimed.changeTask[1].value == 2000)
  assert(totals(claimed.rewards, true)[TOKEN_ID] == 400)
  assert(env.profile.activityStage.taskClaimed["70418131"] == true)
  assert(count(env.profile, TOKEN_ID) == 28080)
  env.reject("ActivityStageTaskRewardReq", {activityId = ACTIVITY_ID, taskUid = task.uid}, "ACTIVITY_TASK_CLAIMED")
  env.reject("ActivityStageTaskRewardReq", {activityId = ACTIVITY_ID, taskUid = 0}, "ACTIVITY_TASK_CLAIMED")
  view = env.call("GetActivityAllReq", {})
  assert(view.stageAct[1].taskList[31].state == 2)
end

local function testCream()
  local env = newEnv()
  env.settle()
  local state = env.profile.activityStage
  state.finishStages[#state.finishStages + 1] = 50506709
  -- Unpassed material stages cannot be swept.
  env.reject("SweepStageReq", {stageId = 50506901}, "DUNGEON_SWEEP_LOCKED")
  state.finishStages[#state.finishStages + 1] = 50506901
  state.finishStages[#state.finishStages + 1] = 50506902
  state.finishStages[#state.finishStages + 1] = 50506903
  state.finishStages[#state.finishStages + 1] = 50506904
  -- Ordinary stages delegate to the previous sweep handler.
  local fallback = assert(env.call("SweepStageReq", {stageId = 50506702}))
  assert(fallback.fallback == true)

  local response, reason, _, saved = env.call("SweepStageReq", {stageId = 50506901})
  assert(response and saved, reason)
  assert(response.stageId == 50506901 and response.activityDrops and #response.activityDrops == 0)
  assert(response.rewards[1].tupleType == 1 and response.rewards[1].item == nil)
  local sum = totals(response.rewards, false)
  assert(sum[21000003] == 5000 and sum[TOKEN_ID] == 150)
  assert(env.profile.activityStage.creamCount == 2 and env.profile.activityStage.creamRuns == 1)
  assert(count(env.profile, 21000003) == 5000 and count(env.profile, TOKEN_ID) == 150)

  local pushes = {}
  local function push(name, payload) pushes[#pushes + 1] = {name = name, payload = payload} end
  ActivityStage.afterDispatch(saved, "SweepStageReq", push, env.replies())
  assert(#pushes == 1 and pushes[1].name == "GetActivityAllRsp")
  local entry = pushes[1].payload.stageAct[1]
  assert(entry.creamCount == 2 and entry.baseInfo.activityId == ACTIVITY_ID)
  local ignored = {profile = env.profile, receipt = {result = {stageId = 50506702}}, replayed = false}
  ActivityStage.afterDispatch(ignored, "SweepStageReq", push, env.replies())
  ignored.replayed = true
  ActivityStage.afterDispatch(ignored, "SweepStageReq", push, env.replies())
  assert(#pushes == 1)

  local second = assert(env.call("SweepStageReq", {stageId = 50506902}))
  local secondSum = totals(second.rewards, false)
  assert(secondSum[21010001] == 3000 and secondSum[TOKEN_ID] == 150)
  local third = assert(env.call("SweepStageReq", {stageId = 50506903}))
  local thirdSum = totals(third.rewards, false)
  assert(thirdSum[21040002] == 3 and thirdSum[TOKEN_ID] == 150)
  env.reject("SweepStageReq", {stageId = 50506904}, "ACTIVITY_CREAM_EMPTY")
  assert(env.profile.activityStage.creamCount == 0 and env.profile.activityStage.creamRuns == 3)

  -- A new game day restores three attempts; the projection shows it even before a write.
  env.advance(DAY)
  local beforeWrite = env.call("GetActivityAllReq", {})
  assert(beforeWrite.stageAct[1].creamCount == 3)
  local fourth = assert(env.call("SweepStageReq", {stageId = 50506904}))
  local fourthSum = totals(fourth.rewards, false)
  assert(fourthSum[21010102] == 2 and fourthSum[TOKEN_ID] == 150)
  assert(env.profile.activityStage.creamCount == 2 and env.profile.activityStage.creamRuns == 4)
  assert(env.profile.activityStage.creamDay == env.clock:day(env.now))
end

local function testBattleAndTasks()
  local env = newEnv()
  env.settle()
  -- Plot stage: win=true directly completes it and grants its first-clear reward.
  env.reject("ChallengeStageReq", {stageId = 50506701, sceneType = 21, win = false}, "ACTIVITY_BATTLE_INVALID")
  local plot, plotReason, _, plotSaved = env.call("ChallengeStageReq",
    {stageId = 50506701, sceneType = 21, win = true})
  assert(plot and plotSaved, plotReason)
  assert(plot.win == true and plot.firstPass == true)
  assert(totals(plot.FirstItemDrops, false)[TOKEN_ID] == 50)
  assert(#env.profile.activityStage.finishStages == 1 and env.profile.activityStage.finishStages[1] == 50506701)
  -- Plot completion is not pushed by afterDispatch; the client refreshes on win.
  local pushes = {}
  ActivityStage.afterDispatch(plotSaved, "ChallengeStageReq",
    function(name, payload) pushes[#pushes + 1] = name end, env.replies())
  assert(#pushes == 0)

  -- Preparing a plot/locked stage is rejected; normal stage 50506702 is now open.
  env.reject("GetStagePrepareInfoReq", {sceneType = 21, stageId = 50506701,
    prepareStoreSceneType = 10000}, "ACTIVITY_STAGE_LOCKED")
  env.reject("GetStagePrepareInfoReq", {sceneType = 21, stageId = 50506704,
    prepareStoreSceneType = 10000}, "ACTIVITY_STAGE_LOCKED")
  local prepared, prepareReason = env.call("GetStagePrepareInfoReq",
    {sceneType = 21, stageId = 50506702, prepareStoreSceneType = 10000, quickBattle = false})
  assert(prepared and prepared.info, prepareReason)
  assert(prepared.info.stageId == 50506702 and prepared.info.sceneType == 21)
  assert(#prepared.info.burstOrderSetting == 0)
  assert(env.session.prepareStage == 50506702 and env.session.prepareMap == 10520)

  local request = {sceneType = 21, stageId = 50506702, prepareStoreSceneType = 10000,
    cardUid2Pos = {[1] = 1}, leaderCardId = 10000101, buildUid2Pos = {}}
  env.reject("PrepareBattleReq", {sceneType = 21, stageId = 50506702, prepareStoreSceneType = 10000,
    quickBattle = true, cardUid2Pos = {[1] = 1}}, "INVALID_FORMATION")
  local battle, battleReason, _, battleSaved = env.call("PrepareBattleReq", request)
  assert(battle and battleSaved, battleReason)
  assert(battle.initMd5 == "" and battle.initData.stageId == 50506702
    and battle.initData.actorLeft.burstId == 1001 and battle.initData.seqId > 0)
  local active = env.session.activityStageBattle
  assert(active and active.init.seqId == battle.initData.seqId)

  -- Losing a fight keeps the stage open and consumes the active session.
  local lost, lostReason = env.call("ChallengeStageReq", {stageId = 50506702, sceneType = 21,
    win = false, seqId = active.init.seqId, battleData = {initData = active.init}})
  assert(lost and lostReason == nil, lostReason)
  assert(lost.win == false and not lost.firstPass and #lost.FirstItemDrops == 0)
  assert(env.session.activityStageBattle == nil)
  assert(not env.profile.activityStage.finishStages[2])

  -- Winning grants the first-clear reward once and advances stage order.
  prepared, prepareReason = env.call("GetStagePrepareInfoReq",
    {sceneType = 21, stageId = 50506702, prepareStoreSceneType = 10000})
  assert(prepared and prepared.info, prepareReason)
  battle, battleReason, _, battleSaved = env.call("PrepareBattleReq", request)
  assert(battle and battleSaved, battleReason)
  active = assert(env.session.activityStageBattle)
  local won, wonReason = env.call("ChallengeStageReq", {stageId = 50506702, sceneType = 21,
    win = true, seqId = active.init.seqId, battleData = {initData = active.init}})
  assert(won and wonReason == nil, wonReason)
  assert(won.win == true and won.firstPass == true and won.battleData and won.battleData.initData)
  assert(totals(won.FirstItemDrops, false)[TOKEN_ID] == 50)
  assert(#env.profile.activityStage.finishStages == 2)

  -- Clear one more normal stage through the same route so a normal-stage task completes.
  env.session.prepareStage, env.session.prepareMap = nil, nil
  local nextRequest = {sceneType = 21, stageId = 50506703, prepareStoreSceneType = 10000,
    cardUid2Pos = {[1] = 1}, leaderCardId = 10000101, buildUid2Pos = {}}
  assert(env.call("GetStagePrepareInfoReq", {sceneType = 21, stageId = 50506703,
    prepareStoreSceneType = 10000}))
  assert(env.call("PrepareBattleReq", nextRequest))
  active = assert(env.session.activityStageBattle)
  assert(env.call("ChallengeStageReq", {stageId = 50506703, sceneType = 21, win = true,
    seqId = active.init.seqId, battleData = {initData = active.init}}))

  local view = env.call("GetActivityAllReq", {})
  local task = view.stageAct[1].taskList[1]
  assert(task.taskId == 70418101 and task.value == 3 and task.state == 1)
  local claimed, claimReason = env.call("ActivityStageTaskRewardReq", {activityId = ACTIVITY_ID, taskUid = 0})
  assert(claimed and claimedReason == nil, claimReason)
  assert(#claimed.changeTask == 1 and claimed.changeTask[1].taskId == 70418101)
  assert(totals(claimed.rewards, true)[TOKEN_ID] == 150)
  assert(env.profile.activityStage.taskClaimed["70418101"] == true)
  env.reject("ActivityStageTaskRewardReq", {activityId = ACTIVITY_ID, taskUid = 0}, "ACTIVITY_TASK_CLAIMED")

  -- Boss stages use the same battle route; unlock_time is measured from startStamp.
  local state = env.profile.activityStage
  state.finishStages[#state.finishStages + 1] = 50506704
  state.finishStages[#state.finishStages + 1] = 50506705
  state.finishStages[#state.finishStages + 1] = 50506706
  state.finishStages[#state.finishStages + 1] = 50506707
  state.finishStages[#state.finishStages + 1] = 50506708
  state.finishStages[#state.finishStages + 1] = 50506709
  state.finishStages[#state.finishStages + 1] = 50506710
  assert(env.call("GetStagePrepareInfoReq", {sceneType = 23, stageId = 50507001,
    prepareStoreSceneType = 10000}))
  local bossRequest = {sceneType = 23, stageId = 50507001, prepareStoreSceneType = 10000,
    cardUid2Pos = {[1] = 1}, leaderCardId = 10000101, buildUid2Pos = {}}
  assert(env.call("PrepareBattleReq", bossRequest))
  active = assert(env.session.activityStageBattle)
  local boss, bossReason = env.call("ChallengeStageReq", {stageId = 50507001, sceneType = 23,
    win = true, seqId = active.init.seqId, battleData = {initData = active.init}})
  assert(boss and bossReason == nil, bossReason)
  assert(totals(boss.FirstItemDrops, false)[TOKEN_ID] == 300)
  assert(count(env.profile, 21090009) == 2 and count(env.profile, 21000001) == 50)
end

local function testStoryActivity()
  local env = newEnv()
  env.settle()
  env.profile.scenes = roundtrip({{sceneType = 1, currentStage = 50110101, currentChapter = 50000101,
    currentStageOpen = false, unlocked = true}})
  env.profile.plotIdLst = json.array()
  local modules = {Story, ActivityStage}
  local part = assert(TableData.GetConfig(301001, "BasePlotPart"))
  local section = assert(TableData.GetConfig(part.section_ids[1], "BasePlotSection"))
  local dialog = section.dialog_ids[1]

  -- Activity plot telemetry uses storyType 3; mainline telemetry rejects it.
  env.reject("StoryOperateReportReq", {storyType = 1, storyId = 301001, dialogId = dialog, jump = 0},
    "INVALID_PLOT", modules)
  env.reject("StoryOperateReportReq", {storyType = 3, storyId = 10101, dialogId = 1010101001, jump = 0},
    "INVALID_PLOT", modules)
  env.reject("StoryOperateReportReq", {storyType = 3, storyId = 301001, dialogId = 1, jump = 0},
    "INVALID_PLOT", modules)
  local report, reportReason = env.call("StoryOperateReportReq",
    {storyType = 3, storyId = 301001, dialogId = dialog, jump = 0}, modules)
  assert(report and reportReason == nil, reportReason)
  assert(env.profile.plotSkipRequests == nil)
  local skipped, skipReason = env.call("StoryOperateReportReq",
    {storyType = 3, storyId = 301001, dialogId = dialog, jump = 1}, modules)
  assert(skipped and skipReason == nil, skipReason)
  assert(env.profile.plotSkipRequests[1] == 301001)

  -- Part 301002 needs its associated stage's previous stage finished.
  env.reject("FinishPlotReq", {plotId = 301001, skip = true}, "INVALID_PLOT", modules)
  env.reject("FinishPlotReq", {plotId = 301002}, "INVALID_PLOT", modules)
  local finished, finishReason = env.call("FinishPlotReq", {plotId = 301001}, modules)
  assert(finished and finishReason == nil, finishReason)
  assert(finished.plotId == 301001 and type(finished.rewards) == "table" and #finished.rewards == 0)
  assert(env.profile.plotIdLst[1] == 301001)
  local replay, replayReason = env.call("FinishPlotReq", {plotId = 301001}, modules)
  assert(replay and replayReason == nil, replayReason)
  assert(replay.plotId == 0)

  local state = env.profile.activityStage
  state.finishStages[#state.finishStages + 1] = 50506704
  finished, finishReason = env.call("FinishPlotReq", {plotId = 301002}, modules)
  assert(finished and finishReason == nil, finishReason)
  assert(finished.plotId == 301002 and #env.profile.plotIdLst == 2)

  -- Chapter 50010158's first plot requires chapter 50010157's last stage.
  env.reject("FinishPlotReq", {plotId = 30105}, "INVALID_PLOT", modules)
  state = env.profile.activityStage
  state.finishStages[#state.finishStages + 1] = 50506715
  finished, finishReason = env.call("FinishPlotReq", {plotId = 30105}, modules)
  assert(finished and finishReason == nil, finishReason)
  assert(finished.plotId == 30105 and #env.profile.plotIdLst == 3)
  assert(env.valid())
  assert(Story.valid(roundtrip(env.profile), json))
end

local function testMiniGameAndPassport()
  local function spendEnergy(env, amount)
    local costs = {{tupleType = 1, itemId = 21000004, count = amount}}
    return env.shared.wallet.apply(env.profile, costs, {}, env.shared, env.allocate, env.now)
  end
  local env = newEnv()
  env.shared.passport = Passport
  Passport.install(nil, env.shared)
  env.settle()
  local modules = {ActivityStage, Passport}
  assert(env.profile.activityStage.mini ~= nil)
  assert(env.profile.passportJp ~= nil and Passport.valid(roundtrip(env.profile), json))

  -- Mini-game info starts from the event config: 12 cumulative plays tasks,
  -- no daily reward yet and level 0 stored in extraCount[1].
  local info = assert(env.call("ActivityGetMiniGameReq",
    {activityId = ACTIVITY_ID, gameId = 70441015}, modules))
  assert(info.gameId == 70441015 and info.miniScore == 0 and info.miniHighScore == 0)
  assert(info.miniDailyStat == 0 and info.miniDailyScore == 0 and info.miniDailyNum == 0)
  assert(info.extraCount[1] == 0 and info.records and #info.records == 0)
  assert(#info.taskList == 12 and info.taskList[1].taskId == 70468101
    and info.taskList[1].state == 0 and info.taskList[1].value == 0)
  env.reject("ActivityGetMiniGameReq", {activityId = 1, gameId = 70441015}, "ACTIVITY_LOCKED", modules)
  env.reject("ActivityGetMiniGameReq", {activityId = ACTIVITY_ID, gameId = 1}, "ACTIVITY_LOCKED", modules)
  env.reject("ActivityPlayMiniGameReq", {activityId = ACTIVITY_ID, gameId = 70441015,
    records = {counts = {[1] = -1}, point = 1}}, "INVALID_MINI", modules)
  env.reject("ActivityPlayMiniGameReq", {activityId = ACTIVITY_ID, gameId = 70441015,
    records = {counts = {[1] = 0}, point = -1}}, "INVALID_MINI", modules)

  local played = assert(env.call("ActivityPlayMiniGameReq", {
    activityId = ACTIVITY_ID, gameId = 70441015, playSec = 12,
    records = {counts = {[1] = 1}, point = 1, stamp = 0},
  }, modules))
  assert(type(played) == "table")
  info = assert(env.call("ActivityGetMiniGameReq",
    {activityId = ACTIVITY_ID, gameId = 70441015}, modules))
  assert(info.miniScore == 1 and info.miniDailyNum == 1 and info.miniDailyStat == 0)
  assert(info.miniDailyScore == 1 and info.extraCount[1] == 1 and #info.records == 1)
  assert(info.taskList[1].value == 1 and info.taskList[1].state == 1)
  assert(info.taskList[2].value == 1 and info.taskList[2].state == 0)
  env.reject("ActivityRewardMiniGameReq", {activityId = ACTIVITY_ID, gameId = 70441015},
    "ACTIVITY_TASK_LOCKED", modules)

  assert(env.call("ActivityPlayMiniGameReq", {
    activityId = ACTIVITY_ID, gameId = 70441015, playSec = 8,
    records = {counts = {[1] = 2}, point = 1, stamp = 0},
  }, modules))
  info = assert(env.call("ActivityGetMiniGameReq",
    {activityId = ACTIVITY_ID, gameId = 70441015}, modules))
  assert(info.miniScore == 2 and info.miniDailyNum == 2 and info.miniDailyStat == 1)
  assert(info.extraCount[1] == 2 and info.taskList[2].state == 1)
  local tokenBefore = count(env.profile, TOKEN_ID)
  local rewarded = assert(env.call("ActivityRewardMiniGameReq",
    {activityId = ACTIVITY_ID, gameId = 70441015}, modules))
  assert(rewarded.gameId == 70441015 and rewarded.miniDailyStat == 2)
  assert(totals(rewarded.rewards, true)[TOKEN_ID] == 100)
  assert(count(env.profile, TOKEN_ID) == tokenBefore + 100)
  env.reject("ActivityRewardMiniGameReq", {activityId = ACTIVITY_ID, gameId = 70441015},
    "ACTIVITY_TASK_CLAIMED", modules)

  local miniTask = info.taskList[1]
  local claimed = assert(env.call("ActivityStageTaskRewardReq",
    {activityId = ACTIVITY_ID, taskUid = miniTask.uid}, modules))
  local claimSum = totals(claimed.rewards, true)
  assert(claimSum[TOKEN_ID] == 300 and claimSum[21010102] == 10)
  assert(#claimed.changeTask == 1 and claimed.changeTask[1].taskId == 70468101
    and claimed.changeTask[1].state == 2)
  env.reject("ActivityStageTaskRewardReq",
    {activityId = ACTIVITY_ID, taskUid = miniTask.uid}, "ACTIVITY_TASK_CLAIMED", modules)
  info = assert(env.call("ActivityGetMiniGameReq",
    {activityId = ACTIVITY_ID, gameId = 70441015}, modules))
  assert(info.taskList[1].state == 2)

  -- Cream run advances group-2 passport task 264 and daily progress.
  local state = env.profile.activityStage
  state.finishStages[#state.finishStages + 1] = 50506709
  state.finishStages[#state.finishStages + 1] = 50506901
  state.finishStages[#state.finishStages + 1] = 50506902
  state.finishStages[#state.finishStages + 1] = 50506903
  state.finishStages[#state.finishStages + 1] = 50506904
  assert(env.call("SweepStageReq", {stageId = 50506901}, modules))

  -- Both group-2 passports are present while the activity is active.
  local passportInfo = assert(env.call("GetBattlePassInfoReq", {}, modules))
  assert(#passportInfo.info == 3)
  assert(passportInfo.info[1].passPortId ~= 70041810)
  local jp = passportInfo.info[2]
  assert(jp.passPortId == 70041810)
  assert(jp.endStamp == env.profile.activityStage.endStamp and jp.isUnLock == false)
  assert(jp.lv == 0 and jp.exp == 0 and #jp.openList == 1 and jp.openList[1] == 70041811)
  assert(#jp.rewards == 1 and #jp.rewards[1].rewardLvs == 0 and #jp.dailyTask == 5)
  assert(jp.dailyTask[1].taskId == 70458101 and jp.dailyTask[1].state == 1)
  assert(jp.dailyTask[2].taskId == 70458102 and jp.dailyTask[2].state == 1)
  assert(jp.dailyTask[3].taskId == 70458103 and jp.dailyTask[3].state == 1)
  local other = passportInfo.info[3]
  assert(other.passPortId == 70041813 and other.endStamp == jp.endStamp
    and #other.dailyTask == 5)

  -- Energy consumption advances both condition-400 tasks on both passports.
  assert(Items.grant(env.profile.items, 21000004, 200, 10001, env.allocate))
  local spent = assert(spendEnergy(env, 120))
  assert(spent)
  passportInfo = assert(env.call("GetBattlePassInfoReq", {}, modules))
  jp = passportInfo.info[2]
  assert(jp.dailyTask[4].taskId == 70458104 and jp.dailyTask[4].state == 1)
  assert(jp.dailyTask[5].taskId == 70458105 and jp.dailyTask[5].state == 1)
  local otherJp = passportInfo.info[3]
  assert(otherJp.dailyTask[4].state == 1 and otherJp.dailyTask[5].state == 1
    and otherJp.dailyTask[3].state == 1)

  local taskResult = assert(env.call("BattlePassTaskRewardReq",
    {phaseId = 70041810, taskUid = 0}, modules))
  assert(taskResult.exp == 500 and taskResult.info.passPortId == 70041810)
  assert(taskResult.info.lv == 1 and taskResult.info.exp == 0)
  for _, task in ipairs(taskResult.info.dailyTask) do assert(task.state == 2) end
  env.reject("BattlePassTaskRewardReq", {phaseId = 70041810, taskUid = 0},
    "PASSPORT_EMPTY", modules)

  env.reject("BattlePassGetRewardReq",
    {phaseId = 70041810, passId = 70041812, rewardLv = 1}, "PASSPORT_LOCKED", modules)
  local goldBefore = count(env.profile, 21000003)
  local rewardResult = assert(env.call("BattlePassGetRewardReq",
    {phaseId = 70041810, passId = 70041811, rewardLv = 1}, modules))
  assert(totals(rewardResult.goods, false)[21000003] == 20000)
  assert(count(env.profile, 21000003) == goldBefore + 20000)
  assert(rewardResult.info.rewards[1].rewardLvs[1] == 1)
  assert(rewardResult.info.rewards[1].rewardLvs[2] == nil)
  env.reject("BattlePassGetRewardReq",
    {phaseId = 70041810, passId = 70041811, rewardLv = 1}, "PASSPORT_EMPTY", modules)
  env.reject("BattlePassGetRewardReq",
    {phaseId = 70041810, passId = 70041811, rewardLv = 2}, "PASSPORT_EMPTY", modules)

  assert(Items.grant(env.profile.items, 21000001, 1200, 10001, env.allocate))
  local bought = assert(env.call("BattlePassBuyLevelReq",
    {phaseId = 70041810, buyLevel = 2}, modules))
  assert(bought.phaseId == 70041810 and bought.level == 3)
  assert(count(env.profile, 21000001) == 600)
  assert(env.call("BattlePassBuyLevelReq",
    {phaseId = 70041813, buyLevel = 1}, modules))
  assert(count(env.profile, 21000001) == 300)
  env.reject("BattlePassBuyLevelReq", {phaseId = 70041810, buyLevel = 99},
    "PASSPORT_LIMIT", modules)

  -- Group-2 passport products (¥68 paid track + costume) must be purchasable
  -- while the Jp1 activity window is open, even though the phase id is not a
  -- regular group-1 battle-passport phase.
  local purchaseModules = {ActivityStage, Passport, Purchase}
  local catalog = assert(env.call("GetPurchaseProductsReq", {productTypes = {4}}, purchaseModules))
  local offered = {}
  for _, row in ipairs(catalog.list) do offered[row.id] = true end
  assert(offered[25000516] and offered[25000517])
  local boughtPass1 = assert(env.call("PurchaseBuyReq", {id = 25000516}, purchaseModules))
  assert(boughtPass1.isBought == true and boughtPass1.limitRecord[25000516] == 1)
  assert(boughtPass1.limitRecord[25000517] == nil)
  assert(env.profile.passportJp.passes["70041810"].tier == 1)
  assert(env.profile.passportJp.passes["70041813"].tier == 0)
  assert(Rewards.ownsFashion(env.profile, 12001993) and not Rewards.ownsFashion(env.profile, 12002003))
  assert(totals(boughtPass1.reward, false)[12001993] == 1)
  env.reject("PurchaseBuyReq", {id = 25000516}, "PURCHASE_LIMIT", purchaseModules)
  local boughtPass2 = assert(env.call("PurchaseBuyReq", {id = 25000517}, purchaseModules))
  assert(boughtPass2.limitRecord[25000516] == 1 and boughtPass2.limitRecord[25000517] == 1)
  assert(env.profile.passportJp.passes["70041813"].tier == 1)
  assert(Rewards.ownsFashion(env.profile, 12002003))
  assert(totals(boughtPass2.reward, false)[12002003] == 1)
  local passInfoAfterBuy = assert(env.call("GetBattlePassInfoReq", {}, modules))
  assert(passInfoAfterBuy.info[2].passPortId == 70041810 and passInfoAfterBuy.info[2].isUnLock == true)
  assert(passInfoAfterBuy.info[3].passPortId == 70041813 and passInfoAfterBuy.info[3].isUnLock == true)

  -- Buying a costume already owned in the wardrobe still activates the paid
  -- track and returns an empty reward list instead of failing the purchase.
  local ownedEnv = newEnv()
  ownedEnv.shared.passport = Passport
  Passport.install(nil, ownedEnv.shared)
  ownedEnv.profile.cards = json.array()
  ownedEnv.profile.cards[1] = roundtrip({cardUid = 1, cardId = 10000199,
    ownFashionIds = {["12001993"] = ownedEnv.now}})
  ownedEnv.settle()
  local ownedBought = assert(ownedEnv.call("PurchaseBuyReq", {id = 25000516},
    {ActivityStage, Passport, Purchase}))
  local ownedRewards = totals(ownedBought.reward, false)
  assert(ownedRewards[12001993] == nil and ownedRewards[21000001] == 1500)
  assert(ownedBought.limitRecord[25000516] == 1)
  assert(ownedEnv.profile.passportJp.passes["70041810"].tier == 1)
  assert(Rewards.ownsFashion(ownedEnv.profile, 12001993))

  assert(Passport.valid(roundtrip(env.profile), json))
  -- Next game day resets daily tasks but keeps level, score and claimed flags.
  env.advance(DAY)
  env.settle()
  local nextInfo = assert(env.call("GetBattlePassInfoReq", {}, modules))
  local nextJp = nextInfo.info[2]
  assert(nextJp.lv == 3 and nextJp.dailyTask[1].state == 1)
  for index = 2, 5 do assert(nextJp.dailyTask[index].state == 0
    and nextJp.dailyTask[index].value == 0) end
  local nextMini = assert(env.call("ActivityGetMiniGameReq",
    {activityId = ACTIVITY_ID, gameId = 70441015}, modules))
  assert(nextMini.miniDailyNum == 0 and nextMini.miniDailyStat == 0
    and nextMini.miniDailyScore == 0 and nextMini.miniScore == 2)
  assert(nextMini.taskList[1].state == 2 and nextMini.taskList[2].state == 1)

  -- Corrupt group-2 state is rejected by validation.
  local function corruptJp(mutate)
    local copy = roundtrip(env.profile)
    mutate(copy.passportJp)
    assert(not Passport.valid(copy, json))
  end
  corruptJp(function(p) p.schema = 2 end)
  corruptJp(function(p) p.passes["70041810"].level = 11 end)
  corruptJp(function(p) p.passes["70041810"].free = 1 << 20 end)
  corruptJp(function(p) p.passes["70041810"].tasks["70458101"].value = -1 end)
  corruptJp(function(p) p.passes["70041899"] = {} end)

  -- Expired activity no longer advertises group-2 passports or products.
  env.advance(30 * DAY)
  local expired = assert(env.call("GetBattlePassInfoReq", {}, modules))
  for _, row in ipairs(expired.info) do assert(row.passPortId ~= 70041810 and row.passPortId ~= 70041813) end
  local expiredCatalog = assert(env.call("GetPurchaseProductsReq", {productTypes = {4}}, purchaseModules))
  for _, row in ipairs(expiredCatalog.list) do
    assert(row.id ~= 25000516 and row.id ~= 25000517)
  end
  env.reject("PurchaseBuyReq", {id = 25000517}, "PURCHASE_LOCKED", purchaseModules)
end

local function jointEnv()
  local env = newEnv()
  env.profile.actor.createStamp = env.now - DAY
  env.profile.festivalId = 70060502
  env.shared.passport, env.shared.festivals = Passport, Festivals
  Passport.install(nil, env.shared)
  env.settle()
  return env, {Passport, Purchase, Festivals, ActivityStage}
end

local function testJpOnly()
  local env, modules = jointEnv()
  assert(not env.profile.passport and Passport.valid(roundtrip(env.profile), json))
  local tables = TableData
  TableData = nil -- slot validation runs before the client loads the tables
  for _, mutate in ipairs({
    function(jp) jp.schema = 2 end,
    function(jp) jp.passes["70041810"].level = 11 end,
    function(jp) jp.passes["70041813"].tasks["70458106"].value = -1 end,
    function(jp) jp.passes["70041810"].tasks["70458106"] = jp.passes["70041813"].tasks["70458106"] end,
    function(jp) jp.passes["70041813"].level, jp.passes["70041813"].paid = 1, 2 end,
  }) do
    local copy = roundtrip(env.profile)
    mutate(copy.passportJp)
    assert(not Passport.valid(copy, json), "corrupt JP-only slot accepted")
  end
  TableData = tables
  local buy = assert(env.call("PurchaseBuyReq", {id=25000516}, modules))
  assert(buy.limitRecord[25000516] == 1 and not env.profile.passport)
  assert(env.profile.purchase.products["25000516"].passStart == env.profile.activityStage.startStamp)
  assert(Purchase.valid(roundtrip(env.profile), json) and Passport.valid(roundtrip(env.profile), json))
  env.profile.purchase.products["25000516"].passStart = nil -- PR #132 sale receipt
  env.reject("PurchaseBuyReq", {id=25000516}, "PURCHASE_LIMIT", modules)
end

local function testStageWindow()
  local env, modules = jointEnv()
  local function scheduled(expected)
    local stages = env.call("GetActivityAllReq", {}, modules).stageAct
    local schedule = env.call("GetFeatureScheduleReq", {}, modules).stageActInfo.stageAct
    for _, list in ipairs({stages, schedule}) do
      assert(list[1].baseInfo.activityId == env.profile.festivalId)
      assert(#list == expected, "wrong number of scheduled activities")
      if expected == 2 then assert(list[2].baseInfo.activityId == ACTIVITY_ID) end
    end
    assert(#env.call("GetBattlePassInfoReq", {}, modules).info == 2 * expected)
  end
  local function closed()
    scheduled(1)
    env.reject("BattlePassTaskRewardReq", {phaseId=70041810, taskUid=0}, "PASSPORT_EXPIRED", modules)
    env.reject("BattlePassGetRewardReq", {phaseId=70041810, rewardAll=true}, "PASSPORT_EXPIRED", modules)
    env.reject("BattlePassBuyLevelReq", {phaseId=70041813, buyLevel=1}, "PASSPORT_EXPIRED", modules)
    env.reject("PurchaseBuyReq", {id=25000517}, "PURCHASE_LOCKED", modules)
    env.reject("ActivityStageSignInReq", {activityId=ACTIVITY_ID, signDay=0}, "SIGN_LOCKED", modules)
    env.reject("ActivityStageTaskRewardReq", {activityId=ACTIVITY_ID, taskUid=0}, "ACTIVITY_LOCKED", modules)
    env.reject("ActivityStageShopBuyReq", {gridId=70438111, buyCount=1}, "SHOP_CLOSED", modules)
  end
  local start, finish = env.profile.activityStage.startStamp, env.profile.activityStage.endStamp
  env.advance(start - env.now - 1)
  closed()
  env.advance(1)
  scheduled(2)
  env.advance(finish - env.now - 1)
  scheduled(2)
  local frozen = json.encode(env.profile.passportJp)
  env.advance(1)
  env.settle()
  closed()
  env.now = finish - 1 -- the persisted clock blocks a rollback
  closed()
  assert(json.encode(env.profile.passportJp) == frozen)
end

local function testManualCream()
  local env, modules = jointEnv()
  env.profile.activityStage.finishStages[1] = 50506709
  local request = {sceneType=22, stageId=50506901, prepareStoreSceneType=10000,
    cardUid2Pos={[1]=1}, leaderCardId=10000101, buildUid2Pos={}}
  for _, win in ipairs({false, true}) do
    assert(env.call("GetStagePrepareInfoReq", request, modules))
    local battle = assert(env.call("PrepareBattleReq", request, modules))
    local result, reason, _, saved = env.call("ChallengeStageReq", {sceneType=22, stageId=50506901,
      seqId=battle.initData.seqId, win=win, battleData={initData=battle.initData}}, modules)
    assert(result and saved, reason)
    -- Bootstrap.publish refreshes activity and passport data on this receipt flag.
    assert((saved.receipt.result.refreshFestival == true) == win, "missing manual material refresh")
    assert(result.refreshFestival == nil)
    local info = env.call("GetBattlePassInfoReq", {}, modules).info
    assert(info[#info-1].passPortId == 70041810 and info[#info].passPortId == 70041813)
    for i=#info-1,#info do assert(info[i].dailyTask[2].value == (win and 1 or 0)) end
    assert(env.profile.activityStage.creamCount == (win and 2 or 3))
  end
end

local function testCoexistingPasses()
  local env, modules = jointEnv()
  local event = Festivals.current(env.profile).config.pass_port_id
  env.reject("BattlePassTaskRewardReq", {phaseId=event}, "PASSPORT_EMPTY", modules)
  assert(env.call("PurchaseBuyReq", {id=25000516}, modules))
  assert(Items.grant(env.profile.items, 21000004, 120, 10001, env.allocate))
  assert(Wallet.apply(env.profile, {{tupleType=1, itemId=21000004, count=120}}, {},
    env.shared, env.allocate, env.now))
  Passport.recordEvent(env.profile, env.shared, env.now, nil, 70441002)
  local rows = env.call("GetBattlePassInfoReq", {}, modules).info
  assert(rows[2].passPortId == event)
  for i=2,4 do
    local found
    for _, task in ipairs(rows[i].dailyTask) do
      local config = TableData.GetConfig(task.taskId, "BaseTask")
      if config.task_condition == 400 then
        assert(task.state == 1)
        found = true
      end
    end
    assert(found, "missing energy progress")
  end
  assert(Items.grant(env.profile.items, 21000001, 1200, 10001, env.allocate))
  for _, id in ipairs({event, 70041810}) do
    assert(env.call("BattlePassBuyLevelReq", {phaseId=id, buyLevel=1}, modules))
    local claim = assert(env.call("BattlePassGetRewardReq", {phaseId=id, rewardAll=true}, modules))
    assert(claim.info.passPortId == id and #claim.info.rewards == 2)
    for _, track in ipairs(claim.info.rewards) do assert(track.rewardLvs[1] == 1) end
  end
  env.reject("PassportSelectPhase", {phaseId=70041810}, "INVALID_PASSPORT_PHASE", modules)
  local catalog = Passport.catalog(env.profile, env.now)
  assert(#catalog == 28)
  for _, phase in ipairs(catalog) do
    assert(env.call("PassportSelectPhase", {phaseId=phase.id}, modules))
    local infos = env.call("GetBattlePassInfoReq", {}, modules).info
    assert(#infos == 4 and infos[1].passPortId == phase.id and infos[2].passPortId == event)
    assert(infos[3].passPortId == 70041810 and infos[4].passPortId == 70041813)
    assert(infos[3].isUnLock and not infos[4].isUnLock)
    assert(env.call("PurchaseGetReq", {}, modules).limitRecord[25000516] == 1)
    local banners = env.call("GetAllRecommendImgReq", {}, modules).infos
    assert(banners[2].uid == phase.id and banners[2].endStamp == infos[1].endStamp)
    assert(Passport.valid(roundtrip(env.profile), json))
  end
  for _, id in ipairs({event, 70041810}) do
    env.reject("BattlePassGetRewardReq", {phaseId=id, rewardAll=true}, "PASSPORT_EMPTY", modules)
  end
  env.reject("PurchaseBuyReq", {id=25000516}, "PURCHASE_LIMIT", modules)
end

local function testClientInstall()
  local opened = {}
  rawset(_G, "PLOT_PLAY_TYPE", {NONE = 0, MAIN_LINE = 1, GUIDE = 2, ACTIVE = 3})
  package.loaded.PlotPlayData = true
  package.loaded.ActivityDungeonData = true
  package.loaded.ActivityDungeonMgr = true
  package.loaded.ActivityDungeonService = true
  package.loaded.RedDot_ActivityDungeon = true
  local redDot = {Keep = function() return "keep" end,
    CanReward = function(showId) return "cn-reward:" .. tostring(showId) end,
    DailyTaskComplete = function(showId) return "cn-daily:" .. tostring(showId) end}
  rawset(_G, "RedDotActivityDungeon", redDot)
  rawset(_G, "ProtoEnum", {TASK_STATE = {NORMAL = 0, FINISHED = 1, REWARD = 2}})
  table.getLen = table.getLen or function(t) return #t end
  local passInfos = {
    [70041810] = {passPortId = 70041810, lv = 2, openList = {1, 2},
      rewards = {{passId = 1, rewardLvs = {1}}, {passId = 2, rewardLvs = {}}}},
    [70041813] = {passPortId = 70041813, lv = 2, openList = {1, 2},
      rewards = {{passId = 1, rewardLvs = {1, 2}}, {passId = 2, rewardLvs = {1, 2}}},
      dailyTask = {{state = 1}}},
  }
  passInfos[70041810].dailyTask = {{state = 2}}
  rawset(_G, "PassportData", {GetPassInfo = function(id) return passInfos[id] end})
  local miniInfo = {taskList = {{state = 1}}, miniDailyStat = 1}
  rawset(_G, "CrossoverAct01_MiniGameData", {GetMiniGameInfo = function(gameId)
    assert(gameId == 70441015)
    return miniInfo
  end})
  local savedShows = {}
  local dataStub = {
    SaveShowId = function(id) savedShows[#savedShows + 1] = id end,
    GetActivityData = function() return {show_id = 101} end,
  }
  local mgr = {
    OpenWindow = function(id) opened[#opened + 1] = "orig:" .. tostring(id) end,
    OpenActivityPlotWindow = function(id) opened[#opened + 1] = "origplot:" .. tostring(id) end,
  }
  rawset(_G, "ActivityDungeonData", dataStub)
  rawset(_G, "ActivityDungeonMgr", mgr)
  rawset(_G, "OpenWindow", function(name, ...) opened[#opened + 1] = {name = name, args = {...}} end)
  rawset(_G, "WinResConfig", {ExistingWindow = {name = "ExistingWindow"}})
  local listeners = {}
  rawset(_G, "Net", {AddListener = function(msg, fn) listeners[msg] = fn end})
  rawset(_G, "Proto", {MsgName = {ActivityStageShopBuyRsp = "ActivityStageShopBuyRsp"}})
  local messages = {ActivityDungeon = {REFRESH_SHOP = 7}}
  rawset(_G, "WindowMsgEnum", messages)
  local initBound, shown = false, false
  local fakeWindow = {
    UpdateInfo = function() return "updated" end,
    InitBtn = function() initBound = true return "btn" end,
    OnInit = function() return "init" end,
    OnShown = function() shown = true return "shown" end,
  }
  rawset(_G, "NewLuaWindow", function(name)
    if name == "ActivityJp1PassportWindow" then return fakeWindow end
    return {package = name}
  end)
  package.loaded.ActivityPlayingScrewMiniGameMainWindow = {
    UpdateInfo = function() return "preloaded" end,
  }
  local preloaded = package.loaded.ActivityPlayingScrewMiniGameMainWindow
  local sent = {}
  rawset(_G, "UIMgr", {SendWindowMessage = function(self, name, msg, para)
    sent[#sent + 1] = {name = name, msg = msg, para = para}
  end})

  local logs = {}
  ActivityStage.installClient(function(message) logs[#logs + 1] = message end)
  assert(PLOT_PLAY_TYPE.ACTIVITY_NORAML == 3)
  local defs = {
    ActivityJp1DungeonWindow = {"ActivityDungeon0001", "ActivityDungeonWindow"},
    ActivityJp1BossBattleWindow = {"ActivityDungeon0001", "BossBattleWindow"},
    ActivityJp1ChallengeWindow = {"ActivityDungeon0001", "ChallengeWindow"},
    ActivityJp1MaterialWindow = {"ActivityDungeon0001", "MaterialWindow"},
    ActivityJp1PassportWindow = {"ActivityDungeon0001", "PassportWindow"},
    ActivityJp1PlotWindow = {"ActivityDungeon0001", "PlotWindow"},
    ActivityJp1ShopWindow = {"ActivityDungeon0001", "ShopWindow"},
    ActivityJp1SignWindow = {"ActivityDungeon0001", "SignWindow"},
    ActivityJp1TaskWindow = {"ActivityDungeon0001", "TaskWindow"},
    ActivityJp1BuyLevelDesWindow = {"ActivityDungeon0001", "BuyLevelDesWindow"},
    ActivityJp1PassportLevelUpTipsWindow = {"ActivityDungeon0001", "PassportUp_LevelUpTipsWindow"},
    ActivityPlayingScrewMiniGameWindow = {"ActivityDungeon0001", "MiniGameStartWindow"},
    ActivityPlayingScrewMiniGameTaskWindow = {"ActivityDungeon0001", "MiniTaskWindow"},
    ActivityPlayingScrewMiniGameMainWindow = {"ActivityDungeon0001", "MiniGameWindow"},
    ActivityPlayingScrewMiniGameExplainWindow = {"ActivityDungeon0001", "MiniExplainWindow"},
    ActivityPlayingScrewMiniGameStartTipsWindow = {"ActivityDungeon0001", "MiniStartTipsWindow"},
    ActivityPlayingScrewMiniGameSubmitWindow = {"ActivityDungeon0001", "MiniStart_EndRewardWindow"},
    ActivityJp1PassportSpecialWindow = {"ActivityDungeon0001", "PassportSpecialWindow"},
  }
  local countDefs = 0
  for name, expected in pairs(defs) do
    local row = assert(WinResConfig[name], name)
    assert(row.name == name and row.package == expected[1] and row.comName == expected[2], name)
    if name == "ActivityJp1DungeonWindow" then assert(row.belowWindowOpr == "close") end
    countDefs = countDefs + 1
  end
  assert(countDefs == 18 and WinResConfig.ExistingWindow.name == "ExistingWindow")

  opened = {}
  ActivityDungeonMgr.OpenWindow(101)
  assert(savedShows[#savedShows] == 101 and #opened == 1 and opened[1].name == "ActivityJp1DungeonWindow")
  ActivityDungeonMgr.OpenWindow(1)
  assert(opened[2] == "orig:1")
  opened = {}
  ActivityDungeonMgr.OpenActivityPlotWindow(101)
  assert(savedShows[#savedShows] == 101 and #opened == 1 and opened[1].name == "ActivityJp1DungeonWindow"
    and opened[1].args[2] == 101)
  ActivityDungeonMgr.OpenActivityPlotWindow(2)
  assert(opened[2] == "origplot:2")

  assert(type(listeners.ActivityStageShopBuyRsp) == "function")
  listeners.ActivityStageShopBuyRsp({})
  assert(#sent == 1 and sent[1].name == "ActivityJp1ShopWindow" and sent[1].msg == 7)
  assert(messages.CrossoverAct1_MiniGame.REFRESH_MINIGAME_INFO == 1
    and messages.CrossoverAct1_MiniGame.RESET == 2)
  assert(redDot.Keep() == "keep")
  assert(redDot.CanReward(101) == "cn-reward:101")
  assert(redDot.DailyTaskComplete(101) == "cn-daily:101")
  assert(redDot.CanReward(101, 70041810) == true)
  assert(redDot.CanReward(101, 70041813) == nil)
  assert(redDot.DailyTaskComplete(101, 70041813) == true)
  assert(redDot.DailyTaskComplete(101, 70041810) == false)
  assert(type(redDot.CrossoverAct01_TaskRewardable) == "function"
    and redDot.CrossoverAct01_TaskRewardable() == true)
  assert(type(redDot.CrossoverAct01_DailyTaskRewardable) == "function"
    and redDot.CrossoverAct01_DailyTaskRewardable() == true)
  miniInfo.taskList = {{state = 0}}
  miniInfo.miniDailyStat = 2
  assert(redDot.CrossoverAct01_TaskRewardable() == nil)
  assert(not redDot.CrossoverAct01_DailyTaskRewardable())
  assert(NewLuaWindow("ActivityJp1PassportWindow") == fakeWindow)
  assert(fakeWindow.UpdateInfo() == "updated")
  assert(fakeWindow.OnInit() == "init")
  assert(fakeWindow.InitBtn() == "btn" and initBound)
  assert(fakeWindow.OnShown() == "shown" and shown)
  assert(preloaded.UpdateInfo() == "preloaded")
  for _, message in ipairs(logs) do
    assert(not message:find("^activity%-window%-error "))
  end
  local installed = false
  for _, message in ipairs(logs) do
    if message == "activity-client-installed" then installed = true end
  end
  assert(installed)
end

testJpOnly()
testStageWindow()
testManualCream()
testCoexistingPasses()
testState()
testSignIn()
testShopAndTasks()
testCream()
testBattleAndTasks()
testStoryActivity()
testMiniGameAndPassport()
local paired = {[12001993] = 100, [12002003] = 200}
Growth.addUnlockedFashions(paired)
assert(paired[12020001] == 200)
local single = {[12001993] = 100}
Growth.addUnlockedFashions(single)
assert(single[12020001] == nil)
testClientInstall()
print("ACTIVITY_STAGE_OK")
