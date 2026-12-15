# 系统清单的依据、现状与未决项

整理于 2026-12-12。配套材料包括[可认领任务](development-tasks.md)、[验收流程](system-acceptance.md)和后续的 [T01 存档验证](profile-acceptance.md)。系统清单初次调查与后续功能改动的结果分开记录。

## 当前基线与支持范围

整理系统清单时核对的本地远端引用为 `test=f3b88f7b45ca3c5a4b677309c8b7b5b57cdb8a95`、`main=2bd43773d861f6c2d48d7545b77b3ceac48059a3`，二者树相同，资源 gitlink 为 `f96e28b37dc0c2bd95563bde4c46f1ef64e98db6`。当前构建从主仓库 `base/official-build23/` 读取原程序和底包重建信息，从固定子模块 `resources/game/` 读取原包资源和冻结输入，版本与迁移范围见[底包分仓验收](base-program-migration-acceptance.md)。

冻结原版为 `2.0.0(23)_A162.D415.O170.V6`，资源版本 `134405862109014364`。原底包 SHA-256 为 `ab9a6977a701aa6e7c4bef8777d47f0dde18910cfff21d8bc88c73908cdeb7ad`。本清单继续沿用完整包内资源与原客户端执行逻辑，独立应用名为“星落单机版”。

| 部分 | 当前可确认的能力 | 仍缺什么／不能推导什么 |
| --- | --- | --- |
| APK、资源与离线启动 | 目录化固定输入、准备／组合／重打包流程已接入；历史验收包含隔离 MuMu 断网首启与冷启 | 不能据此认定任何新玩法已接通；完整包构建不等于玩法可用 |
| 本地账号与导航 | UID10001、Lv3 跳教程起点；原主页、初始成员／详情、返回／主页／快捷菜单有设备证据 | 改名／资料编辑／完整设置、新手全流程与渐进解锁未完成 |
| 存档 | 各档独立的主档与备份、版本保护、迁移、事务及回执，见 [T01 接入说明](profile-transactions.md)和[多档管理](save-manager.md) | 后续玩法的界面同步及导入导出仍需各自接入 |
| 成员与属性 | [养成、换装和编队](member-systems.md)、[徽章](badges.md)、[刻印](seals.md)和[事迹图鉴](story.md)随档保存 | 正常招募、商店、材料来源及主线实战仍待联验 |
| 钱包与理性 | 已接入[扣发与增量、恢复、兑换和欧泊购买](wallet-energy.md) | 复杂礼包、战斗扣返、时段补给与商店仍待接入 |
| 原协议接线 | 已接入[成员与普通编队](members-teams.md)、[邮箱与离线兑换码](mail-notice.md) | 部分请求仍返回初始空数据，任务和招募等尚未完成 |
| 战斗与各场景 | 隔离档可进入主线备战。[探险队](guild.md)提供单机 NPC 与独立演练和会战适配 | 主线开战、结算、奖励和推进仍待接入。各模式设备范围单列 |

历史测试数量、APK 和设备范围见[原主页验收](standalone-home-acceptance.md)与[目录化接入验收](directory-base-acceptance.md)。当前准备与打包流程见[开发者手册](developer-guide.md)。

## 正式运行链和共享状态

正式链由[运行合同](../config/runtime-contract.json)和[生产组合器](../tools/compose_packed_runtime.py)确定：原入口／Unity／xasset → 原登录脚本槽中的本地加载器 → 包内 `standalone.lua` → `StandaloneJson + PackedStore + StandaloneBootstrap + local-seed`。

- [PackedStore](../runtime/PackedStore.lua)把 envelope `schema/revision/session/profile` 保存在 Unity persistentDataPath 的 `StarfallStandalone/profile.json` 与 `profile.backup.json`。
- [种子](../config/local-seed.json)保留 `profile.schema=1`。新档按 `BaseFixed[70010001]` 初始化 20 条物品和四名成员。`badges/teams/storyList` 初始为空，初始主线 50000101／50110101 开放但未通关。
- [Bootstrap](../runtime/StandaloneBootstrap.lua) 在登录时构造响应和角色投影。物品 `syncKey` 登录时为 1，增量推送使用原缓存键及本次提交修订号。原版物品缓存先接收新增、修改和删除，再接收购买或兑换响应。
- 角色等级、突破、技能、觉醒、衣装、关注、已读与编队随档保存。图鉴领奖和装备穿戴从提交后的存档生成，客户端收到变动成员和物品的增量信息。
- T01 在同一个 PackedStore 模块中串行提交，覆盖同步回调与重入。跨进程写入和突然断电后的持久性不在保证范围内。
- T01 在选择主档和备份前检查两份文件的版本。遇到更高版本时停止登录，保留原件。此前发布的旧 APK 没有这项保护。
- session 在原 UI 初始化成功前已递增；重试登录也可能递增，不能拿 session/revision 当业务成功次数或跨重启操作身份。

