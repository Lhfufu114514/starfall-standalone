# D415 常驻塔「无底裂隙」配置投影与接入点

[T14 常驻塔](development-tasks.md) 对应 `SCENE_TYPE.CLIMB_TOWER`（2）与客户端
`TowerWindow` / `TowerListWindow` / `TowerRewardWindow`。本文固定 D415 的
`BaseTowerMap` 快照（本次新增导出），并核对既有的 `BaseChapter`、`BaseStage`、
`BaseMonsterGroup`、`BaseMap` 中属于常驻塔的行。这里只查表与源码调用点，尚未接入
存档、扣费或发奖；验收仍按 T14 的 E07 做真机流程。

## 复核和重新导出

按[构建手册](build.md)准备 Python 依赖、Lua 5.4 和仓库锁定的 `resources/game`。

```sh
python -m tools.extract_mainline_config --tower --check
python -m pytest -q tests/test_tower_config.py
```

[导出器](../tools/extract_mainline_config.py) 新增 `--tower` 选择器，只读取
`BaseTowerMap` 一张表，使用与主线快照相同的 `TableData.GetTable` / `GetConfig`
枚举和 `serialize` 字节格式；不带选择器时仍导出主线四表，`--badges` 的行为不变。
需要重新生成时运行 `python -m tools.extract_mainline_config --tower --write`，
产物是 [BaseTowerMap.json](../tools/BaseTowerMap.json)。
[测试](../tests/test_tower_config.py)只依赖已提交快照，不联网也不启动模拟器。

## 全表与常驻塔范围

| 固定配置 | 行数 | 核对结果 |
| --- | ---: | --- |
| [BaseTowerMap](../tools/BaseTowerMap.json) | 8 | `70072001`–`70072008`，`sort` 1–8；每层 5 章，合起来正好列出 40 章 |
| BaseChapter `type = 2` 的行 | 40 | `50000201`–`50000240`，每章 5 关；`stages` 与 BaseStage 互查一致 |
| BaseStage `chapter_type = 2` 的行 | 200 | `50120101`–`50124005`，全部是 `type = 1` 的战斗关卡 |
| BaseMonsterGroup / BaseMap | — | 200 关引用的怪物组与地图均可在既有快照中查到 |

`BaseTowerMap` 的 8 层按 `sort` 排 1–8，`next` 指向下一层（`70072001` → `70072002`
→ … → `70072008`），除第一层外有 `pre`。每层 `chapter_id` 是 5 个章节 ID 的列表
（例如 `70072001` 为 `50000201`–`50000205`），第 N 层的章节区间连续。
章节的 `pre` / `next` 也按 ID 连成 40 章的一条链（`50000201.pre = 0`、
`50000240.next = 0`）。关卡 `50120101` 起，第 n 章的关卡号为
`50120000 + n * 100 + 1` 到 `+5`。

## 层、章、关字段

