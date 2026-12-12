# T01 共享存档接入说明

[认领记录 #24](https://github.com/luckyking232/starfall-standalone/issues/24) · [运行合同](../config/runtime-contract.json) · [验收用例 E00](system-acceptance.md#e00-底座原数据投影与故障恢复) · [本次验证](profile-acceptance.md)

所有影响进度的业务改动走 `store:transact`。调用者只在成功返回之后刷新页面。一个操作引起的消耗、获得、进度、限次与结果一起保存。T01 提供这项能力，现有主页仍然只读，具体玩法和 T02 的通知顺序需要另外接入。

## 一次提交

正式入口由 [组合器](../tools/compose_packed_runtime.py) 创建[存档管理器](save-manager.md)。登录选中一个档案后，[Bootstrap](../runtime/StandaloneBootstrap.lua) 使用对应的 [PackedStore](../runtime/PackedStore.lua)。新模块接收当前会话的 `store`，退出时释放引用，异步回调须检查会话是否仍然有效。不要缓存整份档案等待退出时写回，或从业务代码调用登录专用的 `save`。

下面使用隔离测试档。测试预先在 `profile.example` 放入 `stock = 10`、`level = 1`、`progress = 0`。这些字段不写入正式初始档。

```lua
local snapshot, failure = store:load()
if not snapshot then return nil, failure end

local key = "example:period-7:objective-42"
local request = {cost = 3}
local saved, reason = store:transact(snapshot.revision, key, request, function(draft)
  local state = draft.example
  if state.stock < request.cost then return nil, "INSUFFICIENT" end
  state.stock = state.stock - request.cost
  state.level = state.level + 1
  state.progress = state.progress + 1
  return {remaining = state.stock, level = state.level}
end)
if not saved then return nil, reason end
return saved.profile, saved.receipt.result, saved.replayed
```

首次成功后库存为 7、等级为 2、进度为 1。重送同一笔操作时回调不会再次运行。`saved.profile` 是当前存档，`saved.receipt.result` 是那次操作的结果。若期间已有别的成功操作，旧回执里的余额不能覆盖页面上的新余额。`saved.replayed` 为真时不要重复发送获得事件。

### 回调的约束

- 回调接收 `draft, allocate`，只能改这次读出的草稿。成功时返回 JSON 对象，无额外结果可返回 `{}`。拒绝时返回 `nil, "业务错误码"`。不要在回调里发通知、调用其他写入、等待异步结果或改变外部对象。事务只能回滚草稿。
- 需要实例编号时在回调内调用 `allocate()`。分配器从当前持有的最大 `cardUid` 和已存的最大分配值继续递增。失败不占号，删除旧实例也不能降低已提交的最大值。接入其他历史 UID 域前先登记该域已有编号和迁移规则。
- 随机结果要同业务改动一起写入回执。重试读原结果，不重新随机。回执只存本次结果所需的小对象，避免保存完整快照、个人资料或资源内容。
- 同一 Lua 模块同一时间只有一次存档操作。重入返回 `STORAGE_BUSY`。回调抛错或挂起返回 `OPERATION_FAILED`。不要用多个运行时或进程同时编辑一份存档。

## 操作身份与恢复

| 场景 | 用法 |
| --- | --- |
| 有稳定业务身份，例如某期某项领奖、同一场结算 | 用含业务域、期次和对象 ID 的稳定字符串键。首次提交后用相同键和相同参数重试 |
| 玩家主动发起一次可重复的新操作 | 传入 `nil` 作为键并提交当前修订号。成功后取得 `saved.receipt.key`，例如 `local:1` |
| 自动重送或明确重试已知操作 | 使用原键和原参数。已有回执时优先返回原结果与最新快照，即使传入旧修订号也不再扣发。相同键、不同参数返回 `OPERATION_CONFLICT` |
| 保存成功但页面未收到结果 | `store:receipt(key)` 查询指定结果。`store:receipt()` 只返回最近一笔自动编号的本地操作，显示前核对内容和业务类型。找不到时返回 `RECEIPT_NOT_FOUND` |
| 参数相同的又一次新点击 | 重新取得当前修订号，传 `nil` 新建动作。不能拿参数、登录次数或内存消息序号充当跨重启标识 |

`local:` 前缀留给存档模块。业务参数应包含动作类型、目标及决定结果的输入。未确认上次是否成功时，应先查看回执。最近一条回执本身不能证明它对应某次丢失的点击。如果没有可靠关联，要提供恢复查看入口，再由玩家决定是否发起新动作。不要把自动重发当作一次新点击。

## 文件、字段和升级

01 号档在 `Application.persistentDataPath/StarfallStandalone/` 下维护 `profile.json` 和 `profile.backup.json`。其他档各自保存在该目录的 `slots/<编号>/` 下。同目录的 `.pending` 只用于写入，冷启动不采用未提交的临时文件。

| 字段 | 归属与要求 |
| --- | --- |
| 外层 `schema / revision / session` | 格式版本为 1。修订号每次成功提交递增，会话号仅在 `beginSession` 递增。两者都是非负有符号 64 位整数 |
| `profile.schema / actor / settings` | 业务版本为 1。账号身份、等级、经验、创建时间和设置由登录及资料模块维护。已有身份不得用新档覆盖 |
| `cards / items / badges / teams / storyList / scenes` | 有序数组。成员、背包、徽章、编队、收藏与关卡分别维护各自领域。成员实例 UID 唯一，配置 ID 不能代替实例 UID |
| `profile._store` | 存档层保留字段，调用者拿到的业务档和回调草稿均不含它。版本为 1，含 `lastUid / lastAction / receipts`。每条回执含 `key / revision / params / result` |

使用 `json.array()` 创建空数组，`{}` 表示空对象。列表从 1 开始且连续。映射键用字符串，数字 ID 做键时先明确十进制表示。不要把整数转为浮点数。非法对象、非有限值、越界整数和稀疏的已标记数组不能提交。当前存储只检查已定义的公共字段，具体材料上限、次数或解锁条件仍由各业务回调验证。

旧版 v1 没有 `_store`。加载时只在内存初始化，已知四类空集合 `items / badges / teams / storyList` 允许从 `{}` 转为 `[]`，保留其他未知字段。第一次成功保存或进入会话时再发布升级结果。当前客户端可识别主档或备份中的更高版本并提示更新。已经安装的历史版本无法获得这项新保护，测试降级时应用隔离副本。

## 故障处理

| 情况 | 行为 |
| --- | --- |
| 主档和备份均不存在 | 管理器仅在玩家明确新建时初始化。浏览、登录和查询回执都不会建档。历史单档调用仍兼容原 `load` 行为 |
| 主档损坏或缺失，备份有效 | 读取备份，`recovered = true`。在第一次写入前显示两秒进度回退提示。提示期间取消登录保留两份原文件，恢复写入中断时保留可用备份 |
| 两份均不可用 | 停止登录，保留原件，返回 `STORAGE_INVALID_PROFILE` |
| 任一份的外层、业务或存档元数据版本更高 | 返回 `STORAGE_NEWER_VERSION`，不写回、不降级 |
| 文件读写错误或迁移失败 | 返回 `STORAGE_ERROR` 或 `STORAGE_MIGRATION_FAILED`，检查环境或修复迁移逻辑后再试 |
| 旧修订号发起新操作 | `REVISION_CONFLICT`。重读当前状态并重新判断资格，不能盲目覆盖 |
| 编号耗尽、非法请求、非法结果或非法草稿 | 分别返回 `COUNTER_EXHAUSTED`、`INVALID_OPERATION`、`INVALID_RESULT`、`INVALID_PROFILE`，不提交 |

先验证候选内容，再将有效旧主档轮换到备份，最后用同目录重命名发布新主档。主档发布前中断可能已更新备份，但不会把业务变更发布一半。旧备份只能恢复到当时已有的进度和回执。文件刷新和关闭不保证突然断电时存储介质已经写稳。

首版保留全部回执，读取和提交成本随档案增长。接入高频操作前应实测长档，按业务可重试期限设计归档策略。不要任意删除仍可重放的业务键。导入导出仍由 D06 单独讨论。

## 复测

```sh
python -m pytest -q tests/test_packed_store.py tests/test_packed_runtime.py
python -m tools.prepare_resources
python -m pytest -q tests/test_runtime.py -k "production_login or committed_profile"
```

第一组使用临时合成档。第二组需要主仓库和资源子模块的固定输入，运行正式组合入口和已有原读取消费者。发布候选另按[开发者手册](developer-guide.md)在隔离设备完成同签升级、断网冷启、界面和故障验证。
