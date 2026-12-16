# T40 竞技与切磋：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 T40（竞技与切磋）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema + 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 5 张竞技配置表 JSON

## 一、协议面

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 10101 / 110101 | ArenaGetAllReq / Rsp | 全量竞技信息 | 段位、排名、匹配信息（ArenaMatchData opponents） |
| 10103 / 110103 | ArenaGetRecordReq / Rsp | 战斗记录 | `repeated ArenaBattleRecord records(1)` |
| 10104 / 110104 | ArenaFightReq / Rsp | 发起挑战 | 挑战结果 |
| 10112 / 110112 | ArenaGetOpponentFormationReq / Rsp | 对手布阵 | BattleFormation |
| 10115 / 110115 | ArenaResetFightNumReq / Rsp | 重置次数 | 重置结果 |
| 10117 / 110117 | ArenaGetAllDefenseReq / Rsp | 防守信息 | 防守布阵 |
| 10118 / 110118 | ArenaSaveBattleRecordReq / Rsp | 保存战报 | 保存结果 |

错误码：`RC_ARENA_FIGHT_NUM_EXIST(5403)` / `RC_ARENA_FIGHT_CD(5404)` / `RC_ARENA_FIGHT_NO_NUM(5405)`；消耗：`CONSUME_RESET_ARENA_FIGHT_NUM(10027)` / `CONSUME_REFRESH_ARENA_FIGHT_CD(10028)`。

核心结构：ArenaMirrorInfo（对手信息，含 arenaMedal 勋章）、ArenaMatchData（matchInfo + opponents[]）、ArenaBattleRecord（战报）。

## 二、配置表语义（5 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseArenaLevel | 1 | 段位定义（50300101）：level、rank_high/low（排名区间）、card_list（示例阵容 4 卡）、card_site（站位）、badge_id |
| BaseArenaMap | — | 竞技地图 |
| BaseArenaRankReward | — | 段位奖励（排名区间发奖） |
| BaseArenaRobot | 41 | 机器人对手（50305001）：region_low/high（排名段）、robot_group_ids（机器人组） |
| BaseArenaTargetRule | 19 | 匹配规则（50300201）：region_low/high、player1/2/3_high/low（分段匹配区间） |

## 三、消费链路（离线投影建议）

```
10101 ArenaGetAll -> 段位/排名 + 匹配池（opponents）
10104 ArenaFight -> 校验次数/CD -> 匹配对手 -> 战斗 -> 段位更新
10112 ArenaGetOpponentFormation -> 对手布阵（切磋预览）
10115 ArenaResetFightNum -> 消耗 10027 重置次数
10117 ArenaGetAllDefense -> 自己的防守布阵
10118 ArenaSaveBattleRecord -> 战报存档
```

要点：
1. **匹配规则**：BaseArenaTargetRule 按排名分段（player1/2/3 区间）匹配真人；BaseArenaRobot 提供机器人对手（单机无真人时）
2. **段位**：BaseArenaLevel 定义段位区间 + 示例阵容 + 徽章
3. **次数与 CD**：fighterCount 挑战次数 + CD 重置（消耗 10027/10028）
4. 单机实现：对手用机器人（BaseArenaRobot）+ 模拟排行

## 四、数据边界声明

1. 5 表为固定版导出；`类型:id:值` 格式与养成一致
2. 战报（ArenaBattleRecord）结构按 BattleRecord 惯例
3. 第六位成员参考实现（arena_gacha.py 55KB）覆盖模拟排名/候选对手——「不代表完整对战和战报」
4. 竞技场勋章（arenaMedal）为独立货币
