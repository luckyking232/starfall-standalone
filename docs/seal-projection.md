# T12 职介刻印：协议字段事实与配置对接

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 T12（职介刻印/源工程「印章」）——协议字段 + 配置数据，reference-only
- 依据：PR-1 协议 schema（2401-2405 全协议）+ 固定版配置表导出（lua54vm 管线）
- 附件：`tools/` 6 张刻印配置表 JSON

## 一、协议面（2401-2405，5 条消息）

| 消息号 | 名称 | 请求 | 响应 |
| --- | --- | --- | --- |
| 2401 / 102401 | GetSealWearInfoReq / Rsp | 空包 | `repeated SealWearInfo wearInfos(1)` |
| 2402 / 102402 | WearSealReq / Rsp | `job(1)`, `sealIds(2)[]` | `SealWearInfo wearInfo(1)` |
| 2403 / 102403 | TakeoffSealReq / Rsp | `job(1)`, `sealId(2)`（0=全取） | `SealWearInfo wearInfo(1)` |
| 2404 / 102404 | CompositeSealReq / Rsp | `sealId(1)`, `count(2)`, `useLucky(3)` | 合成结果 |
| 2405 / 102405 | SealBigLevelupReq / Rsp | `job(1)`, `toLevel(2)` | `SealWearInfo info(1)` |

SealWearInfo（刻印佩戴状态）：

| 字段 | 语义 |
| --- | --- |
| uin | 账号 |
| job | 职业类型 |
| sealIds | 已佩戴的印章 id 列表 |
| bigSealLevel | 大印章等级 |
| bigSealQuality | 大印章突破等级 |
| bigSealAddUpLevel | 大印章增幅等级 |

## 二、配置表语义（6 表）

| 表 | 行数 | 语义 |
| --- | --- | --- |
| BaseSeal | 120 | 印章本体（21171xxx）：job（职业限制）、attr_type、level、value（属性 `类型:id:值`）、cost（升级消耗）、cost_seal（合成消耗印章数）、pro（概率万分比）、next_seal_id（升级链） |
| BaseSealJob | 4 | 职业定义（21170xxx）：job、holes（孔位数 1/2/3）、seal_big_id（大印章 id） |
| BaseSealOnHookLevel | 25 | 挂机等级（21000030001）：next_exp |
| BaseSealBigLevelUp | — | 大印章升级（175KB，最大表） |
| BaseSealBigQualityUp | 36 | 大印章突破：add_attr、cost（货币+材料）、level_max |
| BaseSealBigAddUp | — | 大印章增幅 |

## 三、消费链路（离线投影建议）

```
2401 GetSealWearInfo  -> 按 job 下发 SealWearInfo（佩戴印章 + 大印章三等级）
2402 WearSeal(job, sealIds) -> 校验 sealIds 属于该职业孔位
       -> SealWearInfo 更新（sealIds + 大印章等级联动）
2403 TakeoffSeal(job, sealId) -> 取下（0=全取）-> SealWearInfo 更新
2404 CompositeSeal(sealId, count, useLucky) -> 消耗 count 枚印章合成
       -> BaseSeal[sealId].cost_seal 校验 + pro 概率判定（幸运符保底）
2405 SealBigLevelup(job, toLevel) -> BaseSealBigLevelUp[seal_big_id][toLevel].cost 扣
       -> bigSealLevel/Quality/AddUpLevel 更新
```

要点：
1. **职业孔位限制**：BaseSealJob.holes 定义每职业孔位数（1/2/3），佩戴 sealIds 不得超孔位
2. **大印章三等级**：bigSealLevel（升级）/ bigSealQuality（突破）/ bigSealAddUpLevel（增幅）——独立成长线
3. **合成概率**：BaseSeal.pro 万分比概率，useLucky 幸运符保底
4. **升级链**：BaseSeal.next_seal_id 指向下一级印章 id
5. 第六位成员参考实现（seal_hook.py + equipment.py）可交叉核对

## 四、数据边界声明

1. 6 表为固定版导出；`类型:id:值` 格式与主线/养成一致
2. BaseSealBigLevelUp（175KB）未逐一展开字段，按 SealWearInfo 协议结构处理
3. 挂机收益（BaseSealOnHookLevel）属独立域，与佩戴/合成分离
4. 刻印与徽章（1701-1710）是两套系统——刻印按职业孔位、徽章按角色穿戴，勿混用
5. 第六位成员标注「源工程俗称印章」——T12 职介刻印 = 印章系统
