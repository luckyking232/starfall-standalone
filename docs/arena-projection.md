# T40 荣耀之地与好友切磋

协议与数据由 Lenfoled 提供。按固定版 A162.D415.O170.V6 的 `Proto.Schema`、`ArenaService`、`ArenaRewardWindow`、`BattleService` 和配置表核对。本文供[开发任务 T40](development-tasks.md)查表，未接入离线匹配、比赛、战报或发奖。

## 从匹配到开战

`ArenaGetAllRsp.matchInfo` 的类型是 `ArenaMatchData`，其中 `rank(1)`、`level(2)` 是自己的排名和段位，`opponentRanks(3)[]`、`opponents(4)[]` 是候选名次与对手，`seasonId(5)` 为赛季。每个 `ArenaOpponentInfo` 含 `ArenaMirrorInfo info(1)` 和 `rank(2)`。镜像中的 `arenaMedal` 是勋章字段，单凭这个整数不能认定它可在钱包消费。

原版 `ArenaService` 用名次请求 10112。若 `isChange` 为真，更新候选并提示对手变动。否则以返回的布阵、名次和对手 UIN 进入布阵页。实际战斗走 `PrepareBattle`（1901 / 101901）与 `ChallengeStage`（1503 / 101503），竞技场景为 `ARENA=5`。竞技预备请求含 `arenaOpponentUin(10)` 和 `arenaForceRank(11)`。原版战斗服务在 1503 响应中按场景保存结果，再读取 `battleData` 播放。

好友切磋用 `FRIEND_FIGHT=81`，另有 `GetFriendDefenceFormation`（1908 / 101908）和 `GetFriendFightRecord`（1610 / 101610）。共用的防守数据用 `formationType` 区分，0 为竞技、1 为好友切磋。切磋结果、记录和竞技次数应分开处理。

## 竞技协议

消息名分别加 `Req` 和 `Rsp`。括号内为字段号，`[]` 表示 repeated。下表列出 `ArenaService` 使用的消息，长响应仅列关键字段。

| 请求号 / 响应号 | 消息名 | 请求 | 响应 |
| --- | --- | --- | --- |
| 10101 / 110101 | ArenaGetAll | 空 | `curSeason(1)`、`nextFightTime(2)`、`fightNum(6)`、`buyNum(7)`、`highRank(8)`、`rewardList(9)[]`、`matchInfo(10)`、`rewardPhase(13)`、`historyHighRank(15)` 等 |
| 10102 / 110102 | ArenaGetMatch | `bool isRefresh(1)` | `matchInfo(1)`、`nextSettleTime(2)`、`seasonStat(3)`、`seasonZone(4)`、`isDailySettle(5)` |
| 10103 / 110103 | ArenaGetRecord | 空 | `ArenaBattleRecord[] records(1)` |
| 10106 / 110106 | ArenaSetDefense | `ArenaDefenseFormation defenseFormation(1)` | 空 |
| 10108 / 110108 | ArenaGetTopRank | 空 | `rank(1)`、`arenaMedal(2)`、`ArenaOpponentInfo[] rankList(3)` |
| 10112 / 110112 | ArenaGetOpponentFormation | `opponentRank(1)`。定义另有 `opponentUin(2)`、服务端用 `isSvr(3)` | `isChange(1)`、`BattleFormation formation(2)`、`matchInfo(3)`、`opponentRank(4)`、`fightUin(5)` |
| 10114 / 110114 | ArenaRefreshFightCD | 空 | `nextFightTime(1)` |
| 10115 / 110115 | ArenaResetFightNum | 空 | `fightNum(1)`、`buyNum(2)` |
| 10116 / 110116 | ArenaGetRankReward | `rewardId(1)`、`rewardType(2)` | `ItemTuple[] goods(1)`、`rewardList(2)[]` |
| 10117 / 110117 | ArenaGetAllDefense | `formationType(1)` | `ArenaDefenseFormation defenseFormation(1)`、`formationType(2)` |

`ArenaBattleRecord` 包含 `opponent(1)`、`isWin(2)`、`battleUid(3)`、`stamp(4)`、`isDefend(5)`。协议另定义 10104 `ArenaFight`、10105 `ArenaSwitchRank`、10107 `ArenaUpdateActorMirror`、10118 `ArenaSaveBattleRecord`。其中 10104 请求传 `fightRank` 和 `formation`，响应含字符串 `battleRecord`。10118 请求传双方 UIN、胜负、时间和 `battleUid`，响应为空。未在 `ArenaService` 看到它们的发送调用。10113 / 110113 有命令号，但 `ArenaGetRoleFormation` 的消息体在原 schema 中已注释。

`RC_ARENA_*` 错误码包括 5400 未找到赛区、5402 关闭、5403 尚有次数不能重置、5404 冷却中、5405 次数不足、5407 对手变化、5408 无法挑战。10027 和 10028 分别标识重置次数、刷新冷却的消耗原因，不能用作扣款金额或物品 ID。

## 五张配置快照

| 表 | 行数 | 查表与边界 |
| --- | ---: | --- |
| BaseArenaLevel | 1 | 50300101 的 `level=1`，名次 1 至 3000。四个 `card_list` 条目与 `card_site` 按下标配对，`arena_map_id=50301101`。 |
| BaseArenaMap | 4 | 初始地图标有 `initial_tag=1`。另三张有 `buff_list` 与 `use_rank`。底层地图用 `map_id` 关联 `BaseMap`。 |
| BaseArenaRankReward | 134 | 周奖 type 3 共 8 个名次区间。赛季奖 type 2 按 `rewardPhase` 选 0 至 6 组，每组 18 行。窗口用赛季最高排名 `highRank` 对照 `rank_low` 门槛和已领记录，多个门槛可以同时满足。 |
| BaseArenaRobot | 41 | 每行列 6 个 `robot_group_ids`。相邻区间共用端点，例如首两行均出现 1901，需另核实端点归属。 |
| BaseArenaTargetRule | 19 | `region_low/high` 分段覆盖 1 至 2001。三个 `playerN_high/low` 参数可超过 10000，不宜直接当作候选人的绝对名次。 |

这五表未给出完整的机器人阵容和服务端抽样算法。快照测试与重导方式见[联合复核说明](story-projection.md)。
