# 231 物资补给/扫荡：协议字段事实与对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 231（物资补给/扫荡）——协议字段 + 扫荡数据事实文档，reference-only
- 数据引用：#62 已交付的 `tools/BaseStage.json`（4515 关，含扫荡字段），本文档不重复打包
- 依据：PR-1 协议 schema（1509 定义）+ 私服实测口径（「只有通关过的关卡可扫，收益与结算同一套」）

## 一、协议面

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 1509 / 101509 | SweepStageReq / Rsp | `stageId(1)` | 见下 |

```
SweepStageRsp {
    stageId         = 1;   // 关卡 id（回显）
    rewards         = 2;   // repeated ItemTuple——扫荡奖励
    level           = 3;   // 团队等级
    exp             = 4;   // 团队经验
    activityDrops   = 5;   // repeated ItemTuple——活动掉落
}
ItemTuple {
    tupleType = 1;   // enum TUPLE_TYPE（1=物品）
    itemId    = 2;
    count     = 3;
    uid       = 4;   // 实例 uid（道具类可空）
}
```

注意：**1509 的 rewards 是「扫荡收益」不是「首通奖励」**——首通走 1503 的 first_reward，扫荡收益按结算同一套掉落表生成（私服口径：掉落表 + 经验=体力消耗）。activityDrops 为活动期附加掉落，常规期为空表。

## 二、扫荡数据事实（BaseStage）

| 项 | 数值 |
| --- | --- |
| 可扫荡关（sweep_type=1） | **683**（全部为战斗关，有怪物组） |
| sweep_type 值 | 仅 1（其余关为 0=不可扫） |
| 覆盖章节 | 105 章 |
| challenge_num | -1 × 273（不限次）、1 × 410（每日限次） |
| 体力消耗（cost `1:21000004:{n}`） | 5×1、10×18、15×19、20×27、25×6、30×20、40×4 |

- cost 格式与 1503 结算一致：`类型:道具id:数量`（类型 1=体力，道具 21000004）
- **588/683 关 cost 为空**——未显式配置的关按私服口径处理（默认消耗或按邻近关外推，需运行时确认）

## 三、消费链路（离线投影建议）

```
1509 SweepStageReq(stageId):
  1. 校验 stageId 存在且 sweep_type=1 且已通关（state.stage.cleared[stageId]）
  2. 扣体力：BaseStage[stageId].cost（类型 1:21000004:{n}）
  3. 收益 = 结算同一套掉落表（首通关走 first_reward，扫荡关按掉落组）
  4. exp = 体力消耗数（私服口径：经验=体力消耗）
  5. SweepStageRsp{stageId, rewards=[ItemTuple...], level, exp, activityDrops}
```

要点：
1. **扫荡前置 = 已通关**（与 1509 私服 handler 一致）；未通关拒绝
2. rewards 与 activityDrops 都走 ItemTuple（tupleType/itemId/count/uid）
3. level/exp 是团队等级与经验（与 101503 结算的 level/exp 同字段语义）
4. challenge_num=-1 的关不限扫荡次数，=1 的按每日重置计数

## 四、数据边界声明

1. 588 关空 cost 的处理口径未在配置表显式定义——建议运行时按默认（私服当前实现）或向配置侧确认
2. activityDrops 的触发条件（活动窗口）不在 BaseStage，属活动配置域（BaseActivity*）
3. 肉鸽扫荡（2224 SweepRogueReq/SweepRogueRsp）是独立域，不在本文档范围
4. 扫荡收益掉落组标定表（私服 drop_table.json 为抓包反推）——上游如需掉落标定数据可向私服侧索取
