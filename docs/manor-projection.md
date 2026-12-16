# T27 深渊探索的协议和配置

Lenfoled 在 [#86](https://github.com/luckyking232/starfall-standalone/issues/86) 提供协议和十张配置表，供 [T27 深渊探索](development-tasks.md#t27-深渊探索地图npc事件与地区) 对接。本文依据固定版 D415 的 `Proto.Schema` 和原表复核。客户端读法参考另一资源版本（134377281279792758）的 Lua，单独标明。本次只提供资料和回归测试，未接入地图、存档或结算。

## 请求、应答和通知

消息号 2100 是 `MANOR_START`，2199 是 `MANOR_END`。中间有 12 对请求与应答。下表名称分别加 `Req` 和 `Rsp`，字段前标明原编号。默认类型为 int32，`[]` 表示 repeated，空表示消息无字段。两项恢复时间按顺序为 int64 的 `actionValueRecoverStamp` 和 `plotValueRecoverStamp`。

| 请求 / 应答 | 名称 | 请求字段 | 应答字段 |
| --- | --- | --- | --- |
| 2101 / 102101 | GetManorInfo | 1 mapId | 1 ActorManor manorInfo，2 ManorEvent[] allEvents，3、4 恢复时间，5 ManorFeatureSchedule[] featureSchedules |
| 2102 / 102102 | ManorTriggerEvent | 1 gridId，2 string coordinate，3 eventId，4 mapSubId，5 string nodeCoordinate | 1 ManorEvent event，3、4 恢复时间 |
| 2103 / 102103 | ManorReportPosition | 2 string coordinate，3 mapId | 空 |
| 2104 / 102104 | ManorProcessEvent | 1 eventId，2 nodeId，3 nextNodeId，4 ManorNodeProgress progress，5 mapSubId，6 string nodeCoordinate | 1 DropTuple[] rewards，2 ManorEvent event，4、5 恢复时间 |
| 2105 / 102105 | ManorFinishStory | 1 eventId，2 storyId，3 ManorStoryProgress storyProgress | 1 eventId，2 storyId，3 optionIndexes[] |
| 2106 / 102106 | GetManorInfoSimple | 空 | 1 ActorManor manorInfo |
| 2107 / 102107 | ManorReportEventPosition | 1 eventId，2 string coordinate | 空 |
| 2108 / 102108 | ManorJumpStoryEvent | 1 eventId | 1 ManorEvent event，3、4 恢复时间，5 DropTuple[] rewards |
| 2109 / 102109 | GetManorFeatureSchedule | 空 | 1 ManorFeatureSchedule[] featureSchedules |
| 2110 / 102110 | ManorFetchRookieReward | 空 | 1 ActorManor manorInfo，2 ItemTuple[] rewards |
| 2111 / 102111 | ManorGetActivityRolePlotEvent | 空 | 1 ManorEvent[] events |
| 2112 / 102112 | ManorBatchProcessEvent | 1 eventIds[] | 1 ManorEventReward[] eventRewards |

- 411 `ManorEventUpdateNotify` 含 1 ManorEvent[] events 和 2 int32[] deleteEventIds。413 `ManorConveyNotify` 含 1 string coordinate。414 `ManorInfoUpdateNotify` 含 1 ActorManor manorInfo。
- 2102 自身返回事件。参考版 `AbyssExploreService.TriggerEventRsp` 直接处理它，另有 411 监听器。协议没有规定每次触发后都附送 411，也不能从 2103 的空应答推断会触发邻近事件。
- 2104、2108 用 `DropTuple`（1 ItemTuple item，2 ItemTuple[] changeItem，3 bool isNew）。2112 按事件分组，`ManorEventReward` 是 1 ManorEvent event 和 2 ItemTuple[] rewards。参考版 `ScheduleService` 将批量结果交给宝箱窗口。`ItemTuple` 含 1 tupleType、2 itemId、3 count、4 int64 uid。

## 状态与进度

**地图和资源。** `ActorManor` 含 1 int64 uin、2 mapId、4 string coordinate、6 mapLevel、8 tokenConsumeCount、9 shopFreeCount、10 bool rookieFinished、11 bool rookieReward、12 string guildWarCoordinate、13 `map<int32,string> actCoordinates`（活动地图 ID 对应坐标）。行动值和支线剧情点的物品 ID 分别是 21000009 和 21000013。两个恢复时间戳表示完全恢复的时间，协议没有在 `ActorManor` 中给出这两项余额。

**事件。** `ManorEvent` 是动态状态。1 int64 uin、2 eventId、3 mapId、4 gridId 定位归属和格子组。5 plotNodeId 是已完成节点，0 表示正在处理首节点。6 int64 plotNodeStamp 供延迟节点计时，7 nextPlotNodeId 是待处理节点，8 string coordinate 是事件坐标。支线的 9 int64 resetStamp 为 0 时只标记可能出现的事件，仍待触发。10 int64 finishStamp 非零表示已结束。

其余字段为 11 processTimes、12 ManorNodeProgress[] progress、13 parentId、14 string parameter、15 finishedStoryId[]、16 ManorStoryOption[] options、17 coordinateVersion、18 int64 nextResetStamp、19 bool suspend、20 ManorStoryProgress storyProgress、21 eventType。暂停中的活动支线不能继续处理。

- `ManorNodeProgress` 含 1 nodeId、2 stories[]、3 lastStory。`ManorStoryProgress` 含 1 stories[]、2 lastStory。两者的 stories 记录分叉选择，lastStory 是最后触发的剧情。
- `ManorStoryOption` 含 1 storyId、2 optionIndexes[]，随机选项索引从 0 开始。
- `ManorFeatureSchedule` 含 1 eventType、2 bool open、3 int64 startTime、4 int64 endTime。协议注释列出 4（固定建筑）和 15（增益累积关卡建筑）。参考版 `AbyssExploreMgr.EventFeatureIsOpen` 按 eventType 查询。

## 错误码

以下是独立的 `RC_MANOR_` 返回码，不能按相同数字配对请求。固定版未定义该组的 2105。

| 返回码 | 枚举后缀 | 含义 |
| --- | --- | --- |
| 2100 | NOT_FOUND_EVENT | 找不到事件 |
| 2101 | EVENT_HAS_FINISHED | 事件已完成 |
| 2102 | PRE_NODE_NOT_FINISHED | 前置节点未完成 |
| 2103 | EVENT_CANNOT_TRIGGER | 事件不可触发 |
| 2104 | NOT_IN_EVENT_GRID | 不在事件格子内 |
| 2106 | PRE_EVENT_NOT_FINISHED | 前置事件未完成 |
| 2107 | PLOT_EVENT_EXIST_IN_GROUP | 同组已有支线 |
| 2108 | PLOT_EVENT_NODE_CONFIG_ERR | 支线节点配置错误 |
| 2109 | FIX_BUILDING_TIMES_OVER | 固定建筑次数已用完 |
| 2110 | NO_PLOT_EVENT_CARD | 缺少支线角色 |
| 2111 | MAP_SUB_NOT_OPEN | 当前不在目标区域 |
| 2112 | PLOT_BATTLE_HAS_FINISHED | 剧情战斗已完成 |
| 2113 | ACTIVITY_ROLE_PLOT_SUSPEND | 活动支线暂停中 |
| 2114 | EVENT_EXPIRE | 事件已过期 |

## 固定表之间的关系

[配置快照](../tools/)保留 Lua 从 1 开始的索引键。下列数字仅适用于固定版。

| 表 | 行数 | 核对结果 |
| --- | ---: | --- |
| BaseManorMap | 9 | first_site 指向格子组。75000001 起点为 75101000 |
| BaseManorGrid | 178 | 共 372 个坐标串。每组可有多个坐标，起点示例为 `-3:-31` |
| BaseManorMapSub | 9 | 包含 open_event、open_level 等条件。区域 2、5、6 的 event_group、bgm_group、monster_group 为 3001、7001、8001 |
| BaseManorGoTo | 7 | 参考版 AbyssActivityWindow 按 group_id 分页、map_sub_id 筛已解锁地区、sort 排序。event_type 可带子类，如 `1:3` |
| BaseManorEvent | 389 | 165 行有 site，全部指向同地图格子组。34 行有 open_pre，前置 ID 均可在事件表找到 |
| BaseManorNode | 448 | 62 条角色支线。pre、next 在各组内相互对应，card_id 为整数 |
| BaseManorLevelUp | 5 | level 为 1–5，另有 level_range、bgm_num 和 monster_num 等字段 |
| BaseManorReward | 22 | 按 group_id 分组。参考版 AbyssActivityWindow 用 mapLevel 匹配 level 的两端值，展示奖励 |
| BaseActivityGameMap | 210 | 活动小游戏，197 行含 item_site |
| BaseActivityGameMonster | 44 | 活动小游戏，game_id 均为 70441010，与上表的 game_id 无交集 |

**地图例外。** 事件 76801001–76801018 的 map_id 为 75000101，map_sub_id 均为 1。区域 1 的 map_id 为 75000001。快照保留原值，不按区域反写地图。只有带 site 的行可直接据此找格子组。

**节点和消耗。** 21 条角色剧情（类型 2）和 41 条活动支线（类型 10）以 `int(parameter)` 对应节点的 group_id。例如事件 76300101 的 group 为 1，parameter 为 `"1001"`，对应节点组 1001，首节点 76500101。448 个节点的 cost 均为 `1:21000013:1`，即 1 点剧情点。参考版 `AbyssExploreService` 优先采用消息的非空 parameter，并从下一节点读取消耗。静态事件表无 cost，其他事件的扣款规则仍待确认。

**奖励和轮换。** 204 行直接列 reward，15 行以 reward_pool 对应奖励表的 group_id，55 行列 drop_reward，115 行无这三项。预览配置不能直接确定结算掉落。16 行有 reset_type 为 2 和 reset_time 串 `1:0500:MX0`。另有 82 行 open_time_type 为 1，end_time 为 8 或 22。41 条活动支线没有 open_time_type，参考版按 end_time 读取截止时间。不能把这两组数值都当作绝对时间，也不能仅凭跳转页或玩法日程推导每日轮换、音乐收藏抽选或补发规则。

## 复核

无资源的源码检出可运行 `python -m pytest -q tests/test_manor_config.py`。按[构建手册](build.md)准备固定资源和 Lua 5.4 后，运行 `python -m tools.extract_mainline_config --manor --check` 与原表逐字节比对。如需重导，将 `--check` 改为 `--write`。
