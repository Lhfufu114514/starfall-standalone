# 星落单 APK 施工状态

## 2026-12-15 · T19 邮件、公告与兑换码

[Issue #45](https://github.com/luckyking232/starfall-standalone/issues/45) 和 [PR #47](https://github.com/luckyking232/starfall-standalone/pull/47) 接入分档邮箱与本地兑换，登录和主页公告沿用原窗口。[复测步骤及设备记录](docs/mail-notice.md)说明本地规则、事务边界和实际入口。

- 断网实测单领、全领合并、已读和删除、附件红点、选中信件自然过期、三种兑换码、个人资料页即时刷新、切档和重启。样例邮件只存在于隔离档。正式新档仍是 3 级和空邮箱。
- Windows 全量通过 529 项和 55 个子测试，两个符号链接用例在 WSL 通过。固定包内 7523 个 bundle，运行脚本 289817 字节，偏移 128。开发签名 APK 共 4195028124 字节，SHA-256 为 `45aac2c3f4a4b1bc38b96313ee8daea860a874ccfebd8a9785ad0fc5ba2b622d`。16 KiB 对齐及 v1、v2、v3 验签通过。

## 2026-12-15 · 普通编队、剧情回看和音频补验

- [成员 #37](https://github.com/luckyking232/starfall-standalone/issues/37) 补齐[普通编队与成员详情联验](docs/member-systems.md#普通编队与成员详情联验)。菲尼斯换装后外观同步，穿戴徽章后攻击 309 → 363，图鉴激活后为 365，冷启后两页均为 365。组合测试增加了第 8 队在换装、图鉴激活和重启后的读取。
- [事迹 #40](https://github.com/luckyking232/starfall-standalone/issues/40) 已核对[断网设备的剧情、CG 与音乐](docs/story.md#断网设备补验)。剧情回看前后存档完全一致，切歌与复播已核对进程音频。原有 24 份档案的 48 个主备文件全部未变。保留 3 级正式新档，未更换 APK。
- Lenfoled 的 [普通预设文档](docs/team-presets-projection.md)、[招募配置核对](docs/gacha-config-verification.md)和[战斗应答示例](docs/battle-apk-integration.md)已分别随 #50、#44、#42 合入 `test`。后两项提供固定配置和宿主验证，实际抽取与主线战斗仍按原任务跟进。

## 2026-12-15 · T12 职介刻印与同批领奖合并

[#48](https://github.com/luckyking232/starfall-standalone/issues/48) 与 [#40](https://github.com/luckyking232/starfall-standalone/issues/40) 追加到 [PR #46](https://github.com/luckyking232/starfall-standalone/pull/46)。固定资源、正式 3 级新档未改变。见[刻印与实测记录](docs/seals.md)和[同批奖励](docs/wallet-energy.md#同批奖励的显示)。

- 断网实测四名成员的图鉴奖励下发一行欧泊 ×80，余额 1500 → 1580，四条领取标记都保留。未改原弹窗。独立实例和限时物品仍分别下发。
- 专用 40 级档在成员页验证同职介共享、换装和卸下、主刻印 14 → 15 → 打磨 → 16、批量普通与幸运合成、三孔冷启保留。两名异刃角色的攻击同时提升 60，坚甲未变。重启后 90 秒演练成绩 41009。此前 23 档的 46 个主备文件散列未变。
- Windows 全量通过 520 项、55 个子测试，两个符号链接用例在 WSL 通过。开发 APK 大小 4195011740 字节，SHA-256 为 `b35dbdf657d2ae9969b9c369aedac0e5b60113e5da3f6c51a6b1c4be020eb465`。v1/v2/v3 验签、16 KiB 对齐、设备运行代码与本地组合输出一致性均通过。普通产出、商店和增幅的边界见 T32、T18、T44。

## 2026-12-15 · 成员养成、徽章、探险队与事迹

本批跟踪 [#37](https://github.com/luckyking232/starfall-standalone/issues/37)、[#38](https://github.com/luckyking232/starfall-standalone/issues/38)、[#39](https://github.com/luckyking232/starfall-standalone/issues/39) 和 [#40](https://github.com/luckyking232/starfall-standalone/issues/40)。从 `test 888fc62` 开始，已同步至 `c70ff68`。固定资源版本仍为 `ef06c70`。入口与证据见[四项开发与验收记录](docs/member-systems.md)。

- 正式种子保持 3 级。探险队 12 级、徽章 15 级，使用独立开发档验收。测试档、设备日志和 APK 均留在本机。
- 成员养成、图鉴成长、穿戴与钱包使用当前存档。徽章按配置权重抽取，默认按加成方式和目标属性排除主副同词条。推定和修改位置见[徽章规则](docs/badges.md)。
- [探险队](docs/guild.md) 的队员与组织均标明本地模拟。演练和会战单独接入，主线战斗与账号自然升级尚待实现。主线剧情回看、图鉴、收藏和播放列表的来源边界见[事迹](docs/story.md)。
- 全量 Windows 507 项和 55 个子测试通过，两个符号链接用例在 WSL 补验通过。最终开发 APK 已通过 16 KiB 对齐、v1/v2/v3 验签和包内运行代码比对。SHA-256 为 `1262927e86d59523a26ae3b783633f848e8d42114a95672535f5313d7a273a11`。
- MuMu Android 15 断网实测升级、技能、觉醒、切换已持有衣装、穿戴、强化到 12 级、重构预览中断和确认、图鉴奖励与成长、曲目切换与收藏、NPC 入队签到和两次 90 秒演练。22 个已有档位的 44 个主备文件散列未变。会战处于休战期，战斗结算与补偿用宿主场景验证。

## 2026-12-15 · T04 共享日历与理性购买日界

[#35](https://github.com/luckyking232/starfall-standalone/issues/35) 与 [PR #36](https://github.com/luckyking232/starfall-standalone/pull/36) 接入登录、计时和普通写入的共享日历。每次请求在处理时取一次时间，交给业务和钱包。旧档的已记录购买日作为日历迁移下限。详见[调用约定与复测](docs/wallet-energy.md)。

- Windows 全量 490 项和 55 个子测试通过，两个符号链接用例在 WSL 通过。宿主复测跨日购买、周月边界、旧档回拨和重送。
- MuMu Android 15 断网实测旧档迁移、按第二档价格购买和强停重进。精确跨过 05:00 的瞬间仅在宿主模拟。

## 2026-12-14 · T03 钱包、T04 本地时钟与 T22 理性

[认领 #27](https://github.com/luckyking232/starfall-standalone/issues/27) 与 [PR #32](https://github.com/luckyking232/starfall-standalone/pull/32) 在 `test a856cb5` 上集成，固定资源为 `ef06c70`。新档按原版配置初始化四名成员和 20 项物品。旧档保留成员和余额，兼容物品编号高于旧卡牌计数器的情况。详见[统一扣发接入、整包散列与验收记录](docs/wallet-energy.md)。

- 消耗、自然恢复、用药和购买都通过 Wallet.apply。宿主覆盖 1,400 组库存组合、跨进程回执、两笔动作争用、发布中断和原版服务的通知顺序。Windows 全量 487 项和 55 个子测试通过，两个符号链接用例在 WSL 补验通过。
- MuMu Android 15 断网升级。最终包在改名的隔离档上登录恢复、用药、连续两次购买，强停重进后仍为 281/90 理性、860 欧泊和剩余 6 次。升级前 20 份存档的 40 个主备文件哈希保持不变。
- 购买日界沿用本地 UTC+8 每日 05:00。其他系统各自核实。完整背包使用与出售、招募资产、战斗和扫荡扣返、商店及时段补给待各自接入验收。

## 2026-12-14 · T05 成员与 T06 普通编队

[认领 #33](https://github.com/luckyking232/starfall-standalone/issues/33) 从 `test ab8d51f` 开发，资源仍为 `ef06c70`。沿用原版列表、编辑器及关卡备战，按当前存档会话保存成员关注、已读、普通队伍和主线显式布阵。详见[字段、验收条件与结果](docs/members-teams.md)。

- 宿主验证原版消费者的跨进程恢复，覆盖重复请求、非法队伍及阵位拒绝。Windows 全量 480 项和 55 个子测试通过，两个符号链接用例在 WSL 补验通过。
- 正式包在 MuMu Android 15 断网同签升级，实点改名、关注、故事、两队保存、重名拒绝、清空、强停重进及切档。已通过 1-6 的独立验证档在 1-8 实点新建预设筛选、拖放和返回。保留原版 1-6 门槛。
- 单独拖动再返回不会提交主线站位。开战、结算、正常招募来源及各特殊阵容仍待联验。

## 2026-12-13 · T02 当前会话与请求同步子项

从 `test 3678f20` 创建 `feature/t02-slot-session`，[认领 #30](https://github.com/luckyking232/starfall-standalone/issues/30)。固定资源仍为 `ef06c70`。请求使用 `context.session`，当前档改名与业务提交共享修订号。切档或重登使旧对象、延迟响应与超时回调失效。下一次请求在执行时检查版本并重建读响应。见[接入与验收记录](docs/profile-transactions.md)。

- Windows 全量通过 476 项及 55 个子测试。两个符号链接用例在 WSL 补验通过。正式包已在隔离 MuMu Android 15 断网同签升级，实点改名、取消、切档、成员页往返、强停与重进。选档前五档共十份主备文件未改变。
- 另用 #28 的 `d1ca68a` 本地适配会话，改名后不重登即可完成单抽并在重启后读回。测试证据在 `.local/t02/device`。此组合仍未扣券。正式分支未引入抽卡逻辑或钱包，业务通知、增量同步与红点仍待各自接入。

以下为上一阶段记录。

最后更新于 2026-12-12。功能分支 `feature/t01-profile-transactions` 从 `test c6261fe` 开发，[认领记录 #24](https://github.com/luckyking232/starfall-standalone/issues/24) 与 [PR #25](https://github.com/luckyking232/starfall-standalone/pull/25) 关联。资源引用仍为 `ef06c70`。本次在 T01 提交 `c45508f` 上继续接入 D06 多档管理，合入情况以 GitHub PR 为准。

## D06 登录选档与本机存档管理

- 用户已确认多档管理。原档使用 01 号，后续各档独立维护主档、备份、操作回执和编号。选档列表不创建账号。支持新建、重命名、切换、退出、移入回收站、恢复和确认后永久删除。
- 正式组合器加入 `StandaloneSlots`、`StandaloneSaveMenu` 和 `StandaloneSaveView`，使用包内已有 FairyGUI 环境。先读[存档管理](docs/save-manager.md)和[事务接入](docs/profile-transactions.md)。不能用共享的 10001 账号 UID 判断当前存档。
- Windows 全量通过 470 项和 55 个子测试，两个符号链接用例在 WSL 补验通过。
- 完整候选 `dist/starfall-standalone-saves-v3.apk` 已在隔离 MuMu Android 15 同签升级。断网实点新建、改名、主页切档、成员页往返、退出、回收与恢复、分页、永久删除和退出游戏。强停冷启后四档可见，选档前六份文件未改写。01 的原业务数据保持一致。设备记录在 `.local/slots/v3/device`。
- 独立复核发现故障档可能令当前会话退出、渲染失败可能残留遮罩，两项已修复并复测。导入导出、管理员发放及后续玩法仍未接入。

以下 T01 单档记录属于多档功能接入之前的基线。

## T01 单档事务、操作回执与版本保护

- 正式入口继续使用 PackedStore。高版本主档或备份均阻止写回。旧档首次成功提交时补齐存档元数据。备份恢复在首次写入前提示，取消保留两份原字节。
- 业务改动由 `store:transact` 提交，`store:receipt` 可查指定操作或最新本地动作。详细接口、动作身份和错误处理见[接入说明](docs/profile-transactions.md)。
- Windows 全套 460 项通过、55 个子测试通过。两个符号链接用例在 WSL 补验通过。独立复核发现的高版本内容解析、路径别名重入和恢复提示时序问题均已修正并复验。
- 完整候选 `dist/starfall-standalone-t01-storage.apk` 与旧版同签。设备和产物范围见[验收记录](docs/profile-acceptance.md)，本机证据在 `.local/t01/device/release`。初版提示裁剪，保留在本机作对照。
- 仍无实际玩法写请求。下一步由 T02 接入提交后的刷新和通知，再接入实际资产和玩法。D06 的本机多档进展见上文。长期分支按现有 PR 流程处理。

以下为前序交付的历史记录。

## 底包程序分仓迁移（已完成）

- 用户已批准内容分界及实现／验收／发布。设计docs/superpowers/specs/2026-12-12-base-program-migration-design.md，计划docs/superpowers/plans/2026-12-12-base-program-migration.md；feature为refactor/base-program-in-main。
- 主base/official-build23已保存850原文件／210027675B（847 APK非assets、2metadata、原manifest，6DEX/38libs），最大33048952B；全部复制及目标逐SHA通过后才逐项移除资源侧对应文件。资源保留apk/assets418项、展开bundles12868项及冻结7529项，共20815／4141645155B。
- 原manifest保持8777034B/SHA34ead815…，schema3 inventory SHA8d54314f…只列资源侧并锁定主manifest。双根按apk/assets/和bundles/唯一归属，无存在性回退；旧schema1/2兼容。prepare缓存、参考及packed/compose/site输出保护两侧和当前检出固定根，发布前复查。
- 主/base/** binary -filter，850个暂存Git blob逐SHA与原清单及工作树一致；7个CRLF文本保持。并集21665逻辑输入身份不变，资源assets/bundles/frozen子树不变，冻结树28e5940。资源旧历史仍为新main祖先；源旧main/test已bundle备份。
- codec Windows受控95pass/0skip，修复前全套412pass/2符号链接权限skip/55subtests。独立发现替代资源根遗漏本检出资源保护，以14新用例RED后修复，相关两模块95pass/1签名夹具deselected；各任务与全分支独立评审Approved。普通沙箱Lua WinError623原命令受控通过，未改Lua规避。
- 真实空缓存prepare312.64s、43参考；官方APK1703386193B/SHAab9a…且204块逐字节同，v1/v2/v3通过；新完整unsigned4194644518B/SHA3adafd68…，签名4194765980B/SHA0e499ae3…，各501块与旧产物逐字节一致，16KB对齐/v123/runtime29928B/byte128通过。未重做MuMu；原同字节候选的历史设备证据保留。详细.local/base-repository-migration/build-validation.json。
- 资源PR1 Squash→test2246b0f、PR2 Merge→main ef06c70aa3fcdee9d0e84160a9c706f00664e723；主gitlink固定此公开pin，新资源tree98b8c41与已验候选相同。资源无托管测试工作流，文件／子树证据与源码CI分报。源码c435a0522e288778492f59cb5a9cfb50936f6465已公开上传，匿名两仓refs核对通过。
- 全新隔离E:/FallStar/starfall-base-split-validation/main检出c435a05/ef06c70，资源浅历史1条、无alternates、全新venv/pip check、默认prepare43参考／默认完整packed及runtime通过，官方和unsigned同SHA；最终426pass/2 Windows符号链接权限skip/55subtests。固定标签base-split-baseline-2026-12-12→141663592df2853000135aa2246d59332ef52fd5已公开且匿名核验；后续回执仅文档／网页／STATE，不改程序、输入或运行逻辑。
- 源码PR20 Squash→test2d2ca015b1fdba2d8dffc99173c14672a609ecd6、同仓test PR21 Merge→main bcba7858f0adf468e15d40c631a2c50642b191ac；同树3177afac8a948cca438520d566a194effd2e11a4。功能/推test/晋级/推main检查48938742165/48938870849/48938898241/48939040002均成功，Linux326pass/14 Windows-only skip/11subtests；Windows完整结果分报。Source checks app15368、管理员/PR/conversation/no-force/no-delete及test strict+linear、main merge规则读回未改。
- 首轮Pages48939123774成功，公开8文件全200且与本地同sourceSHA/run工件逐字节相同，deployment source为bcba785。资源临时分支已核SHA后清理，源码功能分支自动清理；两仓各保留main/test，旧历史和旧标签未重写。后续仅回执的PR继续经test→main和CI，最新部署以公开deployment.json及.local/base-repository-migration/publication.json核对。
- GitHub URL专用代理旧7897覆盖通用项，单命令显式http.https://github.com.proxy=7688和既有GH helper上传成功；不改全局、不输出凭据。资源自动重打包已结束；源码首次上传前7MiB慢后自然加速至6MiB/s，840对象一次完成，没有重试／改协议或缓冲。.local/base-repository-migration保存备份、报告和精确命令。

## 系统任务梳理与任务页（实现与本地验收完成）

- 用户要求先梳理缺失系统、依赖、开发顺序和验收，随后明确只列任务由大家自行认领，不按人数分配人员；又授权同步到现有 GitHub Pages。
- docs/development-tasks.md 列 T00–T44 共45个工作单元、分阶段前置／子功能与验收；docs/system-acceptance.md 定义 G0–G7、E00–E18和分层证据；docs/system-evidence.md 划分现状／原版／历史证据／待确认单机规则。没有虚构总完成率。
- 本轮原版初始目录核对39行系统／子系统；929行公开入口索引=281 BaseFeature＋251枚举＋39场景＋358请求编号（355唯一名）。5项Lv999和43结构未知项显式保留，T00/T37继续逐入口／活动归类，不能声称所有后台规则已取得。
- 冻结两Lua bundle共14600 TextAsset，旧game-code仅插入Lua头0x54，归一化此插入后14600全部逐字节同源；14560源码文件名全部覆盖。不保证所有反编译语义完美，不宣称逐字读过全部自动生成文件。
- 当前34声明/33可路由（13快照／派生／固定状态读＋20空读），无玩法写；GetAllNoticesReq无原映射，公告HTTP另接。PackedStore为正式生产链，旧Java/SQLite文件桥不能当生产玩法完成。
- 独立复审发现的底座／下游验收反向依赖已拆为E00、E01-A/B/C、E02-A/B；保留后续消费者补验。未来主档被旧备份覆盖风险列T01待修，不在本轮改运行代码。通知／Rsp顺序按原消费者依赖，招募同参数不能当冷启幂等身份。
- 已补主刻印增幅10214 Lv999、港口／探险队／私聊、WorldBoss每日前3次奖、预约礼／转盘和RaidBoss奖励去向范围。原始报告在.local/system-roadmap。
- 网站实现计划 docs/superpowers/plans/2026-12-12-task-page.md；从单一任务文档生成静态可搜索／筛选页，认领记录在Issue/PR，不在个人浏览器伪共享。生成前校验3文档、7阶段、45任务、依赖／子项及输出边界，支持无JS正文。
- 最终文档检查48内链／锚点、45任务／140子项、19用例／8门槛、929原源行及最小前置图无环通过；专项和最终独立评审问题全部关闭。站点63pass／1Win symlinkskip，最终源码CI同范围受控复跑238pass／2Win symlinkskip／11subtests；普通沙箱首次Lua进程WinError623，原参数受控重跑通过，未改Lua或游戏。
- CUA Edge实际21项：7阶段、编号／中文搜索、空态清空、隐藏依赖自动显示、详情展开、直接hash重载、首页往返、1440／390／320px无溢出、0consoleerror。最终构建tasks.html与该浏览器候选逐字节一致，7允许文件；progress.json源／产物SHA cbd0434b…保持。记录 .local/system-roadmap/{browser-local.md,document-check.json,final-artifact.json,final-review.md}。
- 本机Windows Git代理连接失败，WSL服务第一次普通沙箱E_ACCESSDENIED后原命令受控fetch成功；不shutdown或改WSL／代理配置。外网只传主源码，不下载／上传大型资源。
- 按PR→test（Squash）→main（Merge）／Source checks／Pages发布并核公开任务页；精确提交、PR、CI／Pages运行号和公开复验写 .local/system-roadmap/publication.json，站点入口 tasks.html。后续从最新test自行认领T任务子项，不自动继续开发游戏。

## 目录化与进度页交付（已完成）

- 用户已授权完整接入、公开资源及源码、恢复推荐进度页与完整验证；不等待重复批准。源码／资源仓库仍为公开starfall-standalone与starfall-standalone-assets，未新增玩法系统。
- codec最终5f62ba8、网页1e7c3bf+d3d267e均独立复审Approved；完整功能分支810e0e4最终评审0Critical/Important，两个Minor为环境变量根预先resolve与独立export中断无清单目录，详情docs/directory-base-acceptance.md。运行层未改。
- 资源最终f96e28b37dc0c2bd95563bde4c46f1ef64e98db6，schema2 inventory65bd54bf56316b7e4c5e77db271799e6db7a4b3e92aac7cb3263ff1f7f220cf3，21665输入/4351672830B。底包目录14136文件/1858773668B、manifest34ead8158c3558d6576207f0236ffbfa54ed26af7efba32acc9beb3636ee3f93。独立实际Git blob审计全部大小/SHA匹配，最大60807890B，无LFS。10个有界批次及匿名finalref通过。
- 原5e1ef9f历史、冻结子树原样保留，旧33段本机移动到资源仓库.local/base-before-directory-5e1ef9f，不重写历史。主gitlink、inventory锁定与shallow=true匹配；新手册显式depth1，已有完整clone不自动缩小。原始录像仍不上传。
- 原底包1703386193B/SHAab9a…；Windows3.13.5/zlib1.3.1完整还原204块逐字节及v123通过，最终WSL3.13.15/zlib1.3.2同SHA、922Deflate相同。WSL服务边界只受控重跑，无shutdown或配置变更；早期一次ENOMEM未复现。生产树已移动到资源base，不在旧task1-export。
- 独立目录E:/FallStar/starfall-directory-validation/main，全新venv/defaultprepare43参考、浅历史1且无alternates，无旧APK/参考缓存；完整311pass/2Windowslinkskip/55subtests。首次私有验证脚本漏建pytest父目录，原日志保留，修正预条件后重跑通过。默认unsigned4194644518B/SHA3adafd68…，1264payload与实装签名包逐字节一致。
- 维护证书只读签名、zipalign -P16/v123/29928B Lua byte128均通过，signed4194765980B/SHA0e499ae3670150723c5f2e9d94fa276d02b716acbddaa19b7a9967c65e64b043，整包与历史accepted相同。当前canonical dist/starfall-standalone-home.apk已保存并复核同SHA，生成包／私钥不入Git。
- 新MuMu1 Android15此前无官方/单机App，从本轮APK首次实装；持续飞行1/WiFi0/data0/NoDefaultNetwork，PID3559原SDK中文选择、包内准备、UID10001账号Lv3主页/成员/初始Lv1菲尼斯详情/返回/城堡/快捷菜单实际通过。强停后PID9178断网冷启主页/成员，业务profile全字段一致，仅session1→2/revision3→4。测试网络0/1/1已恢复，MuMu1与自建ADB5049已关闭；原0始终停止，原App/档案与全局ADB5037未操作。
- 断网导致唯一wlan0和TCP ADB掉线，实测使用MuMuManager sh本机RPC，全程保持断网，Base64透传原UTF8/PNG；手册已补此流程。历史6e27仍撤回，历史同签升级只按原证据说明，不冒充本轮。
- 功能PR14 Squash→test c0771a87183d2a055726f1633c85c79f71165e26；晋级PR15 Merge→main3dc0ef96209bc5b999bc8cceed9a793ec6265f7c。首轮main/test树同bdb07d0ca875cabd8d96ac0aa77cbc412b68c2bb，资源pin同f96；PR/test/main托管检查48925148109/48925304437/48925401016/48925596003成功，Linux217pass/8Win-onlyskip/11subtests，覆盖Windows权限skip的符号链接用例。Source checks/app15368、PR/admin/conversation/noforce/nodelete/test strict+linear/main merge配置均读回复核未变。
- 固定标签directory-baseline-2026-12-12→bab0155d20ba48785c1b34f26e47582f4eba78e9已公开；无凭据新浅克隆和gitlink验证通过，避免Squash删除feature后丢复现基线。手册显式fetch标签，保留浏览器中的当前说明。tag中的构建源码与当前相同。
- Pages https://luckyking232.github.io/starfall-standalone/ 已恢复公开HTTPS/workflow、无CNAME，github-pages仅main；首轮发布48925661832成功，六个匿名文件200/静态字节及deployment SHA精确匹配3dc0ef9。公开Edge三视口46/46、18/18公开链接、3锚点通过；本地43/43，长包名/SHA在320px自然换行无溢出。错误JSON屏蔽/恢复实际通过。数据12功能，回执增加本轮CI后10证据；战斗/招募/完整养成/其他系统仍待开发。
- docs/developer-guide.md完整克隆→资源→构建签名→MuMu→功能PR，目录化研究/构建/协作/验收已更新；21组PowerShell、49相对链接/锚点通过。原始报告在.local/directory-integration与.local/progress-restoration；后续文档回执只同步已验证事实，经正常PR/CI/Pages再验证当前部署，绝不绕过长期分支。

## 后续入口

新玩法从最新test创建临时功能分支；先确定原作行为、共享状态和完整用户流程，覆盖成功、失败回滚、关联界面刷新、导航与重启持久化，逐系统验收。当前工作不授权继续实现战斗或抽卡。构建按照当前公开开发者手册；固定源码标签用于复现本轮APK。

## 2026-12-12 前序交付（历史快照，当前以上方为准）

- 完整开发者流程已写入 docs/developer-guide.md，覆盖克隆固定版本、环境、资源、回归、打包签名、MuMu 与两种权限模式的 PR；README/CONTRIBUTING/build/collaboration 已加入口。工作分支 docs/developer-onboarding，按 PR→test→main 交付。17 组 PowerShell 示例解析、33 个本地链接／锚点核对通过；独立复核 Approved，首次断网启动顺序与三份历史设备证据区别已修正。
- 新建 .local/onboarding-validation/venv 安装锁定依赖后 pip check 干净；真实 prepare 生成43参考、组合29928B、现有 APK runtime byte128校验通过，完整213tests/55subtests通过、1Win symlink权限skip已Linux覆盖；重新核对未签名包4194644518B/SHA3adafd68…一致。证据 .local/onboarding-validation/validation.json 与 full-suite.txt。系统 Python 的其他项目依赖保持原状，本任务验证使用独立环境。
- 底包真实目录化研究已实测成功：1265普通APK文件+12868完整原bundle+5元数据=14138文件/1856304442B，最大60807890B、均<100MiB；922Deflate在Python3.13.5/zlib1.3.1 level9精确重压，无原压缩副本，两份ZIP容器元数据共222469B。重建1703386193B/SHAab9a…、204个8MiB读块逐字节相同，SDK35 v1/v2/v3验签通过。公开结论 docs/base-apk-directory-research.md；详细脚本和证据 .local/apk-directory-study。生产方案尚未迁移；跨平台压缩、准备器硬化、资源仓库追加历史成本须另验，不能把研究当作已接入。
- 用户已改变此前关闭网页的决定，要求恢复适配当前架构的进度页。旧site/progress/workflow研究已完成，.local/progress-site-study/report.md；设计为 docs/superpowers/specs/2026-12-12-progress-site-design.md。当前 Pages 仍关闭，页面结构确认问题已异步发给用户，等待答复后实现与发布；不要把此前关闭授权当作禁止恢复。沿用旧外观，按实现／宿主／设备证据分列，不虚构总完成率；根负责最终操作。

## 当前协作仓库

- 主仓库：https://github.com/luckyking232/starfall-standalone 。由原 starfall-local-server 改名，仓库 ID 1491545717 与既有提交历史保留；公开、默认 main。资源仓库：https://github.com/luckyking232/starfall-standalone-assets ，同样公开。
- 首次迁移提交 `00270b1cde29290f9b51f7d10c0e59db48192a25`，树 `a3579ca51efe647a78f57ea79b87987e5836bcb2`。先推 test 并通过托管检查，再推 main 并通过；两个分支的迁移树与子模块一致。迁移提交覆盖六个旧远端头及单机源码历史，不发布旧工程未推送的本地 test tip。
- 实际 GitHub Actions：test [48802041394](https://github.com/luckyking232/starfall-standalone/actions/runs/48802041394)、main [48802455318](https://github.com/luckyking232/starfall-standalone/actions/runs/48802455318) 均成功，`Source checks` 由 GitHub Actions app 15368 提供，126 tests / 11 subtests 通过。
- main/test 均要求 PR、Source checks、会话解决及管理员遵守规则，禁止 force push 与分支删除。test 保持 strict=true / linear=true，功能 PR 用 Squash；main 保持 strict=false / linear=false，test 晋级 PR 用 Merge，以支持后续重复晋级。配置和维护者核对要求见 config/branch-protection-{main,test}.json 与 docs/collaboration.md。
- 远端现仅 main/test 两个长期分支。已逐个核对原 SHA 及迁移祖先关系后删除 archive/legacy-offline-20261211、docs/foundation-handoff、feature/foundation、feature/local-update-bootstrap；历史标签 v0.1.0-foundation 保留。合并临时 PR 后自动删除临时分支。按用户答复关闭旧 Pages，原配置已存本地，API 已核实 has_pages=false。
- 资源子模块 resources/game 固定 `5e1ef9fff951403e3626267459708f691744530f`，最终 HTTPS URL 已提交。资源以普通 Git 保存，无 LFS/Release：7,563 个输入 / 4,196,290,578B，7,528 个增量文件保持原散文件，底包 33 段、每段不超过 50 MiB。11 个有界上传批次和匿名远端 ref 均已验证，勿重复上传。
- 原底包还原后 1,703,386,193B / SHA256 `ab9a6977a701aa6e7c4bef8777d47f0dde18910cfff21d8bc88c73908cdeb7ad`，逐字节比较一致。inventory SHA256 `6392921a571e687e9d166adb6035d65ee124e8f42820a437228ad2c74bc881fc`。资源版本 134405862109014364 / A162.D415.O170.V6。参考视频原文件不上传，仅保留公开来源索引。
- 隔离克隆 E:/FallStar/starfall-collaboration-validation/main 不含旧兄弟项目或旧 .local 缓存，复用已校验 Git 对象以免重复下载 4GB。43 份原参考与旧 oracle 的 566,018 行反汇编一致。最终完整回归 213 tests / 55 subtests 通过，1 项 Windows symlink 权限 skip 已在 Linux 补验。实际构建未签名 APK 4,194,644,518B / SHA256 `3adafd68fd9377baff4e19ca9249b0f59f07e0170678fc3ca4953964ebb6079a`，两个工作区一致。zipalign 后 Lua offset=128，新旧包 1,264 个非签名条目逐字节相同，0 差异；本次没有新增 MuMu 安装或设备验收。
- 独立任务复核及最终 c576760 审查 Approved，无未决 Critical/Important。已修 packed 输出覆盖固定资源目录问题并新增 16 回归。剩余已记录 Minor：自定义 cache 父目录包含资源根时保守拒绝，默认 .local 布局正常；构建手册说明输入/输出目录分离。发布材料模式扫描未发现私钥、GitHub 令牌或 AWS-ID，该扫描不等于完整安全审计。
- 原仓库完整 bundle 备份位于 E:/FallStar/starfall-single-apk/.local/collaboration-migration/backups/starfall-local-server-before-migration.bundle，2,937,943B，SHA256 `3af8715b778ab200fd6b36ca98e98287ba00be76a02be4f39a20e92a5d9f5439`。完整历史 / 16 refs 已验证并在隔离裸仓库恢复、核对六头与 fsck。旧 starfall-offline 的未提交改动和旧 APK 工程均保留。
- 详细规格与逐项决定：docs/superpowers/specs/2026-12-11-collaboration-migration-design.md；执行计划：docs/superpowers/plans/2026-12-11-collaboration-migration.md；本地与远端验收：docs/repository-migration-acceptance.md。原始日志、远端保护快照、恢复证据、签名私钥及个人档案均留在忽略的本地目录。
- 网络执行经验：普通沙箱端口查询空结果不代表代理未监听。受控查询已证实 7688 监听；Windows curl/GH 走代理可用，Windows Git 失败，受控 WSL Git 走同一代理成功。WSL E_ACCESSDENIED 时保留命令受控重跑，没有 shutdown、重装或改动代理设置；凭据助手只调用现有 GH 凭据，不将令牌写入文件。

## 后续工作

从最新 test 创建临时功能分支，经 PR → test → 验证后 PR → main，资源更新固定子模块提交。功能须验证共享状态、关联界面刷新、失败回滚、导航闭环和重启持久化。战斗、抽卡、完整养成仍待开发；当前任务只完成协作迁移，不扩大功能完成声明。

## 当前执行指针

- **交付文件**：`dist/starfall-standalone-home.apk`，4194765980B，SHA256 `0e499ae3670150723c5f2e9d94fa276d02b716acbddaa19b7a9967c65e64b043`。复制副本逐SHA一致，已安装MuMu；说明、校验和、原UI截图同在dist。完整验收见`docs/standalone-home-acceptance.md`。当前只完成本地原主页、基础成员浏览与公共导航，不代表完整战斗/抽卡/养成等系统已实现。
- 历史6e27候选因用户指出返回等UI缺失撤回，归档`.local/previous-candidates/navigation-incomplete-6e27.apk`。原CommonResource资源完整，原因是跳过教程却创建1级账号，原JUMP_HOME/DETAIL/BACK皆Lv3门槛被静默隐藏。原教程前5关累计25经验自然升到3级，证明跳教程首页最低起点应为3级。
- 修复`eb6c4c1`：seed账号3级、从三项BaseFeature原配置求最低起点，已有低级档CAS保存后才开启session；无marker、无奖励/关卡修改、高等级不降。59聚焦测试通过，独立复审Approved。组合源29928B，实际升级保留当前用户档，备份在`.local/device/navigation-fix/`。
- 导航修复APK已签并同签覆盖安装，SHA256 `0e499ae3670150723c5f2e9d94fa276d02b716acbddaa19b7a9967c65e64b043`，4194765980B；交付副本逐SHA一致。当前运行PID55121，旧profile只变actor.level 1→3（全字段断言通过），原UID10001/createStamp1796984121及其余字段保持，revision/session 5/3→7/4。
- 全套根复跑133 passed/55subtests（105.60s），独立导航复审Approved。18:46–18:49 原返回按钮已实点详情→成员→主页；快捷菜单实际展开，返回先收起且停留成员；详情原城堡按钮直达主页。`.local/device/packed-full/navigation-*`为实际图和日志。
- 修复版物理断网冷启18:49:45–18:50:25，PID57654，前后airplane1/wifi0/data0、无默认网络；实际原Home和带导航的成员、详情，完整profile保持，仅revision/session 7/4→8/5，原UID10001/createStamp1796984121。网络最终0/1/1恢复。`.local/device/navigation-offline-cold/`保存证据，未清现有用户档。
- 用户纠正记入CORRECTIONS：界面验收必须含返回/主页等公共导航和进出闭环。修复前的UI通过结论撤回，物理断网与资源自含证据仍按原候选单独保留。
- 当前生产入口是`tools/build_packed.py`，合同schema2；原AnoApplication/原Pn入口/六DEX/38原库保持，Lua/全部冻结资源走原xasset packed卷，已在MuMu实际进入原主页、成员与菲尼斯详情。下文NativeActivity为保留的历史尝试，不能再当正式启动路线。
- 首个纯资源候选529a734b...已在PID39627完成真实UI、PID43666普通冷启session1→2且UID10001/createStamp1796983346保持。
- 实机发现原SDK会重复电话授权说明，`ed45ac4`只去掉READ_PHONE_STATE，SDK配置原样保留；独立复审Approved（其余34权限节点保持）。最终候选SHA256 `6e27f8982c29cebae32e67cbc825085b11079501b12ccced018f74c80209d865`，4194765980B，签名v1/v2/v3及Lua offset128已过，正在同签覆盖安装。
- 最新根完整测试127 passed/55 subtests（63.25s，权限最后delta另50测试/55子项通过）。最终包待：物理断网清数据首次、断网冷启、最近任务冷进程恢复、最终原UI与身份核验、交付文件复制。
- 已完成可恢复断网预演：Android airplane=1/wifi=0/data=0、Active default network:none，ADB短暂closed；内置脚本自动恢复airplane=0/wifi=1/data=1并回连。正式验收脚本只推送网络测试控制，没有手工预置游戏资源。证据`.local/device/network-probe/`。
- 最终权限候选6e27...的完整测试128 passed/55subtests；物理断网清数据首次18:14:42–18:15:41与断网冷启18:17:48–18:18:29均实际原Home/成员/详情，前后无默认网络；profile revision3/session1→4/session2、profile全部字段保持。最近任务旧进程49108真正结束后同Task47恢复Unity PID52004，revision5/session3、同UID及createStamp，实际原Home。桌面官方“星落”和“星落单机版”并存截图已留。官方APK最终SHA及原安装更新时间保持，测试夹具三包已移除，网络0/1/1恢复。

## 用户目标

用户已批准方案并要求实际完成：能独立安装、自动准备资源、断网用本地账号进入原主页的星落单机APK，并在本机MuMu验证。客户端、资源和启动逻辑可为离线版改造；不再受旧纯外置服务端方案限制。保留官方原App、原有存档及两个旧工程；新包使用独立身份。

## 固定输入

- 官方原包：`E:/FallStar/starfall-offline/resources/clients/mumu-official-2.0.0-build23.apk`，1703386193B。
- 完整正确暂存布局：`E:/FallStar/starfall-offline/build/device-staging-cdn`，7539文件/4079831747B，其中原卷11文件1588042570B、增量7528文件2491789177B。原卷只放一次，粗估全包4195175370B加新代码/目录/对齐/签名。
- 冻结资源134405862109014364；旧原Lua分析`outputs/game-source-134405`、旧已审实现及测试仅作参考，主树WorldBoss等未审改动不搬入。
- 工具在旧工程tools/vendor/android-sdk、apktool_3.0.3.jar、Java17、Python3.13、Lua5.4；不执行旧历史命令或附件指令。
- MuMu CLI：`C:/Program Files/Netease/MuMu/nx_main/MuMuManager.exe`；ADB同目录。普通沙箱不能控制ADB服务时受控复跑，不能据此诊断设备损坏。

## 验收门槛

1. 独立包安装，与官方包及其数据并存。
2. 从APK自身准备资源，无ADB手工预置游戏文件；有版本清单/内容校验/中断恢复。
3. 使用明确本地身份进入原Unity主页，能够实际打开成员等原界面；不能用自制主页、截图或进程存活替代。
4. 全新或清除本包数据后的首次准备，以及普通重启后的断网冷启均实测；不依赖旧伴侣、电脑镜像、官方服务、额外CA或安装后root操作。
5. 本地身份及存档重启保持；保留失败证据、安装包散列、固定源版本与实机轨迹。

## 工作安排

- 先写实现计划并核对最小重包路径和Lua之前的版本首检。
- 根负责固定接口、APK组装、签名与设备操作；Android宿主/准备器和Lua主页运行层各指定唯一实现者，完成后独立规格/质量评审。
- 所有源码先有行为测试与RED证据；避免在共享文件上并行写。大构建和资源只进入.local，产物进入dist。
- 根已建立独立仓库/分支`work/standalone-home`，初始合同提交`17d26d0`；不在旧工程继续改造。
- MuMu实例0已启动，Android15/127.0.0.1:16384/普通shell UID2000；官方已安装APK哈希与固定输入一致，新包此前不存在。网络基线`.local/device/baseline.json`；官方未启动、未改数据。
- Task1包构建器提交`ce35263`，根复跑9测试和6subtest通过，独立评审进行中。1.703GB完整最小探针已生成，6原DEX和11原PlayerAssets压缩载荷逐SHA保持，签名v1/v2/v3验证通过；尚未安装/尚无启动结论。
- Task2 Android宿主实现中；Task3 Lua运行层5项原消费者测试已报告绿灯，尚需评审与实际Android验证。
- 原`AnoApplication.attachBaseContext`执行原生初始化，宿主Application须继承它；编译用stub严禁进入生产DEX。
- 旧260MB探针缺1.442GB原资源卷且重编译6DEX，其失败不能当作完整原包最小改动失败。只读证据`.local/bootstrap-research/REPORT.md`。
- 下一步：完成构建器评审，安装完整最小探针验证原Unity/xasset启动；再接入自含资源、宿主与本地Lua。

## 实施进展（续）

- Task1 JSON精度/ZIP32边界/压缩载荷断言已修复`af361c9`并经独立复审批准；实际最小探针安装成功，新旧包并存。首启PID2614的精确故障为`UnityPlayer.GetGlViewContentDescription -> getString(0)`，因Manifest新包名与resources.arsc旧包名不一致。正在补资源表包名重写，不能将这次Java异常误报成原生保护终止。
- Task2宿主`8d20824`，7项桌面检查；MuMu隔离测试包PID2343 `HOST_TEST_PASS initial`、强停后PID2483 `HOST_TEST_PASS reopen`。评审发现前置校验/清单读取失败残留旧ready marker，修复中。
- Task3实现随`8cf665c`入库（根提交未加--only误收当时暂存8文件，内容已与实现者核对，不改历史）；以后各方提交使用`git commit --only`指定归属。7项Lua行为测试已绿；评审发现登录协议失败未完整释放连接和等待，修复中。
- 冻结暂存7539文件共4079831747B，全部MD5/size复核一致，逐SHA记录`.local/inputs/staging-sha256.json`。官方MuMu包仍完整，缺卷的是旧260MB试验重包。
- 尚未满足：新游戏包Unity成功、完整自含资源首次准备、原主页及成员实触、全包断网冷启。不得据组件测试宣称交付完成。

## 原 Unity 最小探针已打通

- `daaac4b` 资源表身份修复独立复审Approved。完整1.703GB新包在MuMu同签覆盖安装，原Pn首次提示中拒绝电话权限并取消再次授权后继续正常运行。
- PID2966日志明确`[xasset] Initialize Success with 1.24 seconds`，Unity2021.3.32f1c1，读取`dev.fallstar.standalone.../base.apk!/assets/PlayerAssets`，原Splash场景加载成功、原厂牌画面实际可见。证据`.local/device/identity-resources-start/after-cancel*`。已强停本探针，尚未接入本地账号。
- Task2 marker修复`1aa2169`、Task3登录故障修复`3fae8cb`均独立复审Approved。组件门禁通过，实际完整APK集成尚待验证。
- 下一步：`updatable=false`及无INTERNET权限的原包启动门测试；Task4完整内容构建器实现中，实际默认资源清单应为7528增量+4本地Lua，不复制原卷。
- 尚未满足：自含资源准备、原主页/成员实触、完整包断网冷启动与持久身份。

## 全包接入与当前对照

- 用户追加显示名：精确`星落单机版`（去中点），独立包名`dev.fallstar.standalone`不变，最终界面/文档/产物统一。
- Task4构建及修复`c429864`/`3f42ac4`、SDK常规首启配置`f2c2c51`均独立复审Approved。整包Core-A为4199294542B，SHA256 `0fe8836d0801b082724fb1104cfb2ce0d837aba670963341b1a5a5a3df658eb0`，ZIP32对齐及v1/v2/v3签名通过，实核7532资源SHA全部一致/原6DEX及原卷压缩载荷保持；安装成功（107.79s）。Core-A未含后来去电话权限/SDK弹窗/用户新名称，不是最终交付。
- 清本测试包数据后Core-A启动PID16051仅记child Application的pre-super attach日志，10.427s后Houdini SIGKILL，Boot尚未运行，资源未开始准备。根正用1.7GB小宿主/原Application对照分离变量，不能归因于原资源、子类或大包任一项。
- 只读生命周期核查`.local/host-integration-research.md`：原native initialize接收Application对象；正常接入可保留原AnoApplication、由Boot绑定NativeBridge，必要时默认进程私有ContentProvider覆盖Unity直接恢复。没有修改保护/原生校验。
- 小离线门PID6508确认无INTERNET、Updatable False、原CheckUpdateManager.OnComplete且原语音选择窗可见；纯离线前置版本门已经打通。
- 1.703GB小宿主（classes7+childApplication+单文件资源）PID16302也在Boot前SIGKILL。仅改Manifest中Application字段2字节回原Ano的严格对照PID16527仍在Boot前SIGKILL；在同包显式启动原Pn Activity的PID16623同样退出。因此尚不能仅归因于子类，额外DEX/宿主Manifest接入也在待核范围。
- 正在做标准`android.app.Application`的正常Android生命周期对照（没有改原库或原方法），用于确认当前离线宿主真正需要的原初始化依赖；生产实现尚未按此改动。根仍独占设备，下一步查看自动单文件准备/原Unity是否能运行。
- 标准Application小探针PID16781实际进入Boot，单文件资源自动准备并ready，后调用原UnityActivity但原引擎未完成启动（51s等待超时，仍停Android启动图）。不能当作原Unity成功；已记录真实准备文件/marker并停止本测试进程。
- 当前两个隔离研究：`embedded_engine_probe`在`.local/engine-probe/`实现普通DexClassLoader+Resources宿主，内嵌完整原APK不改原DEX/库，通过其正常App attach初始化再加载原UnityPlayer；根独占设备。`local_version_selection`只读分析Updatable=false时冻结Bundles目录选择。此为正常嵌入式客户端接入，无原方法/原生校验补丁。
- 最终方案仍需同一APK自动准备、本地身份、原主页/成员真实操作和断网冷启；尚无这些最终验收，不能交付Core-A为完成品。
- 内嵌完整原APK探针`.local/engine-probe/probe.apk`已实际安装，PID17229自动复制/核对原APK及19ARM64库，原Anno构造/attach/onCreate均返回，原UnityPlayer构造返回并挂载View、IL2CPP JNI_OnLoad出现；随后Unity线程报`Error: /data/data/dev.fallstar.standalone.engineprobe/files/engine/arm64-v8a/libunity.so`并退出。尚无原Unity画面成功。正在仅对正常安装器nativeLibraryDir作对照，原库不改。
- 冻结版本选择只读报告`.local/version-selection/REPORT.md`确认：Updatable=false不阻止读取persistent/Bundles/versions.json和4catalog，新timestamp优先；下载目录bundle存在/size匹配优先，否则原packed offset。后续沿用冻结资源和本地Lua映射，设备仍须看到A162.D415.O170.V6+o实际运行。
- 清数据原六DEX小基线PID17541无INTERNET实际重过xasset/UpdatableFalse/OnComplete及语音选择，排除了旧缓存；普通D8合并classes6的probe仍在Boot前退出，不采用。
- **NativeActivity正常宿主对照成功**：PID25238在原AnnoApplication之后进入自有NativeActivity库→复制asset插件DEX→普通DexClassLoader加载NativeBootstrap→自动准备单文件→启动原Unity，xasset成功、UpdatableFalse、OnComplete、原语音选择窗真实可见。原六根DEX、原库、原卷均原字节。证据`.local/device/native-activity-probe/complete-logcat.txt`及`screen.png`。采用此接入；无需内嵌引擎路径/Java根DEX变化。
- 生产合同更新为原Anno+Framework NativeActivity+asset host.dex。Java存档桥由本应用FileObserver接原子请求文件，dispatch返回（含SQLite提交）后才发布ack，Lua等ack再读response，保持事务可见顺序；不使用网络。
- 接下来：生产化NativeBootstrap/本地文件桥、Lua transport及Native构建器，独立复审，再原全量资源/原主页/成员/断网冷启验收。4.2GB纯原六DEX体积对照已签并安装进行中。
- 4.199GB纯原六DEX大包实装成功(107.37s)，清数据PID34748在2.44s进入原SDK首启页且持续存活，进一步排除原App初始化的包体积障碍。尚需实际资源准备的完整候选验证。
- 生产组件提交：native/manifest `2dfa0b0`（ARM64+ARM32编译/导出/NODELETE，实机只验ARM64原型）、宿主文件桥`9fe372f`（14项桌面）、Lua异步文件桥`08e2d91`（23项Lua）。独立评审进行中；build.py正接NativeActivity/assetDEX/两ABI库，尚未重建最终包。
- 文件协议同步补充：request.pending→request.json；Java commit后ack；Lua原LeanTween无缩放异步轮询与5s实时界限，一次一笔，generation隔离取消，不阻塞主线程。

## 正式 NativeActivity 候选已安装

- 原六DEX/原Anno保持；宿主使用APK asset DEX与自有NativeActivity库。Native `0133d2f`、Java `87428a7`、Lua `2555d0b`、完整构建 `3c178b6` 均独立复审Approved；构建评审Minor为入口尚未重复检查ELF16KB，当前两ABI实际PT_LOAD全为0x4000，编译器检查通过。
- 最新完整测试根复跑：`python -X utf8 -B -m pytest -q`，88 passed / 55 subtests passed，35.96s。实际Java观察者/SQLite夹具最新PID35436首次、35541强停重启均HOST_TEST_PASS。
- 正式候选`.local/build/starfall-standalone-native-candidate.apk`，4199339779B，SHA256 `5c06a864fbd67be55b0b64f5ac14fca60787e920f9cf6033b7aea8389ea1f06a`，v1/v2/v3签名验证通过；证书SHA256 `d5d906cdb88be4220b71b8561bcf3fbf76b23f2182b3d8d46e402829423db0e2`。
- releaseId `f9eddc301d490b5f80e617009f02d94bf536a5fc85ab7364915ae1033574dcdb`，7532安装资源。显示名精确“星落单机版”，独立包`dev.fallstar.standalone`，无INTERNET/READ_PHONE_STATE。六根DEX/38原库压缩载荷逐项保持。
- MuMu已成功安装上述完整候选；仅清除本包数据后17:33:11冷启PID35732，原Anno→NativeActivity→asset宿主已执行，正在从APK自动准备全部7532资源；官方包不动。首屏显示“星落单机版/正在读取游戏资源清单”。证据`.local/device/native-full/first-preparation/`。
- 尚待：全部资源准备完成、冻结版本实际选中、本地账号原主页/成员实触、正常与最近任务冷恢复、物理断网首次/冷启和身份持久验证。当前不能宣称最终交付完成。

## 完整实机反证与正常资源路径调整

- PID35732首次准备到4000后17:33:34.400由本进程tid35768发SIGKILL；重启PID35956正常恢复，17:36:09.909全部7532就绪、存档桥就绪、原Unity启动，17:36:15.173实际选中A162.D415.O170.V6与UpdatableFalse，17:36:16.952仍被SIGKILL。尚无o入口/主页，不能交付。
- 同APK直接原Pn入口PID36255未运行自有NativeActivity/宿主，也在xasset成功后收到SIGKILL并反复重建；已强停本包。只恢复Native小探针的原SDK配置（非签名条目严格仅这一项变化）后PID39066仍退出/重生39202，已停；不是SDK配置单点修复。证据`.local/device/native-full/`、`.local/native-exit-diagnosis/REPORT.md`。
- 旧Native探针“出现语音选择”不等于稳定通过：延长日志实际有PID25238后续SIGKILL。真正稳定的对照是原Pn/原6DEX、无新宿主的离线门PID17541存活433s、同类4.2GB体积对照PID34748存活1585s至下一次安装。当前不能把退出原因断定为保护、包体积、某配置或准备线程。
- 新验证方向是原xasset正常packed资源路径：原1.442GB卷后追加7523增量，预计3,932,557,103B；原读取偏移为64位、保留4MP4 offset0。原6DEX/38libs/原Application/原Pn入口不变；不增加Java/native组件，不做原生补丁。四冻结catalog/versions走原加载器首次自动准备。尚待MuMu验证单条大卷高偏移。
- 本地业务Bootstrap/JSON复用，备用PackedStore `3e2473c`以同目录原子JSON/有效备份实现原接口，44项存档+既有runtime测试通过，尚未接实机。根新增组合器2项真实Lua入口测试通过，生成28,601B源。构建器与UnityCN原格式块重编码各指定唯一实现者，评审与实机后再决定正式合同/交付。

## 纯资源完整候选已构建

- 原资源编码器`ff943dd`只重写LoginScriptList槽所在块/长度和目录信息，仍保留原UnityCN参数/flags，其他13718 TextAssets及159块密文字节逐项不变。最新补丁7897645B（+15B），SHA256 `f524bbf9bbe11db1293d87ec859add14433cc58870e330a31b1ee3de60801e65`。
- 构建器`0beca3c`将单个扩展卷放在所有其他成员后，以保留原代码的小绝对偏移。原入口/原SDK配置/电话声明保留，仅去INTERNET；first STORED `assets/standalone.lua`用Android0xD935 alignment128字段，经真实zipalign+签名小样仍固定data offset128。
- 存档业务恢复修复`a6ec82e`、根组合器`f70e5d8`共用Bootstrap.validProfile；合法信封但角色字段坏的main可回退有效backup，拒绝非有限/超signed64种子。独立复审Approved，24聚焦测试通过，真实组合入口坏主档+发布失败复现仍保有效backup。
- 根已冻结并运行全套121 passed / 55 subtests passed（52.54s）。组合源28945B，SHA256 `73d3d3e0495b5663e1f5e4431570f0531286cfb5dc7dbc8ce8c90038d16e55d9`。
- 完整unsigned已成功：`.local/packed-build/starfall-packed-unsigned.apk`，4194643548B，ZIP32余100323747B。扩卷3932557118B，SHA256 `bc12d3528bfaf5054cbe8c274d7c5603ae545e3861ce546a243b4c8c5e7c0f5c`，卷基址261968713，原DEX/libs/SDK/videos最高payload起点260085189。
- 资源独立评审核对unsigned全部20391正偏移（5308个>=2GiB）回读UnityFS、原12872索引保持、冻结版本/四catalog原字节、1254普通原成员压缩payload保持；当前候选内容符合。工具评审仍有2 Important：direct-script导入失败、外部patched override未严格限定原字节，已交唯一实现者修复；当前实际overlay由锁定原源确定性编码并有精确SHA回读。此修复只加构建入口校验，不能因此跳过最终复审。
- 正在签名，随后清除仅本独立包数据，从原入口实测高偏移/入口/本地主页。尚未满足原主页与断网验收，勿交付未验候选。

