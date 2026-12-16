# T39 噩梦投影 WorldBoss

协议与数据由 Lenfoled 提供。本文按固定版 A162.D415.O170.V6 的 `Proto.Schema`、`WorldBossService`、`WorldBossMgr`、`WorldBossRankRewardWindow` 和配置表核对。当前[单机入口](../runtime/StandaloneBootstrap.lua)仅为 3002 返回 `schedule.state=WBS_NONE`，尚未接入挑战、排行或领奖。

## 模式与协议

「噩梦投影」用 `SCENE_TYPE.WORLD_BOSS=34` 和 3001 至 3005。「幻象禁地」由 `RaidBossService` 使用 2001 至 2007，其中 2004 是放弃挑战、2007 是领取挑战奖励。两者的次数、奖励和排行独立。模式边界见[开发任务 T36、T39](development-tasks.md)。

消息名分别加 `Req` 和 `Rsp`。括号内为字段号，`[]` 表示 repeated。注意 3002、3003 的 `Info` 首字母大写。

| 请求号 / 响应号 | 消息名 | 请求 | 响应 |
| --- | --- | --- | --- |
| 3001 / 103001 | GetWorldBossSchedule | 空 | `WorldBossSchedule schedule(1)` |
| 3002 / 103002 | GetWorldBossAllInfo | 空 | `WorldBossSchedule schedule(1)`、`ActorWorldBossInfo Info(2)` |
| 3003 / 103003 | FetchWorldBossDailyReward | 空 | `ActorWorldBossInfo Info(1)`、`ItemTuple[] rewards(2)` |
| 3004 / 103004 | GetWorldBossRank | `int32 startIndex(1)` | `startIndex(1)`、`totalRank(2)`、`schedule(3)`、`WorldBossRankInfo[] rankList(4)`，首页另有本人 `rank(5)`、`rankRatio(6)`、`damage(7)` |
| 3005 / 103005 | GetWorldBossFormation | 定义为 `int64 targetUin(1)` | `string name(1)`、`WorldBossFormation formation(2)` |

- `WorldBossSchedule` 包含 `seasonId(1)`、`phase(2)`、`state(3)`、`startStamp(4)`、`endStamp(5)`、`settle(6)`。状态 0 至 4 依次为无活动、预告、挑战、结算、关闭。未开启错误为 `RC_WORLD_BOSS_NOT_START=2450`。
- `ActorWorldBossInfo` 包含 `uin(1)`、`seasonId(2)`、`leftDailyRewardCnt(3)`、`fetchedDailyRewardCnt(4)`、`formation(5)` 和 `dailyResetStamp(6)`。两项计数分别表示可领取和已领取日奖次数。原版每日前 3 次挑战可领奖，期末按最终排名发邮件。日奖计数不能推导挑战总上限。
- 排行首页传 0，后续传已取得的条数。排行与阵容记录最高伤害，`WorldBossFormation` 含 `battleTime(1)`、`damage(2)` 和 `CardSimple[] cardInfoList(3)`。原版 3005 包装函数虽然接收 UIN，调用 `Net.Send` 时却传 nil，请求目标在实际调用中需另行核实。
- 战斗沿用 1901 `PrepareBattle` 与 1503 `ChallengeStage`。原协议注明，名次变化时 `ChallengeStageRsp.extData(13)` 可携带 `WorldBossBattleResult`，包括最高伤害以及前后名次、排名比例。不能按多场伤害求和。

## 四张配置快照

| 表 | 行数 | 查表与边界 |
| --- | ---: | --- |
| BaseWorldBoss | 9 | `WorldBossMgr` 用 `schedule.phase` 匹配活动期次 1 至 9。行 ID 为 50700001 至 50700009，`next` 指向下一行 ID，末行为 0。每期含预告和挑战时间窗、`chapter_id`、`boss_id`、`monster_id`、`reward1` 至 `reward3`。 |
| BaseWorldBossPhase | 21 | 活动行的 `phase_group_id` 关联这里的 `group_id`。101、102、103 三组各有 7 个战斗阶段，`phase` 在组内重计。每阶段有 `duration` 与 `add_attr`，第 2 至 7 阶段另有 `spawn_group_id`。 |
| BaseWorldBossSpawn | 20 | `group_id` 对应上述生成组，1001、1002、1003 分别有 6、8、6 行。同组同一 `time` 可有多个 `summon_group_id`，按时间作唯一键会丢行。 |
| BaseWorldBossReward | 90 | 只有 `phase` 1 至 6，每组 15 行。9 行 `rank_type=1` 覆盖第 1 至 50 名，6 行 `rank_type=2` 以万分比表示 5%、10%、20%、40%、70%、100% 门槛。 |

例如活动第 4 期指向章节 50007001、阶段组 101，该组战斗第 2 阶段引用生成组 1001。组中 `time=3` 同时有 10002、10003 两条召唤记录。活动期次、战斗阶段、奖励分组须分别查表。

固定客户端的排行奖励预览用常量 1 调用 `GetRewardData`。这只能说明窗口如何展示，无法确认服务器对第 7 至 9 期的奖励选表方式，不能自行循环发奖。快照测试与重导方式见[联合复核说明](story-projection.md)。
