# 深海探索（远征）的协议和固定表

[认领 #97](https://github.com/luckyking232/starfall-standalone/issues/97) · Lenfoled 提供四张表和初稿。以下是固定 D415 的接入依据。远征的场景类型为 `EXPEDITION=6`，与深渊探索的庄园玩法分开。当前输入缺少关卡和发奖数据，未开放离线挑战。

## 查询与领取

| 请求 / 响应 | 请求字段 | 应答字段 |
| --- | --- | --- |
| 10701 / 110701 · GetExpeditionInfo | 空 | curStage(1)、chapters[](2)、nextRefreshStamp(3)、records[](4)、rewards[](5)、highPassStar(6)、cycle(7) |
| 10703 / 110703 · GetExpeditionReward | rewardId(1) | goods[](1) 为 DropTuple，rewards[](2) 为已领编号 |

- `ChapterInfo` 有 chapterId(1)、unlockStamp(2)、buffID(3)。`ExpeditionStateRecord` 有 stageId(1)、challenged[](2)、battleUid[](3)，最后一项是 64 位战斗编号。回看沿用 1905 / 101905。
- `ExpeditionService` 把应答交给 `ExpeditionData`。周期和下次刷新时间来自应答。内部结构 `ExpeditionInfo` 的 jumpRefresh 和 rewardIndex 不属于查询应答。
- `ExpeditionRewardWindow` 用 highPassStar 比较 unlock_points，以 conf.id 查询已领记录并请求奖励。结算后展示 goods，刷新 rewards。十档编号为 24010001–24010010，门槛从 3 至 30，每档差 3。固定 `BaseExpeditionReward` 没有窗口期望的 reward 数组，不能从名称推断实际发放内容。

## 四表复核

- `BaseExpedition` 有六个方案，每个方案四组引用。左侧合计八个不同章节编号，右侧均是 46201101。该编号出现在 `BaseSkillBuffPre`，指向 buff 45211011，`ExpeditionMgr` 读取章节 buffID。敌组表中没有这个编号。当前 `BaseChapter` 和 `BaseStage` 都没有场景 6，不能据此生成关卡。
- `BaseExpeditionMap` 的三条记录对应地图 10408、10603、10803，上阵人数为 4、6、8。三张地图均能在 `BaseMap` 找到。
- `BaseExpeditionRobot` 仅一行，power_range 为 99999。三个 robot_group_ids 也见于 `BaseArenaRobot[50305032]` 的引用列表，均不在 `BaseMonsterGroup`。机器人组成和匹配规则尚未确定。

## 复验

```console
python -m tools.extract_mainline_config --expedition --check
python -m pytest -q tests/test_expedition_config.py
```

重新生成快照时将 `--check` 换为 `--write`。证据来自 D415 的 Proto、原版服务、窗口及包内固定表，不包含账号数据。
