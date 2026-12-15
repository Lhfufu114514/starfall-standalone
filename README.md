# 星落单机版

登录时先选择本机存档。第一次使用请点「新建存档」，输入名称或留空使用默认名称，再点「进入游戏」。升级后原有进度保留在 01 号档。主页上方的「存档 · 管理」入口可以新建、重命名、切换或退出存档，也可以退出游戏。删除先移入回收站，永久删除需要再次确认。详见[存档管理](docs/save-manager.md)。

当前可用本地账号打开原版主页、浏览成员与角色详情，并使用原返回、主页和快捷菜单。包名为 `dev.fallstar.standalone`，可与官方版并存。新档使用 UID 10001「单机玩家」，账号为 3 级以满足原导航门槛，初始有四名 1 级成员和 20 项物品。已有存档保留各自的成员和余额。

点击主页理性旁的加号，可查看恢复倒计时、使用持有的恢复道具或花费欧泊购买理性。新档初始 80/90 理性、1,500 欧泊和 5,000 金币。详情见[钱包、时钟与理性](docs/wallet-energy.md)。

主页信封可查阅邮件、单领或全领附件。登录页和主页的游戏公告从本机读取。点主页左上角头像，再点个人资料左下角的票券图标，可使用[单机兑换码](docs/mail-notice.md)。每份存档独立记录使用情况，正式新档不会额外收到测试邮件。

在成员页可关注或取消关注，查看详情后保存已读状态。在编队页可编辑、命名、切换和清空普通预设。每份存档独立保存这些记录。关卡备战另用成员实例与格子记录阵位，具体范围见[成员与普通编队](docs/members-teams.md)。

主页左侧的[成员养成和衣装](docs/member-systems.md)、[事迹](docs/story.md)、[探险队](docs/guild.md)和[徽章](docs/badges.md)共享一份存档。探险队使用标明本地模拟的 NPC。徽章按配置权重抽取，固定攻击与攻击百分比可共存，同类主副属性互斥。详细的单机规则与测试范围见各模块说明。

进入「成员 → [刻印](docs/seals.md)」可以为整个职介装备攻击、防御和生命刻印，合成高等级刻印，强化或打磨主刻印。[同批物品奖励](docs/wallet-energy.md#同批奖励的显示)按实际堆叠合并。图鉴一次领取四名初始成员的奖励时显示一项欧泊 ×80，四名成员分别记为已领。

普通新档仍为 3 级。探险队需账号 12 级，徽章需 15 级，刻印需 30 级，主刻印需 40 级。主线和账号成长来源尚未完整接通，普通新档暂时无法自然玩到全部高等级入口。验收使用的高等级档不随包分发。

单机 APK 自带冻结资源，由原 xasset 在首次启动时自动准备。账号和存档保存在本应用目录。APK 移除了 `android.permission.INTERNET` 和 `android.permission.READ_PHONE_STATE`，保留首次 SDK 条款和中文／日文配音选择。主线开战、招募和其他未接入的请求会明确返回失败。

## 获取源码和固定资源

**第一次参与开发请从[新开发者完整流程](docs/developer-guide.md)开始**，其中包含 Windows 命令、固定版本复现、资源准备、打包签名、MuMu 安装及两种权限模式的 PR 步骤。

准备认领功能时查看[开发任务清单](docs/development-tasks.md)：按依赖列出缺失系统、子功能和完成标准，配有[联动验收用例](docs/system-acceptance.md)及[原版依据与现状](docs/system-evidence.md)。负责人由参与者自行认领；清单中的待开发项不代表当前 APK 已支持。

开发需要保存进度的功能时请先读 [T01 存档与 T02 会话接入说明](docs/profile-transactions.md)。本地请求通过 `context.session:transact` 一次提交业务数据和操作回执。当前档改名后会话跟进新版本，退出或切档后旧请求失效。具体玩法的扣发规则和页面刷新由相应任务接入。

完整构建需要约 4.35 GB 固定输入。主仓库 `base/official-build23/` 保存原 APK 的程序文件、容器元数据和重建清单。资源子模块 `resources/game/` 保存底包的 `apk/assets/`、展开的 `bundles/` 和 `frozen/` 冻结增量。准备工具自动校验两边的固定输入，重建并验证官方底包后，再由打包器生成独立的单机 APK。

先安装 Python 3.13。下面快速命令使用 Bash；Windows 请用[完整流程](docs/developer-guide.md)中的 PowerShell 命令，直接调用虚拟环境，无需激活脚本。

```sh
git clone --recurse-submodules --shallow-submodules https://github.com/luckyking232/starfall-standalone.git
cd starfall-standalone
python3.13 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python -m tools.prepare_resources
python -m tools.compose_packed_runtime
python -m tools.build_packed --build --runtime-source-file .local/packed-build/standalone.lua
```

已有源码仓库切换版本后运行 `git submodule update --init --recursive --depth 1`。这会检出主仓库固定的资源提交。旧分段和分仓前的程序文件仍可从资源历史获取，新克隆可用浅子模块减少历史下载。只跑源码检查可以先跳过子模块。工具配置、全量测试和本地签名见[构建手册](docs/build.md)。

## 协作与验收

- 本次仓库改名、资源上传、干净克隆构建和远端门禁的结果见 [协作工程迁移与复现验收](docs/repository-migration-acceptance.md)。
- 两仓库的固定输入、还原命令和验收记录见[底包分仓验收](docs/base-program-migration-acceptance.md)。旧标签及对应的 Windows、WSL 和 MuMu 结果见[目录化接入验收](docs/directory-base-acceptance.md)。公开的[复刻进度页](https://luckyking232.github.io/starfall-standalone/)分别记录实现、本地检查和设备证据。
- 从 `test` 创建临时分支，经 PR 合入 `test`。验证后再从 `test` 提 PR 到 `main`。操作和功能验收要求见 [协作手册](docs/collaboration.md)。
- 正式打包与运行结构见 [运行合同](config/runtime-contract.json)。已有 MuMu 验收对应的历史签名包及验证范围见 [原主页验收](docs/standalone-home-acceptance.md)。近期进度见 [STATE.md](STATE.md)。
- 公开录像来源见 [研究视频索引](docs/research-videos.md)。自有代码采用 [MIT 许可](LICENSE)，署名和游戏素材归属见 [NOTICE](NOTICE)。
