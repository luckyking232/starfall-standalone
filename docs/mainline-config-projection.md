# D415 主线推进配置与字段对照

Lenfoled 为 [#61](https://github.com/luckyking232/starfall-standalone/issues/61) 提供四表和字段说明，供[主线 T09](development-tasks.md) 与战斗 T08 对接。固定版本为 `A162.D415.O170.V6`，资源号 `134405862109014364`。这些快照只用于查表和测试，未接入 APK、关卡解锁、扣发或存档。

## 复核和重新导出

按[构建手册](build.md)准备 Python 依赖、Lua 5.4 和仓库锁定的 `resources/game`。也可用 `STARFALL_RESOURCE_ROOT` 指向同版资源目录。在仓库根目录运行下列命令。

```sh
python -m tools.extract_mainline_config --check
python -m pytest -q tests/test_mainline_config.py
```

[导出器](../tools/extract_mainline_config.py) 校验两份固定 bundle 的 SHA-256，在临时目录使用原版 `TableData.GetTable` 和 `GetConfig` 枚举、读取每行，再执行文本访问函数。第一条命令重提并逐字节比较四个文件，差异会使命令失败。需要重新生成时运行 `python -m tools.extract_mainline_config --write`。第二条命令只需已提交的快照，核对数量、关联、缺省值和文本参数。

顶层键为十进制 ID 字符串，每行保留数值字段 `id`。Lua 列表保留从 1 开始的字符串键，例如 `{"1":50110101,"2":50110102}`。读取时按数字顺序取值，不能依赖 JSON 对象的遍历顺序。Lua 缺省字段在 JSON 中省略，显式的 0 保留。

## 全表与主线范围

| 固定配置 | 行数 | 核对结果 |
| --- | ---: | --- |
| [BaseStage](../tools/BaseStage.json) | 4,515 | 3,987 条战斗配置、528 条剧情配置，覆盖多种玩法 |
| [BaseChapter](../tools/BaseChapter.json) | 589 | `stages` 共列出 4,422 个不同关卡，均能反查对应章节和类型 |
| [BaseMonsterGroup](../tools/BaseMonsterGroup.json) | 2,721 | 2,707 组有 `monster_list` 和 `monster_site`，另 14 组使用建筑列表和位置 |
| [BaseMap](../tools/BaseMap.json) | 183 | `role_site` 和 `role_site_type` 按相同索引配对，备战需要校验阵位 |

**主线按 `BaseStage.chapter_type = 1` 筛选**，共有 297 条，其中 165 条战斗、132 条剧情。按 `BaseChapter.type = 1` 的 25 个章节读取 `stages`，实际列出 287 条，其中 160 条战斗、127 条剧情。

差额来自 `50112601` 至 `50112610`。它们的 `chapter_id` 均为 `50000126`，固定章节表中缺少该行，`50000125.next` 为 0。保留这十条配置，无法据此认定第 26 章可进入。另有 83 条非主线关卡未设 `chapter_id`。

## 关卡和章节字段

| 字段 | 取值与使用边界 |
| --- | --- |
| `BaseStage.type` | 1 为战斗，均有单项 `monster_group_list` 和 `map_id`，两项可查到对应配置。3 为剧情，均有 `story_id`，省略怪物组和地图。 |
| `pre`、`next` | 关卡的 `pre` 是可选整数。`next` 有 3,704 行单目标、4 行三目标、807 行缺省。共 3,716 个目标均可查到，例如 `50130503` 指向 `50130504`、`50130505` 和 `50130506`。不能统一只取第一项。 |
| `sweep_type` | 全表 683 条为 1，全部在主线以外。主线均为 0。标记本身不说明开放条件、次数或实际收益。 |
| `cost`、`first_reward` | 可选列表，按“类型、物品 ID、数量”拆分冒号串。`1:21000004:5` 表示 5 点理性，由物品编号识别。剧情关也可配置消耗。扣除时点和失败返还另行验证。 |
| `reward_show`、`drop_reward` | 前者为展示配置，例如 `1:1:21000001:1` 有四段。后者可含掉落编号。两者均不能直接当作首通奖励发放。 |
| `win_condition`、`type_show` | 前者为字符串，有 `"1"`、`"2::56"` 等值。后者是可选的两项列表。`settlement_no_show`、`no_battle_check` 是可选数值标记。 |
| `BaseChapter.stages`、`pre`、`next` | 章节内关卡按列表索引排序。章级前后关系使用整数，0 表示该方向没有指定章节。另保留 `open_condition` 等开放条件。 |
| `chapter_reward`、`chapter_reward_stage` | 章节奖励与关联关卡，例如 `50000101` 指向 `50110109`。领取记录与关卡首通需要分别处理。 |

`name`、`name_detail`、`name_english`、`des` 等文本字段用 `__fn__` 记录原函数 `T` 的词条号和参数。章节 `50000101` 的名称为 `{"__fn__":["T",80200000,1]}`，关卡 `50110101` 的名称参数为字符串 `"01"`。参数还可能嵌套另一层 `T`，见 `50130101.name_subtitle`。快照保留引用，不能保证每个编号都能在 `BaseWord_cn` 查到文案，例如章节 `50010104` 的 `80206004`。

## 首章示例与协议对照

首章 `50000101` 的第一关 `50110101` 为剧情，`story_id = 10101`，配置消耗 5 点理性。`next["1"]` 指向战斗关 `50110102`，后者使用怪物组 `50210101` 和地图 `10402`。

以下名称和字段取自 D415 的 `Proto.Schema`。协议声明只说明消息结构，无法单独确定进度算法或掉落规则。

| 请求 → 应答 | 字段与接入点 |
| --- | --- |
| 1502 → 101502 | `GetChapterStageReq.chapterIds` 对应 `GetChapterStageRsp.sceneChapters`。每项 `SceneChapter` 有 `chapterId`、`stages` 和 `stageOpenProgress`。 |
| 1901 → 101901 | [战斗宿主示例](battle-apk-integration.md) 按 `PrepareBattleReq.stageId` 查表，填入 `PrepareBattleRsp.initData.mapId` 和 `initData.actorRight.monsterGroupId`。 |
| 1503 → 101503 | `ChallengeStageReq` 含战斗编号、关卡、胜负和中止标记。`ChallengeStageRsp` 包含 `info`、`currentChapter`、`firstPass`、`FirstItemDrops`、`itemDrops` 等字段。宿主示例未写入首通或发放物品。 |
| 1509 → 101509 | `SweepStageReq.stageId` 对应 `SweepStageRsp` 的关卡、`rewards`、`activityDrops`、等级和经验等字段。四表无法证明扫荡与普通结算采用相同收益。 |
