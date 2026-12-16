# 212 深海探索（远征）：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 212（深海探索/寻幽探秘）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema（10700-10703）+ 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 4 张深海探索配置表 JSON

## 一、协议面

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 10701 / 110701 | GetExpeditionInfoReq / Rsp | 空包 | `curStage(1)`（当前进度）, `repeated ChapterInfo chapters(2)`, `nextRefreshStamp(3)`（下次更新时间）, `repeated ExpeditionStateRecord records(4)`（挑战记录）, `repeated int32 rewards(5)`（已领奖励 index） |
| 10703 / 110703 | GetExpeditionRewardReq / Rsp | 领取奖励 | 奖励结果 |

核心结构：

```
ExpeditionInfo { uin, cycle（当前周期）, jumpRefresh（跨周期更新）, chapters[], curStage, records[] }
ChapterInfo { 章节信息 }
ExpeditionStateRecord { stageId, challenged[]（完成的挑战）, battleUid[] }
```

## 二、配置表语义（4 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseExpedition | 6 | 远征本体（50700001）：type、index、chapter_ids（`章节id:怪物组id` 映射，4 章） |
| BaseExpeditionMap | 3 | 地图（101）：map_id（10408）、role_num（上阵人数 4） |
| BaseExpeditionReward | 10 | 奖励（24010001）：index、unlock_points（解锁所需点数） |
| BaseExpeditionRobot | 1 | 机器人对手（77070501）：power_range、robot_group_ids（机器人组） |

## 三、消费链路（离线投影建议）

```
10701 GetExpeditionInfo -> curStage + chapters + nextRefreshStamp（周期刷新）+ records + rewards
10703 GetExpeditionReward -> 按 unlock_points 解锁 -> 发放奖励
```

要点：
1. **周期制玩法**：cycle（当前周期）+ jumpRefresh（跨周期更新）+ nextRefreshStamp——按周期重置进度
2. **章节-怪物组映射**：BaseExpedition.chapter_ids `章节id:怪物组id`——挑战复用通用战斗（怪物组在 BaseMonsterGroup 快照可查）
3. **机器人对手**：power_range + robot_group_ids——单机无真人时用机器人（参考竞技 BaseArenaRobot 惯例）
4. 挑战记录（ExpeditionStateRecord）按 stageId 存完成状态

## 四、数据边界声明

1. 4 表为固定版导出；`__fn__` 文本引用透传即可
2. 远征战斗复用通用战斗链路（1901/1503），本文档只覆盖远征专属协议与配置
3. 机器人组（504129xx）在 BaseMonsterGroup 快照中需确认存在（引用 #62）
4. 第六位成员参考实现（BaseExpedition 仅 949B 数据薄）——「只有初始查询，开始/取消及领取仍缺」，本文档补齐协议面
