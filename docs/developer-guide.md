# 新开发者：从克隆到 APK，再到 PR

本文面向第一次参加项目的开发者。按顺序完成第 1–8 节，可以在自己的电脑上构建、签名、安装并自行验收固定基线；从第 9 节开始进入日常开发。主流程使用 **Windows PowerShell**，命令在主仓库根目录运行。逐段执行，任一步失败先解决错误，再继续下一步。Linux/macOS 的命令差异见第 13 节。

已验收的目录化版本使用 Windows x64 和标准版 CPython 3.13.5。Windows 安装 Python 时选择 64 位常规构建。

源码仓库：[starfall-standalone](https://github.com/luckyking232/starfall-standalone)。固定输入仓库：[starfall-standalone-assets](https://github.com/luckyking232/starfall-standalone-assets)。两者均公开，读取不需要仓库写权限，资源使用普通 Git。

## 1. 先确认要复现的版本

本文按底包分仓后的布局构建原主页版本。主仓库保存原 APK 的程序和重建信息，`resources/game` 子模块保存原包资源及冻结增量。复现固定版本时，以[分仓验收记录](base-program-migration-acceptance.md)中的源码提交或公开标签为起点，并检出该提交记录的子模块。

| 项目 | 固定输入及构建核对值 |
| --- | --- |
| 主底包清单 | `base/official-build23/manifest.json`，`apk-directory-v1`，8,777,034 字节，SHA-256 `34ead8158c3558d6576207f0236ffbfa54ed26af7efba32acc9beb3636ee3f93` |
| 资源清单 | `resources/game/inventory.json`，schema 3，20,815 个输入 / 4,141,645,155 字节，SHA-256 `8d54314f153d7ab2a4164b4db3cb1c73a2183727db5c480ec8de7618d066e689` |
| 资源版本 | `134405862109014364` / `A162.D415.O170.V6` |
| 官方底包 | 1,703,386,193 字节；SHA-256 `ab9a6977a701aa6e7c4bef8777d47f0dde18910cfff21d8bc88c73908cdeb7ad` |
| 未签名单机 APK | 4,194,644,518 字节；SHA-256 `3adafd68fd9377baff4e19ca9249b0f59f07e0170678fc3ca4953964ebb6079a` |
| 应用身份 | `dev.fallstar.standalone`，桌面名称「星落单机版」 |
| 当前功能 | 本地账号、原版主页、成员列表、初始角色详情及返回／主页／快捷菜单 |

新账号为 UID 10001「单机玩家」，账号 3 级、初始角色 1 级。战斗、抽卡、完整养成等仍待开发。上表的 APK 身份用于比较分仓构建与前序验收产物，实际验证范围见[分仓验收记录](base-program-migration-acceptance.md)。

已签名的 `0e499a…` 在分仓前的目录化验收中完成 MuMu 断网首次准备、主页／成员／初始详情、原导航实点、断网冷启与业务档案核对。其源码、资源和设备范围见[目录化接入验收](directory-base-acceptance.md)，更早的设备记录见[原主页验收](standalone-home-acceptance.md)。自己生成的新签名包，应按第 8 节记录自己的设备结果。

官方 APK 是构建输入，准备工具从真实 APK 文件、完整 bundle 与小型容器元数据中无损重建它。安装最终单机 APK 后，资源由 APK 自身提供，运行不需要再安装官方 App，也不需要电脑启动服务。

## 2. 准备工具和空间

建议给工程所在磁盘预留 **40 GB 以上**可用空间。两仓固定输入合计约 4.35 GB，Git 实际下载量由压缩和检出历史决定。Git 对象、工作树、底包缓存、扩展资源卷及未签名／对齐／已签名三个 APK 会同时占空间。下载和构建期间保留这些文件，便于校验与重试。

| 工具 | 版本及用途 | 获取方式 |
| --- | --- | --- |
| Git | 克隆、子模块、分支与 PR | [Git 官方下载](https://git-scm.com/downloads)；Windows 安装 Git for Windows |
| Python | CPython **3.13**；基线实测 **3.13.5** | [Python 3.13.5](https://www.python.org/downloads/release/python-3135/)，Windows 选择与本机架构匹配的安装器 |
| Lua | **5.4**；基线实测 **5.4.8**，用于 Lua 回归 | [LuaBinaries 下载](https://luabinaries.sourceforge.net/download.html)，Windows x64 选择 `lua-5.4.8_Win64_bin.zip`；不要误用页面上的 5.5 包 |
| JDK | **17**，提供 `java`、`javac`、`keytool` | [Temurin JDK 17](https://adoptium.net/temurin/releases/?version=17) 等 JDK 17 发行版 |
| Android SDK | **Build Tools 35.0.0**；完整回归另需 **Platform 35**；安装设备需 **Platform-Tools** | [Android Studio](https://developer.android.com/studio) 的 SDK Manager |
| LLVM | `clang`、`ld.lld`、`llvm-readelf`；仅完整回归中的历史原生宿主测试需要，基线实测 Clang **23.1.4** | 基线使用 [llvm-mingw 20261020](https://github.com/mstorsjo/llvm-mingw/releases/tag/20261020) 的 Windows x64 UCRT 包；解压后将 `bin` 放入 PATH，确认含这三个程序 |
| MuMu 或 Android 测试设备 | 安装和实际界面／断网验收 | MuMu 需开启 ADB；使用兼容原客户端的设备环境 |
| GitHub 账号 | 推送分支、提交 PR 时使用 | 公开仓库克隆阶段可以不登录 |

在 Android Studio 的 SDK Manager 中记录 **Android SDK Location**；安装 Android 15 / API 35、Android SDK Platform-Tools，并在 SDK Tools 的包详情中选择 Android SDK Build-Tools **35.0.0**。项目直接使用这些工具，不通过 Android Studio 的项目构建按钮打包。SDK 管理方式参见 [Android 官方说明](https://developer.android.com/tools/sdkmanager)。

没有 LLVM 时仍可生成正式 packed APK，但部分历史测试会跳过；不能把有未说明跳过项的结果写成「完整环境全通过」。

## 3. 克隆源码并拉取对应资源

以下示例克隆源码并检出[分仓验收记录](base-program-migration-acceptance.md)对应的固定标签，再同步该版本记录的资源。若要构建当前 `main`，跳过获取标签和 detached 检出的四行，直接同步 `main` 记录的子模块。

```powershell
git clone https://github.com/luckyking232/starfall-standalone.git
if ($LASTEXITCODE) { throw 'source clone failed' }
Set-Location starfall-standalone -ErrorAction Stop
git fetch origin tag base-split-baseline-2026-12-12
if ($LASTEXITCODE) { throw 'baseline tag fetch failed' }
git switch --detach base-split-baseline-2026-12-12
if ($LASTEXITCODE) { throw 'baseline checkout failed' }
git rev-parse HEAD
git submodule sync --recursive
git submodule update --init --recursive --depth 1
if ($LASTEXITCODE) { throw 'fixed resource checkout failed' }
git rev-parse HEAD:resources/game
git -C resources/game rev-parse HEAD
git submodule status resources/game
```

两条资源提交查询应输出相同 SHA。`git submodule status` 正常行以空格开头，`-` 表示尚未初始化，`+` 表示工作树版本与主仓库记录不同。先处理版本差异，再准备资源。

固定复现使用 detached HEAD。留存本次实际的主仓库和子模块 SHA，后面的开发步骤仍从最新 `test` 创建功能分支。要复现分仓前的 schema 2 版本，按[历史固定标签的检出命令](directory-base-acceptance.md#固定复现基线)切换后使用该快照内的构建文档。

首次读取约 4.35 GB 原始输入对应的 Git 对象，耗时取决于网络。主仓库已设置浅子模块，命令显式加 `--depth 1`。旧分段和分仓前的程序文件保留在资源历史中，浅取减少历史下载。已有完整资源克隆的旧对象仍在本地，可用 `git -C resources/game rev-parse --is-shallow-repository` 查看检出是否为浅克隆。需要保留 `.git` 和 `resources/game`，GitHub 的 Download ZIP 只提供主仓库文件。用上面的固定提交更新命令保持源码与资源匹配。

新克隆也可用 `git clone --recurse-submodules --shallow-submodules https://github.com/luckyking232/starfall-standalone.git` 一次完成，此时以实际检出的源码与资源版本为准。

## 4. 配置本机环境

下面路径均为示例，换成自己的安装目录；无需建立维护者电脑上的 `E:/FallStar/starfall-offline` 等旧项目目录。后续命令在同一个 PowerShell 窗口执行；重新开窗口时重新配置环境变量和 `$python`。

```powershell
$env:JAVA_HOME = 'C:\tools\jdk-17'
$env:STARFALL_ANDROID_SDK = 'C:\tools\Android\Sdk'
$env:STARFALL_LUA = 'C:\tools\lua54\lua54.exe'
$env:Path = "$env:JAVA_HOME\bin;C:\tools\LLVM\bin;$env:Path"

git --version
py -3.13 --version
& $env:STARFALL_LUA -v
java -version
javac -version
clang --version
ld.lld --version
llvm-readelf --version

$buildTools = Join-Path $env:STARFALL_ANDROID_SDK 'build-tools/35.0.0'
Test-Path (Join-Path $buildTools 'zipalign.exe')
Test-Path (Join-Path $buildTools 'apksigner.bat')
Test-Path (Join-Path $env:STARFALL_ANDROID_SDK 'platforms/android-35/android.jar')
Test-Path (Join-Path $env:STARFALL_ANDROID_SDK 'platform-tools/adb.exe')
```

Python 应为 3.13，Lua 应为 5.4，Java/Javac 应为 17；四条 `Test-Path` 应输出 `True`。环境变量 `STARFALL_LUA` 填实际可执行文件路径，文件名不一定叫 `lua54.exe`。

创建项目独立 Python 环境并安装固定依赖：

```powershell
py -3.13 -m venv .venv
if ($LASTEXITCODE) { throw 'venv failed' }
$python = (Resolve-Path '.venv/Scripts/python.exe').Path
& $python -m pip install -r requirements.txt
if ($LASTEXITCODE) { throw 'dependency installation failed' }
& $python -m pip check
if ($LASTEXITCODE) { throw 'dependency check failed' }
```

后文直接调用 `$python`，不要求修改 PowerShell 执行策略或激活脚本。虚拟环境和依赖的说明见 [Python venv 文档](https://docs.python.org/3.13/library/venv.html)。不要自行升级 `requirements.txt` 中的包来复现基线。

## 5. 校验资源并还原底包

```powershell
& $python -m tools.prepare_resources
if ($LASTEXITCODE) { throw 'resource preparation failed' }
Get-FileHash -Algorithm SHA256 '.local/inputs/mumu-official-2.0.0-build23.apk'
```

准备工具对照固定身份校验主底包清单和 schema 3 资源清单，逐项验证两侧文件、冻结输入及原目录映射。工具从两边真实文件重建官方 APK，通过整包 SHA-256 校验后才原子发布缓存，同时从冻结资源生成 55 份回归使用的原版 Lua／配置参考。复用正确底包缓存前仍会校验两侧输入。若清理过 `.local/inputs` 或 `.local/reference`，同步子模块后重新运行本节命令即可恢复。

| 结果 | 位置 |
| --- | --- |
| 官方 APK 的程序与重建信息 | `base/official-build23/`，含 `apk/` 中的非 `assets/` 文件、`manifest.json`、`metadata/` |
| 官方 APK 的原包资源与完整 bundle | `resources/game/base/official-build23/apk/assets/`、`resources/game/base/official-build23/bundles/` |
| 原 AB／目录输入 | `resources/game/frozen/`，7,528 个散文件，保持原字节 |
| 校验还原的官方底包 | `.local/inputs/mumu-official-2.0.0-build23.apk` |
| 生成的 Lua／配置参考 | `.local/reference/` |

底包 SHA-256 应与第 1 节一致。命令失败时先检查主仓库与子模块版本、两侧文件是否缺失或损坏，以及重压缩环境是否兼容。默认路径已把输入和输出分开。仅还原官方 APK、指定输入位置或排查输出路径时，见[构建手册](build.md#2-获取和校验固定输入)。

此步骤准备的是**电脑上的构建输入**。设备安装最终 APK 后，首次启动的资源准备由 APK 自身完成，不需要手工向模拟器拷贝 AB。

## 6. 运行回归并生成未签名 APK

准备完工具和资源后运行全套回归：

```powershell
& $python -m pytest -q -rs --tb=short
if ($LASTEXITCODE) { throw 'regression tests failed' }
```

分仓后的回归范围见[分仓验收记录](base-program-migration-acceptance.md)，前序隔离克隆的测试数量、工具和跳过原因见[目录化接入验收](directory-base-acceptance.md#完整验证)。运行时按实际结果记录通过数、跳过项及原因。若需跑到 SDK、Lua 或 LLVM 相关用例，先补齐相应工具。

正式构建运行：

```powershell
& $python -m tools.compose_packed_runtime
if ($LASTEXITCODE) { throw 'runtime composition failed' }
& $python -m tools.build_packed --build --runtime-source-file .local/packed-build/standalone.lua
if ($LASTEXITCODE) { throw 'packed APK build failed' }
Get-Item '.local/packed-build/starfall-packed-unsigned.apk' | Select-Object Length
Get-FileHash -Algorithm SHA256 '.local/packed-build/starfall-packed-unsigned.apk'
```

| 输出 | 含义 |
| --- | --- |
| `.local/packed-build/standalone.lua` | 由当前运行层和 seed 组合出的源码 |
| `.local/packed-build/playerassets.assets` | 原资源前缀及 7,523 个追加 bundle 的资源卷 |
| `.local/packed-build/starfall-packed-unsigned.apk` | 未签名单机 APK，不能直接作为最终安装包 |
| `.local/packed-build/inventory.json` | 实际输入、资源卷、运行层及 APK 的大小与散列记录 |

未改动基线源码且使用对应工具时，未签名 APK 应与第 1 节的大小和 SHA-256 一致。功能改动后应记录新产物及测试结果。打包器还会校验原六个 DEX、38 个库和运行层字节位置等合同条件。

只改源码、暂不拉大资源的贡献者，可先运行[构建手册中的源码检查](build.md#源码检查)；GitHub `Source checks` 使用这一较小范围。它不代替上面的完整资源回归、APK 构建或设备测试。

## 7. 用自己的开发证书签名

在同一 PowerShell 窗口运行。第一次执行会创建 `.local/keystore/dev.jks`，交互输入证书信息和密码；后续保留并复用它，别每次重新生成。`local-dev` 是下面命令约定的密钥别名。

```powershell
$buildTools = Join-Path $env:STARFALL_ANDROID_SDK 'build-tools/35.0.0'
$unsigned = '.local/packed-build/starfall-packed-unsigned.apk'
$aligned = '.local/packed-build/starfall-packed-aligned.apk'
$signed = 'dist/starfall-standalone-home.apk'
$key = '.local/keystore/dev.jks'
New-Item -ItemType Directory -Force .local/keystore, dist | Out-Null

if (-not (Test-Path -LiteralPath $key)) {
    keytool -genkeypair -storetype JKS -keystore $key -alias local-dev -keyalg RSA -keysize 2048 -validity 10000
    if ($LASTEXITCODE) { throw 'keytool failed' }
}
& (Join-Path $buildTools 'zipalign.exe') -P 16 -f 4 $unsigned $aligned
if ($LASTEXITCODE) { throw 'zipalign failed' }
& (Join-Path $buildTools 'apksigner.bat') sign --ks $key --ks-key-alias local-dev --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true --v4-signing-enabled false --out $signed $aligned
if ($LASTEXITCODE) { throw 'APK signing failed' }
& (Join-Path $buildTools 'apksigner.bat') verify --verbose --print-certs $signed
if ($LASTEXITCODE) { throw 'signature verification failed' }
& (Join-Path $buildTools 'zipalign.exe') -c -P 16 4 $signed
if ($LASTEXITCODE) { throw 'alignment verification failed' }
& $python -m tools.build_packed --verify-apk $signed --runtime-source-file .local/packed-build/standalone.lua
if ($LASTEXITCODE) { throw 'runtime verification failed' }
Get-FileHash -Algorithm SHA256 $signed
```

最后的运行层检查应显示 `assets/standalone.lua` 位于 **byte 128**，长度和内容匹配。顺序是 **生成未签名包 → zipalign → 签名 → 验证**；签名后不再改写或重新压缩 APK。该顺序也符合 [Android apksigner 文档](https://developer.android.com/tools/apksigner)。

最终安装包是 `dist/starfall-standalone-home.apk`。自己的证书与维护者证书不同，最终**已签名** APK 的 SHA-256 可以不同；前一节的固定散列针对未签名基线。密钥、密码、生成 APK 和设备个人数据留在本机，`.gitignore` 已覆盖常用产物路径。

## 8. 安装到 MuMu 并验收

启动测试实例并开启 ADB。以下使用 Android SDK 的 ADB，实例端口要以自己的 MuMu 设置为准；`127.0.0.1:16384` 只是维护者实例曾使用的地址。

```powershell
$adb = Join-Path $env:STARFALL_ANDROID_SDK 'platform-tools/adb.exe'
& $adb devices -l
```

若实例尚未列出，先按自己的端口执行 `adb connect`，例如：

```powershell
& $adb connect 127.0.0.1:16384
& $adb devices -l
```

确认状态为 `device` 后，输入列表中的**设备序列号**并安装：

```powershell
$serial = Read-Host '输入 adb devices 显示的测试设备序列号'
$apk = (Resolve-Path 'dist/starfall-standalone-home.apk').Path
& $adb -s $serial install -r $apk
if ($LASTEXITCODE) { throw 'APK installation failed' }
& $adb -s $serial shell pm path dev.fallstar.standalone
```

安装应显示 `Success`，桌面出现「星落单机版」，可与官方版并存。先完成下面的断网检查，再首次启动。

首次验收建议使用新测试实例，保留已有存档。按下面顺序记录设备、APK SHA-256、操作和结果：

1. 在模拟器／设备内开启飞行模式，并关闭 Wi-Fi 与移动数据，确认设备没有默认网络；电脑保持联网下载工具不算设备断网。
2. 此时首次点击「星落单机版」，完成 APK 自身的准备。在选档页新建或选择现有档案后进入主页。首次验收不预先向设备推送资源或账号文件。
3. 打开成员列表与初始角色详情，实点原返回、主页、快捷菜单，检查界面进出闭环。
4. 完全退出应用进程后，在断网状态冷启动，确认登录页等待玩家选档。按[存档管理](save-manager.md)核对切换、退出、删除及恢复，只用临时测试档验证永久删除。
5. 记录首次准备、冷启、导航和持久化分别是否通过。只运行进程、看到启动图或通过宿主测试，不能填写为设备验收通过。

ADB 仍连接时，可在首次启动和冷启前后执行 `& $adb -s $serial shell dumpsys connectivity` 保存网络状态。目录化验收使用的 MuMu Android 15 在断网时输出 `Active default network: none`。遇到 ADB 断连时，通过下面的本机管理通道核对实际网络状态。

目录化验收使用的 MuMu 实例只有一张虚拟 Wi-Fi 网卡，关闭 Wi-Fi 会同时中断 ADB TCP 通道。此时保留断网，通过 MuMu 的本机管理通道查询和控制。以下路径换成本机实际安装位置，实例编号必须与刚安装的测试实例一致，先用 `info` 核对名称和端口。

```powershell
$mumuManager = 'C:\Program Files\Netease\MuMu\nx_main\MuMuManager.exe'
$vmIndex = [int](Read-Host '输入刚安装APK的MuMu测试实例编号')
& $mumuManager info -v $vmIndex
& $mumuManager sh -v $vmIndex -c 'settings get global airplane_mode_on'
& $mumuManager sh -v $vmIndex -c 'settings get global wifi_on'
& $mumuManager sh -v $vmIndex -c 'settings get global mobile_data'
& $mumuManager sh -v $vmIndex -c 'dumpsys connectivity'
```

保存首启前和冷启前后的输出。飞行模式、Wi-Fi、移动数据应分别为 `1`、`0`、`0`，并确认无默认网络。继续在模拟器窗口中点「星落单机版」，实测主页、成员、详情和导航。冷启时可以使用同一本机管理通道，先确认进程被停，再重新打开原启动 Activity：

```powershell
& $mumuManager sh -v $vmIndex -c 'am force-stop dev.fallstar.standalone'
& $mumuManager sh -v $vmIndex -c 'pidof dev.fallstar.standalone'
& $mumuManager sh -v $vmIndex -c 'am start -W -n dev.fallstar.standalone/com.pn.sdk.activitys.PnAppStartUpActivity'
```

强停后的 `pidof` 应为空，重新打开后等待原加载结束并实际进入主页。验收后停止测试应用，将飞行模式、Wi-Fi 和移动数据恢复到测试前记录的值，再关闭该测试实例。

`INSTALL_FAILED_UPDATE_INCOMPATIBLE` 通常表示已有单机版使用另一把签名密钥。使用同一开发密钥重打，或先在独立测试实例安装；需要切换签名时先安排存档备份。不要为处理签名冲突直接清空已有用户数据，也不要卸载官方 App。

## 9. 从固定快照转入日常开发

开工前读 [STATE.md](../STATE.md)、[CORRECTIONS.md](../CORRECTIONS.md)、[运行合同](../config/runtime-contract.json)和当前 [README](../README.md)。基线复现完成后，功能开发从最新 `test` 创建临时分支。下面 A、B **按自己的权限选一种**。

需要持久化的改动先核对 [T01 存档接入说明](profile-transactions.md)。PR 请写明字段归属、动作标识、重复提交与冷启恢复的测试结果。

先设置自己的 Git 提交身份；使用真实可用邮箱或 GitHub 提供的 noreply 邮箱：

```powershell
git config user.name 'YOUR_DISPLAY_NAME'
git config user.email 'YOUR_EMAIL_OR_GITHUB_NOREPLY'
$featureBranch = 'feature/yourname-member-detail'
```

把示例姓名、邮箱与分支中的 `yourname` 换成自己的值；每个功能使用独立分支。

### A. 有主仓库写权限的协作者

完成维护者的仓库协作邀请后，前面的 `origin` 仍指向主仓库：

```powershell
$sourceRemote = 'origin'
git fetch origin
git switch --no-track -c $featureBranch origin/test
git submodule update --init --recursive --depth 1
```

### B. 没有主仓库写权限的 Fork 贡献者

先在 GitHub 对**源码仓库**点击 Fork，建立自己账号下的 `starfall-standalone`。普通源码开发不用另 Fork 资源仓库，也不用重新下载一份资源。复用前面已经克隆的工程，把主仓库远端命名为 `upstream`，自己的 Fork 命名为 `origin`：

```powershell
$githubUser = 'YOUR_GITHUB_LOGIN'
git remote rename origin upstream
git remote add origin "https://github.com/$githubUser/starfall-standalone.git"
$sourceRemote = 'upstream'
git fetch upstream
git switch --no-track -c $featureBranch upstream/test
git submodule update --init --recursive --depth 1
git remote -v
```

确认 `origin` 是自己的 Fork、`upstream` 是 `luckyking232/starfall-standalone`。这些远端只需配置一次；已配置过的工程不要重复 `remote add`。这也适用于 Fork 初始只复制了 `main` 的情况，功能分支直接从上游 `test` 创建。原理见 [GitHub Fork 远端说明](https://docs.github.com/en/pull-requests/how-tos/work-with-forks/configuring-a-remote-repository-for-a-fork)。

两种模式下资源子模块均使用自己的绝对 HTTPS URL，继续由主仓库提交固定版本。切换到最新 `test` 后，如果资源或构建代码有更新，重新执行第 5–8 节相应的准备、测试和构建。

## 10. 改哪些文件，怎样判定功能完成

| 位置 | 用途 |
| --- | --- |
| `runtime/StandaloneBootstrap.lua` | 本地账号、原界面消费者及请求处理的主要运行逻辑 |
| `runtime/PackedStore.lua`、`runtime/StandaloneJson.lua` | 存档、持久化与数据编码 |
| `runtime/StandaloneWallet.lua`、`runtime/StandaloneItems.lua` | [统一扣发、物品实例和原版缓存同步](wallet-energy.md) |
| `runtime/StandaloneClock.lua`、`runtime/StandaloneEnergy.lua` | 本地时钟、理性恢复和购买，也可作为接入钱包的示例 |
| `config/local-seed.json` | 新账号初始状态；已有存档不会靠改 seed 自动重置 |
| `tools/compose_packed_runtime.py`、`tools/build_packed.py` | 正式运行层组合及打包入口 |
| `tests/` | Python、Lua、原版消费者、资源及打包回归 |
| `base/official-build23/` | 原 APK 的程序、容器元数据与重建清单 |
| `resources/game/` | 原包资源与冻结增量子模块 |

`host/`、`native/`、`tools/build.py` 等还保留早期实验与测试，正式产物以运行合同声明的 packed 入口为准。

每个功能 PR 都写清入口、原版行为依据、共享状态和受影响界面，并验证成功、失败、中断及重启后的结果。例如抽卡功能的完成链应覆盖：

**抽卡结果 → 卡牌归属写入 → 成员页出现角色卡 → 详情可见 → 退出重进仍保留**。

凡是消耗物品或发放堆叠物的玩法，在当前档的同一笔事务里调用 `shared.wallet.apply`。以招募为例，扣券或扣欧泊、发放物品、成员入队前的持有记录、保底和抽取结果都要一起保存。任一步失败都返回错误。同一操作重试时读取回执，不能重新扣费或随机。接入示例及失败用例见[钱包接入说明](wallet-energy.md#给接入新玩法的开发者)。

还应验证扣费或请求失败时状态保持一致、重复操作的行为，以及返回／主页导航。单个接口返回成功只完成了链中的一环。界面改动附可复现的实点轨迹或截图，说明与原版配置、消费者或视频片段的对应关系。

每次改运行层后重新运行 `tools.compose_packed_runtime` 再打包；生成的 `.local/packed-build/standalone.lua` 是输出，不作为修改源码的入口。

## 11. 测试、提交并发 PR 到 test

按影响范围运行第 6 节的回归。改动运行层、资源、打包或设备行为时，补充完整构建和相应设备验证；只写文档时检查链接、命令和差异。测试或构建失败时先处理原因。

下面假设修改了运行层与对应测试，`git add` 的文件名按自己实际改动调整：

```powershell
git status --short
git diff --check
git diff
git add -- runtime/StandaloneBootstrap.lua tests/test_packed_runtime.py
git diff --cached --check
git diff --cached --stat
git commit -m 'feat: implement member detail behavior'
git push -u origin $featureBranch
```

提交前核对暂存区。源码、测试和必要文档可以提交；个人存档、账号凭据、抓包、设备原始日志、录像、证书私钥和生成 APK 保留本地。不要使用 `git add -f` 把这些产物加入仓库。

在 GitHub 点击 Compare & pull request，确认：

- **目标仓库**：`luckyking232/starfall-standalone`；**base 分支**：`test`。
- A 模式的 head 是主仓库中自己的功能分支；B 模式选择 compare across forks，head 是自己 Fork 的功能分支。
- 描述写明改动、原版依据、完整操作链，以及实际运行的测试、构建和设备结果；未验证的项目明确写未验证。

可在描述中使用以下内容框架：

```text
改动与触发场景：
原版依据：
关联状态／界面：
成功与失败流程：
测试命令及结果（含跳过项）：
APK／资源版本与设备操作结果：
未覆盖内容：
```

使用 GitHub CLI 的贡献者可先 `gh auth login`，把描述写入本地 `.local/pr-body.md`，再按权限选择一条：

```powershell
# A：主仓库内的功能分支
gh pr create --repo luckyking232/starfall-standalone --base test --head $featureBranch --title 'feat: member detail' --body-file .local/pr-body.md

# B：自己的 Fork 分支；$githubUser 来自第 9 节
gh pr create --repo luckyking232/starfall-standalone --base test --head "${githubUser}:$featureBranch" --title 'feat: member detail' --body-file .local/pr-body.md
```

GitHub 会运行 `Source checks`。维护者评审通过且检查成功后，使用 **Squash and merge** 合入 `test`。`test` 要求线性历史和与最新目标同步，不能直接 push。

若其他人的 PR 已先合入 `test`，在自己的功能分支上同步，解决冲突、重新测试并 push；不用把 `main` 合回 `test`：

```powershell
git fetch $sourceRemote
if ($LASTEXITCODE) { throw 'fetch failed' }
git merge "$sourceRemote/test"
if ($LASTEXITCODE) { throw 'Resolve and commit merge conflicts, then rerun validation before pushing' }
git submodule update --init --recursive --depth 1
if ($LASTEXITCODE) { throw 'submodule update failed' }
& $python -m pytest -q -rs --tb=short
if ($LASTEXITCODE) { throw 'updated branch regression failed' }
```

资源、运行层或打包改动还需按第 5–8 节重新准备／构建和对应设备验收。完成本次所需验证后再执行 `git push`，更新 PR。

PR 合入后停止往该功能分支追加工作。主仓库内临时分支会自动清理；Fork 的分支由贡献者在确认 PR 已合并后清理。下个功能重新 fetch 上游并从最新 `test` 创建新分支。

## 12. 维护者晋级 main，以及资源更新

普通贡献者完成到 `test` 的 PR。维护者在 `test` 核对相应的全量回归、APK 和设备证据，再发起 **同一主仓库 `test` → `main`** 的 PR。使用 CLI 时：

```powershell
gh pr create --repo luckyking232/starfall-standalone --base main --head test
```

维护者确认实际来源为本仓库的 `test`，审查工作流修改，并等最新合并版本的 `Source checks` 通过；晋级选择 **Create a merge commit**。长期保留 `test` 和 `main`，只清理临时分支。`main` 允许 Merge 且不要求 `test` 先合回 `main` 的晋级提交，支持持续重复晋级。

资源仓库先经临时分支 PR → `test` → `main` 发布经过核验的提交。主仓库随后按相同流程更新子模块引用、清单身份及相关版本／格式约束，并完成固定输入准备、全量回归和构建。具体引用命令见[协作手册](collaboration.md#更新资源)。

## 13. Linux/macOS 命令差异

第 3 节的 Git 命令通用，`Set-Location` 换成 `cd`。Python 和环境变量示例如下，路径换成本机安装；随后使用这里的 `$python`，无需 Windows 的 `&` 调用符：

```sh
export JAVA_HOME=/path/to/jdk-17
export STARFALL_ANDROID_SDK=/path/to/android-sdk
export STARFALL_LUA=/path/to/lua5.4
export PATH="$JAVA_HOME/bin:/path/to/llvm/bin:$PATH"
python3.13 -m venv .venv
python="$PWD/.venv/bin/python"
"$python" -m pip install -r requirements.txt
"$python" -m pip check
"$python" -m tools.prepare_resources
"$python" -m pytest -q -rs --tb=short
"$python" -m tools.compose_packed_runtime
"$python" -m tools.build_packed --build --runtime-source-file .local/packed-build/standalone.lua
```

签名时使用 SDK `build-tools/35.0.0/zipalign` 和 `apksigner`，去掉 `.exe`／`.bat`；密钥、输入输出与参数顺序沿用第 7 节。ADB 位于 `platform-tools/adb`。比较散列可用 `sha256sum`，macOS 可用 `shasum -a 256`。

目录化历史基线的托管源码 CI 在 Linux 上通过，原底包在 WSL 完整重建，完整单机 APK 构建、签名和 MuMu 验收在 Windows 完成。分仓之后的实际测试环境见[分仓验收记录](base-program-migration-acceptance.md)。

## 14. 常见卡点

| 现象 | 处理 |
| --- | --- |
| `resources/game` 是空目录 | 使用 Git 克隆，运行 `git submodule update --init --recursive --depth 1`；不要只下载源码 ZIP |
| 清单、底包目录文件或冻结资源散列不匹配 | 核对主仓库 `base/official-build23/`、记录的 gitlink 和子模块 HEAD，保留报错并恢复成对的固定输入后重新准备 |
| PowerShell 禁止运行 `Activate.ps1` | 使用第 4 节的 `$python` 直接调用虚拟环境，无需改变系统执行策略 |
| Lua/SDK/LLVM 测试跳过 | 看 `pytest -rs` 原因，补齐对应工具或明确说明范围；Lua 要求 5.4 |
| `cache` 或输出路径被拒绝 | 使用默认 `.local` 布局，使缓存、构建输出和参考目录同时与主侧底包和资源侧输入分离 |
| 签名或对齐后 byte 128 检查失败 | 核对 SDK 35.0.0、构建／对齐／签名顺序与当前生成的 runtime；保留候选，不用其他 ZIP 工具重压 |
| APK 安装提示签名冲突 | 复用原开发密钥或改用新测试实例；先处理存档备份，再决定如何切换签名 |
| push `test/main` 被拒绝，或 PR 目标误设 `main` | 从功能分支向 `test` 提 PR；晋级由同仓库 `test` 向 `main` 发起 |
| GitHub 下载连接失败 | 检查自己的网络与代理。需要时只对该次 Git 命令设置代理，端口使用自己的配置；原始输入约 4.35 GB，使用浅子模块并注意流量 |
| MuMu 断网后 ADB 一直等待或变成 offline | 保持设备断网，改用第 8 节的 `MuMuManager sh` 本机管理通道，不以断连代替网络状态证明 |

复现问题时提供源码提交、子模块提交、工具版本、完整命令、错误和测试跳过原因；涉及设备时补充 APK SHA-256 与实际操作。敏感原始数据留在本地，PR 只写可公开的复现摘要。
