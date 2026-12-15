# 229 难度/突破/星级：养成配置表字段事实与对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 229（难度/突破/星级）——养成配置数据 + 协议字段文档，reference-only
- 数据来源：固定版 Lua 5.4 变体字节码（lua54vm 管线导出），团队共享的 878 表管线
- 附件：`tools/BaseCard.json`（109 卡）、`tools/BaseCardLevelUp.json`（6800 行）、`tools/BaseCardLevelUpCost.json`（340 行）、`tools/BaseCardQualityUp.json`（555 行）、`tools/BaseCardGradeUp.json`（666 行）

## 一、协议面（升级/突破/觉醒）

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 1402 / 101402 | LevelupCardReq / Rsp | `cardId(1)`, `itemUid2Count(2)`（消耗物品 uid→数量） | `CardUpdate updateInfo = 1` |
| 1403 / 101403 | QualityUpCardReq / Rsp | `cardId(1)` | `CardUpdate updateInfo = 1` |
| 1405 / 101405 | GradeUpCardReq / Rsp | `cardId(1)` | `CardUpdate updateInfo = 1` |
| 1416 / 101416 | MultiGradeUpCardReq / Rsp | 多次觉醒 | `CardUpdate updateInfo = 1` |

CardUpdate（增量更新）：

| 字段 | 语义 |
| --- | --- |
| basic | `CARD_BASE_ATTR` 枚举→值：**1=LEVEL（内部等级）、2=QUALITY（突破）、6=POWER（战力）、7=EXP（经验）**（#41 评审确认） |
| skill2Level / gradeUpSkills | 技能等级变化（删除填 -1） |
| attributes | 全量属性 diff（ATTR_ID→值），客户端据此重算战力 |
| syncKey | 客户端同步游标（递增） |
| ownFashionIds / skillUpFinishStamp | 时装/技能升级时间覆盖 |

## 二、配置表语义

### BaseCard（game.actor_card，109 卡）

| 字段 | 语义 |
| --- | --- |
| star | **星级 1-5**（10000101 star=1——与 #41 文档一致；注意与 rarity 展示档位区分） |
| quality_max / grade_max | 突破上限 4 / 觉醒上限 5 |
| max_hp/atk/def/crt/... | 1 级基础属性（成长基数） |

### BaseCardLevelUp（game.card_level_up，6800 行）

- 键 `4000210{level}{cardId}`——**等级成长表**
- `add_attr`：`{"1": "1:40000103:0", ...}` 属性成长（类型:属性id:值）
- `level_show`：内部等级→显示等级映射（#41 实例：内部 280/281 → 显示 60/61）

### BaseCardLevelUpCost（game.card_level_up_cost，340 行）

- 键 `4000300{cardId}{level}`——**升级消耗表**
- `next_exp`：升到下一级所需经验；`cost_money`：货币消耗

### BaseCardQualityUp（game.card_quality_up，555 行）

- 键 `1000010{cardId}{quality}`——**突破表**（quality 0..4）
- `add_attr`：突破属性增量；`cost`：突破材料（`1:21000003:3000` 格式）；`card_level_max`：该突破等级的等级上限

### BaseCardGradeUp（game.card_grade_up，666 行）

- 键 `1000010{cardId}{quality}`——**觉醒表**
- `cost`：觉醒碎片（`1:21070101:1`）；`unlock_skill_id`：解锁技能

## 三、消费链路（离线投影建议）

```
1402 升级:  BaseCardLevelUpCost[cardId][level].next_exp 校验经验
           -> BaseCardLevelUp[cardId][level+1].add_attr 累加属性
           -> basic{1: 新等级, 7: 剩余经验}, attributes 全量重算
1403 突破:  quality < quality_max(4) 才可突破
           -> BaseCardQualityUp[cardId][quality].cost 扣材料
           -> add_attr 累加, basic{2: 新突破}, card_level_max 抬等级上限
1405 觉醒:  grade < grade_max(5)
           -> BaseCardGradeUp[cardId][grade].cost 扣碎片
           -> unlock_skill_id 解锁技能, basic 同步
```

要点：
1. **升级消耗走 itemUid2Count**（实例 uid），突破/觉醒材料按配置 cost 表扣（道具 id）
2. CardUpdate.attributes 是**全量**属性（客户端以它重算战力），basic 只是关键字段 diff
3. 战力（POWER）不在任何表里直存——由 attributes 按权重换算（#41 文档「战力权重换算」）
4. 重复卡折星辉（zzzz259 #28 已实现）与 grade 提升的关系待确认（他清单里「重复卡直接折星辉，不先提升突破等级」）

## 四、数据边界声明

1. 五表为固定版导出；`add_attr`/`cost` 的 `类型:id:值` 格式与抽卡 drop_pool 的 `id:权重` 不同
2. `__fn__` 文本引用透传即可
3. star 与 rarity 档位是两个维度（BaseCard.star=星级；概率窗 rarity 为展示档位），勿混用
4. 340 行 LevelUpCost 覆盖部分卡的部分等级段，未覆盖段按邻近等级外推或按私服口径处理
5. 技能升级（1404 LevelupCardSkillReq）不在本表范围，另见 #38
