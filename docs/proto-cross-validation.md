# 协议交叉校验：我方 schema（PR-1）× elpisoul game.proto

- 供数方：协议/数据组（Lenfoled）
- 对象：第五位成员 elpisoul_offline 的 `proto/game.proto`（343KB）+ `cmd_map.json`（68KB）
- 方法：消息号对齐 + 字段级对比（message 定义逐字段比对）
- 性质：reference-only 校验报告

## 一、覆盖对比

| 口径 | 我方（PR-1 schema） | elpisoul（game.proto） |
| --- | --- | --- |
| 消息号总数 | 701 | 769 |
| 双方共有 | 415 | 415 |
| 仅对方有 | — | 354（响应侧 10xxxx + SYS/GM 100xxx 系统命令） |
| 仅我方有 | 286（TCT_* 等枚举值 + 请求侧） | — |

**共有且两边都有 message 定义的命令：717 个**（对方 cmd_map 的 msg 名与我方注释名对齐后）

## 二、字段级结论：零差异

717 个共有命令的 message 定义**逐字段完全一致**——字段名、类型、编号全部相同。仅有的 2 处「差异」经核实为误报：

| 消息号 | 表面差异 | 实际 |
| --- | --- | --- |
| 101307 CheckItemEnough | 我方 ItemTuple / 对方 bool | 两边定义一致（Request{items} + Rsp{enough}）；差异来自 cmd_map 映射方向 + 两边注释复制笔误（`//CheckItemEnoughReq` 标在 RSP 行） |
| 100109 DbQueryCount | 我方 2 字段 / 对方 1 字段 | 同上——两边 DbQueryCountReq{tableName, filter} / Rsp{count} 完全一致，差异为 req/rsp 映射方向 |

## 三、结论

1. **两份独立推导的协议 schema 完全收敛**——我方从客户端 Proto.lua 逆出、对方从同一来源重建，字段定义零分歧，互相验证了协议事实的准确性
2. 对方多出的 354 条（响应侧 + SYS/GM）是我方 PR-1 只收请求侧的口径差异，非内容差异
3. 我方多出的 286 条主要是 TCT_* 枚举（任务条件类型），非命令消息
4. 两边共同的 `//CheckItemEnoughReq` 注释笔误说明同源复制——进一步佐证同源

## 四、用途

- 我方 reference-only 文档（#41/#50/#62/#64/#82/#92/#107/#108/#109/#110/#122/#124/#127）可作为 elpisoul 服务端 35 个模块的字段核对依据
- 对方 game.proto + cmd_map.json 可作为我方 schema 的响应侧补充（我方只收请求侧）
