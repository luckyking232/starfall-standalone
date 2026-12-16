# T27 深渊探索：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 T27（深渊探索）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema（2100-2112 全协议）+ 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 10 张深渊配置表 JSON

## 一、协议面（2100-2112，13 条消息）

### 信息获取

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 2101 / 102101 | GetManorInfoReq / Rsp | `mapId(1)` | `ActorManor manorInfo(1)`, `repeated ManorEvent allEvents(2)`, `actionValueRecoverStamp(3)`, `plotValueRecoverStamp(4)`, `repeated ManorFeatureSchedule featureSchedules(5)` |
| 2106 / 102106 | GetManorInfoSimpleReq / Rsp | 简化查询 | `ActorManor manorInfo(1)` |

### 事件触发与处理

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 2102 / 102102 | ManorTriggerEventReq / Rsp | `gridId(1)`, `coordinate(2)`, `eventId(3)`, `mapSubId(4)`, `nodeCoordinate(5)` | 事件触发结果 |
| 2104 / 102104 | ManorProcessEventReq / Rsp | `eventId(1)`, `nodeId(2)`, `nextNodeId(3)`, `ManorNodeProgress progress(4)`, `mapSubId(5)`, `nodeCoordinate(6)` | 事件处理结果 |
| 2112 / 102112 | ManorBatchProcessEventReq / Rsp | 批量处理 | 批量结果 |

### 位置与剧情

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 2103 / 102103 | ManorReportPositionReq / Rsp | `coordinate(2)`, `mapId(3)` | 位置上报 |
| 2105 / 102105 | ManorFinishStoryReq / Rsp | 剧情完成 | 剧情结果 |
| 2107 / 102107 | ManorReportEventPositionReq / Rsp | 事件位置 | 位置确认 |
| 2108 / 102108 | ManorJumpStoryEventReq / Rsp | 跳转剧情事件 | 跳转结果 |

### 功能与奖励

| 消息号 | 名称 | 说明 |
| --- | --- | --- |
| 2109 / 102109 | GetManorFeatureScheduleReq / Rsp | 玩法开启状态 |
| 2110 / 102110 | ManorFetchRookieRewardReq / Rsp | 新手奖励 |
| 2111 / 102111 | ManorGetActivityRolePlotEventReq / Rsp | 活动角色剧情事件 |

### 核心消息结构

```
ActorManor { mapId, actionValue, plotValue, level, ... }  // 探险地图状态
ManorEvent { uin, eventId, mapId, gridId, plotNodeId, plotNodeStamp, nextPlotNodeId, coordinate }
ManorNodeProgress { nodeId, stories[], lastStory }
ManorStoryProgress { stories[], lastStory }
ManorFeatureSchedule { featureId, openTime, closeTime }  // 玩法开启窗口
```

### 通知

| 消息号 | 名称 | 说明 |
| --- | --- | --- |
| 411 | ManorEventUpdateNotify | 事件更新（events[] + deleteEventIds[]） |
| 413 | ManorConveyNotify | 传送通知 |
| 414 | ManorInfoUpdateNotify | 地图信息更新（ActorManor） |

## 二、配置表语义（10 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseManorMap | 9 | 地图（75000001）：map_path、first_site（起始格子） |
| BaseManorGrid | 178 | 格子（751010xx）：map_id、coordinate（`x:y` 坐标） |
| BaseManorNode | 448 | 节点（765001xx）：type、group_id、parameter、cost（行动值消耗）、reward、next（节点链） |
| BaseManorEvent | 389 | 事件（762010xx）：type、sub_type、reset_type、site、map_sub_id |
| BaseManorReward | 22 | 奖励（755010xx）：level_range、reward |
| BaseManorLevelUp | 5 | 等级（750010xx）：next_exp、bgm_num、monster_num、level_range |
| BaseManorMapSub | — | 子地图区域 |
| BaseManorGoTo | 7 | 跳转（756001xx）：event_type、map_sub_id、sort |
| BaseActivityGameMap | 210 | 活动小游戏地图（709100xx）：item_site（物品分布） |
| BaseActivityGameMonster | — | 活动小游戏怪物 |

## 三、消费链路（离线投影建议）

```
2101 GetManorInfo(mapId) -> ActorManor + allEvents + 恢复时间戳 + featureSchedules
2102 TriggerEvent(gridId, coordinate, eventId) -> 触发事件 -> ManorEventUpdateNotify
2104 ProcessEvent(eventId, nodeId, nextNodeId, progress) -> 处理事件节点
  -> ManorNodeProgress 记录剧情走向（stories + lastStory）
  -> 消耗行动值（BaseManorNode.cost `1:21000013:1`）
  -> 发放奖励（BaseManorNode.reward / BaseManorEvent 奖励）
2105 FinishStory -> 剧情完成 -> ManorStoryProgress 更新
2103 ReportPosition -> 位置上报 -> 触发邻近事件
2109 FeatureSchedule -> 玩法开启窗口（跨日轮换）
2110 RookieReward -> 新手奖励
```

要点：
1. **行动值/剧情点**是深渊的核心资源——actionValue（行动值恢复时间戳）、plotValue（剧情点恢复时间戳）
2. **事件节点链**：ManorEvent.plotNodeId → nextPlotNodeId 形成支线事件链，ManorNodeProgress 记录剧情走向
3. **地图格子**：BaseManorGrid.coordinate 是 `x:y` 格式，客户端按格子渲染地图
4. **跨日轮换**：BaseManorGoTo.event_type + map_sub_id 控制每日轮换的地图区域
5. **featureSchedules** 控制玩法开启窗口（第六位成员标注「跨日轮换和音乐收藏」核对点）

## 四、数据边界声明

1. 10 表为固定版导出；`类型:id:值` 格式与主线/养成一致
2. BaseManorEvent（111KB，最大表）未逐一展开字段，按 ManorEvent 协议结构处理
3. 第六位成员参考实现（_manor_rotation.py + _manor_features.py）覆盖轮换/地图/事件/故事/音乐——可交叉核对
4. 深渊凭证（通行证）是独立系统（T23），不在本文档范围——凭证协议走 10801/10802 段
5. 活动小游戏（BaseActivityGameMap/Monster）属活动域，非深渊本体
