# 232 荒野巡逻队派遣：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 232（荒野巡逻队派遣）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema（17000-17003）+ 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 3 张派遣配置表 JSON

## 一、协议面

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 17000 / 117000 | DispatchGetInfoReq / Rsp | 空包 | `repeated DispatchGroupShow groups(1)`, `level(2)`, `exp(3)` |
| 17002 / 117002 | StartDispatchInfoReq / Rsp | `groupId(1)`, `rewardId(2)`, `cards(3)[]`, `extraPos(4)` | `repeated DispatchGroupShow groups(1)` |
| 17003 / 117003 | RewardDispatchInfoReq / Rsp | `groupId(1)` | `repeated DropTuple drops(1)`, `repeated DispatchGroupShow groups(2)`, `level(3)`, `exp(4)` |

DispatchGroupShow：`groupId(1)`, `rewardId(2)`。

## 二、配置表语义（3 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseDispatchLevel | 20 | 派遣等级（70074001）：level、next_exp |
| BaseDispatchTeam | 3 | 队伍（70073301）：dispatch_level、job_num（各职业人数 5/4/2/1）、quality_level、card_level（71）、card_level_show、dispatch_reward（奖励映射） |
| BaseDispatchReward | 168 | 奖励（70075001）：group_id、level_range、time（240 分钟）、reward、exadd_reward（额外奖励）、exadd_rate（万分比）、exadd_cost |

## 三、消费链路（离线投影建议）

```
17000 GetDispatchInfo -> groups（派遣组）+ level + exp
17002 StartDispatch(groupId, rewardId, cards, extraPos) -> 派遣开始
17003 RewardDispatch(groupId) -> 领取 drops（DropTuple）+ level/exp 更新
```

要点：
1. **派遣队伍**：BaseDispatchTeam 定义职业构成（job_num）+ 卡等级（71 级）
2. **时长制**：BaseDispatchReward.time（240 分钟）——派遣按时长产出
3. **额外奖励**：exadd_rate 万分比 + exadd_cost（消耗触发额外奖励）
4. 派遣消耗 SID_DISPATCH_EXP（21000022，派遣经验）

## 四、数据边界声明

1. 3 表为固定版导出；`类型:id:值` 格式与养成一致
2. 派遣战斗复用通用战斗链路（1901/1503），本文档只覆盖派遣专属协议与配置
3. 第六位成员参考实现（misc.py 仅初始查询）——本文档补齐协议面
4. 派遣与深渊探索（2101 段）、寻路探险（2111 段）是独立系统，勿混用