| 字段 | 取值与使用边界 |
| --- | --- |
| `BaseTowerMap.chapter_id` | 5 个章节 ID，从 1 开始的 Lua 列表；客户端 `TowerWindow` 用它读这层的 5 个章节按钮、`TowerListWindow` 用它算当前层 |
| `BaseTowerMap.sort` / `next` / `pre` | 层的展示顺序和上下层链接；`70072008` 没有 `next`，`70072001` 没有 `pre` |
| 层的文本 | `name` = T(80256001–80256008)，`name1` = T(802561xx)，`name_english` = T(802570xx)，`des` = T(802580xx)；`icon` = `Tower:LayersTips_001`–`008` |
| `BaseChapter.type = 2` 与 `stages` | 40 章各列 5 个关卡，共 200 个互不重复的关卡；与 `BaseStage.chapter_type = 2` 的集合完全一致 |
| `BaseChapter.open_condition` | 40 章都带 `70020100:<等级>`（`CONDITION_ENUM.LV`）；除首章外 39 章还用 `|` 追加 `70020200:<上一章最后一关>`（`CONDITION_ENUM.STAGE`）。等级序列为 `7, 8, 10, 12, … 36, 37, … 60`（前段偶数步进、36 之后连续）。`TowerWindow.GetOpenConditionLv` 只拆 `70020100` 与角色等级比较；等级与关卡门槛都要服务端自己校验 |
| `BaseChapter.chapter_reward` | 40 章完全相同：`1:21000001:600`（欧泊）、`1:21000003:10000`（金币）、`1:21010001:5000`（映像符石）。是章奖励的字符串列表，不是发放记录 |
| `BaseChapter.chapter_reward_stage` / `pre` / `next` | 每章的 `chapter_reward_stage` 等于本章最大关卡号（第 5 关，如 `50120105`）；`pre` / `next` 与 ID 顺序一致。`rate_name` = T(80250001–80250040)；`icon` 是层图标 `Tower:LayersDot_001`–`008`（每层 5 章共用） |
| `BaseStage.type` / `chapter_type` | 200 关全为 `type = 1`（战斗）、`chapter_type = 2`；`win_condition = "1"`；`challenge_num = 1`、`challenge_reset = 0`、`sweep_type = 0` 全一致 |
| `BaseStage.cost` / `drop_reward` | **200 关都没有这两个字段**。没有 `cost` 不能推出「免费」或「零体力」，只是这份固定表没有给出消耗；实际扣不扣、扣什么、通不通要由服务端/协议决定，别从字段缺失自行设定 |
| `BaseStage.next` / `pre` | `next` 有 160 条（每章前 4 关），缺的是每章第 5 关（`50120105`…`50124005`）；`next` 逐关指向同章下一关，无错链。`pre` 有 198 条，**缺 `50120101` 与 `50122101`**（第 21 章第一关没有 `pre`），属配置缺省，不能因此认定该关不开放或可以跳过前面的章 |
| `BaseStage.monster_group_list` / `map_id` | 每关一个怪物组（如 `50220101`）与一个地图 ID（如 `10502`），均在既有快照中查到；每关 `buff_list` 恰有一项（如 `50120101` 的 `46101101`） |
| `BaseStage.first_reward` | 8 种取值，每种覆盖 5 章（25 关）。四件物品：`21000001` 欧泊 120、`21000005` 10、`21010001` 映像符石（首 5 章 1000，之后每 5 章 +200，直到 2400）、`21000003` 金币（首 5 章 1500，之后每 5 章 +300，直到 3600）。首通与普通掉落不能混为一谈 |
| `BaseStage.reward_show` | 每关相同 3 项，如 `1:1:21000001:1` 是四段串；只是展示配置，不能当发奖依据 |
| 关卡文本 | `name` = T(80220001, "01"…)（带两位序号参数）；`name_Headline` = T(80251001…) 与章名同词条；`name_detail` = T(80254001…)；`name_english` = T(80255001…)；`name_subtitle` 嵌 `T(80220020, T(80220019), "01")`；`des` = T(80220001)（200 关相同）；`name` 的两位参数是关内序号 `"01"`–`"05"`；`icon` 每层共用一个 `Tower:LayersSign_001`–`008` |

## 客户端读取路径与协议对照

| 请求 → 应答 | 字段与接入点 |
| --- | --- |
| 1501 → 101501 `GetSceneInfoReq` / `GetSceneInfoRsp` | `sceneTypes` 里包含 `CLIMB_TOWER = 2`；应答的 `SceneInfo` 取 `currentChapter`、`currentStage`、`rewardedChapter`、`totalPassed` 等。客户端 `AdventureData.SaveSceneData` 按 `sceneType` 缓存 |
| 1502 → 101502 `GetChapterStageReq` / `GetChapterStageRsp` | `TowerWindow.GetChaptersInfo` 把该层 5 个 `chapter_id` 传进 `chapterIds`；应答 `sceneChapters` 每项是 `SceneChapter`（`chapterId`、`stages`、`stageOpenProgress`），`stages` 经 `ChallengeTableKey` 变成 `stageId` 索引的 `StageInfo` |
| 1506 → 101506 `FetchSceneChapterRewardReq` / `FetchSceneChapterRewardRsp` | 客户端点章奖励按钮发 `{chapterId, sceneType}`；应答 `rewardedChapter` 与 `rewards`（`ItemTuple` 列表），客户端 `SaveRewardedChapter` 并弹 `GetItemTips.Show(msg.rewards)` |
| 1503 → 101503 `ChallengeStageReq` / `ChallengeStageRsp` | 关卡开打用 `stageId` + `sceneType = 2`，带 `win`、`battleData`、`abort`、`costTime` 等；应答 `info`（`StageInfo`）、`currentChapter`、`firstPass`、`FirstItemDrops` / `itemDrops` 等。属于战斗侧 T08，本文没有实现 |
| 1508 → 101508 `FetchSceneStageRewardReq` / `FetchSceneStageRewardRsp` | 请求 `stageId` / `stageIdLst`；应答 `rewards` 与 `rewardedStages`。与章奖励是两套记录 |
| 1509 → 101509 `SweepStageReq` / `SweepStageRsp` | 请求只有 `stageId`。常驻塔 200 关 `sweep_type = 0`，客户端 `AdventureData.StageCanSweep` 也要求 `sweep_type == 1` 且 `IsStagePassed`，塔关不满足 |
| 1507 → 101507、1505 → 101505、1515 → 101515 | `GetOpenStagesReq`（`stageIds`）、`GetChallengeRecordReq`、`GetSceneRankReq` 等；塔没有单独协议名，均走通用 `SCENE_TYPE` 字段 |

