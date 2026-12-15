# D415 战斗应答的宿主示例

[示例](../tools/battle_replies.lua)在宿主上演示普通主线和金币试炼的开局、结算与重送。它不在 [packed 运行清单](../config/runtime-contract.json) 中，不改 APK、存档、进度或钱包。这里只检查应答数据和局内身份，无法据此判断玩家已解锁关卡或真实通关。

## 复跑

在仓库根目录运行以下命令，环境准备见[开发者手册](developer-guide.md)。

```sh
python -m pytest -q -rs tests/test_battle_replies.py
```

- `isolated` 用小型配置和属性替身，缺少固定资源时仍可运行。
- `original` 需要先用 `python -m tools.prepare_resources` 准备 `.local/reference`。缺少原协议时 pytest 明确跳过此项。[Lua 用例](../tests/lua/battle_replies_test.lua)加载 D415 的 `Protoc`、`Proto.Schema`、`TableData` 和 `CardData`，通过仓库的[宿主二进制编解码器](../tests/lua/music_host_pb.lua)分别往返两组请求与应答。这里未运行设备原生 pb 模块或 Unity 战斗。

## 开局和结算

按用例初始化原表、枚举、属性工具和 `config/local-seed.json` 后，每个宿主会话建立一次应答表。

```lua
local battle = require("tools.battle_replies")
local replies = battle.buildReplies(profile)
local card = profile.cards[1]
local start = assert(replies.PrepareBattleReq({
  stageId=50110102, sceneType=1, prepareStoreSceneType=10000,
  cardUid2Pos={[card.cardUid]=303}, leaderCardId=card.cardId,
}, {sequence=1}))
local init = start.initData
local finish = assert(replies.ChallengeStageReq({
  seqId=init.seqId, stageId=init.stageId, sceneType=init.sceneType, win=false,
}, {sequence=2}))
```

**1901 → 101901**　`PrepareBattleReq` 没有 `seqId`。示例在成功开局时分配会话内递增的战斗编号。按 `BaseStage.chapter_type` 核对场景，读取 `map_id`、单一 `monster_group_list` 和可选的 `limit_frame`。下表的阵位按 `BaseMap.role_site` 和 `role_site_type` 核对。

| 场景 | 关卡 | 地图 | 怪物组 | 回归使用的初始成员与格子 |
|---|---|---|---|---|
| 主线 1 | 50110102 | 10402 | 50210101 | 10000101 在 303 |
| 金币试炼 11 | 50130105 | 10807 | 50230405 | 10000104 在 101，10000101 在 603，后者为队长 |

- `prepareStoreSceneType` 缺省或为零时按普通阵容 10000 处理。在临时表上调用 [StandaloneTeams.formation](../runtime/StandaloneTeams.lua)，校验成员归属、人数、格子、队长和总攻顺序。地图 10402 没有 603 格，不能沿用试炼阵位。
- `actorLeft.uin` 和单位 `uin` 来自 `profile.actor.uin`。只为上阵成员生成 `actorLeft.unitList`，配置编号写入 `BattleUnitInit.id`。[StandaloneGrowth.card](../runtime/StandaloneGrowth.lua) 按存档与原表还原等级、突破、觉醒、衣装、技能和徽章，实际生命取战斗属性的 `MAX_HP`。图鉴、藏品和刻印随账号投影传入。
- 按格子升序给单位分配从 1000001 起的临时 `uid`，同步转换 `burstOrderSetting[].cardList`。请求和存档仍用原 `cardUid`。队长沿用请求的 `leaderCardId`，与排序无关。
- D415 将 `randomSeeds` 声明为可重复整数，未在协议中指定长度。旧示例列出的 12 个值和资料提及的 50 个值均不能证明固定长度或上限。这里沿用 [StandaloneGuildBattle](../runtime/StandaloneGuildBattle.lua) 的本地算法，按战斗编号生成 4096 个值。协议存在 `PrepareBattleRsp.initMd5`，示例留空。

**1503 → 101503**　仅当前一局的 `seqId`、`stageId`、`sceneType` 全部匹配才能结算。未开局、已被新开局替代、错号或已结算均返回 `nil, reason`。成功时一次调用直接返回 `ChallengeStageRsp` 表并关闭该局。示例采信上报的胜负，`abort=true` 优先按失败处理。三个掉落列表都为空，不采信传入奖励，不写首通、不推送物品。

`context.sequence` 是请求编号。相同消息名、编号和载荷重送会返回原成功应答，不重新开局或结算。相同编号换载荷会被拒绝。另用请求编号重复结算也会被拒绝。省略编号时每次视为新请求。回执和当前局只保存在实例内，换档、重建实例或重启后失效。

## 与现有分发的关系

[StandaloneBootstrap](../runtime/StandaloneBootstrap.lua) 的 `project` 按快照重建读取应答，再由 `Bootstrap.bind` 绑定模块。`localSend` 调用一次处理器，先编码应答体，再封装 `Msg`。现有 [StandaloneGuildBattle](../runtime/StandaloneGuildBattle.lua) 已处理会战 32 和演练 51–54。宿主已有应答表时，可调用 `battle.bind(replies, profile)`，非目标场景会原样转交原处理器，包含上下文和全部返回值。

正式接入还需用当前档位的 [会话事务与持久回执](profile-transactions.md) 管理战斗编号和未结算状态，核对解锁、消耗与实际战斗结果，并联验进度、奖励、重启恢复和设备流程。把此示例直接放入 `project` 会在版本变化时丢失局内状态。
