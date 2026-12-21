# 用真实编号查询剧情文本

[认领 #121](https://github.com/luckyking232/starfall-standalone/issues/121) · Lenfoled 提供文本清单和剧情表初稿。本文与[剧情回放协议](story-projection.md)配套。导出使用本仓库固定的 D415 资源，不读取账号、抓包或存档。

## 生成与检查

按[构建手册](build.md)准备资源子模块、Python 依赖和 Lua 5.4。在仓库根目录运行以下命令。

```sh
python -m tools.extract_story_text --write
python -m tools.extract_story_text --check
```

文件写入 `.local/story-text/`。两条命令都会核对固定包身份、行数、引用、原表缺口和[输出摘要](../tools/story_text_manifest.json)。第二条还会逐字节比较本地四个文件，不覆盖修改。完整正文和对话动作数据只在本地生成。

| 生成文件 | 行数 | 查询方式 |
| --- | ---: | --- |
| BasePlotWord_cn.lua.txt | 70,874 | 剧情词条，用 `T_S` 的参数查询。 |
| BaseWord_cn.lua.txt | 64,625 | 通用词条，用 `T` 的参数查询。保留 sub_name。 |
| BasePlotDialog.json | 48,176 | 对话配置，保留 talk_text、next_dialog 和原始演出字段。 |
| BaseStorySimple.json | 34,776 | 简单剧情，保留 next、option_next、条件和奖励。 |

## 两条查询路径

- **主线对白**。在 BasePlotDialog 中查 1010101001。它的 talk_text 调用 `T_S(10101010010)`，应查剧情词条 10101010010。下一句按 next_dialog 跳转。47,918 个带 talk_text 的节点全部能找到对应词条。
- **简单剧情**。在 BaseStorySimple 中查 77000101。它的 remark 调用 `T(86100101)`，应查通用词条 86100101。34,496 条 remark 都能对应到通用词条。280 个选择节点按原下标读取 option_next。77000104 的两个选项都跳到 77000105，仍要保留两个选项。

```sh
rg '^\[10101010010\] ' .local/story-text/BasePlotWord_cn.lua.txt
rg '^\[86100101\] ' .local/story-text/BaseWord_cn.lua.txt
```

词表每行用 `[原始ID]` 加一段 JSON 表示。换行符在 JSON 内转义，缺失字段保持缺失。剧情词条 24413010018、24413010019 没有 name。行号会随排序变化，不能用作节点 ID。

## 保留原表差异

- 113 个节点同时有 type 和 key_tag。例如 140000102 的 type 为 4，key_tag 为 1。两列分别导出。
- 77000102、77000103、77000105 的 next 分别指向 77000203、77000204、77000011。这三个目标在固定简单剧情表中缺失，查看链路时应在此停下。导出不会补写跳转。
- [投稿索引](../tools/story_source_inventory.json)保留 89 个源文件名、分组和投稿行数，其中 80 个以 `_fui.bytes` 结尾。索引记录投稿来源，已移除个人路径。该统计与原表记录数口径不同，也无法据此定位具体对话。

无资源时可用 `python -m pytest -q tests/test_story_text.py` 检查导出格式、选择项和缺失引用。以上是开发参考，未修改剧情播放、选择或领奖逻辑。
