# D415 肉鸽协议与配置对照

Lenfoled 为 [#84](https://github.com/luckyking232/starfall-standalone/issues/84) 提供协议资料与 13 张表，供 [T33 肉鸽](development-tasks.md) 对接。协议按 `A162.D415.O170.V6` 的 `Proto.Schema` 核对，快照从固定资源 `134405862109014364` 重新导出。本文和快照仅供查阅与测试，未接入 APK、扣发或存档。

## 复核与导出

无游戏资源时可运行 `python -m pytest -q tests/test_rogue_config.py`。测试读取仓库快照，检查行数、键、序列化、分支、消耗、文本参数及跨表引用，战斗池另用已有的 [BaseStage](../tools/BaseStage.json)。

按[构建手册](build.md)准备仓库锁定的 `resources/game` 和 Lua 5.4 后，在仓库根目录运行 `python -m tools.extract_mainline_config --rogue --check`，从固定资源重提并逐字节比对。需要更新 13 份快照时将 `--check` 改为 `--write`。

顶层键是十进制 ID 字符串，行内 `id` 是整数。Lua 列表保留从 `"1"` 起的键，缺省字段省略。`__fn__` 记录文本函数及实参，例如节点奖励 `50841005` 的 `des` 为 `{"__fn__":["T",80275005,25]}`，同一行的 `parameter` 为字符串 `"2500"`。

## 24 组请求与应答

`ROGUE_START = 2200` 和 `ROGUE_END = 2299` 标识消息区间。下表的名称分别加 `Req` 和 `Rsp`，括号为 protobuf 字段号，`[]` 表示 repeated，横线表示空消息。请求字段除 `param` 是 string 外均为 int32 或其列表。字段按原拼写保留，包括 `talendId`。

| 请求 → 应答 | 消息名 | 请求字段 | 应答字段 |
| --- | --- | --- | --- |
| 2201 → 102201 | `GetRogueInfo` | — | `themeInfo(1)`、`trendInfos(2)[]`、`themeUnlockLevel(3)`、`initialRecruitCount(4)`、`initialTreasureCount(5)`、`allCards(6)[]`、`cardBadges(7)[]` |
| 2202 → 102202 | `StartRogueGame` | `difficultyLevel(1)` | `themeInfo(1)`、`chapterInfo(2)`、`rewards(4)[]` |
| 2203 → 102203 | `GetRogueStateInfo` | — | `themeInfo(1)`、`chapterInfo(2)`、`cardInfos(3)[]` |
| 2204 → 102204 | `EnterRogueNode` | `nodeId(1)` | `chapterInfo(1)`、`rewards(2)[]` |
| 2205 → 102205 | `ExitRogueNode` | `nodeId(1)` | `chapterInfo(1)`、`rewards(2)[]`、`settleInfo(3)`、`extraGainTreasureId(4)` |
| 2206 → 102206 | `EnhanceRogueCardAttrib` | `cardId(1)`、`attribId(2)` | `cardInfo(1)`、`themeInfo(2)` |
| 2207 → 102207 | `ActivateRogueTalent` | `talendId(1)` | `themeInfo(1)` |
| 2208 → 102208 | `BuyRogueNodeShopTreasure` | `itemId(1)` | `themeInfo(1)`、`chapterInfo(2)`、`rewards(3)[]`、`gainTreasureId(4)`、`unlockHolyIds(5)[]` |
| 2209 → 102209 | `RefreshRogueNodeShop` | — | `chapterInfo(1)` |
| 2210 → 102210 | `FetchRogueNodeReward` | `rewardId(1)`、`param(2)` | `themeInfo(1)`、`chapterInfo(2)`、`cardInfos(3)[]`、`rewards(4)[]`、`gainTreasureId(5)`、`unlockHolyIds(6)[]`、`rewardId(7)` |
| 2211 → 102211 | `QuitRogueGame` | — | `settleInfo(1)` |
| 2212 → 102212 | `GetRoguePicNewState` | — | `newTreasureIds(1)[]`、`newEventIds(2)[]`、`newEndingIds(3)[]`、`newHolyIds(4)[]` |
| 2213 → 102213 | `ClearRoguePicNewState` | `roguePicType(1)` | — |
| 2214 → 102214 | `GetRogueAllPic` | `roguePicType(1)` | `picInfo(1)` |
| 2215 → 102215 | `GetRogueTrends` | — | `trendInfos(1)[]`、`groupId(2)` |
| 2216 → 102216 | `FetchRogueThemeLevelReward` | `rewardLevel(1)` | `themeInfo(1)`、`rewards(2)[]` |
| 2217 → 102217 | `GetRogueTopScoreRecord` | — | `record(1)` |
| 2218 → 102218 | `FetchRogueTrendTaskReward` | `trendId(1)`、`taskId(2)` | `trendInfo(1)`、`rewards(2)[]` |
| 2219 → 102219 | `FinishRogueEventStory` | `eventId(1)` | — |
| 2220 → 102220 | `RecruitRogueInitialCard` | `cardIds(1)[]` | `themeInfo(1)`、`chapterInfo(2)`、`cardInfos(3)[]` |
| 2221 → 102221 | `ChooseRogueInitialTreasure` | `treasureIds(1)[]` | `themeInfo(1)`、`rewards(2)[]` |
| 2222 → 102222 | `FinishRogueEventKeyStory` | `eventId(1)`、`storyId(2)` | `themeInfo(1)`、`chapterInfo(2)`、`cardInfos(3)[]`、`rewards(4)[]`、`gainTreasureId(5)`、`unlockHolyIds(6)[]` |
| 2223 → 102223 | `ChooseRogueEventBattleStory` | `eventId(1)`、`storyId(2)`、`preStoryId(3)` | `chapterInfo(1)` |
| 2224 → 102224 | `SweepRogue` | `themeId(1)` | `themeInfo(1)`、`gainTalent(2)`、`gainExp(3)` |

`themeInfo`、`chapterInfo`、`cardInfo(s)`、`trendInfo(s)`、`settleInfo`、`record` 和 `picInfo` 分别对应 `RogueTheme`、`RogueChapter`、`RogueCardInfo`、`RogueTrend`、`RogueSettleInfo`、`RogueRecord` 和 `RoguePicInfo`。2201 的 `allCards` 是 `CardInfo` 列表，`cardBadges` 是 `RogueCardBadge` 列表。2218 的 `rewards` 是 `DropTuple` 列表，其余表中同名字段均为 `ItemTuple` 列表。另有 417 `RogueCardUpdateNotify`，携带 `cardInfos(1)[]`。

### 如何区分局内状态与静态表

- `RogueTheme.themeId` 关联主题。`level`、`exp`、`rewardedLevel`、`talentIds` 记录进度。`running`、`curDifficultyLevel`、`chapterId`、`cardIds`、`treasureIds` 和 `holyIds` 描述本局。`sweepCount` 是已用次数，另有 `ActorState.rogueSweepCount`，两者的同步与重置规则仍需验证。
- `RogueChapter` 记录 `chapterId`、`layerIndex`、`finishedNodeIds`、`curNode`、`usedPoolIds`、`stats`、后继战斗映射 `nextNode2StageIds` 与 `nextNode2PoolId`，以及 `lastNodeEndingId`、`triggerHideLayer`、`finishLayer`。地图路径与连线查配置。
- `RogueNode.nodeId` 关联节点。`jobDone` 表示任务完成，可进入领奖阶段。`finished` 表示连奖励也处理完毕。`rewardOptions` 与 `doneRewardOptions` 分别为可选和已领选项，`supplyRewardCount` 为补给领取上限。2210 提交已选 `rewardId`，招募用 `param` 传角色 ID，复活可用 `|` 分隔多个角色 ID。商店另有 `shopTreasure2Prices` 和 `shopResetCount`。
- `RogueCardInfo` 含 `uin(1)`、`themeId(2)`、`cardId(3)`、`info(4)`、`attribLevels(5)`、`rogueAttributes(7)[]`。`info` 是 `CardInfo`，`attribLevels` 按属性 ID 存等级，`rogueAttributes` 每项格式为 `attrId:initValue:extraRatio`。
- 战斗初始化用 `BattleInitData.rogueData(16)`，其中 `difficultyId` 指向难度表行 ID。1503 的 `ChallengeStageRsp.extData(13)` 在肉鸽战斗中承载 `RogueNodeBattleResult`。该结构的 `gameSettle` 为真时 `settleInfo` 有效，另含 `chapterInfo`、`cardInfos` 与 `rewards`。
- `RogueSettleInfo` 包含 `themeInfo`、`record`、`rewards`、`gainThemeExp` 和 `endingId`。`RogueRecord` 含 `score`、`cardInfos`、`stats`、`allPass`、`endingId` 等。2217 查询最高分记录，协议未规定同分时的保留策略。

## 固定配置

| 快照 | 行数 | 关联与边界 |
| --- | ---: | --- |
| [BaseRogueTheme](../tools/BaseRogueTheme.json) | 1 | 主题 `50800001`，组 `101`。经验、天赋点、代币、属性点的物品 ID 依次为 `21160001` 至 `21160004`。 |
| [BaseRogueLevel](../tools/BaseRogueLevel.json) | 160 | ID 为主题 ID × 1000 加等级。每 40 级一个 `unlock_phase`。末行 `50800001160` 的 `level=160`、`max_tag=1`，`next_exp` 仍为 700。 |
| [BaseRogueDifficulty](../tools/BaseRogueDifficulty.json) | 10 | `level` 为 0 至 9，`pre` 与 `next` 按行 ID 串联。2202 传难度等级。 |
| [BaseRogueChapter](../tools/BaseRogueChapter.json) | 13 | `layer_index` 为 1 至 6，各层分别有 3、3、3、2、1、1 个章节。按 `chapterId` 取 `map_path` 与 `back_ground`。 |
| [BaseRogueNode](../tools/BaseRogueNode.json) | 151 | `chapter_id` 关联章节。`next` 缺省、单路、双路、三路分别有 13、110、21、7 行。`50911104` 有两个前驱、三个后继。 |
| [BaseRogueNodeReward](../tools/BaseRogueNodeReward.json) | 84 | 节点 `reward_option` 每项首段为奖励 ID，另有原拼写 `speical_reward_option`。类型 1 至 7 依次为招募、代币、属性点、随机宝物、回血、复活、指定宝物。 |
| [BaseRoguePool](../tools/BaseRoguePool.json) | 102 | `type` 1、2、3 分别有 21、9、5 行，`parameter` 均指向 `chapter_type=9` 的关卡。类型 12 的 67 行分别指向 67 个事件。池还有限定层、难度的范围字段。 |
| [BaseRogueEvent](../tools/BaseRogueEvent.json) | 67 | 使用 `story_id` 指向剧情，事件 ID 和剧情 ID 分开。 |
| [BaseRogueEnding](../tools/BaseRogueEnding.json) | 4 | 各有 `story_id` 和 `effect_path`。事件池中有 3 行的 `ending_condition` 引用结局。 |
| [BaseRogueTreasure](../tools/BaseRogueTreasure.json) | 164 | 包含 `buff_list` 或 `function_type` 等效果字段。类型 7 的节点奖励用 `parameter` 指向指定宝物。 |
| [BaseRogueCardAttribEnhance](../tools/BaseRogueCardAttribEnhance.json) | 90 | 组内按 `attrib_id`、`star`、`level` 查行，3 个属性 × 5 个星级 × 0 至 5 级。`cost` 引用 `point_item`。 |
| [BaseRogueTalent](../tools/BaseRogueTalent.json) | 28 | `pre` 和 `next` 使用天赋 ID。`cost` 引用 `talent_item`，合计 74，与 `talent_max` 一致。 |
| [BaseRogueScore](../tools/BaseRogueScore.json) | 16 | `type` 覆盖 `ROGUE_STAT` 的 1 至 16。`score_unit` 随统计项变化，含分段值、小数与负值。 |

节点类型 1、2、3 分别是常规、遭遇、首领战，11、12、13 为商店、事件、补给。`BaseRoguePool` 只含三类战斗与事件。仅凭这 13 张表无法还原商店随机、奖励概率与保底、隐藏层及结局触发、评分取整和扫荡收益。

## 客户端消费线索

以下按参考 Lua `134377281279792758` 的调用点整理。版本与固定 D415 不同，供后续接入和实测核对。

1. `RogueGameMgr.Start` 先发 2203。未开局时发 2202，再用 2201 取候选与数量。`RogueGameStartChoiceWindow` 先用 2221 选宝，再用 2220 提交所选角色。续局按是否已有宝物和角色恢复对应页面。
2. `RogueTalentWindow.PreIsContain` 检查全部 `pre` 是否激活，`next_line` 对应界面连线。局内 `running` 为真时界面限制激活。`RogueGameCardUpWindow` 按当前等级查强化消耗，考虑 `starAttribPointAddCosts`、`freeEnhanceCardTimes`，达到 5 级显示满级。
3. `RogueGameEventWindow` 用 `curNode.eventId` 查 `BaseRogueEvent`，优先续读大于零的 `eventStoryId`，否则取 `story_id`。协议中 `eventId` 的注释写作剧情表 ID，与该调用点有差异，接入时须核对。
4. `RogueGameService` 收到 2210 的错误 2209 时会重新请求 2203。2205 仅在 `settleInfo` 非空时进入结算，否则更新节点。`RogueWindow` 用 `BaseFixed[70011301].int_value` 减 `themeInfo.sweepCount` 显示剩余快速探索次数。

## 返回码和收支原因

`RC_ROGUE_` 前缀下共有 21 个返回码。它们与上面的请求号分别计数。

| 代码 | 名称后缀 | 代码 | 名称后缀 |
| --- | --- | --- | --- |
| 2200 | `GAME_RUNNING` | 2211 | `HAS_OWN_TREASURE` |
| 2201 | `DIFFICULTY_LEVEL_LOCKED` | 2212 | `SHOP_TREASURE_NOT_EXIST` |
| 2202 | `CARD_ATTRIB_LEVEL_MAX` | 2213 | `SHOP_RESET_MAX` |
| 2203 | `TALENT_HAS_LEVELUP` | 2214 | `GAME_NOT_RUNNING` |
| 2204 | `PRE_TALENT_NOT_LEVELUP` | 2215 | `THEME_LEVEL_LOW` |
| 2205 | `PRE_NODE_NOT_FINISHED` | 2216 | `INITIAL_RECRUIT_DONE` |
| 2206 | `CUR_NODE_NOT_FINISHED` | 2217 | `NODE_FINISHED_CANNOT_REWARD` |
| 2207 | `RANDOM_POOL_ERR` | 2218 | `OWN_ALL_TREASURE` |
| 2208 | `NODE_REWARD_NOT_FETCHED` | 2219 | `NO_SWEEP_COUNT` |
| 2209 | `NODE_REWARD_FETCHED` | 2220 | `CUR_NODE_FINISHED` |
| 2210 | `CARD_RECRUITED` |  |  |

`CONSUME_ROGUE_*` 从 10035 至 10042 依次对应强化、天赋、复活、局末清理、购买宝物、重置商店、招募、事件剧情。`GAIN_ROGUE_*` 从 20054 至 20060 依次对应节点选项、主题等级奖励、开局、进节点、进新层、宝物一次性效果、结算。这些枚举说明收支原因，金额和发放条件还需另行核对。
