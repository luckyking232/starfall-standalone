# T17 剧情文本存量：对话全文、词表与剧情链

- 供数方：协议/数据组（Lenfoled）
- 对口：上游任务表 T17（剧情与回放）/ T24（事迹图鉴）——剧情文本存量交付，reference-only
- 依据：dec_cfg bundle 提取（lua54vm 管线）+ 剧情 fui.bytes 文本解码
- 附件：`tools/` 4 个文件

## 一、交付内容

| 文件 | 大小 | 内容 |
| --- | --- | --- |
| BasePlotWord_cn.lua.txt | 3.9 MB | **剧情对话全文**（`[编号] 文本` 格式，序章起：学员遇险/安妮斯……）——T17 剧情回放的核心文本 |
| BaseWord_cn.lua.txt | 4.9 MB | **全量词表**（游戏所有文案的 BaseWord_cn——配置表 `__fn__` 引用的 `["T", id]` 文本源） |
| BaseStorySimple.json | 5.0 MB | **剧情链图**（34,776 节点，id→type/remark/next 链）——剧情分支走向 |
| index.json | 15 KB | fui.bytes 文本索引（按窗口/系统分组的 UI 文本清单） |

## 二、使用说明

1. **对话文本**：BasePlotWord 按 `[编号]` 顺序排列，编号即剧情节点 id——按 BaseStorySimple.next 链推进剧情
2. **词表查询**：配置表文本引用 `{"__fn__": ["T", 80220001]}`——在 BaseWord_cn 里按编号查原文（BaseWord_cn 格式同 `[编号] 文本`）
3. **剧情链**：BaseStorySimple 的 next 字段定义分支走向（type 区分节点类型）

## 三、数据边界声明

1. 文本为提取解码产物（fui.bytes/lua 字节码→文本），非官方源文件
2. BaseWord_cn 含全部系统文案（含 UI/活动/商城等），大小 4.9MB——按需查询不必全量加载
3. 敏感词表（SensitiveWords 661KB）未随包——如需要单独提供
4. 与 T17 文档（story-projection.md）配套使用：协议面 + 文本面
