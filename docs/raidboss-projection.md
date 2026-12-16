# D415 幻象禁地 RaidBoss 配置投影与接入点

[T36 幻象禁地](development-tasks.md) 对应 `SCENE_TYPE.BOSS_CHALLENGE`（7）与客户端
`RaidBossWindow` / `RaidBossQuickBattleWindow` / `RaidBossGiveUpWindow` /
`RaidBossActionRecordWindow` / `RaidBossPlayerRankWindow` / `RaidBossRewardShowWindow` /
`RaidBossRankChangeWindow` / `RaidBossQuickRewardWindow`，以及 `RaidBossService` /
`RaidBossData` / `RaidBossMgr`。原版入口为 feature 10307（`ADVENTURE_RAID`，等级门槛 20，
见 `docs/planning/original-entry-index.csv`）。本文固定 D415 的 `BaseRaidBossReward`
快照（本次新增导出），核对既有的 `BaseChapter` / `BaseStage` / `BaseMonsterGroup` /
`BaseMap` 中属于 BOSS 挑战的行，并给出协议对照。这里只查表与源码调用点，尚未接入存档、
扣费、发奖或战斗结算；验收仍按 T36 的 E14/E17 做真机流程。

## 复核和重新导出

按[构建手册](build.md)准备 Python 依赖、Lua 5.4 和仓库锁定的 `resources/game`。

```sh
python -m tools.extract_mainline_config --raidboss --check
python -m pytest -q tests/test_raidboss_config.py
```

[导出器](../tools/extract_mainline_config.py) 新增 `--raidboss` 选择器（与导出器的
其余快照选择器互斥），只读取 `BaseRaidBossReward` 一张表，使用与主线快照相同的
`TableData.GetTable` / `GetConfig` 枚举和 `serialize` 字节格式。需要重新生成时运行
`python -m tools.extract_mainline_config --raidboss --write`，产物是
[BaseRaidBossReward.json](../tools/BaseRaidBossReward.json)。
[测试](../tests/test_raidboss_config.py)只依赖已提交快照，不联网也不启动模拟器。

## 奖励表 BaseRaidBossReward（396 行）

| 字段 | 取值与使用边界 |
| --- | --- |
| `id` | `2402{期 01–66}{档 1–6}`，按期跨步编号（`24020101`…`24026606`），不是连续区间 |
| `phase` | 1–66，每期固定 6 档；与 `GetBossInfoRsp.phase`（发奖周期）的映射不在表里，实现期由 `season`/`phase` 决定 |
| `rank_type` / `rank_high` / `rank_low` | 每期前两档是 `rank_type=1` 绝对排名（1–5、6–50）；后四档是 `rank_type=2` 万分比段位（`rank_high` 全为 0，`rank_low` = 1000/3000/5000/10000，即 `rankRatio` 的 10%/30%/50%/100%），`rank_text` 为 "5"/"50"/"10"/"30"/"50"/"100" |
| `reward` | 字符串列表 `"1:itemId:count"`。名次档与 10%/30% 档（每期 4 行）是 3 件：期代币 `21181001`–`21181015` 之一 + 欧泊 `21000001` + 金币 `21000003`；50%/100% 两档（每期 2 行）只有欧泊 + 金币，无代币 |

15 种期代币在 66 期中循环复用，不是一期一套；单期用哪几个代币由行内 `reward` 直接给出，
不要按期号推算。榜单结算属于 T39/D03 之外的常规领奖（`2007`），但「按什么排名给哪一档」
在单机需要单独定规则（见文末边界）。

## 章节与关卡（复用主线四表）

| 固定配置 | 行数 | 核对结果 |
| --- | ---: | --- |
| BaseChapter `type = 7` 的行 | 66 | `50003001`–`50003066`；字段只有 `id` / `pre` / `next` / `open_condition` / `show_type` / `stages` / `type`，没有名称与图标字段 |
| BaseStage `chapter_type = 7` 的行 | 594 | `50170011`–`50170669`，全部 `type = 1` 战斗关 |

