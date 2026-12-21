# 日服残留日文本地化（中文词表覆盖）

日服客户端冻结的 CN 词表里，联动活动与联动角色的部分条目仍是日文。运行时在载入词表时对 `name` 字段做中文覆盖，不改词条 ID、存档、协议、`%s`/`%%` 占位符、换行与颜色标签，也不改动冻结资源包本身。

## 覆盖范围

- `BaseWord_cn`：517 条含假名的词条（452 条不同文本），包括联动角色名/简介、活动标题与梗概、语音、剧情对话、小游戏 UI。
- `BasePlotWord_cn`：804 条含假名的词条（535 条不同文本），主要是联动剧情台词与角色名。
- 覆盖数据在 `config/localization-zh.json`，每条保留原始日文（`source`）与中文（`zh`），按词条 ID 索引。
- `tools/build_localization.py` 从上述 JSON 生成 `runtime/StandaloneLocalization.lua`；`--check` 用于确认生成文件未过期。

## 实现

- `runtime/StandaloneLocalization.lua` 的 `install(trace)` 在 `Bootstrap.install` 开始时包装 `TableData.GetTable`。
- 包装器在 `BaseWord_cn` / `BasePlotWord_cn` 首次返回（或缓存清空后重新载入）时，把覆盖表中存在行的 `row.name` 写成中文；按表对象缓存已处理状态，后续 `T()` / `T_S()` / 直接读表都不再重复遍历。
- 只改已有行的 `name`：不新增词条，不改 `sub_name` 或其它字段，不改其它表；表与词条 ID 原样保留，因此存档、网络消息、原生 UI 绑定和旧档均不受影响。
- 启动日志会多出 `loc-install`，并各打印一次 `loc-table BaseWord_cn changed=<n>/517` 与 `loc-table BasePlotWord_cn changed=<n>/804`；若安装时 `TableData` 尚不可用会打印 `loc-install-skip`。

## 未覆盖（需单独确认）

- **美术烘焙文字**：卡池横幅/背景/标题贴图里的日文是图片像素的一部分（例如 `LotteryBg_501_1/2` 上的「エルフの王女」「シェラ」以及联动横幅上的美术字）。运行时词表覆盖无法改动；如需中文，只能重制贴图并重新打包对应资源 bundle。
- `BaseCvNameJp`（声优名表）：保留原样，不属残留日文文本。
- `BaseWord_jp` / `BasePlotWord_jp` 等日文语言变体：当前语言为 `cn`，不参与显示。

## 校验

```sh
python -m tools.build_localization --check
python -m pytest -q tests/test_localization.py
```

`tests/test_localization.py` 校验覆盖表完整性、无假名残留、占位符/换行保持，并运行 Lua 侧包装器单测（幂等、缓存清空后重新应用、不新增词条、不触碰其它表）；构建流程的定向回归见 `tests/test_packed_runtime.py`。