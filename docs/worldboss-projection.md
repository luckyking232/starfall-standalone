# T39 世界首领：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 T39（世界首领）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema + 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 4 张世界首领配置表 JSON

## 一、协议面

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 2001 / 102001 | GetBossInfoReq / Rsp | 空包 | `season(1)`, `endStamp(2)`, `nextStartStamp(3)`, `fighterCount(4)`（普通挑战次数）, `challengeCount(5)`（高难次数）, `highScore(6)`, `bossChapter(7)`（解锁章节） |
| 2002 / 102002 | GetBossTopRankReq / Rsp | 排行榜 | `repeated BossRankActorInfo rankList(3)` |
| 2006 / 102006 | StartBossChallengeReq / Rsp | 开始挑战 | 挑战结果 |
| 2007 / 102007 | GiveupBossChallengeReq / Rsp | `stage(1)` | 放弃结果 |

BossRankActorInfo：排名、uin、伤害等排行字段。

## 二、配置表语义（4 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseWorldBoss | 9 | BOSS 本体（50700001）：phase、next（阶段链）、chapter_id、notice_begin/end（预告窗口）、challenge_begin/end（挑战窗口，unix 时间戳）、phase_group_id、reward1 |
| BaseWorldBossPhase | 21 | BOSS 阶段（50710001）：group_id、phase、duration（秒）、add_attr（阶段属性 `类型:id:值`） |
| BaseWorldBossReward | 90 | 排行奖励（24060101）：phase、rank_type、rank_high/low（排名区间）、reward |
| BaseWorldBossSpawn | — | BOSS 刷新规则 |

## 三、消费链路（离线投影建议）

```
2001 GetBossInfo -> season + 时间窗（预告/挑战）+ 次数 + highScore
2002 GetBossTopRank -> rankList（排行）
2006 StartBossChallenge -> 校验时间窗 + 次数 -> 挑战（伤害累计）
2007 GiveupBossChallenge(stage) -> 放弃
```

要点：
1. **时间窗驱动**：notice_begin/end（预告）+ challenge_begin/end（挑战）——按 unix 时间戳判定当前阶段
2. **阶段链**：BaseWorldBoss.phase → next，BaseWorldBossPhase 按 group_id+phase 组织（duration 秒 + add_attr）
3. **排行奖励**：BaseWorldBossReward 按 rank_type + rank_high/low 区间发奖
4. 伤害累计与队伍联动（第六位成员标注「缺完整伤害累计及队伍联动」——需运行时确认）

## 四、数据边界声明

1. 4 表为固定版导出；时间戳为 unix 秒（本地时区换算）
2. 挑战结算（伤害累计/排行更新）规则需运行时确认（第六位成员参考实现 guild.py 仅框架）
3. 与公会战 BOSS（2302 段）是不同系统——世界首领是全服排行、公会战是公会内
4. add_attr 格式 `类型:id:值` 与养成一致
