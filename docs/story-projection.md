# T17 剧情回放与 T24 事迹图鉴

对话原文、词条编号和分支的查法见[剧情文本复验](story-text.md)。

协议与数据由 Lenfoled 提供。本文按固定版 A162.D415.O170.V6 的 `Proto.Schema`、`ActorService`、`StoryMgr` 和配置表核对。已接入的范围与复测见[事迹、图鉴与剧情回看](story.md)。

## 从通关条件到回看

`StoryMgr.GetPlotData` 遍历 `BaseStoryChapter.child_ids`，按每个 `BaseStory.open_condition` 判断能否回看。以第一章 70110001 为例，章节行写的是 50110108，首段 70200101 要求的却是 50110101。因此通关 1-1 就能按 `story_ids` 的顺序回看 10120、10101。只完成剧情段、点击跳过或打开图鉴都不会代替通关。

[单机实现](../runtime/StandaloneStory.lua)分开保存剧情段完成记录、对白领奖记录与跳过请求。普通逐句上报只校验来源。回看沿用原版固定播放，不推进关卡或再次发奖。庄园的 `ManorStoryProgress` 属于独立玩法，不能据此补写主线或活动分支。

## 协议

消息名分别加 `Req` 和 `Rsp`。括号内为字段号，`[]` 表示 repeated，未标类型的字段为 int32。

| 请求号 / 响应号 | 消息名 | 请求 | 响应 |
| --- | --- | --- | --- |
| 1114 / 101114 | GetStoryList | `newStory(1)`，登录传 0 | `storyList(1)[]`、`staredSoundLst(2)[]`、`soundPlaylist(3)[]` |
| 1122 / 101122 | FinishPlot | `plotId(1)`、`stepIds(2)[]`、`bool skip(3)` | 同名同号前三字段及 `ItemTuple[] rewards(4)` |
| 1123 / 101123 | GetAllFinishedPlots | 空 | `plotIdLst(1)[]` |
| 1131 / 101131 | StoryOperateReport | `storyType(1)`、`storyId(2)`、`dialogId(3)`、`jump(4)` | 空 |
| 1138 / 101138 | OperateStarSound | `soundId(1)`、`opType(2)`，1 收藏、2 取消 | `staredSoundLst(1)[]` |
| 1139 / 101139 | OperateSoundPlayList | `soundId(1)`、`opType(2)`，1 加入、2 移除、3 上移、4 下移 | `soundPlaylist(1)[]` |
| 1310 / 101310 | GetStoryMonsterList | 空 | `storyMonsterIds(1)[]`、`clickedStoryEventId(2)[]` |
| 1312 / 101312 | ClickStoryEventReport | `eventIds(1)[]` | 空 |
| 1412 / 101412 | ClickCardStoryEventReport | `CardClickedStoryEventInfo[] infos(1)` | 空 |
| 1413 / 101413 | GetCardClickedStoryEvents | 空 | `CardClickedStoryEventInfo[] infos(1)` |

- 1114 的 `storyList` 在单机中列出已取得的 CG 和音乐，另补读已通关主线首奖里的 CG。剧情段完成列表走 1123。1131 的 `storyType` 取 1 主线、2 引导、3 活动，`jump=1` 只表示请求跳过。当前本地上报仅处理主线。
- 1310 分别返回已取得的怪物图鉴和已点击的事迹。角色故事与语音由[成员模块](../runtime/StandaloneMembers.lua)单独记录。`CardClickedStoryEventInfo` 含 `int64 uin(1)`、`cardId(2)`、`eventIds(3)[]`。已读上报不授予图鉴。

## 七张配置快照

| 表 | 行数 | 查表与边界 |
| --- | ---: | --- |
| BaseStoryChapter | 25 | 全为 type 1，共引用 129 个不同的回看片段。 |
| BaseStory | 573 | 条件均为 `70020200:关卡ID`，对应 `BaseStage`。其余 444 行未出现在上述章节列表中。 |
| BaseStoryCgChapter | 10 | 两类各五章。type 1 的 10 个子项能关联 CG 表，type 2 的 70141001 至 70141010 在 CG 表中没有同 ID 行。 |
| BaseStoryCg | 28 | 有 18 行未列入上述章节。`StoryMgr` 直接遍历 CG 表，不能仅按章节子项重建图鉴。 |
| BaseStoryMonster | 79 | `camp_id` 关联阵营。`level`、`max_hp`、`atk`、`def` 都是 `T` 文本引用，不能当作战斗数值。 |
| BaseStoryMonsterCamp | 6 | 六种阵营均有图鉴条目引用。 |
| BaseStoryRelation | 5 | `child_ids` 列出角色编号。70120002、70120003、70120005 的 `child_num` 各比实际列表长度多 1，保留原值。 |

这些快照保留 Lua 从 1 起的字符串下标和 `__fn__` 中的文本调用参数。剧情正文、语音与对白奖励还需原资源和对应配置。与[竞技](arena-projection.md)、[噩梦投影](worldboss-projection.md)一起复核 16 表时，无资源环境运行 `python -m pytest -q tests/test_story_modes_config.py`。按[构建手册](build.md)准备固定资源和 Lua 5.4 后运行 `python -m tools.extract_mainline_config --story-modes --check`。需要重导时将 `--check` 换为 `--write`。
