# 物资补给与扫荡的协议和配置

Lenfoled 在 [#66](https://github.com/luckyking232/starfall-standalone/issues/66) 提供表项和统计，供 [T13 物资补给](development-tasks.md) 对接。复核沿用 [#62 的固定版关卡数据](mainline-config-projection.md)，本次仅提交资料和回归，未开放扫荡或发放奖励。

## 单关扫荡

D415 的 `SweepStageReq`（1509）只有 `stageId` 一个 int32 字段，编号 1。原客户端的 `AdventureData.StageCanSweep` 同时检查 `sweep_type == 1` 与 `IsStagePassed(stageId)`。这两个条件成立后，具体玩法还可能检查开放状态、剩余次数和消耗。一次请求没有传入次数或自选的奖励。

| 应答 SweepStageRsp（101509） | 类型 | 用途 |
| --- | --- | --- |
| 1 · stageId | int32 | 对应关卡 |
| 2 · rewards | repeated ItemTuple | 本次普通奖励 |
| 3 · level | int32 | 团队等级 |
| 4 · exp | int32 | 团队经验 |
| 5 · activityDrops | repeated ItemTuple | 活动追加掉落 |

`ItemTuple` 的 1–3 号字段依次为 int32 的 `tupleType`、`itemId` 和 `count`，4 号 `uid` 为 int64。扫荡应答与 1503 首通应答分开处理。原 `SweepService` 将结果投给扫荡窗口，部分场景会另行更新副本进度。肉鸽使用独立的 2224 `SweepRogueReq`。

## D415 数据核对

[BaseStage.json](../tools/BaseStage.json) 的 4,515 行中有 683 条带扫荡标记，覆盖 105 章，均为战斗关且有怪物组。其余 3,832 条标记为 0。683 条跨多种场景，不可全部计作物资补给关。

| 配置范围 | 行数 | challenge_num | cost |
| --- | ---: | ---: | --- |
| 章节类型 11–15、41–43、72 | 95 | -1 | 明确列出理性消耗 |
| 章节类型 8、22、61–63 | 178 | -1 | 未提供 |
| 章节类型 23 | 410 | 1 | 未提供 |

消耗串 `1:21000004:10` 表示 10 点理性。首段 1 是物品类型，第二段才指定理性。95 条的消耗分布如下。

| 每关理性 | 5 | 10 | 15 | 20 | 25 | 30 | 40 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 关数 | 1 | 18 | 19 | 27 | 6 | 20 | 4 |

另 588 条缺少 `cost`，需根据所属玩法查验其他资格和消耗来源。缺项无法证明免费，亦无依据套用邻关价格。`challenge_num` 分别为 -1 或 1，表中没有给出各场景的重置日界。贡献者在另一实现中使用了“经验等于理性消耗”和共用结算掉落的规则，固定协议与这张表均不足以证实。正式接入时须单独核实经验、奖励和活动追加条件。

在仓库根目录运行 `python -m pytest -q tests/test_mainline_config.py` 可复核统计。按[构建手册](build.md)准备固定资源后运行 `python -m tools.extract_mainline_config --check` 可再核对源表。
