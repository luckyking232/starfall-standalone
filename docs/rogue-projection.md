# T33 肉鸽 Rogue：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 T33（肉鸽 Rogue）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema（2200-2224 全协议）+ 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 13 张肉鸽配置表 JSON

## 一、协议面（2200-2224，25 条消息）

### 局生命周期

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 2201 / 102201 | GetRogueInfoReq / Rsp | 空包 | `RogueTheme themeInfo(1)`, `repeated RogueTrend trendInfos(2)`, `repeated RogueCardBadge cardBadges(7)` |
| 2202 / 102202 | StartRogueGameReq / Rsp | `themeId(1)` | `RogueTheme themeInfo(1)`, `RogueChapter chapterInfo(2)` |
| 2220 / 102220 | RecruitRogueInitialCardReq / Rsp | 初始招募 | `themeInfo(1)`, `chapterInfo(2)`, `repeated RogueCardInfo cardInfos(3)` |
| 2221 / 102221 | ChooseRogueInitialTreasureReq / Rsp | 初始选宝 | `themeInfo(1)` |
| 2203 / 102203 | GetRogueStateInfoReq / Rsp | 查询状态 | `themeInfo(1)`, `chapterInfo(2)`, `repeated RogueCardInfo cardInfos(3)` |
| 2204 / 102204 | EnterRogueNodeReq / Rsp | 进入节点 | `RogueChapter chapterInfo(1)` |
| 2205 / 102205 | ExitRogueNodeReq / Rsp | 退出节点 | `chapterInfo(1)`, `RogueSettleInfo settleInfo(3)` |
| 2211 / 102211 | QuitRogueGameReq / Rsp | 退出当局 | `RogueSettleInfo settleInfo(1)` |

### 局内操作

| 消息号 | 名称 | 说明 |
| --- | --- | --- |
| 2206 / 102206 | EnhanceRogueCardAttribReq / Rsp | 强化角色属性（消耗货券） |
| 2207 / 102207 | ActivateRogueTalentReq / Rsp | 激活天赋 |
| 2208 / 102208 | BuyRogueNodeShopTreasureReq / Rsp | 购买节点商店宝物 |
| 2209 / 102209 | RefreshRogueNodeShopReq / Rsp | 刷新商店 |
| 2210 / 102210 | FetchRogueNodeRewardReq / Rsp | 领取节点奖励 |
| 2219 / 102219 | FinishRogueEventStoryReq / Rsp | 完成事件剧情 |
| 2222 / 102222 | FinishRogueEventKeyStoryReq / Rsp | 完成关键剧情 |
| 2223 / 102223 | ChooseRogueEventBattleStoryReq / Rsp | 选择战斗剧情 |

### 图鉴/趋势/结算/扫荡

| 消息号 | 名称 | 说明 |
| --- | --- | --- |
| 2212 / 102212 | GetRoguePicNewStateReq / Rsp | 图鉴 NEW 状态 |
| 2213 / 102213 | ClearRoguePicNewStateReq / Rsp | 清除 NEW |
| 2214 / 102214 | GetRogueAllPicReq / Rsp | 图鉴全量 |
| 2215 / 102215 | GetRogueTrendsReq / Rsp | 趋势任务 |
| 2216 / 102216 | FetchRogueThemeLevelRewardReq / Rsp | 主题等级奖励 |
| 2217 / 102217 | GetRogueTopScoreRecordReq / Rsp | 最高分记录 |
| 2218 / 102218 | FetchRogueTrendTaskRewardReq / Rsp | 趋势任务奖励 |
| 2224 / 102224 | SweepRogueReq / Rsp | 肉鸽扫荡 |

### 核心消息结构

```
RogueTheme { id, name, level_exp_item, talent_item, talent_max, tokens_item, point_item, score_exp, score_talent, gambit_treasure }
RogueChapter { id, group_id, layer_index, map_path, back_ground, curNode, stats }
RogueNode { id, chapter_id, next{1:id,2:id}, type, reward_option{1:id:weight}, speical_reward_option }
RogueCardInfo { cardUid, cardId, level, rogueAttributes[] }  // attrId:initValue:extraRatio
RogueTalent { id, next{1:id}, add_attr, cost, pos, next_line{1:line} }
RogueSettleInfo { themeInfo, record }  // record 含 cardInfos + stats
```

### 错误码（2200-2220，20 条）

