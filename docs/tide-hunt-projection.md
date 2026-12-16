# 213 潮汐「魔物猎场」：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 213（潮汐魔物猎场）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema（10801-10825 活动段）+ 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 2 张活动小游戏配置表 JSON

## 一、协议面（活动通用段 10801-10825）

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 10801 / 110801 | GetActivityAllReq / Rsp | 空包 | `repeated ActivitySignIn signInAct(1)`（签到活动）, `repeated ActivityStage stageAct(2)`（关卡活动）, `repeated ActivitySearch searchAct(3)`, `ActivityReturn returnAct(4)`, `repeated ActivityTurnTable turnAct(5)`（转盘）, `ActivityTurnTableRound roundAct(6)` |
| 10802 / 110802 | ActivitySignInReq / Rsp | 活动签到 | 签到结果 |
| 10806 / 110806 | GetAllBannerReq / Rsp | 活动 banner | banner 列表 |
| 10807 / 110807 | GetOpActivityByIdReq / Rsp | 按 id 查活动 | 活动详情 |
| 10814 / 110814 | GetActivityReviewInfoReq / Rsp | 回归活动 | `unlockList(2)`, `boughtItem(3)`（已购商品） |
| 10819 / 110819 | ActivityGetGameTopRankReq / Rsp | 小游戏排行 | 排行 |
| 10825 / 110825 | ActivityGetStageDropMultiReq / Rsp | 关卡掉落多倍 | 掉落 |

活动通用结构：ActivitySignIn（签到）、ActivityStage（关卡活动）、ActivitySearch、ActivityReturn、ActivityTurnTable（转盘）。

## 二、配置表语义（2 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseActivityGameMap | 210 | 小游戏地图（70910001）：game_id、item_site（物品分布 `|区域:数量|`） |
| BaseActivityGameMonster | — | 小游戏怪物 |

## 三、消费链路（离线投影建议）

```
10801 GetActivityAll -> signInAct + stageAct + searchAct + returnAct + turnAct
10802 ActivitySignIn -> 活动签到（BaseActivityCheckIn 九档）
10807 GetOpActivityById -> 按 actId 查活动详情（含潮汐猎场）
10819 ActivityGetGameTopRank -> 小游戏排行
10825 ActivityGetStageDropMulti -> 关卡多倍掉落
```

要点：
1. **活动容器**：10801 GetActivityAll 是活动总入口——按 actId 分发到各玩法（签到/关卡/转盘/回归）
2. **小游戏地图**：BaseActivityGameMap.item_site 定义物品分布（`|区域:数量|` 竖线分隔）
3. 潮汐猎场属活动关卡类——ActivityStage + BaseActivityGameMap/Monster
4. 活动期次由 BaseActivitySchedule 控制（活动日历）

## 四、数据边界声明

1. 2 表为固定版导出；`__fn__` 文本引用透传即可
2. 活动通用协议（10801-10825）覆盖所有活动玩法——潮汐/旧日/寻路等小游戏共用
3. BaseActivityGameMonster 未逐一展开字段，按 BaseMonster 惯例
4. 第六位成员参考实现（activity.py 22KB）覆盖活动查询/签到/活动商店——「复刻和转盘不完整」
5. 活动数值（BaseActivity* 系列）为本地约定，需按固定版复核
