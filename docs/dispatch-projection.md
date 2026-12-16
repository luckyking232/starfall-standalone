# 荒野巡逻队派遣

[认领 #99](https://github.com/luckyking232/starfall-standalone/issues/99) · Lenfoled 提供初稿与三张表。本文按 D415 的 Proto、`ExploreAFKService`、`ExploreAFKWindow` 核对。仅提供开发参考，未开放离线派遣。

## 界面与消息

| 请求 / 响应 | 请求字段 | 应答字段 |
| --- | --- | --- |
| 17001 / 117001 · GetDispatchInfo | 空 | groups[](1)、level(2)、exp(3) |
| 17002 / 117002 · StartDispatchInfo | groupId(1)、rewardId(2)、cards[](3)、extraPos(4) | groups[](1) |
| 17003 / 117003 · RewardDispatchInfo | groupId(1) | drops[](1)、groups[](2)、level(3)、exp(4) |
| 17004 / 117004 · CancelDispatchInfo | groupId(1) | groups[](1)、returnItem(2) |

`DispatchGroupShow` 依次包括 groupId(1)、rewardId(2)、cards[](3)、overStamp(4，64 位)、isExtra(5)。原服务每次用应答的 groups 重建当前派遣列表。领取后还更新派遣等级和经验，展示 DropTuple。取消时如有 ItemTuple 格式的 returnItem，窗口显示返还提示。这四条操作不要求先发通用战斗请求。

## 配置与参数

1. `BaseDispatchLevel` 有 20 级。`BaseDispatchTeam` 有三支队伍，派遣等级门槛 1、6、14。三个 groupId 为 70073301–70073303。job_num 的 5、4、2、1 是四个位置的职业编号。成员用配置编号，界面按位置显示。
2. 三队的 quality_level 为 2、3、3，card_level 为 71、131、220，card_level_show 为 1、60、90。窗口按等级分段换算显示值。实际服务端筛选规则仍需单独验证。
3. 队伍的 dispatch_reward 指向奖励分组。窗口用 `下限 ≤ 派遣等级 < 上限` 筛选 `BaseDispatchReward`，开始派遣传所选明细行的 id。共 168 行，每队四种时长，依次为 240、480、720、1,200 分钟。倒计时按秒计算。
4. reward 包含派遣经验 21000022 和物品 21000025。选择加成时，extraPos 对应从 1 开始的费用位置。两种选项为欧泊或物品 21000024，四种时长分别花 12、24、36、60。所有行的 exadd_reward 等于基础奖励，界面将 exadd_rate 的 20,000 除以 10,000 显示倍率 2。没有额外概率抽取的依据。

## 复验

```console
python -m tools.extract_mainline_config --dispatch --check
python -m pytest -q tests/test_dispatch_config.py
```

需要更新快照时将 `--check` 换为 `--write`。
