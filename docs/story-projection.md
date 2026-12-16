# T17 剧情与回放：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 T17（剧情与回放）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema + 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 7 张剧情配置表 JSON

## 一、协议面

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 1114 / 101114 | GetStoryListReq / Rsp | `newStory(1)` | `repeated int32 storyList(1)`, `repeated int32 staredSoundLst(2)`（收藏音乐）, `repeated int32 soundPlaylist(3)`（播放列表） |
| 1122 / 101122 | FinishPlotReq / Rsp | 剧情完成 | 完成结果 |
| 1123 / 101123 | GetAllFinishedPlotsReq / Rsp | 空包 | `repeated int32 plotIdLst(1)`（已通关剧情） |
| 1131 / 101131 | StoryOperateReportReq / Rsp | 剧情操作上报 | 上报结果 |
| 1310 / 101310 | GetStoryMonsterListReq / Rsp | 剧情怪物列表 | 怪物列表 |
| 1312 / 101312 | ClickStoryEventReportReq / Rsp | 点击剧情事件 | 上报结果 |
| 1412 / 101412 | ClickCardStoryEventReportReq / Rsp | 卡牌剧情事件 | 上报结果 |
| 1413 / 101413 | GetCardClickedStoryEventsReq / Rsp | 卡牌已点击剧情 | 已点击列表 |

## 二、配置表语义（7 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseStory | 573 | 剧情（70200101）：open_condition（解锁条件 `70020200:50110101`）、story_ids（关联剧情 id） |
| BaseStoryChapter | 25 | 章节（70110001）：child_ids（子剧情列表）、type |
| BaseStoryCg / BaseStoryCgChapter | — | CG 图鉴/章节 |
| BaseStoryMonster | 79 | 剧情怪物（70181001）：type、level、max_hp、atk、des |
| BaseStoryMonsterCamp | — | 怪物阵营 |
| BaseStoryRelation | — | 剧情关联 |

## 三、消费链路（离线投影建议）

```
1114 GetStoryList(newStory) -> storyList（未读剧情）+ staredSoundLst（收藏音乐）
1122 FinishPlot -> 标记已通关 -> 1123 GetAllFinishedPlots 回 plotIdLst
1310 GetStoryMonsterList -> 事迹怪物图鉴
1312/1412 ClickStoryEventReport -> 剧情事件点击上报（红点/进度）
```

要点：
1. **剧情与音乐收藏联动**：staredSoundLst（收藏音乐）+ soundPlaylist（播放列表）与 T24 音乐系统共享
2. **解锁条件**：BaseStory.open_condition `70020200:<关卡>`（STAGE 条件）
3. 剧情文本（22 万行）为独立存量资产，不在配置表内
4. BaseStorySimple（5MB 简版剧情文本）未打包，按需提供

## 四、数据边界声明

1. 7 表为固定版导出；`__fn__` 文本引用透传即可
2. BaseStorySimple（5MB）未随包提供
3. 剧情分支走向（stories 记录）按 ManorStoryProgress 惯例处理
4. 与 T24 事迹（图鉴/音乐）共享收藏数据
