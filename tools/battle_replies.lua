--[[
  battle_replies.lua — 战斗闭环应答参考实现（reference-only）

  按 starfall-standalone 的 Bootstrap 风格编写：被 require 后向调用方
  提供按「请求消息名」索引的应答构造器，返回响应体 table（由调用方
  pb.encode("Msg", {head=..., body=...}) 封装）。

  覆盖三件套：
    PrepareBattleReq   -> 101901 PrepareBattleRsp { initData }（不下发 initMd5）
    ChallengeStageReq  -> 1503  仅校验 seqId/stageId（battleData 不校验）
    ChallengeStageRsp  -> 101503 ChallengeStageRsp { stageId, sceneType, win,
                                                   info, itemDrops, level }

  依据：docs/reference/battle-protocol.md + battle-sample-parse.md
  （2.0.5 实机：initMd5 不存在；initData 语义一致字节不一致，无需逐字节复刻；
   敌方只靠 monsterGroupId，客户端按 BaseMonsterGroup 配置自建单位）

  用法（接入他们 Bootstrap 的示例）：
    local battle = require("battle_replies")
    local replies = battle.buildReplies(store.profile, store.cards)
    -- replies["PrepareBattleReq"](request) -> response table
--]]
local battle_replies = {}

local M = {}
M.__index = M

-- 实机样本种子（2026-12-07 货币试炼 V，docs/reference/battle-sample-parse.md）
local SAMPLE_SEEDS = {
    3892, 7787, 921, 6659, 59, 1079, 4340, 8962, 8302, 7644,
    3340, 4444,
}

--[[
  构造 BattleInitData（101901 的 body.initData）
  profile: StandaloneStore 的 profile（actor/cards/settings）
  cards:   makeCards(profile) 的产物（cardUid/cardId/level/quality/...）
  stageId/sceneType: 由 1901 请求携带；缺省时用样本值
  返回: { seqId, sceneType, stageId, randomSeeds, actorLeft, actorRight }
--]]
function M.buildInitData(profile, cards, stageId, sceneType, seqId)
    stageId = stageId or 50130105
    sceneType = sceneType or 11
    seqId = seqId or 520561049892595257

    local actorLeft = {}
    -- 我方单位：从 cards 生成（pos 按编队槽位，缺省 100+index*100）
    for index, card in ipairs(cards or (profile and profile.cards) or {}) do
        local pos = (card.pos or card.slot or 100 + (index - 1) * 100)
        actorLeft[#actorLeft + 1] = {
            cardUid = card.cardUid,
            pos = pos,
            level = card.level or 1,
            quality = card.quality or 0,
            hpMax = card.hpMax or card.hp or 10000,
            hp = card.hp or card.hpMax or 10000,
        }
    end

    -- burstId/leaderCardId/handBookGrowId 从 profile.actor 取（样本值见文档）
    local actor = profile and profile.actor or {}
    local actorLeftHead = {
        uin = actor.uid or 10368094,
        burstId = actor.burstId or 1001,
        leaderCardId = actor.leaderCardId or 10000210,
        handBookGrowId = actor.handBookGrowId or 24046901,
    }

    -- 敌方：只给 monsterGroupId，客户端按 BaseMonsterGroup 配置自建
    -- 单机实现可从 TableData.GetTable("BaseStage") 按 stageId 查 monsterGroupId；
    -- 这里默认样本值 50230405，由调用方覆盖
    local monsterGroupId = 50230405

    return {
        seqId = seqId,
        sceneType = sceneType,
        stageId = stageId,
        randomSeeds = SAMPLE_SEEDS,
        actorLeft = actorLeftHead,
        actorLeftUnits = actorLeft,
        actorRight = { monsterGroupId = monsterGroupId },
    }
end

--[[
  应答构造器集合（键 = 请求消息名，值 = 返回响应体 table 的函数）
  调用方：Bootstrap 拦截 Net.send 后按 name 查表，pb.encode 封装
--]]
function M.buildReplies(profile, cards)
    local replies = {}

    -- 1901 PrepareBattleReq -> 101901 PrepareBattleRsp
    replies["PrepareBattleReq"] = function(request)
        local stageId = request and request.stageId
        local sceneType = request and request.sceneType
        local seqId = request and request.seqId
        local initData = M.buildInitData(profile, cards, stageId, sceneType, seqId)
        -- PrepareBattleRsp { 1: initData }；字段 2 initMd5 不写（2.0.5 实测不存在）
        return { initData = initData }
    end

    -- 1503 ChallengeStageReq -> 校验 seqId/stageId（battleData 不校验）
    -- Bootstrap 层面只需确认请求可应答；响应体由 101503 侧统一构造
    replies["ChallengeStageReq"] = function(request)
        if not request or not request.seqId or not request.stageId then
            return nil, "invalid ChallengeStageReq payload"
        end
        return true
    end

    -- 101503 ChallengeStageRsp（结算应答，由 1503 成功后构造）
    replies["ChallengeStageRsp"] = function(request, win)
        request = request or {}
        win = win ~= false
        local drops = request.itemDrops or { { itemId = 21000003, count = 10000 } }
        return {
            stageId = request.stageId or 50130105,
            sceneType = request.sceneType or 11,
            win = win,
            info = {
                uin = (profile and profile.actor and profile.actor.uid) or 10368094,
                stageId = request.stageId or 50130105,
                sceneType = request.sceneType or 11,
            },
            itemDrops = drops,
            level = (profile and profile.actor and profile.actor.level) or 60,
        }
    end

    return replies
end

return M
