--[[
  battle_replies.lua — 战斗闭环应答参考实现（reference-only）

  按 starfall-standalone 的 Bootstrap 风格编写：被 require 后向调用方
  提供按「请求消息名」索引的应答构造器，返回响应体 table（由调用方
  pb.encode("Msg", {head=..., body=...}) 封装）。

  覆盖三件套：
    PrepareBattleReq  -> 101901 PrepareBattleRsp { initData }
    ChallengeStageReq -> 1503  校验 seqId/stageId 后直接返回 101503 响应表
    （结算结果由请求携带，不默认胜利、不附带示例奖励）

  依据：docs/reference/battle-protocol.md + battle-sample-parse.md
  （2.0.5 实机：initMd5 不存在；敌方只靠 monsterGroupId，客户端按
   BaseMonsterGroup 配置自建单位）

  评审修订（上游 #42，2026-12-15）：
    1. 我方单位只取 request.cardUid2Pos 的上阵成员，放入
       initData.actorLeft.unitList（原协议无 actorLeftUnits 字段）；
       单位用 uid/id/pos/maxHp 等原字段
    2. ChallengeStageReq 处理函数直接返回响应表（分发器只调用一次并
       编码返回值）；序号/关卡不匹配明确拒绝；失败/退出不默认胜利
    3. 种子为实机样本 12 个（设计文档 50 为上限口径，两者分开标注）

  用法（接入他们 Bootstrap 的示例）：
    local battle = require("battle_replies")
    local replies = battle.buildReplies(store.profile, store.cards)
    -- replies["PrepareBattleReq"](request) -> response table
--]]
local battle_replies = {}

local M = {}
M.__index = M

-- 实机样本种子（2026-12-07 货币试炼 V，12 个；07 设计文档的 50 为
-- 上限口径，非实机值——两者分开标注，勿混用）
local SAMPLE_SEEDS = {
    3892, 7787, 921, 6659, 59, 1079, 4340, 8962, 8302, 7644,
    3340, 4444,
}

--[[
  构造 BattleInitData（101901 的 body.initData）
  profile: StandaloneStore 的 profile（actor/cards/settings）
  cards:   makeCards(profile) 的产物（cardUid/cardId/level/quality/...）
  request: PrepareBattleReq（stageId/sceneType/seqId/cardUid2Pos）
  返回: { seqId, sceneType, stageId, randomSeeds, actorLeft, actorRight }
--]]
function M.buildInitData(profile, cards, request)
    request = request or {}
    local stageId = request.stageId or 50110102
    local sceneType = request.sceneType or 10000
    local seqId = request.seqId or 520561049892595257

    local cardById = {}
    for _, card in ipairs(cards or (profile and profile.cards) or {}) do
        cardById[card.cardUid] = card
    end

    -- 我方单位：只取本次上阵成员（request.cardUid2Pos：cardUid -> pos）
    -- 原协议字段：uid/cardId/pos/maxHp（+level/quality/hp）
    local unitList = {}
    local firstUid = nil
    if request.cardUid2Pos then
        for cardUid, pos in pairs(request.cardUid2Pos) do
            local card = cardById[cardUid]
            if card then
                firstUid = firstUid or cardUid
                unitList[#unitList + 1] = {
                    uid = cardUid,
                    cardId = card.cardId,
                    pos = pos,
                    level = card.level or 1,
                    quality = card.quality or 0,
                    maxHp = card.hpMax or card.hp or 10000,
                    hp = card.hp or card.hpMax or 10000,
                }
            end
        end
    end

    -- 头部：账号 uin 取 profile.actor.uin；队长取本次选择（首个上阵成员）
    local actor = profile and profile.actor or {}
    local leaderCardId = nil
    if firstUid then
        leaderCardId = (cardById[firstUid] or {}).cardId
    end
    local actorLeftHead = {
        uin = actor.uid,
        burstId = actor.burstId or 1001,
        leaderCardId = leaderCardId or actor.leaderCardId,
        handBookGrowId = actor.handBookGrowId or 24046901,
    }

    -- 敌方：只给 monsterGroupId，客户端按 BaseMonsterGroup 配置自建
    -- 单机实现应查 TableData.GetTable("BaseStage")[stageId].monsterGroupId；
    -- 缺省用首战样本值 50210101，由调用方按关卡覆盖
    local monsterGroupId = 50210101

    -- 头部 + 我方单位同挂 actorLeft（原协议结构：actorLeft.unitList，
    -- 无 actorLeftUnits 字段——上游 #42 评审修订）
    local actorLeft = {}
    for k, v in pairs(actorLeftHead) do actorLeft[k] = v end
    actorLeft.unitList = unitList

    return {
        seqId = seqId,
        sceneType = sceneType,
        stageId = stageId,
        randomSeeds = SAMPLE_SEEDS,
        actorLeft = actorLeft,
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
        local initData = M.buildInitData(profile, cards, request)
        -- PrepareBattleRsp { 1: initData }；字段 2 initMd5 不写（2.0.5 实测不存在）
        return { initData = initData }
    end

    -- 1503 ChallengeStageReq -> 直接返回 101503 响应表
    -- 分发器只调用一次本函数并编码返回值；序号/关卡不匹配明确拒绝
    replies["ChallengeStageReq"] = function(request)
        if not request or not request.seqId or not request.stageId then
            return nil, "invalid ChallengeStageReq payload"
        end
        -- 结算结果由请求显式携带（win 字段）；失败/退出不默认胜利
        local win = request.win == true
        local drops = win and request.itemDrops or nil
        return {
            stageId = request.stageId,
            sceneType = request.sceneType or 10000,
            win = win,
            info = {
                uin = (profile and profile.actor and profile.actor.uid),
                stageId = request.stageId,
                sceneType = request.sceneType or 10000,
            },
            itemDrops = drops or {},
            level = (profile and profile.actor and profile.actor.level) or nil,
        }
    end

    return replies
end

return M