相关枚举与错误码（`Proto.Schema`）：`SCENE_TYPE.CLIMB_TOWER = 2`；错误码
`RC_SCENE_CHAPTER_NOT_OPEN = 1400`、`RC_SCENE_PRE_NOT_PASS = 1401`、
`RC_SCENE_CHALLENGE_COUNT_MAX = 1403`、`RC_SCENE_NOT_UNLOCKED = 1404`、
`RC_SCENE_NOT_OPEN = 1405`、`RC_SCENE_CHAPTER_REWARD_FETCHED = 1408`、
`RC_SCENE_NOT_PASS_CHAPTER = 1409`、`RC_SCENE_CUR_STAGE_NOT_OPEN = 1410`、
`RC_SCENE_STAGE_REWARD_FETCHED = 1411`、`RC_SCENE_NOT_PASS_STAGE = 1412`。
`ItemTuple` 是 `tupleType`、`itemId`、`count`、`uid` 四个字段。

## 客户端流程摘录（反编译 Lua，用于找接入点）

- `TowerListWindow`：按 `BaseTowerMap.sort` 列出层；用当前章的 `currentChapter`
  找到所在层，往后最多展示 4 层，不足 3 层时补未来层占位；点已解锁层打开
  `TowerWindow`，锁层 / 未来层给文本提示；条件不足时 `open_condition` 的 LV
  与角色等级比较后用 `T(933, …)` 提示。
- `TowerWindow`：`OnInit(mapId)` 读 `BaseTowerMap`，`GetChaptersInfo` 调
  `AdventureService.GetChapterStageReq(chapter_id, cb)` 并刷新。5 个章节按钮按
  `chapter_id[i]` 与 `sceneInfo.currentChapter` 比较分成已过 / 当前 / 未到；
  当前章里 `stageId < currentStage` 的关看已通过，等于 `currentStage` 的看当前，
  其余锁定。锁关点击提示，已过关不能重复打，当前关打开 `DungeonInfoWindow`。
  它把 `PlayerPrefsUtil.SetInt(TOWER_CHAPTER_OPEN, sceneInfo.currentChapter)` 记到本地。
  章奖励红点：`rewardedChapter` → `AdventureMgr.GetTowerNextChapterId`
  （在 `BaseChapter.type == CLIMB_TOWER` 里找第一个比传入章大的 ID）→ 取
  `chapter_reward_stage`，与 `currentStage` 比较决定是否可领。
- `TowerRewardWindow`：读 `BaseChapter.rate_name` 与 `chapter_reward`；
  `FetchSceneChapterRewardReq(chapterId, chapterData.type, cb)` 成功后刷新
  `TowerRewardWindow.Init()` 并更新冒险红点。
- `AdventureData.IsStagePassed(stageId)` 只特判 `MAIN_LINE` 与每日 / Boss 类型
  （`GetStageDataType` 不包含 `CLIMB_TOWER`），爬塔关卡不会走通用「已通关」判定；
  塔的进度应读 `SceneInfo.currentChapter` / `currentStage` 或 `SceneChapter.stages`。
  `AdventureData.GetSceneData(SCENE_TYPE.CLIMB_TOWER)` 是窗口取状态的入口。

## 对 T14 的边界与待办

- 这份投影是「把固定表摊开 + 标出客户端调用点」，**没有**写常驻塔的存档 schema、
  扣费、通关结算、章奖励发奖或与限时塔（T34）的隔离；那些要等实现时一起定。
- 存档至少需要 `sceneType = 2` 的 `SceneInfo`：`currentChapter`、`currentStage`、
  `rewardedChapter`，以及章奖励领取记录；不能与 T34 限时塔共用同一份进度；
  `ChallengeStage` 的每次通关记录另放。
- `50122101` 的 `pre` 缺失、塔关无 `cost` 字段是两份需要在实现前确认的数据边界；
  不要从「没有字段」或「没有 pre」推断开放规则。
- 200 关都是战斗关，当前 standalone 的战斗与通关结算（T08）尚未做完；这里只
  做了数据准备，不能当作可玩验收。
