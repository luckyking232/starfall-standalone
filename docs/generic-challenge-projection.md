# T214/T226/T233 通用挑战与挂机玩法：数据事实对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 T214（霜冻旧日遗迹）、T226（拓殖寻路探险）、T233（山岭哨站）——数据事实文档，reference-only
- 依据：PR-1 协议 schema + 固定版配置表导出（lua54vm 管线）
- 数据引用：BaseExpedition 系（#107 已交付）、BaseSealOnHookLevel（#90 已交付），本文档不重复打包

## 一、协议面（无独立协议段，复用通用链路）

三个玩法均**无专属协议消息**——复用通用链路：

| 玩法 | 复用协议 | 说明 |
| --- | --- | --- |
| T214 旧日遗迹 | 1501 GetSceneInfo + 1503 ChallengeStage | 通用关卡挑战（场景进度 + 结算），无专属场景协议 |
| T226 寻路探险 | 10701 GetExpeditionInfo + 10703 GetExpeditionReward | 复用远征协议（周期制，见 #107 文档） |
| T233 山岭哨站 | 17000 DispatchGetInfo + 17003 RewardDispatch | 复用派遣协议（时长制产出，见 #108 文档） |

## 二、配置数据事实

| 玩法 | 数据源 | 事实 |
| --- | --- | --- |
| T214 旧日遗迹 | BaseStage（chapter_type 过滤） | 无专属表——按章节类型走通用关卡链路（怪物组/首通/扫荡同主线口径） |
| T226 寻路探险 | BaseExpedition（6 章）+ BaseExpeditionMap + BaseExpeditionReward + BaseExpeditionRobot | 周期制（cycle + nextRefreshStamp），章节-怪物组映射 `章节id:怪物组id`，机器人对手 power_range |
| T233 山岭哨站 | BaseSealOnHookLevel（25 级）+ BaseDispatch 系 | 挂机等级（next_exp 500/级），派遣时长产出（BaseDispatchReward.time 240 分钟） |

## 三、消费链路

```
T214: 1501 GetSceneInfo -> 场景进度 -> 1503 ChallengeStage 结算（同主线）
T226: 10701 GetExpeditionInfo -> 周期进度 -> 10703 领奖励
T233: 17000 GetDispatchInfo -> 派遣状态 -> 17003 领产出（按时长）
```

## 四、数据边界声明

1. 三个玩法协议薄（无专属消息），实现以通用链路 + 配置数据为主
2. 第六位成员 SYSTEMS.md 标注：T29 旧日遗迹「仅提供通用挑战计数」、T32 山岭「挂机收益可参考，资源探查和清剿未独立验收」、T30 寻路「同名用法有歧义，勿与 T33 合并」
3. BaseExpedition/BaseSealOnHookLevel 快照见 #107/#90，本文档只做玩法归属与协议对照
4. 资源探查/清剿等子玩法无配置依据，需运行时确认
