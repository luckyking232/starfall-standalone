# 旧日遗迹、寻幽探秘与山岭探索

[认领 #123](https://github.com/luckyking232/starfall-standalone/issues/123) · Lenfoled 整理初稿。本文根据 D415 的 `AbyssExploreConst`、`AbyssWindow`、`AbyssExploreMgr`、各窗口服务和 `Proto.Schema` 复核。上游标号 T214、T226、T233 与[仓库任务清单](development-tasks.md)分开使用。本次只提供开发依据，未开放离线玩法。

## 先按事件编号找到入口

| 地图事件 | 功能编号、配置等级 | 界面和数据来源 | 仓库任务 |
| --- | --- | --- | --- |
| 15 · FROST_DUNGEON | 11315，10 级 | 旧日遗迹，BuffStage | T29 |
| 13 · ROGUELIKE | 10308，25 级 | 寻幽探秘，Rogue | T33 |
| 11 · EXPEDITION_BUILDING | 10305，24 级 | 同名的远征窗口，Expedition | T30 |
| 18 · EXPLORE_AFK | 11316，30 级 | 深渊先遣队，Dispatch | T31 |
| 25 · SEAL_DUNGEON | 12701，40 级 | 山岭探索，刻印挂机和突破 | T32 |

等级只描述 BaseFeature 门槛。四条现有跳转 `BaseManorGoTo[75600105..75600108]` 依次引用 15、13、18、25。固定版 BaseManorEvent 中这四类事件各有一条，未找到 11。不能只凭界面名称或“挂机”二字选择服务。

## T214 旧日遗迹

`FrostDungeonService` 的查询和领奖有独立消息。协议字段按序号列出，数组写作 `[]`。

- 14001 / 114001 · BuffStageGetInfo。请求为空。响应包含 chapterId(1)、endStamp(2)、stages[](3)、chapterTarget(4)、buffList(5)、openStages[](6)、highScore(7)。每个 BuffStage 带 stageId、buffLayer、targets、openStamp、score、isUnLock。窗口分别判断开放列表和开放时间。
- 14002 / 114002 · BuffStageReward。请求传 rewardStage(1) 和 rewardId(2)。章节领奖传 0 和章节目标 1201，单关领奖传关卡号和目标编号。响应为 DropTuple[] rewards(1)、stage(2)、chapterTarget(3)。窗口更新章节目标和对应关卡，再展示奖励。
- `FrostDungeonDetailsWindow` 按 BUFF_STAGE 场景 8 备战，扫荡通过 1509 / 101509。通用挑战结算 1503 不能替代上述查询与领取。

章节 50004001 包含 50190001–50190005。五关各有四个目标，`challenge_condition` 查 BaseStageChallenge，首项为基础目标，其后三项在客户端标记为星级目标。章节目标另算。这 21 项属于全表 27 项的一部分。

`score_factor` 查独立的 BaseStageScore。前四关各引用两个计分时段，时间端点为 0、2700、9999。末关只引用 1009，带有 damage_score。两表均有编号 1001，不能混用。评分公式、最终分数和发奖资格仍需跟实战记录对照。

## T226 同名入口

`BaseFeature[10305]` 和 `[10308]` 共用词条 80625305。现有地图的 13 号事件走 [Rogue](rogue-projection.md)，进入前按 `AbyssExploreMgr` 查询 2201 GetRogueInfo 与 15001 GetCycleTaskInfo。场景 9 在 BaseStage 有 62 行。

旧的 `AbyssActivityWindow` 同时保留远征面板，使用 11 号事件和 [Expedition](expedition-projection.md) 的 10701、10703。场景 6 目前没有对应的章节和关卡。远征表的 6 行是方案，`chapter_ids` 右侧的 46201101 指向增益。开发时须先确定是哪个窗口，分别保存进度。

## T233 山岭探索

`ExploreDungeonMainWindow` 分为两个可识别入口。资源探查 12702 和恶敌清剿 12703 均为 40 级，第三项 12704 为 999 级且无目标窗口。18 号事件的[派遣](dispatch-projection.md)另用 17001–17004。

| 窗口动作 | 请求 / 响应 | 参数与结果 |
| --- | --- | --- |
| 查询资源探查 | 2408 / 102408 · GetSealBigHookInfo | 空请求，返回 info(1) |
| 普通或快速领取 | 2409 / 102409 · FetchSealBigHookReward | fastCollect(1) 为 true 时附所选 consumeType(2)，返回 info(1)、ItemTuple[] rewards(2) |
| 退出挑战 | 2410 / 102410 · QuitSealBigHookChallenge | 空请求，返回 info(1) |
| 恶敌清剿 | 1501 / 101501 · GetSceneInfo | sceneTypes 传 SEAL_QUALITY_UP，仅读取场景 72 的进度 |

资源探查按场景 71 查章节 50001101–50001109，每章三关，均有 `on_hook_reward` 和 `on_hook_reward_quick`。SealBigHookInfo 保存挂机等级、经验、计时、剩余快速领取次数、已过关卡、轮次和已用成员。BaseSealOnHookLevel 共 25 级，前两级 next_exp 为 500、525，末级为 0。

`ExploreDungeonUpgradeWindow` 读取 BaseFixed 70011701–70011704 的 3600 秒间隔、默认产出、86400 秒上限和快速领取次数 1。`ExploreDungeonFastCollectWindow` 另读 70011705、70011706 的默认快速产出和费用选项。窗口展示以服务返回为准。

恶敌清剿的章节 50001201 包含 50151001–50151004 四关，每关配置消耗 40 理性并引用各自的掉落编号 22051001–22051004。实际掉落仍待单机业务验收。

## 复查

```sh
python -m tools.extract_mainline_config --challenge --check
python -m pytest -q tests/test_challenge_config.py
```

第一条从固定资源重读目标与评分两表。第二条在无资源环境中核对跳转、事件、场景、目标、评分时段、挂机等级和突破关卡。