`runtime/entry.lua`、`StandaloneStore.lua`、旧 NativeActivity／Java／SQLite 文件桥，以及[早期运行页](runtime-home.md)正文属于历史路线。可以复用其中针对原消费者的断言，但生产状态与故障边界须按 PackedStore 重新验证。

| 权威事实 | 负责这类状态的任务 | 主要消费者／生产者 |
| --- | --- | --- |
| 身份／设置／账号等级经验 | T15；经验由 T09 等结算提出变更 | 主页、资料、门槛、图鉴展示 |
| 货币／物品／共同扣发 | T03；各来源提交获得／消耗意图 | 招募、成长、商店、奖励、体力及全部模式 |
| 角色持有／稳定身份与属性投影 | T05；成长 T10、徽章 T11、刻印 T12、图鉴 T24 提供增量事实 | 成员、详情、选择器、编队、实战、衣装 |
| 普通队伍／布阵 | T06；专用模式在自身域保留局内快照 | 主线、竞技、远征、肉鸽、会战等 |
| 对局与各模式进度 | T08 公共生命周期；T09／T13／T14／T27–T41 各自模式事实 | 奖励、任务、解锁、战报、日程 |
| 卡池／保底／历史 | T07 | 成员获得、图鉴、任务、招募 UI |
| 目标／已领／周期权益 | T20／T21／T23／T37 等各自领域 | 钱包／背包、红点、活动与日程 |
| 时间／期次定义 | T04 提供共同时间；各领域保存自己的周期状态 | 所有时效系统 |
| 存档提交／迁移／操作回执 | T01 | 所有写入；T02 负责提交后的原客户端同步 |

这是数据职责，不是人员分配。未来字段名仍需在首个相关 PR 中冻结；不要为了照抄表格另造第二份钱包／角色缓存。提议的业务事实发布与原 UI 事件保持在本地运行层，不需要引入远端消息服务。

## 当前消息覆盖核对

当前快照、派生数据和固定状态读取包括以下请求。

`EnterGameReq`、`GetActorInfoReq`、`GetItemsReq`、`GetAllCardsReq`、`GetAllBadgesReq`、`GetCardAllTeamReq`、`GetStoryListReq`、`GetSceneInfoReq`、`CheckFeatureOpenReq`、`HeartBeatReq`、`GetAllCardFashionReq`、`GetSelfDetailInfoReq`、`GetWorldBossAllInfoReq`。

其中 `GetWorldBossAllInfoReq` 返回无活动 `WBS_NONE`，`CheckFeatureOpenReq` 的开放集合为空，不能称完整场景或开关实现。

成员和编队通过 `GetCardClickedStoryEventsReq` 和 `GetStagePrepareInfoReq` 读取已读事件和主线站位。`SetCardFocusReq`、`ClickCardStoryEventReportReq`、`SetCardTeamReq`、`ChangeCardTeamNameReq`、`SaveStagePrepareInfoReq` 经当前会话提交。`ExitStagePrepareReq` 只清除本次备战上下文。

事迹从当前档读取 `GetAllFinishedPlotsReq` 和 `GetStoryMonsterListReq`。图鉴成长、领奖、音乐收藏、剧情回看，及与成员和徽章的联动，见[四项开发与验收记录](member-systems.md)。职介刻印的 `GetSealWearInfoReq` 返回四个职介的完整数据。以下 15 项仍为可路由的初始空读。

`GetGuideProgressReq`、`GetCommonTaskInfoReq`、`GetSupplyInfoReq`、`GetActivityAllReq`、`GetCarnivalInfoReq`、`GetPlantInfoReq`、`GetGachaInfoReq`、`GetGiftInfoReq`、`GetAgreementInfoReq`、`GetOperateRecordReq`、`GetFriendsReq`、`GetChannelNewestMessageReq`、`GetBattlePassInfoReq`、`PurchaseGetReq`、`GetTaskRefreshStampReq`。