- 章节链：`pre` / `next` 按 ID 顺序成链（`50003001.pre = 0`，`50003066.next = 0`）。
  当前章节由服务端 `GetBossInfoRsp.curChapter` 决定，客户端不做本地推导。
- `show_type` 1–5 分布 15/15/14/13/9：客户端 `RaidBossConfig`（纯客户端显示表，
  非 Base 配置）按 `show_type` 选 5 套 Boss 形象与特效资源。
- `open_condition` 全部是 `70020100:1`（等级条件 1）：它不是真实门槛，入口受
  feature 10307 的 20 级限制控制；服务端自行校验时不要把等级 1 当作开放条件。
- 关卡链只在章内：每章 `stages` 9 关按 `difficulty_level` 1–9 排列，第 1 关无 `pre`、
  第 9 关无 `next`，链不跨章。
- 难度 9（最高难）：`limit_frame = 5400` 且无 `first_reward`；难度 1–8 为
  `limit_frame = 3600`，`first_reward` = `21000402`×5（难度 1–6）或 ×10（难度 7–8）
  + 欧泊 `21000001`×50。
- `rounds` ∈ 1–3（分布 {1:18, 2:45, 3:531}），是 BOSS 战的轮次/波数，
  客户端 `RaidBossMgr.GetCurLevelRounds` 直接读它。
- 全部 594 关共享：`challenge_num = -1`、`challenge_reset = 0`、`sweep_type = 0`、
  `win_condition = "1"`、`map_id = 10710`；没有 `cost` / `drop_reward` 字段。
  与主线投影相同的告诫：无 `cost` 不能推出「免费」，消耗规则由协议与实现决定。
- 挑战次数不在配置表里：难度 1–8 用 `fighterCount`（普通挑战次数）、难度 9 用
  `challengeCount`（高难挑战次数），客户端 `GetRemainingChallenges(IsHardestLevel)`
  二选一，数值完全由 `GetBossInfoRsp` 下发；`sweep_type = 0` 也意味着不走 `1509`
  通用扫荡，快战走自己的 `2005`。
- 引用完整性：每关 `monster_group_list` 恰一项，共 72 个不同组
  （`50281001`–`50281089`），均可在既有 `BaseMonsterGroup` 快照中查到；
  地图 `10710` 在 `BaseMap` 快照中。

## 协议对照

| 请求 → 应答 | 字段与接入点 |
| --- | --- |
| 2001 → 102001 `GetBossInfoReq` / `GetBossInfoRsp` | 应答带 `season`、`endStamp`、`nextStartStamp`、`fighterCount`、`challengeCount`、`highScore`、`curChapter`、`curStage`、`bossHpMax`、`bossHpCur`、`rank`、`rankRatio`、`challenge`（`BossChallengeRecord` 列表）、`isStart`、`rewardStages`、`highScoreDiff`、`phase`。窗口打开与战斗完成都会重发；`RaidBossData.SetRaidBossData` 落地 |
| 2002 → 102002 `GetBossTopRankReq{index}` / `GetBossTopRankRsp` | 应答 `rank`、`rankRatio`、`rankList`（`BossRankActorInfo` 列表）、`index`、`rankCount`。排行榜按 10 条一页请求（`RaidBossMgr.RequireRankInfo` 缓冲去重） |
| 2003 → 102003 `GetBossRankActorRecordReq{uin}` / `GetBossRankActorRecordRsp` | 应答 `uin` + `challenges`；打开 `RaidBossActionRecordWindow` 展示该玩家各轮记录 |
| 2004 → 102004 `GiveupBossChallengeReq{stage}` / `GiveupBossChallengeRsp` | 有挑战记录时先弹 `RaidBossGiveUpWindow` 确认；成功后重发 2001 |
| 2005 → 102005 `QuickBossChallengeReq{stage, count}` / `QuickBossChallengeRsp{rewards}` | **数据缺口**：proto 快照与 `docs/message_map.csv` 均无这对消息的定义，字段号未知。请求语义来自 `RaidBossService.SweepReq` 的赋值（`stage` = 关卡、`count` = 次数，上限为当前剩余挑战次数）；应答 `rewards`（`DropTuple` 列表）打开 `RaidBossQuickRewardWindow`。实现前需要抓包或按服务端约定补定义，不能按字段名猜号 |
| 2006 → 102006 `StartBossChallengeReq` / `StartBossChallengeRsp` | 空消息；客户端把本地 `isStart` 置真表示挑战进行中 |
| 2007 → 102007 `RewardBossChallengeReq{stage}` / `RewardBossChallengeRsp` | 应答 `rewards`（`DropTuple` 列表）与更新后的 `rewardStages`；客户端 `GetItemTips.Show` 弹奖励 |
| 推送 416 `BossChallengeHighScoreNotify` | `curRank`、`curRankRatio`、`upRank`、`highScore`、`highScoreDiff`；`RaidBossData.SetRankUpdateInfo` 缓存，供结算后的排名变化提示 |

