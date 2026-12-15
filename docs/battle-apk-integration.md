# 220 战斗接入 · APK 侧对接说明（给 luckyking starfall-standalone）

> 交付：PR-B `battle_replies.lua` 的接入说明——怎么把它挂进 `StandaloneBootstrap`
> 依据：PR-B 实现 + 第三团队《07 战斗域设计》（1901 算法）+ 新协作者抓包（1503 ×14 含失败分支）
> 日期：2026-12-14

---

## 一、他们 Bootstrap 的现状（接入点）

`StandaloneBootstrap.install(store, trace)` 拦截 `Net` 模块，`localSend` 按
`Proto.MsgIdByName[name]` 查应答命令号、`pb.encode("Msg", {head={cmd=+100000, sequence, retCode=RC_OK}, body})` 封装。
现有 `buildReplies(profile, cards)` 只覆盖 `EnterGameReq` 等登录链——**战斗三件套（1901/1503/101503）未覆盖**。

接入只需两处改动（不动 PackedStore 内核）：

1. `StandaloneBootstrap.lua`：require battle_replies，`buildReplies` 合并战斗应答器
2. `tools/compose_packed_runtime.py`：把 `battle_replies.lua` 打进 packed runtime 卷

## 二、接入代码（最小 diff）

```lua
-- StandaloneBootstrap.lua，install 函数内：
local battle = require("battle_replies")
...
function Bootstrap.buildReplies(profile, cards)
    local replies = {}   -- 现有 EnterGameReq 等
    ...
    -- 战斗应答（与现有合并）
    local br = battle.buildReplies(profile, cards)
    for name, fn in pairs(br) do replies[name] = fn end
    return replies
end
```

`battle_replies.lua` 的约定与他们的 localSend 完全一致：
- 键 = 请求消息名（`"PrepareBattleReq"` / `"ChallengeStageReq"`）
- 值 = `function(request)` 返回**响应体 table**（调用方 pb.encode 封装，head 由他们的框架填）
- 1503 的应答器**直接返回 101503 响应表**（分发器只调用一次并编码返回值）；结算结果由请求显式携带 `win` 字段，失败/退出不默认胜利、不附带示例奖励

## 三、三个应答器的字段算法（07 设计对齐）

### 1901 PrepareBattleReq → 101901

```
initData = {
  seqId       = state.battle.seqId + 1（持久化单调递增）
  sceneType   = request.sceneType
  stageId     = request.stageId
  randomSeeds = state.rng 生成（实机样本见下；**代码参考实现用 12 个样本值，2.0.5 样本为 50 个——两者分开标注，勿混用**）
  actorLeft   = { uin, burstId, leaderCardId, handBookGrowId,
                 unitList = 只取 request.cardUid2Pos 的上阵成员（uid/cardId/pos/maxHp…） }
  actorRight  = { monsterGroupId = BaseStage.monster_group_list[1] }
  -- initMd5 不写（2.0.5 实机不存在；07 设计允许 "local-<seqId>" 占位）
}
```

要点：actorLeft.unitList 每单位 `{uid, pos, level, quality, hp, maxHp, skillLevels, badgeSuitIds, badgeAttributes}`——
**skillLevels = [normal_skill, special_skill, burst_skill] 各 1 级**（101901 样本确认）。
敌方**只给 monsterGroupId**，客户端按 BaseMonsterGroup.monster_list 自建（不要手填怪物）。

### 1503 ChallengeStageReq（只校验）

- 校验 `state.battle.active.seqId == request.seqId` 且 stageId 一致
- `abort=true` → 清理 active，返回失败
- `win=false` → 记失败，**不发奖**
- battleData 不校验（离线采信客户端上报）

### 101503 ChallengeStageRsp（win=true 时构造）

```
{ stageId, sceneType, win=true,
  info = { uin, stageId, sceneType, challengeCount },
  currentChapter, firstPass = (state.stage.cleared[stageId] == nil),
  FirstItemDrops = 首通掉落, itemDrops = 常规掉落,
  level, exp }
```

**奖励不在 101503 里**（新协作者抓包确认）：掉落走 `101106 eventType=3` 物品推送
（与 101302 同构）——结算页看到的掉落是推送来的。落库后推送，客户端自行刷新。

## 四、状态字段（他们 T01 事务的接入合同）

| 字段 | 写入时机 | 读取 |
|---|---|---|
| `state.battle.seqId` | 1901 应答后 +1 并 touch | 1503 校验 |
| `state.battle.active` | 1901 写入 {seqId, stageId, initMd5, at} | 1503 校验/清理 |
| `state.stage.cleared[stageId]` | 101503 win=true 时 | firstPass 判定 |
| `state.items` | 掉落落库（transact） | 推送 101106 |

全部走他们 T01 的 `store:transact`（业务改动统一事务提交），失败原子回滚。

## 五、实测种子（测试用）

- 教程首战：`stageId=50110102`、`monsterGroupId=50210101`、`mapId=10402`、`next=[50110103]`、
  first_reward=`1:21000001:200|1:21000005:5|1:21010001:500|1:21000003:1000`（07 实测）
- 2.0.5 样本：sceneType=11、stageId=50130105、50 种子、8 单位、leader=10000210、burstId=1001（样本值，非实现值）
- 失败分支：新协作者抓包有 2 次 win=false 的 1503（结算失败不发奖）

## 六、验收对照（他们的测试体系）

- 同一存档/阵容/种子，两次战斗结果一致（确定性）
- 通关后 StageInfo/掉落/经验/等级与抓包同结构，重启不丢
- 未解锁关卡/非法卡牌/错误 seqId 被拒绝且无副作用
- 教程期（sceneType 区分）任何失败视为致命——首战种子 50110102 可作教程回归