`GetAllMailsReq` 按当前档返回未过期邮件。原登录与主页公告各有独立的 HTTP 入口，T19 在本地调用相应窗口和服务回调。固定 Proto 中没有 `GetAllNoticesReq` 请求／响应映射。`PrepareBattleReq` 和 `ChallengeStageReq` 已接入探险队演练与会战。`DoGachaReq`、主线开战和未知请求仍明确返回失败。

原消费者已有可接入的路径，例如：

- `ActorService` 的 `CardUpdateNotify → ActorData.UpdateCard → E_MSG_CARD_CHANGE／红点`；账号、物品也有各自全量／增量与广播。
- `LotteryService.DoGachaRsp` 更新抽卡模型并发出 UPDATE_GOLD，窗口消费者随后读取 ActorData 余额；它本身不把奖励卡装入 ActorData。提交后通知／响应必须按实际依赖排序，不能一律成功回包在先。
- `CardMgr` 的当前详情和列表／选择器要跟着新状态刷新。反复发一次全量读不自然证明删除收敛。
- `CardData.GetCardListByTeam` 的一条路径使用 `team.cardIds` 按配置 ID 查询，不能把所有模式统一假设为 `cardUid`。

这些是原消息与缓存行为的证据，不是本地写链已经接通的声明。

## 原版目录覆盖与同源检查

本地研究源目录为 `starfall-offline/outputs/game-source-134405`，包含 **14,560** 个 Lua 文件名：2,474 个非 `ByName` 文件、12,086 个 UI 自动绑定文件。它用于找入口与消费者，不是当前单机项目已实现的代码目录。

本轮用当前资源仓库的两个固定 bundle 做了全量 TextAsset 字节身份比对：

| 冻结输入 | Lua TextAsset 数 | SHA-256 |
| --- | --- | --- |
| `Bundles/a3823a6ad7a5012068c80df2e86ebe11.bundle` | 13,719 | `a3b913d4c0c4ebdfdd6e620da794d679c73ddf9b6cbdeeec85d39b7acb512b7a` |
| `Bundles/904ee34c766c4bfeb496b9ebe55a1571.bundle` | 881 | `5a0d472218c939ad3aae2b5698112a11ae0e614ec63ce00629a3db98db001aad` |

14,600 个 TextAsset 与旧 `game-code-134405` 原字节档对应：其中旧字节码把客户端头中的 Lua 版本处插入一个 `0x54`，**只归一化这一字节插入**后，14,600／14,600 逐字节相同；40 个原明文无需归一化。14,560 个解包源文件名全部在这两个冻结 bundle 中。没有用标准 opcode 转换后的宿主参考直接比较客户端 opcode。

这证明原始字节资料的同源与源文件名覆盖；不证明所有反编译文本语义完美。关键规则仍要回到固定原字节码／配置和消费者验证，也不证明服务端规则已经齐全。本轮未逐字阅读所有 UI 绑定、剧情分卷和自动生成行。

直接复核了入口、场景、Service／Data 与配置的系统目录，代表定位包括：