`BossChallengeRecord` 是 `{score, cardList(cardId → showId 的 map)}`：当期每一轮挑战
的积分与参战角色；`RaidBossMgr.IsCardUsed` 用它限制同一角色在当期重复参战。
`DropTuple` = `ItemTuple` + `changeItem` + `isNew`。

## 战斗入口与模拟

- `RaidBossMgr.PrepareEnterBattle(stageId, simulate)`：
  `FormationService.GetStagePrepareInfoReq(sceneType = BOSS_CHALLENGE, stageId)` →
  `FormationMgr.OpenFormationWindow` → 通用战斗链（T08 的范围，本文未实现）。
- `simulate` 来自 `RaidBossWindow` 的 `TestBattleBtn.selected`（「模拟」勾选）。
  模拟对局不发真实奖励、不计真实成绩的单机规则是 T36 的待定项，不能默认模拟等同实战。
- `limit_frame`（3600/5400 秒）对应枚举注释「boss战斗关卡通关剩余时长」，是关卡内
  的倒计时上限。

## 客户端流程摘录（反编译 Lua，用于找接入点）

- 窗口打开、战斗完成、放弃、快战后都重发 `GetBossInfoReq` 刷新；
  `RaidBossMgr.IsInProgress` 判定 `endStamp < now < nextStartStamp` 为休赛期，
  用 `T(20331)` 提示下期开始剩余时间。
- 关卡列表来自 `curChapter` 的 `BaseChapter.stages`；已过 / 当前 / 未到由
  `curStage` 与 `GetLatestLevelIndex` 决定，BOSS 血条读 `bossHpCur` / `bossHpMax`。
- 快捷挑战：`RaidBossQuickBattleWindow` 在 1–剩余次数 里选 `count`，发 `2005`。
- 领奖与红点：`rewardStages` 记录已领关卡；`GetRewardReq(stage)` 发 `2007`。
- 赛季切换记录：客户端用 `PLAYER_PREF_ENUM.RAID_BOSS_SEASON_RECORD` 在本地记上一次
  见过的 `season`。

## 与相近系统的区分

| 名字 | 区别 |
| --- | --- |
| 领主巢穴（T35） | `SCENE_TYPE` 的 `BOSS_WATER`/`BOSS_FIRE`/`BOSS_WOOD`/`BOSS_LIGHT`/`BOSS_DARK`（41–45），不是本场景 |
| 噩梦投影 WorldBoss（T39） | `WORLD_BOSS_*` 3001+，独立场景与赛季排行 |
| 魔物抵御战（T38） | 活动 17 的小游戏（`gameId=70441022`），与 BOSS 挑战无关 |

## 对 T36 的边界与待办

- 这份投影只做「把固定表摊开 + 标出客户端调用点」，**没有**写存档 schema、扣费、
  通关结算、期次结算或发奖；那些在实现期一起定。
- 排行榜（2002/2003、`rank` / `rankRatio` / `rankCount`、416 推送）在单机没有真实
  对手，离线替代规则属 D03，本投影不定规则、不伪造他人记录。
- 2005/102005 的消息定义缺口见协议对照表；实现前必须补证据。
- `season` / `phase` → 章节（66 章）与奖励期（66 期）的映射、休赛与期切换结算，
  实现期定；本表不发奖，也不能当作已经可玩。
