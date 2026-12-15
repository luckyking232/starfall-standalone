# 228 主线推进：主线配置表字段事实与对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 228（主线推进）——配置数据 + 字段语义文档，reference-only
- 数据来源：固定版 Lua 5.4 变体字节码（BaseStage/BaseChapter/BaseMonsterGroup/BaseMap），由第六位合作者的 `tools/lua54vm.py` 执行导出（878 张表管线），我方按 228 需求取四表
- 附件：`tools/BaseStage.json`（4515 关）、`tools/BaseChapter.json`（589 章）、`tools/BaseMonsterGroup.json`（2721 组）、`tools/BaseMap.json`

## 一、数据核对（与私服实测口径一致）

| 核对项 | 数值 | 说明 |
| --- | --- | --- |
| BaseStage 总关数 | 4515 | 含剧情关/宝箱关（无怪物组） |
| 有怪物组的战斗关 | **3987** | 与私服 README「3987 关可动态生成」一致 |
| 可扫荡关（sweep_type≠0） | 683 | 扫荡收益与结算同一套 |
| BaseChapter 章数 | 589 | 含主线/活动/肉鸽等章节类型 |
| BaseMonsterGroup 组数 | 2721 | 1901 的 actorRight.monsterGroupId 来源 |
| next 链完整性 | 0 缺失 | 全部 next 指向存在的关 |
| 教程首关 50110101 | monster_group_list=null、type=3、cost=1:21000004:5 | 剧情引导关，无战斗；50110102 起有怪物组 50210101 |

## 二、BaseStage 字段语义（game.actor_stage）

| 字段 | 类型 | 语义 | 消费方 |
| --- | --- | --- | --- |
| id | int | 关卡 id（5011xxxx 主线段） | 全部 |
| name / name_detail / name_english / des | text-ref | `{"__fn__": ["T", <BaseWord_cn 文本id>, ...]}` —— **文本引用模式**，按 BaseWord_cn 查文案；`T` 为取文本函数 | 客户端渲染 |
| next | map | `{"1": <下一关id>}` —— 关卡推进链（结算后推进） | 1503 结算/章节推进 |
| chapter_id | int | 所属章节（50000101 起） | 1502 章节关卡 |
| chapter_type / type | int | 章节/关卡类型（1=主线） | 类型分发 |
| sweep_type | int | 0=不可扫荡，非 0=可扫荡（683 关） | 1509 扫荡 |
| cost | map | `{"1": "1:21000004:5"}` —— **体力消耗格式 `类型:道具id:数量`**（类型 1=体力） | 开战扣体力/扫荡收益 |
| monster_group_list | map | `{"1": 50210101}` —— **怪物组 id（1901 的 actorRight.monsterGroupId 直接来源）**；剧情/宝箱关为 null | 1901 战斗准备 |
| win_condition | string | 胜利条件（"1"） | 客户端判定 |
| first_reward | map | 首通奖励 `{"1": "1:21000001:200", ...}`（格式同 cost） | 1503 首通 |
| reward_show | map | 奖励展示（扫荡/关底） | UI |
| story_id | int | 关联剧情（10101） | 剧情触发 |
| type_show / settlement_no_show / no_battle_check | int/bool | UI 显示与结算控制 | 客户端 |

## 三、BaseChapter 字段语义（game.actor_chapter）

| 字段 | 语义 |
| --- | --- |
| id | 章节 id（50000101 起） |
| stages | `{"1": 50110101, ...}` —— **章节内关卡有序列表**（1502 按此下发） |
| pre / next | 章节链（0=首章） |
| open_condition | 解锁条件（"70020100:1"） |
| chapter_reward / chapter_reward_stage | 章节奖励与发放关卡 |

## 四、消费链路（上游接入点）

```
1502 GetChapterStageRsp      -> BaseChapter[chapterId].stages 按通关记录过滤 -> openStageIds
1901 PrepareBattleReq       -> BaseStage[stageId].monster_group_list[1] -> actorRight.monsterGroupId
                               （客户端按 BaseMonsterGroup 自建敌方单位——与 #42 文档一致）
1503 ChallengeStageReq(win)  -> BaseStage[stageId].first_reward 首通（firstPass 判定）
                               -> next[1] 推进 currentStage
1509 GetSweepStageReq       -> sweep_type≠0 且已通关 -> cost 体力换收益（与结算同套）
```

## 五、数据边界声明

1. 四表为固定版导出（lua54vm 管线），与私服实测口径一致（3987 战斗关/0 next 缺失）；上游如需增量更新可复用同一管线
2. `__fn__` 文本引用模式：`["T", 文本id, ...]` 第三参为序号（如 "01"），客户端按 BaseWord_cn 查文案——**离线实现无需解析文本**，直接透传引用即可
3. cost/first_reward 的 `类型:道具id:数量` 格式与抽卡 drop_pool 的 `道具id:权重` 不同，勿混用
4. BaseMap（271KB）为地图配置，228 主线战斗不直接消费，附带供扩展
5. 剧情关（monster_group_list=null）不进入战斗链路，next 链照常推进
