# 210 成员属性投影 · 字段事实文档（给 luckyking / LocalServer）

> 交付：101401 CardInfo 全字段投影 + level 语义存疑分析 + 成员属性派生规则
> 依据：PR-1 schema（1,086 消息）+ 新协作者抓包（1401 ×1，1017B）+ PACKET_SPEC（19529B/58 卡）+ 第三团队 04 协议基准
> 日期：2026-12-14

---

## 一、101401 GetAllCardsRsp → CardInfo 全字段投影

```
101401 = { 1: cardList[] CardInfo, 2: syncKey }
```

| 号 | 字段 | 类型 | 语义 | 投影来源（离线实现） |
|---|---|---|---|---|
| 1 | cardUid | int64 | 卡片实例 ID（服务端发号，雪花式） | store 账本 allocate()（他们 #29 抽卡已实现同款） |
| 2 | uin | int64 | 归属玩家 | profile.actor.uin |
| 3 | cardId | int32 | 卡牌配置 ID | **BaseCard.id**（投影数值的唯一入口） |
| 4 | level | int32 | 「等级」——**语义存疑，见 §三** | 存档字段（离线档直接存） |
| 5 | quality | int32 | 突破（品质） | 存档字段；**不是** BaseCard.quality（配置初始值） |
| 6 | grade | int32 | 觉醒等级（升星） | 存档字段；1405/1416 突破请求推进 |
| 7 | power | int32 | 战力 | **派生**：BaseCard 基础属性 + level/grade 成长 + attributes 求和（公式见 §四） |
| 8 | exp | int32 | 经验 | 存档字段（1402 升级消耗/产出） |
| 9 | skill2Level | map<skillId, level> | 技能等级 | 存档字段；键来自 BaseSkill.id |
| 10 | gradeUpSkills | map<skillId, level> | 觉醒带来的技能 | 存档字段（1405 突破产出） |
| 11 | attributes | map<attrId, value> | **全量属性**（不含徽章加成） | **派生**：BaseCard + level/grade 成长公式（见 §四） |
| 12 | fashionId | int32 | 当前使用时装 | 存档字段；BaseFashion 表校验 |
| 13 | ownFashionIds | map<fashionId, 时间戳> | 已拥有时装 | 存档字段（10604 FashionBuy 写入） |
| 14 | wearBadgeUids | repeated uid | 穿戴的徽章物品 | 存档字段（1702 WearBadge） |
| 15 | badgeSuitIds | repeated id | 生效套装 | **派生**：wearBadgeUids → BaseBadgeSuit |
| 16 | badgeAttributes | repeated string | 徽章加成 `"attrId:initValue:extraRatio"` | **派生**：徽章配置 |
| 17 | badgeId2Levels | map<badgeId, level> | 穿戴徽章等级 | 存档字段 |
| 18 | focus | bool | 关注 | 存档字段（1417 SetCardFocus） |
| 19 | handBookReward | bool | 图鉴奖励已领 | 存档字段（1419） |

**增量更新**：1402 LevelupCardRsp / 1403 QualityUpCardRsp 只回 `CardUpdate`（变化的字段），不是全量——离线实现按「全量初始化（101401）+ 增量补丁（101402/101403/101405）」维护本地 CardInfo。

## 二、101102 ActorInfo（成员头部，与 101002.2 同构）

| 号 | 字段 | 语义 | 投影 |
|---|---|---|---|
| 1 | openId | 账号 | 本地身份 |
| 2 | uin | 玩家 ID | profile.actor.uid |
| 3 | exp / 4 level | 账号经验/等级 | **账号等级**（导航门槛 3 级——luckyking 已修） |
| 6 | name | 昵称 | profile.actor.name |
| 8 | faceId | 头像 | BaseItem 表 |
| 9 | createStamp | 创建时间 | profile 字段 |
| 13 | deviceId | 建号设备 | 建号 1101 记录 |
| 18-19 | actorHead / showFashionIds | 头像/展示时装 | BaseFashion |

**注意账号 level ≠ 角色 level**：ActorInfo.level 是账号等级（导航/功能开放用），CardInfo.level 是卡牌等级（战斗/养成用）——两套独立量纲。

## 三、CardInfo.level 语义存疑（PACKET_SPEC §4.3 提出，我们的核对结论）

抓包证据链：
- 101401 抓包 level 取值 1~55（同账号卡牌），界面显示 Lv60/61
- 101402 升级应答 `updateInfo.basic = {1:281, 6:8064}`——basic map 的 1/6 号键对不上 CardInfo 的 level/quality
- 101901 战斗单位快照同类卡 `level=281`

**结论**：`CardInfo.level` **不是显示等级**，疑似「等级×系数」或「累计经验档」。离线实现的稳妥口径：
1. 存档直接存抓包原值（level 原样投影，不换算）
2. 显示等级若需要，从 `attributes`（11 号全量属性）派生或从 BaseCard 成长公式反查
3. **建养成数值前先与抓包派对齐**——若 level 真是系数，1402 升级的 exp→level 曲线会整体错位

## 四、power / attributes 派生公式（离线投影口径）

```
attributes[attrId] = BaseCard 初始属性
                  + level 成长（BaseCardLevelUp 表，按 level 查）
                  + grade 成长（BaseCardGradeUp 表）
                  + 技能/徽章加成（skill2Level × BaseSkill.attribute + badgeAttributes）
power = Σ attributes × 权重（BaseAttribute.power 表）
```

- 初值：level=1/quality=0/grade=0 时 attributes = BaseCard 基础值（BaseCard 表已含 109 条全字段：max_hp/atk/def/crt/blk/eva）
- **徽章加成不进 attributes**（schema 注释明说），单独存 badgeAttributes——客户端自算
- 101401 下发的 attributes 是**全量**（服务端算好的），离线实现首登时按上式算一次，之后增量维护

## 五、给他们 #32 钱包 PR 的物品域对接（101301 ItemInfo）

```
101301 = { 1: items[] ItemInfo, 2: syncKey }
ItemInfo = { 1: itemUid, 2: uin, 3: count, 4: itemId, 5: expireStamp }
```

- 货币（钻石 21000001 / 金币 21000003 / 行动力 21000004）**也是 ItemInfo**——钱包账本（他们 StandaloneWallet）与物品列表同源，itemId → BaseItem.type 区分货币/堆叠物/碎片/带 UID 资产
- 1304 UseItemRsp 只回产出（DropTuple），剩余量靠 101106 eventType=3 推送——钱包扣发后必须推同款推送

## 六、成员详情页数据源（界面投影）

成员详情（角色页）= CardInfo 全字段 + BaseCard 配置（名称/立绘/技能列表）+ BaseBiography（简介）+ BaseCardHandBook（成长进度）——离线实现按「CardInfo 存档 + Base* 配置表 join」渲染。
