# 日服合并内容

本分支只提交日服合并内容，按 `test` 当前架构合入离线 Lua 层：Jp1 活动、日服联动卡池与五星自选扩展、JP 专属 Lua 脚本重放，以及 CN 词表残留日文的中文覆盖。冻结资源包、存档结构和协议字段均保持兼容；不涉及其它功能模块的改动。

## 1. 合并范围

| 模块 | 内容 | 主要文件 |
| --- | --- | --- |
| JP 脚本重放 | 从 D416 `assets_lualogic_jp` 提取 278 条 JP 专属 Lua 资产，按原名装进 `package.preload`，解码后交给原客户端 VM `load`，不再让 xasset 读取同名冲突 bundle | `runtime/StandaloneJpScripts.lua`、`tools/build_jp_scripts.py` |
| 日服联动卡池 | `BaseGacha 24000021`（UP `10000199` 雪拉）、`24000022`（UP `10000200` 蕾姆）作为常开横幅进入 `GetGachaInfoRsp` 的 `openList` 与 `poolList`，不参加每周轮换 | `runtime/StandaloneGachaCatalog.lua`、`runtime/StandaloneGacha.lua` |
| 典藏自选扩展 | 在原有 55 个五星自选选项后追加模板 21、22 生成 `24000157`、`24000158`；共享五星池由 55 人扩为 57 人，五星自选共 57 项 | `runtime/StandaloneGachaCatalog.lua`、`docs/recruitment.md` |
| Jp1 活动 | 活动 `70060581`（`BaseActivityStageConfig 70440081`、`show_id=101`）：30 天窗口（首次使用时锚定在前 10 天）、42 条任务、谜解き小游戏 `70441015`、签到、商店、普通/素材/Boss 关卡、两套 JP Passport 与剧情回顾 | `runtime/StandaloneActivityStage.lua` 等 |
| 本地化词表 | 冻结 CN 词表中仍含日文的 `BaseWord_cn` 517 条（452 个不同文本）与 `BasePlotWord_cn` 804 条（535 个不同文本）在运行时只改写已有行的 `name` 为中文 | `config/localization-zh.json`、`tools/build_localization.py`、`runtime/StandaloneLocalization.lua` |
| 日服合并清单 | 本次合并相对上游固定资源新增的 103 个 bundle、重新生成的 3 个分类清单及 170 条日服索引的机器可读清单 | `config/jp-merge.json` |

## 2. 日服合并清单与资源

`config/jp-merge.json` 记录相对上游固定资源（`starfall-standalone-assets` 提交 `ef06c70`，`frozen/staging-manifest.json` 7,539 文件 / 7,523 bundle）的差异：

- 合并后 staging 清单 7,642 文件 / 7,626 bundle，新增 103 个 bundle：
  - 100 个可对应到日服索引 `jp_only.json` 的 hash 与逻辑名；
  - 3 个额外 bundle：`557cde0e7ee77127a45ae205d32157d4`（`assets_lualogic_jp`，7,190,690 B，内含 278 条 JP 专属 Lua 脚本）、`45e54a87e671a341980279ca34acc4e7`、`e6ebbba600baa5505fbb9ab37c411b40`；
  - 3 个重新生成的分类清单：`arts_8e8c8e980a2547567e4ee646e96cd620.json`、`data_57473bfd585aaa704ba4d41a819aed83.json`、`other_1d3574dbe6f7e553a0ad5d38668bbb1e.json`。
