# 潮汐魔物猎场的场景与奖励

[认领 #100](https://github.com/luckyking232/starfall-standalone/issues/100) · Lenfoled 提供初稿。本页按 D415 的 `AbyssExploreConst`、`TideDungeonService`、`TideDungeonData`、`TideWindow` 和 `TideRewardWindow` 核对开发依据。战斗与领取接口尚待单机接入。

## 三类场景

| 页签 | Proto 枚举 | 章节 | 关卡 |
| --- | --- | --- | --- |
| 水 | MANOR_WATER (61) | 50001001 | 50180001–50180003 |
| 火 | MANOR_FIR (62) | 50001002 | 50180011–50180013 |
| 木 | MANOR_WOOD (63) | 50001003 | 50180021–50180023 |

- `AbyssTideDungeon` 指向这三个场景。查询走 1501 / 101501，`GetSceneInfoReq.sceneTypes` 传场景编号列表。客户端只缓存应答 sceneInfos 中对应的三种场景，按 sceneType 更新。
- 从 currentChapter 查 `BaseChapter.stages`，以 currentStage 在列表中的位置判断前面的关卡已过。当前关为 0 时全章通过。rewardedStages 记录已经领取的关卡编号，通关和领奖分开。
- `FetchSceneStageRewardReq` 走 1508 / 101508。单领用 stageId(1)，批量用 stageIdLst[](2)。窗口收集已过且未领的编号。应答包含 stageId(1)、rewards[](2，ItemTuple)、rewardedStages[](3)。更新已领列表并刷新红点。
- 每种场景的三关依次使用 `2::56`、`2::70`、`2::84` 条件，时限 3,600 帧。九个敌组均指定一座建筑，未列普通怪物。建筑编号 13320011 至 13320231 对应的九行在 D415 的 BaseBuilding 中均可查到。奖励窗口展示 first_reward，每关 40 欧泊、25,000 金币和 20、20、30 份物品 21010103 中对应的一档。

## 与活动小游戏的区别

原投稿中的两张表已经随[深渊探索资料](manor-projection.md)入库。210 行 `BaseActivityGameMap` 和 44 行 `BaseActivityGameMonster` 与库内数据语义一致，且两表的 game_id 没有交集。潮汐窗口查阅的是场景章节与关卡，不能据这两张表推断潮汐排期或用活动签到、小游戏排行代替关卡领取。

## 复验

```console
python -m tools.extract_mainline_config --check
python -m tools.extract_mainline_config --manor --check
python -m pytest -q tests/test_tide_config.py tests/test_manor_config.py
```

第一条复验章节、关卡、敌组和地图，第二条复验已有的庄园及活动小游戏快照。
