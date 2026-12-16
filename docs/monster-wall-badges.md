# 234 怪物墙与徽章全流程：协议字段事实与对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 234（怪物墙/徽章全流程）——协议字段 + 配置数据，reference-only
- 数据引用：怪物墙用 #62 已交付的 `tools/BaseMonsterGroup.json`（2721 组），不重复打包
- 依据：PR-1 协议 schema（1701-1710 徽章全协议）+ 固定版配置表导出

## 一、怪物墙（BaseMonsterGroup）

怪物墙 = 战斗中敌方怪物的展示墙（1901 应答的 actorRight.monsterGroupId 展开）：

| 字段 | 语义 |
| --- | --- |
| id | 怪物组 id（50210101 等，BaseStage.monster_group_list[1] 引用） |
| monster_list | `{"1": 30100001, ...}` 组内怪物 id 列表（样本 8 只） |
| monster_site | `{"1": 1102, ...}` 各怪物的**站位**（战斗布阵坐标） |

客户端按 BaseMonster.monster_list 逐只建墙单位——**离线实现只需下发 monsterGroupId，墙由客户端按配置自建**（与 #42 战斗文档一致）。2721 组全部可展开。

## 二、徽章全流程协议（1701-1710）

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 1701 / 101701 | GetAllBadgesReq / Rsp | 空包 | `repeated BadgeInfo badges(1)`, `syncKey(2)` |
| 1702 / 101702 | WearBadgeReq / Rsp | `badgeUidLst(1)`, `cardId(2)` | `repeated BadgeInfo badgeInfos(1)`, `repeated CardInfo cardInfos(2)` |
| 1703 / 101703 | TakeoffBadgeReq / Rsp | `badgeUidLst(2)` | `BadgeInfo badgeInfo(1)` + 角色更新 |
| 1704 / 101704 | LevelupBadgeReq / Rsp | `badgeUid(1)` | `BadgeInfo badgeInfo(1)` |
| 1705 / 101705 | DecomposeBadgeReq / Rsp | `badgeUidLst(2)` | `delBadgeUidLst(1)`（删除的徽章） |
| 1706 / 101706 | SetBadgeLockStateReq | 锁定状态 | — |
| 1707 / 101707 | ClearBadgeNewTagReq | 清 NEW 标 | — |
| 1708 / 101708 | SwitchBadgeReq | 切换 | — |
| 1709-1710 | ResetBadgeReq / Confirm | 重置（两步确认） | — |

BadgeInfo：`uin(1)`, `badgeUid(2)`, `badgeId(3)`, `level(4)`, `exp(5)`, `mainAttribute(6)`（主属性 id）, `viceAttributes(7)`（副属性 id 列表）, `attributeLevels(8)`（属性等级 map）。

## 三、徽章配置表语义

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseBadge | 144 | 徽章本体：`main_attribute`（主属性 `属性id:值`）、`vice_attribute`（副属性 `id:值` 列表）、star、type |
| BaseBadgeAttribute | 84 | 属性成长：`value`（等级成长 `类型:属性id:值`）、`value_add`（每级增量） |
| BaseBadgeLevelUp | — | 徽章升级消耗 |
| BaseBadgeSuit | 24 | **套装**：`badge_ids`（9 枚一组，如 21080011/012/013/021/022/023/031/032/033） |
| BaseBadgeSuitGroup | — | 套装组（套装加成聚合） |

**套装加成链路**（#41 文档已确认「穿戴徽章后攻击 309→363」）：穿戴的徽章按 BaseBadgeSuit.group 聚合成套装 → CardInfo.badgeSuitIds（15）+ badgeAttributes（16，`attrId:initValue:extraRatio`）→ 角色 attributes 重算。

## 四、消费链路（离线投影建议）

```
1701: store.badges 全量下发（badgeUid/badgeId/level/exp/属性）
1702: 校验 badgeUidLst 属于该 cardId 持有 -> 写 wearBadgeUids
       -> badgeSuitIds/badgeAttributes 按 BaseBadgeSuit 重算 -> cardInfos 回 CardInfo 全量
1704: BaseBadgeLevelUp[badgeUid].cost 扣材料 -> level+1, attributeLevels 更新
1705: 分解 -> delBadgeUidLst, 返还材料（按配置）
```

要点：
1. 徽章实例存 badgeUid（账本分配），配置查 BaseBadge.badgeId
2. 穿戴后**必须回 CardInfo 全量**（cardInfos）——客户端以它刷新角色属性
3. 套装判定按 BaseBadgeSuit.badge_ids 分组（9 枚一组），未满组不生效
4. 1702 的 cardId 是目标角色（穿戴到谁身上）

## 五、数据边界声明

1. BaseMonsterGroup 引用 #62；怪物墙无需服务端下发怪物明细
2. 1706-1710（锁定/NEW/切换/重置）请求字段未逐一展开，按 BadgeInfo 惯例处理
3. 徽章分解返还、重置规则按配置表运行时确认（BaseBadgeLevelUp/私服口径）
4. 套装 extraRatio 格式（`attrId:initValue:extraRatio`）与 #41 文档一致
