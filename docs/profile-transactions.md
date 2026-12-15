# T01 共享存档与 T02 会话接入说明

[认领记录 #24](https://github.com/luckyking232/starfall-standalone/issues/24) · [运行合同](../config/runtime-contract.json) · [验收用例 E00](system-acceptance.md#e00-底座原数据投影与故障恢复) · [本次验证](profile-acceptance.md)

所有影响进度的业务改动都由 PackedStore 一次保存消耗、获得、进度、限次与结果。正式请求从 [T02 当前存档会话](https://github.com/luckyking232/starfall-standalone/issues/30) 调用 `context.session:transact`。调用者只在成功返回之后刷新页面。具体玩法、增量通知与红点由对应模块接入。

## 改名、切档与下一次请求

登录时选定存档，[存档管理器](../runtime/StandaloneSlots.lua) 在 `beginSession` 成功后创建一个会话。[Bootstrap](../runtime/StandaloneBootstrap.lua) 调用每个请求处理函数时传入 `request, context`。后者包含 `session`、消息序号 `sequence` 和重发标记 `resend`。历史文件桥不提供这个写入口。

- 当前档改名和业务提交共用同一修订号。不要在钱包、招募等模块里再保存登录时的修订号，也不要遇到冲突就改用磁盘上的最新版本重试。另一个存档即使有相同 UID 和会话号，也有独立的登录对象。
- `session:read()` 返回当前已提交的独立快照。改动返回的表不会写盘。检查余额、资格等业务前提时，在事务的 `draft` 上重新判断。只需版本号可调用 `session:revision()`。
- 处理函数成功时返回响应表，拒绝时返回 `nil, reason`。拒绝会结束等待并走错误回调。提交后下一个排队的请求按新版本重建读响应。已经打开的列表、顶栏等仍须按各自消费者的要求发送通知，不能用全量重读代替。
- 异步任务须捕获发起时的 `context.session`，延迟回调先检查 `session:isCurrent()`。退出、切档或重登会使旧对象失效，再读写会返回 `SESSION_CLOSED`。超时重发和延迟响应也要通过原会话检查。
- 只有当前登录会话同时匹配会话号、修订号及有效主档，才允许提交或回放。出现 `REVISION_CONFLICT` 时停止操作，重新进入存档。需要从备份恢复时由登录流程提示。原有离线工具仍可按 T01 的显式版本接口访问 PackedStore。

## 一次提交

正式入口由 [组合器](../tools/compose_packed_runtime.py) 创建[存档管理器](save-manager.md)。每份存档使用对应的 [PackedStore](../runtime/PackedStore.lua)。不要缓存整份档案等待退出时写回，或从业务代码调用登录专用的 `save`。

下面使用隔离测试档。测试预先在 `profile.example` 放入 `stock = 10`、`level = 1`、`progress = 0`。这些字段不写入正式初始档。

```lua
local key = "example:period-7:objective-42"
local request = {cost = 3}
local saved, reason = context.session:transact(key, request, function(draft)
  local state = draft.example
  if state.stock < request.cost then return nil, "INSUFFICIENT" end
  state.stock = state.stock - request.cost
  state.level = state.level + 1
  state.progress = state.progress + 1
  return {remaining = state.stock, level = state.level}
end)
if not saved then return nil, reason end
return {remaining = saved.profile.example.stock, level = saved.profile.example.level}
```

首次成功后库存为 7、等级为 2、进度为 1。重送同一笔操作时回调不会再次运行。`saved.profile` 是当前存档，`saved.receipt.result` 是那次操作的结果。若期间已有别的成功操作，旧回执里的余额不能覆盖页面上的新余额。`saved.replayed` 为真时不要重复发送获得事件。

### 回调的约束

- 回调接收 `draft, allocate`，只能改这次读出的草稿。成功时返回 JSON 对象，无额外结果可返回 `{}`。拒绝时返回 `nil, "业务错误码"`。不要在回调里发通知、调用其他写入、等待异步结果或改变外部对象。事务只能回滚草稿。
- 通过 `Bootstrap.bind` 的 `write(name, apply, after, project)` 注册时，`apply` 收到草稿、请求、会话、编号分配器和本次时间。可选的 `project(result, profile, request, shared, saved)` 在成功或重送时把回执转为原响应，例如恢复数值键或读取最新角色。此时事务已提交，投影不得再次扣发，也不能依赖在这一步回滚。原响应分发完成后才调用 `after(profile, request, saved)`。
- 需要实例编号时在回调内调用 `allocate()`。分配器从现有 `cardUid`、`itemUid`、`badgeUid` 和已存分配值的最大值继续递增。旧档先按原有成员规则验证，再在内存中预留物品和徽章编号，下一次成功写入时保存新上界。失败不占号，删除旧实例也不能降低已提交的最大值。详见[钱包和理性接入](wallet-energy.md)与[徽章实例](badges.md)。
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
| `profile.seals` | 以职介编号为键的可选对象，记录已装配的刻印与主刻印成长。穿脱、合成与打磨的背包变化及业务回执一起提交。见[职介刻印](seals.md) |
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
python -m pytest -q tests/test_runtime.py -k "production_login or committed_profile or packed_session or packed_save_selection"
```

第一组使用临时合成档。第二组需要主仓库和资源子模块的固定输入，运行正式组合入口和已有原读取消费者。发布候选另按[开发者手册](developer-guide.md)在隔离设备完成同签升级、断网冷启、界面和故障验证。

## T02 会话子项验收记录

2026-12-13，基于 `test 3678f20`，固定资源 `ef06c70`，存档格式不变。

- 宿主测试在当前档改名后提交一次隔离的场景变更，再读取此前已排队的 `GetSceneInfoReq`。原 `AdventureData` 读到新值。拒绝时只调用错误回调，等待队列清空，存档原字节不变。测试写入只加在临时组合物中。
- 另一个用例保留原 `MsgWaiter` 的超时回调，在切档后重新调用。新档没有登记该请求，先前排队的响应也没有送达。回执重放、过期修订、同版本备份及写盘故障另用真实 PackedStore 验证。
- 正式候选在隔离 MuMu Android 15 断网同签升级。登录 01 档，主页改名让修订号从 4 变为 5，会话号保持 2。除名称和修订号外数据相同。取消第二次改名后文件不变。切换到 02 档查看成员列表并返回，01 档未变。
- 强停后断网冷启，停在选档页时五档的十份主备文件逐字节不变。重进 01 档保留新名称，成员页只有初始角色。正式包 SHA-256 为 `3d0b9c5008080fce7399e383ab5dfe1bb5e5ebfa28c9c9a21c59441bb7f1856b`。正式范围不含抽卡、钱包业务或完整通知同步。

### 供钱包和招募分支联调

把业务处理函数注册到 `buildReplies`，统一从 `project` 装配依赖。处理函数的第二个参数是 `context`。把原先的 `store:transact(revision, key, params, apply)` 改为 `context.session:transact(key, params, apply)`，去掉模块自己的版本变量。保留各业务的回执键和错误码映射。已有工厂需要闭包时，在 `project` 中捕获本次登录的 `menu.slots.session`，定时通知也检查该对象是否仍有效。

在另一个本地测试包中接入 [#28 的 d1ca68a](https://github.com/luckyking232/starfall-standalone/pull/28/commits/d1ca68abf82680bba264ea9615717e61fb1bfe8c)，让招募提交和延迟刷新使用上述会话，保留该提交的抽取逻辑。隔离 MuMu 断网实测，03 号测试档有 1 张券和 1 条记录。主页将 `RenameQA` 改为 `RenameQA2` 后直接单抽，点 SKIP 得到「慈悲者」。会话号保持 3，修订号从 8 经 9 到 10，记录增至 2 条。强停重进后名称与记录保留，其他四档未变。余额仍为 1 张券，扣费需另行修正。该结果仅适用于本地适配后的组合。
