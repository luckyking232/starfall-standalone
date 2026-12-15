# D415 成员升级、突破与觉醒配置核对

Lenfoled 为 [#63](https://github.com/luckyking232/starfall-standalone/issues/63) 提供五张配置表与协议说明。固定版为 `A162.D415.O170.V6`，资源号 `134405862109014364`。本文只核对成员养成数据和接口。仅凭这五张表无法推定关卡难度、重复招募结算或技能升级规则。

## 一、五张表如何关联

先用角色配置号 `cardId` 查 [BaseCard](../tools/BaseCard.json)。109 张卡初始均为内部等级 1、突破 0、觉醒 0，突破上限 4、觉醒上限 5。`star` 是角色固有星级（1 至 5），与存档里的觉醒进度 `grade` 分开。招募概率窗的分档见[招募配置核对](gacha-config-verification.md)。

| 表 | 行数 | 数值键公式 | 读取内容 |
| --- | ---: | --- | --- |
| [BaseCardLevelUp](../tools/BaseCardLevelUp.json) | 6,800 | `grow_model_id * 1000 + level` | 当前内部等级的 `add_attr`、显示等级 `level_show` |
| [BaseCardLevelUpCost](../tools/BaseCardLevelUpCost.json) | 340 | `grow_cost_model_id * 1000 + level` | 升往下一级所需的 `next_exp` 和单位道具的金币费用 `cost_money` |
| [BaseCardQualityUp](../tools/BaseCardQualityUp.json) | 555 | `cardId * 1000 + quality` | 突破 0 至 4 的属性、等级上限、材料和衣装 |
| [BaseCardGradeUp](../tools/BaseCardGradeUp.json) | 666 | `cardId * 1000 + grade` | 觉醒 0 至 5 的材料和解锁技能 |

109 张卡共用 20 套成长模型，每套都有 1 至 340 级。升级消耗只有一套模型 `40003001`，覆盖全部 340 级，无需外推。突破与觉醒两表各有 111 组，均多出 `10000225`、`10000226`。快照保留这些行，角色是否存在以 `BaseCard` 为准。

JSON 外层用十进制 ID 字符串索引，行内 `id` 为整数。列表用从 `"1"` 开始的字符串键，按数值顺序读取。`add_attr`、`cost` 的元素采用 `类型:编号:数值` 格式。名称与说明保留原词条引用，例如 `{"__fn__":["T",80101101]}`。

## 二、内部等级和扣费

| 突破 quality | 内部等级 level | 显示等级 level_show | 阶段最后一级的 next_exp |
| ---: | ---: | ---: | ---: |
| 0 | 1–30 | 1–30 | 0 |
| 1 | 31–70 | 1–40 | 0 |
| 2 | 71–130 | 1–60 | 0 |
| 3 | 131–220 | 1–90 | 0 |
| 4 | 221–340 | 1–120 | 0 |

以菲尼斯（`10000101`，`star=1`，`grow_model_id=40002102`）为例，内部 280、281 分别显示 60、61。存档和查表始终使用内部等级。以下扣费和回包行为对应本仓库的 [StandaloneGrowth](../runtime/StandaloneGrowth.lua)。

- **升级**按 `itemUid2Count` 中的物品实例核账。1 级查 `40003001001`，需要 100 经验。`BaseFixed[70010006]` 指定金币和经验物品，单件经验来自 `BaseItem.effect_value`。每级按剩余所需经验向上取整计算件数，再乘 `cost_money` 计费。长按逐级检查，数量不足或越过阶段上限时整批拒绝。
- **突破**要求内部等级达到当前行的 `card_level_max`。首次突破扣 `10000101000` 的 `cost`，再进入 `10000101001`，内部 30 → 31，显示 30 → 1，经验归零。新行决定衣装解锁和下一阶段上限。突破 4 无下一笔费用，内部 340 已满级。
- **觉醒**按当前 `grade` 行扣费。首次扣 `10000101000` 的 `1:21070101:1`，达到 1 后由 `10000101001` 解锁技能 `41014101`。本机先用同名碎片，再按规则使用通用碎片。批量逐档支付，材料不足时停在最后一个已支付的等级。达到 5 后无下一笔费用。
- **属性**由原版 `CardData.CalculatorCardAttr` 按当前状态重算。成长表中的 `add_attr` 不能逐级重复累加，例如菲尼斯 30、31 级的成长行相同。成员回包传基础与养成属性，战力另按包含加成的属性乘 `BaseAttribute.power`，求和后除以 10000 向下取整。详见[成员的持久字段与显示值](member-systems.md#成员的持久字段与显示值)。

## 三、协议面

以下消息号和字段取自固定版 `Proto.MsgNameByID` 与 `Proto.Schema`。四个请求的字段 1 都是 `int32 cardId`，四个应答的字段 1 都是 `CardUpdate updateInfo`。

| 请求 / 应答号 | 消息名 | 其他请求字段 |
| --- | --- | --- |
| 1402 / 101402 | LevelupCardReq / LevelupCardRsp | 字段 2 为 `map<int64, int32> itemUid2Count`，物品实例号到数量 |
| 1403 / 101403 | QualityUpCardReq / QualityUpCardRsp | 无 |
| 1405 / 101405 | GradeUpCardReq / GradeUpCardRsp | 无 |
| 1416 / 101416 | MultiGradeUpCardReq / MultiGradeUpCardRsp | 无，批量请求不传次数 |

| CardUpdate 字段号 | 字段 | 含义 |
| --- | --- | --- |
| 1 | `cardId` | 成员配置号 |
| 2 | `basic` | 键来自 `CARD_BASE_ATTR`，本机回传 1 内部等级、2 突破、5 觉醒、6 战力、7 经验、8 当前衣装 |
| 3 | `skill2Level` | 技能等级，协议约定删除时填 -1 |
| 4 | `gradeUpSkills` | 觉醒影响的技能等级 |
| 5 | `attributes` | 按属性 ID 索引的全量基础与养成属性 |
| 6 | `syncKey` | 本机使用已提交的存档修订号 |
| 7、8 | `ownFashionIds`、`skillUpFinishStamp` | 协议定义的衣装获得时间与技能升级时间覆盖表，本机养成回包只填前者 |

`basic` 枚举值与 [CardInfo 字段号](card-attribute-projection.md)分开使用。例如 `CardInfo.grade` 是字段 6，更新时取 `basic[5]`，而 `basic[6]` 是战力。

## 四、复核方法

按[构建手册](build.md)准备 Python 依赖、Lua 5.4 和固定资源子模块，也可设置 `STARFALL_RESOURCE_ROOT` 指向同版资源目录。在仓库根目录运行以下命令。

```sh
python -m tools.extract_cultivation_config --check
python -m pytest -q tests/test_cultivation_config.py
```

[提取器](../tools/extract_cultivation_config.py) 校验两个 bundle 的 SHA-256，在临时目录加载转换后的原版 Lua，用 `TableData.GetTable` 枚举，再按 ID 和表名用 `GetConfig` 读取。核验逐字段比较五表，忽略空白和对象键序，重复键、字段缺失或数值类型变化均会失败。`--check` 不写快照，改用 `--write` 可补回缺失或内容已变的文件。内容一致时保留贡献者原文件。

第二条命令只读已提交数据，可独立核对表间引用与等级边界。准备好原版参考文件后，另可执行 `python -m pytest -q tests/test_growth.py` 验证本机养成、拒绝路径和重启。