| 任务 | 原版证据入口（相对解包源目录） |
| --- | --- |
| T05–T12、T24、T25 | `ActorService.lua`、`ActorData.lua`、`CardData.lua`、`CardMgr.lua`、`CardService.lua`、`TeamService.lua`、`FormationService.lua`、`LotteryService.lua`、`BadgeService.lua`、`SealService.lua`、`StoryService.lua`、`MusicPlaybackService.lua`、`WatchWindow.lua` |
| T08、T09、T13、T14、T17 | `BattleService.lua`、`BattleMgr.lua`、`BattleData.lua`、`AdventureService.lua`、`PlotDungeonWindow.lua`、`PlotPlayService.lua`、`DailyMapWindow.lua`、`SweepService.lua`、`TowerWindow.lua` |
| T15、T16、T18–T23、T26、T43 | `PlayerWindow.lua`、`ActorInfoWindow.lua`、`SettingUtil.lua`、`GuideMgr.lua`、`ShopService.lua`、`MailService.lua`、`NoticeService.lua`、`DailyTaskService.lua`、`CarnivalService.lua`、`SignService.lua`、`ActivityReturnService.lua`、`EnergyService.lua`、`PassportService.lua`、`ScheduleWindow.lua`、`ReservationWindow.lua:37` |
| T27–T36 | `AbyssExploreService.lua`、`AbyssExploreEventHandler.lua`、`TideDungeonService.lua`、`FrostDungeonService.lua`、`ExpeditionService.lua`、`ExploreAFKService.lua`、`ExploreDungeonService.lua`、`RogueGameService.lua`、`TimeLimitedTowerService.lua`、`BossDungeonMgr.lua`、`RaidBossService.lua` |
| T37、T38 | `ActivityDungeonMgr.lua`、`ActivityDungeonService.lua`、`ActivityPlotService.lua`、`RaffleWindow.lua:173`、`Activity1_MiniGameService.lua` 至已发现的编号40家族；`Activity17MiniGame2MainWindow.lua:5`、`Activity17MiniGameChoice2Window.lua:96`、`MiniGameBattleMgr.lua:50`、`Activity17_MiniGameService.lua:31` |
| T39–T44 | `WorldBossService.lua`、`RankingWindow.lua:356`、`ArenaService.lua`、`GuildService.lua`、`GuildWarService.lua`、`GuildBossMainWindow.lua:13`、`FriendService.lua`、`ChatService.lua`、`RanklistService.lua`、`BiographyService.lua` |
| 全局查漏 | `HomeWindow.lua`、`CurrencyReturnWindow.lua`、`AdventureWindow.lua`、`AbyssExploreEventHandler.lua`、`ScheduleWindow.lua`、`LuaWinRegister.lua`、`BaseFeature.lua`、`GlobalConst.lua`、`Proto.lua`、各 `BaseActivity*` |

完整解包目录不是新协作者的构建前提。[资源准备器](../tools/prepare_resources.py)目前从固定输入生成 43 份宿主参考；它们是转换后的二进制 Lua，不能按普通文本阅读。需要新增原消费者／配置时，T00 在主仓库扩展受控提取或取证入口并锁定资源身份，让其他人从固定子模块可复现；不要求复制维护者旧 E 盘目录，也不把未审的旧服务端处理器搬成已完成系统。

## 可查漏的入口索引

[原版入口索引 CSV](planning/original-entry-index.csv)保存本轮抽取的名称、ID、门槛、别名、场景、请求及原文件行号，不含 Proto Schema 或整个原版源码。

- BaseFeature：281 行，其中带中文名 38、显式窗口 38、关卡门槛 9、事件门槛 5、Lv999 5、纯背景 40、仅 ID 97。上述是结构标签，不能相加当功能数。
- FEATURE_ENUM：251 条（247 个具名赋值、4 个裸 ID）；7 条枚举记录没有对应 BaseFeature 行，保留为待查差异。
- SCENE_TYPE：39 条，含哨兵与通用备战类型，不是 39 个独立玩法。
- 原请求：358 条编号记录、355 个唯一名字。`DbQueryCountReq`、`ActivateHandBookGrowReq`、`CheckItemEnoughReq` 各有同名异编号；按源码表登记保留，实际分发还要核对最终映射与消费者，不能按名字猜编号。
- 43 条功能没有名称／显式窗口／具名别名，已标 `entry_unknown`。这只是结构上无法指认，部分可能是占位／内部功能，不等于发现了 43 个缺失玩法。

此索引暂不声称完成了所有行的任务归属，也不覆盖 SDK／HTTP、动态调用和所有活动期次。T00 的后续要求是给每行补“任务／子项、结构项非玩家功能、已证实本版不可达、待证据”中的一种归类，并从原窗口／HTTP／活动配置反向补索引没有覆盖的入口。T37 再生成逐活动／逐游戏的子任务台账。**未知项显式保留，不能在统计时消失。**

查漏顺序：

1. 从主页／快捷菜单／冒险／深渊／日程／活动入口正向走到动作和结算。
2. 从配置／场景／原请求／服务反向查消费者与入口，确认是玩家功能、内部配置还是旧项。
3. 将每个有效子功能绑定 T 任务、E 子用例、G 门槛和本轮结果；未绑定的保持待取证。
4. 在新资源版本、活动扩张或完成阶段时重做差异检查；有入口而无用例、有奖励而无事务、有页面读写而无刷新／恢复检查，都不能关闭任务。

