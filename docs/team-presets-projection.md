# T06 普通编队预设的协议与存档

普通预设用于按顺序筛选成员，主线备战另存阵位。下表按[固定资源版本](../config/runtime-contract.json) `134405862109014364` 的 `Proto.MsgIdByName`、`Proto.Schema` 和原版服务监听关系整理。存档规则见 [StandaloneTeams.lua](../runtime/StandaloneTeams.lua)。

## 普通预设

| 客户端请求 → 本地服务 | 请求字段 | 本地服务响应 → 客户端 | 响应字段 | 原版客户端服务 |
| --- | --- | --- | --- | --- |
| 1406 `GetCardAllTeamReq` | 无字段 | 101406 `GetCardAllTeamRsp` | `repeated CardTeamInfo teams = 1` | `ActorService` |
| 1407 `SetCardTeamReq` | `int32 teamId = 1`、`repeated int32 cardIds = 2`、`string name = 3` | 101407 `SetCardTeamRsp` | `CardTeamInfo teamInfo = 1` | `TeamService` |
| 1408 `ChangeCardTeamNameReq` | `int32 teamId = 1`、`string name = 2` | 101408 `ChangeCardTeamNameRsp` | `CardTeamInfo teamInfo = 1` | `TeamService` |

### CardTeamInfo 与当前存档

| 协议字段 | 存档含义 |
| --- | --- |
| `int64 uin = 1` | 当前账号的 `profile.actor.uin`，新建记录时从事务草稿的 `draft.actor.uin` 取值 |
| `int32 teamId = 2` | 页签编号 1–8，上限来自 `TeamData.maxTeamIndex` |
| `string name = 3` | 该页签的队名 |
| `repeated int32 cardIds = 4` | 本档持有的 `profile.cards[].cardId`（配置编号），保留顺序。每队最多 20 人，取自 `TeamData.GetTeamCardLimitNum()` 对应的 `BaseFixed[70010008]` |

`profile.teams` 是连续数组，按每条记录的 `teamId` 查找。1406 返回已保存的记录，空档返回空列表。例如空档先保存第 8 队，再给尚未保存的第 4 队改名，数组第 1 条的 `teamId` 为 8，第 2 条的 `teamId` 为 4 且 `cardIds` 为空。不能用数组下标推断页签。

- 1407 整体替换该队名称和成员。传空列表会清空成员并保留队伍记录。原版 `CardData.GetCardListByTeam` 对同一编号会重复返回成员，离线写入会拒绝同队重复、未持有或超限的列表。传入实例编号 `cardUid` 不会自动转换为 `cardId`。
- 1408 只改名称，保留原有成员和顺序。未保存的页签会创建空队。两种写入成功后都返回完整的 `teamInfo`。
- 两种写入都要求队名为非空、有效的 UTF-8 字符串，拒绝匹配 Lua 模式 `[%s%c]` 的字符。名称不能与其他页签重名，未保存的页签按默认名 `T(10043, index)` 比较。[StandaloneBootstrap.lua](../runtime/StandaloneBootstrap.lua) 通过当前档的 `context.session:transact` 提交，校验失败时保留原存档。

## 与主线备战的分工

| 原版客户端服务 | 请求 → 响应 | 用途 |
| --- | --- | --- |
| `FormationService` | 1902 `GetStagePrepareInfoReq` → 101902 `GetStagePrepareInfoRsp` | 读取备战，已有布阵时通过 `info` 返回 |
| `BattleService` | 1906 `SaveStagePrepareInfoReq` → 101906 `SaveStagePrepareInfoRsp` | 显式保存布阵，成功响应无字段 |
| `BattleService` | 1901 `PrepareBattleReq` → 101901 `PrepareBattleRsp` | 请求开战，独立于显式保存 |

主线使用 `prepareStoreSceneType = PREPARE_STORE_COMMON` 共享 `profile.commonFormation`。`cardUid2Pos` 按实例编号 `cardUid` 映射到格子，`burstOrderSetting[].cardList` 也使用实例编号，`leaderCardId` 仍用配置编号。普通预设的 `cardIds` 不含站位。

## 复验

[成员与普通编队](members-teams.md) 列出了资源准备、测试命令和设备验收范围。[存档测试](../tests/lua/members_teams_test.lua) 覆盖改名、清空、重复编号拒绝及切档。[原版服务测试](../tests/lua/runtime_test.lua) 的 `packed-roster` 和 `packed-roster-restart` 覆盖 8 队、每队 20 人的配置断言，以及预设和主线布阵的跨进程读回。