`RC_ROGUE_GAME_RUNNING(2200)` / `DIFFICULTY_LEVEL_LOCKED(2201)` / `CARD_ATTRIB_LEVEL_MAX(2202)` / `TALENT_HAS_LEVELUP(2203)` / `PRE_TALENT_NOT_LEVELUP(2204)` / `PRE_NODE_NOT_FINISHED(2205)` / `CUR_NODE_NOT_FINISHED(2206)` / `RANDOM_POOL_ERR(2207)` / `NODE_REWARD_NOT_FETCHED(2208)` / `NODE_REWARD_FETCHED(2209)` / `CARD_RECRUITED(2210)` / `HAS_OWN_TREASURE(2211)` / `SHOP_TREASURE_NOT_EXIST(2212)` / `SHOP_RESET_MAX(2213)` / `GAME_NOT_RUNNING(2214)` / `THEME_LEVEL_LOW(2215)` / `INITIAL_RECRUIT_DONE(2216)` / `NODE_FINISHED_CANNOT_REWARD(2217)` / `OWN_ALL_TREASURE(2218)` / `NO_SWEEP_COUNT(2219)`

### 消耗/奖励枚举

- **消耗**（CONSUME_ROGUE_*）：强化角色(10035)、激活天赋(10036)、复活角色(10037)、自动清理(10038)、购买宝物(10039)、重置商店(10040)、招募角色(10041)、事件剧情(10042)
- **奖励**（GAIN_ROGUE_*）：节点奖励选项(20054)、主题等级奖励(20055)、开局奖励(20056)、进入节点奖励(20057)、进入新层奖励(20058)、宝物效果奖励(20059)、结算奖励(20060)

## 二、配置表语义（13 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseRogueTheme | 1 | 主题（50800001）：经验物品/天赋物品/货券/荣誉/评分经验 |
| BaseRogueChapter | 13 | 章节（508311xx）：层索引、地图路径 |
| BaseRogueNode | 151 | 节点（509111xx）：next 分支（1/2）、type、reward_option（权重池） |
| BaseRogueCardAttribEnhance | 90 | 角色属性强化：attrib_id、star、level、cost（货券） |
| BaseRogueTalent | 28 | 天赋：next 链、next_line 分支、add_attr、cost、pos |
| BaseRogueTreasure | — | 宝物（46KB，最大表） |
| BaseRoguePool | — | 随机池（招募/商店/事件） |
| BaseRogueScore | 16 | 评分类型：score_unit 分段 |
| BaseRogueLevel | 160 | 主题等级：next_exp、reward、unlock_phase |
| BaseRogueDifficulty | 10 | 难度：buff_list、score_ratio、monster_attribute |
| BaseRogueEnding | 4 | 结局：story_id、effect_path |
| BaseRogueEvent | — | 事件节点 |
| BaseRogueNodeReward | — | 节点奖励选项 |

## 三、消费链路（离线投影建议）

```
2201 GetRogueInfo     -> themeInfo + trends + cardBadges（招募池预览）
2202 StartRogueGame  -> 初始化 chapter（layer 1）+ theme
2220 RecruitInitial  -> 从 pool 抽卡 -> cardInfos
2221 ChooseTreasure  -> 初始选宝
2204 EnterNode       -> 节点 type 分发（战斗/事件/商店/宝箱）
  2206 Enhance       -> CardAttribEnhance[attrib_id][level].cost 扣货券 -> rogueAttributes 更新
  2207 ActivateTalent -> Talent[next_line] 链校验 -> add_attr 累加
  2208 BuyTreasure   -> 商店池购买 -> theme.tokens_item 扣
  2210 FetchReward   -> reward_option 权重池抽取
2205 ExitNode        -> settleInfo（record 含 stats + cardInfos）
2211 QuitGame        -> 终局结算 -> RogueRecord 持久化
2216 ThemeLevelReward -> BaseRogueLevel[level].reward
2224 Sweep           -> 快速探索（消耗 rogueSweepCount）
```

要点：
1. **节点 next 是分支**（1/2 两路），形成肉鸽树状图
2. **天赋 next_line 是多线分支**（pos A01 → AL01），需按线校验前置
3. rogueAttributes 格式 `attrId:initValue:extraRatio`（与徽章 badgeAttributes 同格式）
4. 评分 score_unit 分段（200|400|600|800|1000|1200），difficulty score_ratio 缩放
5. 结局 BaseRogueEnding 4 个，story_id 关联剧情

## 四、数据边界声明

1. 13 表为固定版导出；`类型:id:值` 格式与主线/养成一致
2. BaseRogueTreasure（46KB）和 BaseRoguePool 未逐一展开字段，按 RogueCardInfo/RogueNode 惯例处理
3. 肉鸽扫荡（2224）消耗 rogueSweepCount，与主线扫荡（1509）独立
4. 第六位成员参考实现（rogue_run.py 19KB + rogue_manor.py 108KB）覆盖局内外状态/岔路/商店/评分——可交叉核对规则差异
5. 隐藏层、奖励选择数量、高难度曲线需运行时确认（第六位成员标注「不能据此认定」）