## 容易混淆的名字与范围

| 原名／代码 | 本次归类与证据 |
| --- | --- |
| 魔物抵御战 | 活动17第二小游戏，`gameId=70441022`；`BaseActivityStageGame.lua:836`、`BaseManorEvent.lua:794`、专用 BaseShoot 数据；T38 |
| 噩梦投影 / WorldBoss | 独立场景34，日奖／赛季伤害排行；`RankingWindow.lua:356` 对应中文词条；T39 |
| 幻象禁地 / RaidBoss | `BOSS_CHALLENGE` 场景，难度／轮次／伤害与奖励；T36 |
| GuildBoss | GuildWar 首领视图，读取同一 GuildWarData，不重复列第二套会战；T41 |
| 无底裂隙 vs 限时挑战塔 | 常驻层数与轮换期次两套状态；T14／T34 |
| 深渊先遣队 vs 山岭探索 | 前者派遣，后者资源挂机／挑战与刻印产出；T31／T32 |
| 守护田园 | 已发现活动素材关名，尚无独立通用“守护系统”入口证据；T37／T44 |
| 宿命与馈赠 / Biography | 有种植／任务／领奖代码，主入口 Lv999、还有条件侧入口；本版可达与排期待证；T44 |
| 主刻印增幅 / SEAL_EXPAND_AMPLIFY | 独立功能10214，Lv999；`BaseFeature.lua:447`、`SealWindow.lua:953`；T44，不能与已证主刻印强化／突破一起默认开放 |

有配置／窗口类／场景常量并不保证当期可达。未开放的光暗首领、山岭第三格、旧排行榜等需要证据或明确的范围决定。

## 实机录像如何使用

本地 `starfall-offline/resources/research-videos` 保留两投稿共 15 分 P，公开来源见[录像索引](research-videos.md)。原件继续不上传，不经代理重复下载或上传整段录像。

本轮核对了索引及既有成员／成长截图，没有完整重看全部录像，也没有声称完成同版全玩法实机对照。

| 资料 | 已能定位的内容 | 用法与限制 |
| --- | --- | --- |
| BV1fb421J7jG P04 04:52 / 04:56 / 05:04 / 17:05 | 成员立绘／网格、辉夜成长、卡莎普通详情的既有取证帧；本轮直接查看了网格与成长两帧 | 画面版本为 `0.3.0(6)_A51.D88.O52.V4`，适合布局与操作参考，数值／解锁不能直接替代冻结版规则 |
| 同投稿 P04／P06／P08／P09 | 标题分别提示抽卡、深渊、成长、动皮 | 用于后续找片段，标题不等于该玩法已完成取证，时间点待各任务补录 |
| BV1xi421h7xX 共3分P | 公测与直播素材索引 | 对照时记录具体 P、时间和能辨认的版本，不把不同时期素材混成同版完整流程 |
| 同冻结版既有截图与离线 APK 轨迹 | 成员、详情、公共导航，以及本地原主页验收 | 只支持对应入口与操作范围，不支持尚未实测玩法 |

证据优先看固定同版配置与原消费者，再用同版实际行为校准；旧版录像补视觉／动作参考。概率、长期掉落、保底继承、服务端排名、支付权益和原服活动排期不能由少数帧或单次抽卡推定。

## 初次整理任务清单的检查范围

- 已核对正式运行合同、种子、Bootstrap／PackedStore、现有测试范围、当前源码／资源引用；逐条查验可路由消息与拒绝边界。
- 已建立原版系统族目录、功能／枚举／场景／请求的结构化索引，核对原始字节资料同源，保留受限、结构项、重复编号和未知入口。
- 已编写任务依赖、子功能、完成门槛、跨系统用例与复核记录模板；负责人留空，自行认领。
- 本轮没有实现游戏功能，没有改资源 pin、存档种子、APK 或已有功能的完成状态；用户随后授权将任务清单同步到 GitHub Pages，发布后提供网页入口。没有请求真实游戏账户／支付／服务器，没有启动官方 App 或进行新的设备验证。

原始研究报告与身份检查 JSON 留在 `.local/system-roadmap/`。公开文档给出可复核的来源、固定输入和范围；设备原始日志、个人档案、私钥与录像原文件继续留本地。