- `jpOnlyIndex` 保留 170 条日服索引记录（逻辑名、hash、是否以独立 bundle 进入本冻结阶段的 `mergedStandalone`；其中 100 条为 true，其余 70 条未作为独立 bundle 出现）。
- 资源本体不进入本仓库，继续由资源子模块 `resources/game` 管理。本次日服合并资源已单独提交到资源仓库 PR [#3](https://github.com/luckyking232/starfall-standalone-assets/pull/3)（新增 103 个 bundle、3 个分类清单、更新 `versions.json` / `staging-manifest.json` / `inventory.json`）。维护者更新资源仓库时可依据清单逐项核对 hash、大小与分类清单；`python -m tools.prepare_resources` 校验资源清单后，使用 `tools/build_jp_scripts.py --check` 可核对内嵌的 278 条脚本是否来自同一份 `assets_lualogic_jp` bundle。资源 PR 合并后主仓库还需更新 `resources/game` 子模块 pin 与 `project_inputs.INVENTORY_SHA256`（资源仓库新 inventory SHA-256 为 `47bd9644b22a694f1f594dfe1a49d259252a9907c22c943c9a84b0402a081fc9`）。

Jp1 所需的配置行（如 `BaseActivityStageConfig 70440081`、`BaseActivity 70060581`、`BaseActivityStageGame` 及活动关卡表）位于现有冻结配置表；界面渲染所需的 JP 脚本已由本模块内嵌，JP 界面图集/资源以清单中的合并资源为准。

## 3. 具体改动

### 3.1 JP 脚本重放

- `tools/build_jp_scripts.py`：从 `--bundle`（默认资源根下 `frozen/Bundles/557cde0e...bundle`）读取 TextAsset，筛选名称前缀 `ActivityDungeon0001_`、`CrossoverAct01_`、`ActivityJp1`、`ActivityPlayingScrew` 及 `ActivityDungeon1_ReviewWordByName`、`MessageMgr`，按名称排序，base64 编码生成 `runtime/StandaloneJpScripts.lua`。`--check` 可校验生成文件未过期。
- `runtime/StandaloneJpScripts.lua`：`install(trace)` 把 278 条脚本注册到 `package.preload`；首次 `require` 时解码并 `load` 原始 game-format chunk，启动日志打印 `play-jp-scripts 278`。
- `tools/compose_packed_runtime.py`：在 `require("LoginMgr")` 之前调用 `JpScripts.install(trace)`。
- `tests/test_jp_merge.py`：校验 `config/jp-merge.json` 与内嵌脚本条数/唯一性；`tests/test_packed_runtime.py` 期望 `play-jp-scripts 278`。

### 3.2 日服联动卡池与五星自选

- `runtime/StandaloneGachaCatalog.lua`：
  - `collab = {21, 22}`，总选项数 46 模板 + 9 补位 + 2 联动 = 57；
  - `Catalog.kind` 对 `24000021/24000022` 返回 `nil`，轮换列表构造跳过它们，其余 99 个临时横幅的轮换保持不变；
  - `five` 追加 `:10000199:10000200`，`featured` 断言 57，`content[4]` 补到 57 项；
  - 追加的 `24000157/24000158` 沿用 `24000021/24000022` 的横幅、背景与主卡，模式与底池按 `(id-24000000)*10` 偏移生成。
- `runtime/StandaloneGacha.lua`：
  - `groups` 增加 `collab21`、`collab22`；`valid` 动态计数并识别 `collabModes`（`24001211/12`、`24001221/22`），两模式分别进入对应独立组；
  - `withRotations` 兼容缺失 `special/collection/collab21/collab22` 的旧档，读取时补视图、写回时才落盘；
  - `info` 将两个联动池作为 `openList[poolId]=-1` 与 `poolList` 条目输出；`draw` 路由联动模式到固定池；
  - `GetGachaRecordsReq`：`poolId=2` 且当前页为每周典藏池时仍只返回典藏记录，否则合并 `choice + collab21 + collab22`，按 `timestamp` 降序、插入顺序稳定 tie-break，记录保留各自 `poolId`；按具体 `poolId` 查询只返回对应池。`poolId=1`、`poolId=regular/beginner`、显式 `kind(id)` 与 `choice(id)` 行为保持不变。
- 测试与文档：`tests/lua/gacha_rules.lua`、`tests/lua/gacha_test.lua`（新增 `collab` 场景，验证拒绝/扣券/50-50/十连/跨重启/记录合并/加旧档兼容）、`tests/test_gacha.py`（新增 `collab` 场景），`docs/recruitment.md`、`docs/offline-recruitment.md`、`docs/choice-level60.md`、`README.md` 计数同步为 57/109，`config/runtime-contract.json` 更新 `recruitment` 规则。

### 3.3 Jp1 活动

- `runtime/StandaloneActivityStage.lua`：在 `profile.activityStage`（schema 1）保存状态；提供 `valid`、`settle`、`afterDispatch`、`installClient`：
  - 协议处理：`GetActivityAllReq`、`GetFeatureScheduleReq`（合并 JP1 活动条目）、`ActivityStageSignInReq`、`ActivityStageTaskRewardReq`、`ActivityStageShopBuyReq`、`ActivityGetMiniGameReq`、`ActivityPlayMiniGameReq`、`ActivityRewardMiniGameReq`、`GetStagePrepareInfoReq`、`PrepareBattleReq`、`ChallengeStageReq`、`SweepStageReq`；
  - 处理 42 条任务、签到、商店、30 天窗口、每日素材关卡、Boss 关卡、谜解き小游戏与剧情回顾；
  - 与上游 D415 的 40 个每周节日活动共存：非 JP1 `activityId`/非 JP1 关卡/非 JP1 商店网格的请求在包装器里交还原处理器，不改变原 `StandaloneFestivals`/`StandaloneActivities` 行为；
  - `installClient` 注册 `ActivityDungeon0001` 窗口、`CrossoverAct1` 消息枚举、红点与剧情入口钩子，并修正 JP Passport 窗口的红点/刷新逻辑。
- `runtime/StandalonePassport.lua`：新增第二组 JP Passport `70041810/70041813` 的状态（`profile.passportJp` schema 1）、`periodFor`、`settle`、`activityScene`、`miniGame` 进度与领奖逻辑；`Purchase` 调用 `periodFor` 区分不同凭证周期。
- `runtime/StandalonePurchase.lua`：`periodFor` 支持按产品凭证 ID 取周期；空发放包直接完成购买回执，便于 JP 凭证类商品。
- `runtime/StandaloneStory.lua`：`FinishPlotReq`/`StoryOperateReportReq` 支持 Jp1 活动剧情关卡（`storyType=3`、活动章节白名单与开放条件），并合并上游 `shared.festivals.plot` 的节日剧情回退。
- `runtime/StandaloneGrowth.lua`：`Growth.addUnlockedFashions` 按 `BaseFashion.unlock_item` 投影前置组合衣装（如 `12020001`），供 JP 特殊誓约页与衣装列表使用。
- `runtime/StandaloneBootstrap.lua`：`Bootstrap.install` 开头调用 `shared.localization.install(trace)`；`settle` 调用 `activityStage.settle` 与 `passport.settle`；回复分发后调用 `activityStage.afterDispatch`；启动末尾调用 `activityStage.installClient`；`write` 返回注册的处理器，供模块包装复用。
- `tools/compose_packed_runtime.py`：加入 `StandaloneLocalization`、`StandaloneJpScripts`、`StandaloneActivityStage` 的合成、`shared` 注入、`validate` 校验与模块绑定顺序。
- 测试：`tests/lua/activity_stage.lua` + `tests/test_activity_stage.py` 覆盖 Jp1 状态、任务、商店、小游戏、关卡、Passport 与客户端接线；上游现有 `tests/test_story.py`、`tests/test_growth.py`、`tests/test_passport.py`、`tests/test_purchase.py`、`tests/test_seals.py`、`tests/test_activity_rules.py` 均保持通过。

### 3.4 本地化词表（翻译表）

- `config/localization-zh.json`：按词条 ID 保存 `source`（冻结 CN 词表中的原文）与 `zh`（中文译文）；`BaseWord_cn` 517 条、`BasePlotWord_cn` 804 条，共 1,321 个 ID（其中 80882001 的 `ACE(工藤ともり、CHiCO)` 按音乐署名保留原文，其余假名残留清零）。保留换行与 `%s`/`%%` 占位符。
- `tools/build_localization.py`：从 JSON 生成 `runtime/StandaloneLocalization.lua`；`--check` 校验同步。
- `runtime/StandaloneLocalization.lua`：`install(trace)` 包装 `TableData.GetTable`，词表首次载入或缓存清空后重新载入时只改写已存在行的 `row.name`；不改词条 ID、`sub_name`、其它字段与其它表，缺行不新增。启动日志 `loc-install`、`loc-table BaseWord_cn changed=516/517`、`loc-table BasePlotWord_cn changed=804/804`。
- `tests/test_localization.py` 与 `tests/lua/localization_test.lua` 校验覆盖完整性、无假名、格式/换行保真、幂等、缓存重载与缺行不新增；`docs/localization.md` 记录机制与未覆盖的美术烘焙字（如卡池贴图上的日文标题）。

## 4. 明确未覆盖

- 本 PR 只包含日服合并相关改动（Jp1 活动、联动卡池与自选、JP 脚本重放、中文词表覆盖及其文档/测试），不包含其它系统模块的改动。
- 未提交 `play-trace` 诊断包装；JP 模块只保留正常启动日志。
- 贴图烘焙文字（例如 `LotteryBg_501_1/2` 贴图上的「エルフの王女」「シェラ」）不在运行时词表覆盖范围内；`BaseCvNameJp` 声优名保留原样；`BaseWord_jp` 等日文语言变体不改。
- 未修改默认种子。

## 5. 复核

按[构建手册](build.md)准备固定资源与 Lua 5.4 后：

```sh
python -m pytest -q tests/test_jp_merge.py tests/test_localization.py tests/test_activity_stage.py
python -m pytest -q tests/test_gacha.py tests/test_gacha_config.py tests/test_packed_runtime.py
python -m pytest -q tests/test_story.py tests/test_growth.py tests/test_passport.py tests/test_purchase.py tests/test_activity_rules.py
python -m tools.build_jp_scripts --check --bundle <assets_lualogic_jp.bundle>
python -m tools.build_localization --check
python -m tools.compose_packed_runtime
```

本次在 Windows + Lua 5.4 本地以合并资源参考文件运行：`test_localization.py`、`test_jp_merge.py`、`test_activity_stage.py`、`test_gacha*.py`、`test_packed_runtime.py`、`test_packed_store.py`、`test_story.py`、`test_growth.py`、`test_passport.py`、`test_purchase.py`、`test_seals.py`、`test_activity_rules.py` 等均通过；全量套件中其余失败来自测试机 Python 3.10 缺少 `hashlib.file_digest`、临时克隆未检出 `resources/game`/`base` 固定输入与 Android SDK 环境变量，与本次改动无关。
