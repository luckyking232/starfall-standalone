# 211 队伍预设：协议字段事实与离线投影对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 211（队伍预设管理）——字段事实文档，reference-only
- 依据：PR-1 协议 schema（101406–101408 定义）+ PACKET_SPEC 实测样本（210B / 4 个编队）+ 上游 #34（T05+T06 编队管理已合入 test）
- 性质：纯文档，不动运行时 Lua/资源/打包

## 一、消息面

| 消息号 | 方向 | 名称 | 请求字段 | 响应字段 |
| --- | --- | --- | --- | --- |
| 1406 / 101406 | C→S→C | GetCardAllTeamReq / Rsp | 空包（7B） | `repeated CardTeamInfo teams = 1` |
| 1407 / 101407 | C→S→C | SetCardTeamReq / Rsp | `teamId(1)`, `cardIds[](2)`, `name(3)` | `CardTeamInfo teamInfo = 1` |
| 1408 / 101408 | C→S→C | ChangeCardTeamNameReq / Rsp | `teamId(1)`, `name(2)` | `CardTeamInfo teamInfo = 1` |

路由归属：TeamService（全项目仅 3 条：1406/1407/1408，无请求侧以外的队伍消息）。

## 二、CardTeamInfo 逐字段（game.actor_card_team）

| 字段 | 类型 | 含义 | 离线投影来源 |
| --- | --- | --- | --- |
| uin | int64 | 账号 uid（冗余，服务端按会话填） | store 账本 uin |
| teamId | int32 | 编队槽位编号（样本：1=「主要」等） | 本地 store.teams 键 |
| name | string | 编队名称（样本：「主要」「pvp预定」…） | 本地 store.teams[teamId].name |
| cardIds | repeated int32 | **编队成员 = 卡牌配置 id 列表**（注意：不是 cardUid） | 本地 store.teams[teamId].cardIds；下发前可按 BaseCard 校验 id 存在性 |

**关键语义事实**：编队存的是 **cardId（BaseCard 配置 id）**，不是 CardInfo 的 cardUid（实例 uid）。客户端拿到 cardIds 后自行查 BaseCard 渲染；离线实现里 cardIds 列表即编队全部状态，无需 uid 转换。101406 的 uin 字段与 101407/101408 响应中的 teamInfo.uin 相同，均为账号 uid 冗余。

## 三、实测样本（PACKET_SPEC，干净账号）

- `1406 GetCardAllTeamReq`：7B 空包
- `101406 GetCardAllTeamRsp`：210B，**4 个编队**（名称样本：「主要」「pvp预定」…）
- `101407 SetCardTeamReq`：请求带 teamId + cardIds + name；响应回整个 teamInfo
- `101408 ChangeCardTeamNameReq`：请求仅 teamId + name；响应回更新后的 teamInfo

## 四、离线投影建议（Bootstrap 风格）

```
-- 101406：全量下发本地编队
teams = {}
for teamId, t in pairs(store.teams) do
    teams[#teams+1] = {uin=store.uin, teamId=teamId, name=t.name, cardIds=t.cardIds}
end
return {teams = teams}

-- 101407：整体覆盖式保存（请求带全量 cardIds，以请求为准）
store.teams[msg.teamId] = {name=msg.name, cardIds=msg.cardIds}
return {teamInfo = {uin=store.uin, teamId=msg.teamId, name=msg.name, cardIds=msg.cardIds}}

-- 101408：仅改名
store.teams[msg.teamId].name = msg.name
return {teamInfo = {uin=store.uin, teamId=msg.teamId, name=msg.name, cardIds=store.teams[msg.teamId].cardIds}}
```

要点：
1. **101407 是覆盖式**：请求 cardIds 即编队最终状态（样本 4 编队说明槽位固定，teamId 即槽位号）；无需 diff
2. 101408 改名后响应回**全量 teamInfo**（含 cardIds），客户端以响应刷新
3. 与 T01 状态合同一致：编队写入走 `context.session:transact`，失败整批不生效
4. 编队数量上限：样本 4 个，未见上限字段——按槽位号（teamId）自由扩展即可

## 五、与上游 T05+T06 的对接

上游 #34（T05+T06 成员关注与已读、普通编队管理和主线备战存档）已合入 test：编队页已可用 101406/101407/101408。本文档字段事实与其实现逐字段一致（teamId/name/cardIds），可直接作为其字段核对依据；备战布阵另走 1901/1902（按 prepareStoreSceneType 共享布阵，见上游 12-14 补充 3），与编队预设分离，不冲突。

## 六、数据边界声明

1. 编队上限、name 长度/字符集、teamId 取值范围未见协议约束（样本 teamId=1 起连续），按本地 store 自由实现即可
2. cardIds 是否允许重复/空编队未见约束；建议空编队允许（cardIds 空表），重复 id 由 BaseCard 查询侧自然去重
3. 101406 的 uin 冗余字段是否被客户端校验未知——按 store.uin 填即可，与上游实现一致
4. 主线备战布阵（1901/1902 cardUid2Pos）与本编队预设（cardIds）是两套数据，勿混用
