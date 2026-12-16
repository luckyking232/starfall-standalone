# D415 敌组展开与徽章协议

Lenfoled 为 [#81](https://github.com/luckyking232/starfall-standalone/issues/81) 提供敌组与徽章字段说明和五张徽章表。对应仓库任务 T08 战斗和 T11 徽章。这里把任务中的「怪物墙」限定为战斗单位展开。事迹的怪物图鉴另见[事迹](story.md)。

## 关卡如何生成敌方单位

[主线配置](mainline-config-projection.md)已有 `BaseStage` 和 `BaseMonsterGroup` 快照。[1-2 极速前进](mainline-opening.md)使用地图 10402，`BaseStage[50110102].monster_group_list[1]` 指向敌组 50210101。开局应答的 `initData.actorRight.monsterGroupId` 传这个组号。

D415 的 `BattleData.GetAllUnitData` 通过 `BaseMonsterGroup` 查组，按以下字段的**同一序号**配对。JSON 对象用从 1 开始的十进制字符串键，按数值读取，不能假设对象的遍历顺序与配置相同。

| 行数 | 对应字段 | 读法 |
| ---: | --- | --- |
| 2,707 | `monster_list`、`monster_site` | 由成员编号和位置构建右方单位。50210101 内的 31010101、31010102、31010103 分别在 1102、1104、1303 |
| 14 | `building_list`、`building_site`、`building_camp` | 由 `BaseBuilding.monster_id` 构造单位，再应用建筑编号、位置和阵营。50282001 的建筑 13320011 在 1704，阵营 2 |

普通主线开局可以传组号和空的右方单位列表。若模式还提供右方状态，原程序按编号及位置匹配并覆盖当前和最大生命。不能由普通主线推断所有场景都只用组号。2,721 行的检查覆盖字段配对，未把所有组逐一进场。

## 徽章请求和响应

以下为固定版 `Proto.Schema` 与消息编号。消息列加 `Req`、`Rsp` 分别得到请求、响应名。括号内为字段号，`[]` 表示重复字段。注意 1703 响应的 `badgeInfo` 是列表，1709 响应的字段名为 `info`。

| 请求 / 响应 | 消息 | 请求字段 | 响应字段 |
| --- | --- | --- | --- |
| 1701 / 101701 | `GetAllBadges` | 空 | `badges(1)[] syncKey(2)` |
| 1702 / 101702 | `WearBadge` | `badgeUidLst(1)[] cardId(2)` | `badgeInfos(1)[] cardInfos(2)[]` |
| 1703 / 101703 | `TakeoffBadge` | `cardId(1) badgeUidLst(2)[]` | `badgeInfo(1)[] cardInfo(2)` |
| 1704 / 101704 | `LevelupBadge` | `badgeUid(1) itemUid2Count(2)` | `badgeInfo(1) cardInfo(2)` |
| 1705 / 101705 | `DecomposeBadge` | `all(1) badgeUidLst(2)[]` | `delBadgeUidLst(1)[] gainItems(2)[]` |
| 1706 / 101706 | `SetBadgeLockState` | `badgeUid(1) locked(2)` | `badgeUid(1) locked(2)` |
| 1707 / 101707 | `ClearBadgeNewTag` | `badgeUidLst(1)[] clearAll(2)` | `badgeUidLst(1)[] clearAll(2)` |
| 1708 / 101708 | `SwitchBadge` | `cardId1(1) cardId2(2) badgeTypes(3)[]` | `badgeInfos(1)[] cardInfos(2)[]` |
| 1709 / 101709 | `ResetBadge` | `badgeUid(1)` | `info(1)` |
| 1710 / 101710 | `ConfirmResetBadge` | `badgeUid(1) replace(2)` | `badgeInfo(1) cardInfo(2)` |

`BadgeInfo` 的 13 个字段如下。

| 字段 | 用途 |
| --- | --- |
| `uin(1) badgeUid(2) badgeId(3)` | 账号和实例编号是 64 位整数。配置编号单独查 `BaseBadge` |
| `level(4) exp(5) mainAttribute(6) viceAttributes(7)[] attributeLevels(8)` | 等级、余经验和主副属性定义编号。属性等级映射用定义编号作键，包含主、副属性 |
| `wearCardId(9) locked(10) isNew(11) costGold(12) resetViceAttributeLevels(13)` | 穿戴者、保护锁、新标记、累计金币和待确认的重构等级。两张属性等级映射的键和值都是 int32 |

`CardInfo` 用 `wearBadgeUids(14)[] badgeSuitIds(15)[] badgeAttributes(16)[] badgeId2Levels(17)` 分别传穿戴实例、生效套装、汇总属性和定义编号到等级的映射。属性字符串顺序是属性编号、固定值、额外比例。更新受影响成员时应同步角色资料。未穿戴徽章强化时没有关联角色。

## 五表与现有单机规则

| 快照 | 行数 | 读取方式 |
| --- | ---: | --- |
| [BaseBadge](../tools/BaseBadge.json) | 144 | 部位、星级、主副候选、初始词条数、成长模型、套装组及分解物品 |
| [BaseBadgeAttribute](../tools/BaseBadgeAttribute.json) | 84 | `value` 记录加成类型、目标属性和初值。增量按属性等级乘 `value_add`，缺省按零 |
| [BaseBadgeLevelUp](../tools/BaseBadgeLevelUp.json) | 40 | 键为 `grow_model_id * 1000 + 等级`。四条曲线含零级与满级，最高分别为 6、8、10、12 级 |
| [BaseBadgeSuitGroup](../tools/BaseBadgeSuitGroup.json) | 12 | 按 `suit_group_id` 读取，每组的 `suit_id` 指向两条套装效果 |
| [BaseBadgeSuit](../tools/BaseBadgeSuit.json) | 24 | 每条效果的 `badge_ids` 列出 4 星级 × 3 部位的 12 个候选。触发门槛由 `equip_num` 指定，分别为 2 件和 3 件 |

- 同一角色每部位至多一枚。穿戴允许未占用或已经穿在目标角色上的实例，跨角色使用交换。每条效果独立计数，满足门槛时只触发一次。10 条效果有 `add_attr`，14 条有 `buff_list`。40007015 和 40007023 是两件触发的增益效果。不能将所有效果都换算成固定面板属性。
- 强化的 `itemUid2Count` 用材料实例编号映射到消耗数。用徽章的成长模型读取当前 `next_exp` 和 `cost_money`，用升到的等级读取 `vice_type`。分解只处理明确选中的实例，锁定、穿戴或待确认重构时拒绝分解。返回物资取 `gainItems`。
- 主副属性候选的第二个数字在本地解释为相对权重。同类型、同目标的主副属性互斥。重构预览单独保存，只有确认替换才改当前加成。概率、返还和存档细节见[徽章与徽章箱](badges.md)及[本地实现](../runtime/StandaloneBadges.lua)。

## 复核

五张快照只供开发与测试。原表函数记录 `T` 的完整参数，包括套装说明中的数值和组说明中的嵌套名称。使用[固定输入](build.md)时，以下命令分别校验五张徽章表、原四张主线表与原协议读写。重新导出徽章表可运行 `python -m tools.extract_mainline_config --badges --write`，不会改动主线快照。

```sh
python -m tools.extract_mainline_config --badges --check
python -m tools.extract_mainline_config --check
python -m pytest -q tests/test_badge_config.py tests/test_mainline_config.py tests/test_badges.py
```

没有本地资源时，可单独运行前两个配置测试文件。它们检查快照内部的引用、候选、门槛与参数结构。
