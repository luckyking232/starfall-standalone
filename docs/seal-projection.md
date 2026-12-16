# T12 职介刻印协议与配置

协议与数据由 Lenfoled 提供。本文按固定版 A162.D415.O170.V6 的 `Proto.Schema`、`SealService`、`SealData` 和配置表核对。协议称「印章」，界面称「刻印」。单机实现及实测见[职介刻印和主刻印](seals.md)。下列 JSON 是审查用快照，运行时仍读原版 `TableData`。

## 请求和响应

消息名分别加 `Req` 和 `Rsp`。括号内为字段号，`[]` 表示 repeated。请求字段除标明 bool 外均为 int32。

| 请求号 / 响应号 | 消息名 | 请求 | 响应 |
| --- | --- | --- | --- |
| 2401 / 102401 | GetSealWearInfo | 空 | `SealWearInfo[] wearInfos(1)` |
| 2402 / 102402 | WearSeal | `job(1)`, `sealIds(2)[]` | `SealWearInfo wearInfo(1)` |
| 2403 / 102403 | TakeoffSeal | `job(1)`, `sealId(2)`，0 为该职介全卸 | `SealWearInfo wearInfo(1)` |
| 2404 / 102404 | CompositeSeal | `sealId(1)`, `count(2)`, `bool useLucky(3)` | `ItemTuple[] gainItems(1)` |
| 2405 / 102405 | SealBigLevelup | `job(1)`, `toLevel(2)` | `SealWearInfo info(1)` |
| 2406 / 102406 | SealBigQualityUp | `job(1)` | `SealWearInfo info(1)` |
| 2407 / 102407 | SealBigAddUp | `job(1)` | `SealWearInfo info(1)` |
| 2408 / 102408 | GetSealBigHookInfo | 空 | `SealBigHookInfo info(1)` |
| 2409 / 102409 | FetchSealBigHookReward | `bool fastCollect(1)`, `consumeType(2)`，快速采集用 1 代币或 2 欧泊 | `SealBigHookInfo info(1)`, `ItemTuple[] rewards(2)` |
| 2410 / 102410 | QuitSealBigHookChallenge | 空 | `SealBigHookInfo info(1)` |

`SealWearInfo` 按职介记录 `int64 uin(1)`、`int32 job(2)`、`int32[] sealIds(3)` 和三个 int32 字段 `bigSealLevel(4)`、`bigSealQuality(5)`、`bigSealAddUpLevel(6)`，分别表示强化等级、打磨品质、增幅等级。`ItemTuple` 包含 `int32 tupleType(1)`、`int32 itemId(2)`、`int32 count(3)`、`int64 uid(4)`。

原版 `SealService` 监听前七个响应。2408 至 2410 使用独立的挂机状态，涵盖挂机等级、经验、产出、采集和挑战进度。列出这些协议仅供查表。刻印商店另用 `BuySealShopGoods`（10204 / 110204）。

`RET_CODE` 与上表的 `CMD` 各自编号。原版定义了 2413 `RC_SEAL_LEVEL_MAX`（普通刻印满级）、2414 `RC_SEAL_BIG_LEVEL_LIMIT`（强化达上限）、2415 `RC_SEAL_BIG_QUALITY_MAX`（打磨达上限）、2416 `RC_SEAL_BIG_ADD_UP_MAX`（增幅达上限）、2417 `RC_SEAL_BIG_LEVEL_LOW`（主刻印等级不足）。单机使用本地错误名，例如 `SEAL_LEVEL_MAX` 可对应多种上限，不能据此反推原服的具体返回码。

## 六张配置表的关联

| 表 | 行数 | D415 查表规则 |
| --- | ---: | --- |
| BaseSealJob | 4 | 按 ID 排序，四页的 `job` 依次为 1、2、4、5，`seal_big_id` 依次为 21180001 至 21180004。每页 `holes` 都是三个 `SEAL_POS` 枚举值，1 攻击、2 防御、3 生命。 |
| BaseSeal | 120 | 4 个职介 × 3 种 `attr_type` × 10 级。ID 同背包物品 ID。`value` 为属性三元组，`cost` 为合成费用。沿 `next_seal_id` 在同职介、同孔位升一级。 |
| BaseSealBigLevelUp | 1084 | 每职介 0 至 270 级。0 级只有 ID，1 至 269 级有 `add_attr` 和 `cost`，270 级无费用。 |
| BaseSealBigQualityUp | 36 | 每职介品质 0 至 8。`level_max` 依次为 15、30、45、75、105、135、180、225、270。末行仍有 `cost`，但没有下一品质。 |
| BaseSealBigAddUp | 44 | 每职介增幅 0 至 10。0 档只有 ID，1 至 10 档的 `level_condition` 均为 10，`add_attr` 为整数。仅 1 至 9 档有费用。 |
| BaseSealOnHookLevel | 25 | 键为挂机经验物品 ID `21000030 × 1000 + 挂机等级`。1 至 24 级的 `next_exp` 从 500 增至 16156，25 级为 0。此表未给出产出明细。 |

三个主刻印表都按 `seal_big_id × 1000 + 当前档位` 查行，档位分别取强化等级、品质、增幅等级。JSON 中表键和 Lua 从 1 起的下标都保留为字符串。费用项形如 `1:物品ID:数量`，属性项形如 `1:属性ID:数值`。

## 单机消费规则

- [穿戴与强化](../runtime/StandaloneSeals.lua)按 `BaseFeature` 的 10212、10213 在 30、40 级开放。2402 发送该职介的完整目标列表，每孔至多一枚。只扣新穿的永久库存并退回换下的刻印，穿戴不改变主刻印等级。
- [合成](../runtime/StandaloneSealSynthesis.lua)的 `count` 是投入总枚数，每 `cost_seal`（2）枚尝试一次，另付 1000 金币。1 至 3 级必成，4 至 9 级的 `pro` 从 9000 降至 4000。这六级启用幸运时每次另付 1 至 6 枚魔能秘石，`pro + add_pro` 为 10000。10 级无下一级。单机逐组抽取，成功得下一级一枚，失败返原级一枚。按物品汇总至 `gainItems`，原窗口以不同于投入 ID 的一行读取成功数。
- 2405 从当前等级逐行累计至 `toLevel - 1`，不可跨越品质上限。例如职介 1 从 14 升到 15 用 `21180001014` 行，各扣 730 材料和金币。到顶后用 2406 消耗当前品质行的费用，品质加一，保留累计等级。2407 因增幅未开放（10214 配置为 999 级）固定返回 `SEAL_AMPLIFY_LOCKED`。

## 复核

无资源环境可运行 `python -m pytest -q tests/test_seal_config.py` 检查表间关系。按[构建手册](build.md)准备固定资源和 Lua 5.4 后，用 `python -m tools.extract_mainline_config --seals --check` 逐字节核对六张快照。需要重导时将 `--check` 换为 `--write`。
