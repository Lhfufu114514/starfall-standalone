# 本地构建星落单机版

第一次参加项目，请先按[新开发者完整流程](developer-guide.md)从工具安装走到设备验收；本文保留构建参数、输入校验和本地签名的技术说明。

在主仓库根目录执行以下步骤。正式入口是 `python -m tools.build_packed`，保留原客户端启动入口和 xasset 资源读取路径。`tools/build.py`、`host/` 和 `native/` 属于 [早期 NativeActivity 试验](research/native-host-contract-v1.json)，相关测试仍保留。

## 1. 准备工具

| 用途 | 工具 |
| --- | --- |
| 准备资源和构建未签名 APK | Git、CPython 3.13、[固定 Python 依赖](../requirements.txt)。目录化历史基线使用 Windows 3.13.5/zlib 1.3.1 与 WSL 3.13.15/zlib 1.3.2 验证底包重建 |
| Lua 源码和原版消费者回归 | Lua 5.4（已验证 5.4.8）。显式设 `STARFALL_LUA`，或在 `PATH` 上提供 `lua5.4`、`lua54`、`lua` |
| 本地签名及完整宿主测试 | JDK 17、Android SDK Build Tools 35.0.0。全量测试另需 Android SDK Platform 35 |
| 历史原生宿主测试 | `PATH` 上的 LLVM `clang`、`ld.lld`、`llvm-readelf`（已验证 Clang 23.1.4） |

Windows PowerShell 可用下列方式选择自己的工具安装。把示例路径换成实际安装位置。SDK 也可由 `ANDROID_HOME` 或 `ANDROID_SDK_ROOT` 指定，JDK 可以直接在 `PATH` 上发现。

```powershell
$env:STARFALL_LUA = 'C:\tools\lua54\lua54.exe'
$env:STARFALL_ANDROID_SDK = 'C:\tools\Android\Sdk'
$env:JAVA_HOME = 'C:\tools\jdk-17'
$env:Path = "$env:JAVA_HOME\bin;C:\tools\llvm\bin;$env:Path"
```

使用独立 Python 虚拟环境。在 Windows PowerShell 运行 `py -3.13 -m venv .venv`，再执行 `.\.venv\Scripts\Activate.ps1`。在 Linux 上运行 `python3.13 -m venv .venv`，再执行 `source .venv/bin/activate`。然后安装依赖。

```sh
python -m pip install -r requirements.txt
```

## 2. 获取和校验固定输入

首次执行 `git clone --recurse-submodules --shallow-submodules https://github.com/luckyking232/starfall-standalone.git` 并进入 `starfall-standalone`。已有源码仓库在切换分支或更新主仓库后同步子模块。

```sh
git submodule update --init --recursive --depth 1
git submodule status resources/game
python -m tools.prepare_resources
```

| 项目 | 位置和校验 |
| --- | --- |
| 主底包目录 | `base/official-build23`，含原 `apk/` 的非 `assets/` 文件、两份二进制容器元数据和原清单，共 850 文件 / 210,027,675 字节 |
| 主底包清单 | `base/official-build23/manifest.json`，`apk-directory-v1`，8,777,034 字节，SHA-256 `34ead8158c3558d6576207f0236ffbfa54ed26af7efba32acc9beb3636ee3f93` |
| 资源底包目录 | `resources/game/base/official-build23`，含 `apk/assets/` 和 `bundles/`。子模块提交由主仓库 gitlink 固定 |
| 固定资源清单 | `resources/game/inventory.json`，schema 3，只列资源侧文件，共 20,815 项 / 4,141,645,155 字节，SHA-256 `8d54314f153d7ab2a4164b4db3cb1c73a2183727db5c480ec8de7618d066e689` |
| 冻结增量 | `resources/game/frozen`，版本 `134405862109014364`（`A162.D415.O170.V6`），7,528 个散文件 |
| 还原的官方底包 | `.local/inputs/mumu-official-2.0.0-build23.apk`，1,703,386,193 字节，SHA-256 `ab9a6977a701aa6e7c4bef8777d47f0dde18910cfff21d8bc88c73908cdeb7ad` |
| 测试参考 | `.local/reference`，从两份固定原版 bundle 提取 110 个 Lua 消费者与配置，并转换为标准 Lua 5.4 可读的格式以执行宿主回归 |

`tools.prepare_resources` 根据主仓库的固定身份校验主底包清单和资源清单。资源清单的 `officialApk` 也记录主清单的大小和 SHA-256。底包文件按逻辑路径绑定到唯一来源，`apk/assets/` 和 `bundles/` 从资源侧读，其余从主侧读。工具验证两边的文件集合、逐项散列、冻结清单、原 `PlayerAssets` 路径映射及容器布局，从真实文件生成原压缩流与完整官方 APK。原包整包校验通过后才原子发布缓存。已有缓存命中前也先验证固定输入，任一侧缺失、损坏、错放或多出文件均会报错。未签名构建的对照身份与实测范围见[底包分仓验收](base-program-migration-acceptance.md)。

两边均用普通 Git 保存。主仓库 `/base/**` 用 `binary -filter` 保留原字节，包括 7 个含 CRLF 的原文件。旧 33 段和分仓前的程序文件留在 Git 历史中，浅子模块减少新克隆的历史下载，已有完整资源克隆继续保留旧对象。首次检出、构建和签名会同时占用 Git 对象、工作树、底包缓存、扩展资源卷和多个约 4.2 GB 的 APK 文件，建议预留 40 GB 以上空间。

默认从当前源码检出的 `base/official-build23` 和 `resources/game` 读取。准备器的 `--base-root` 或 `STARFALL_BASE_ROOT` 可以指定同一版主底包目录。`STARFALL_RESOURCE_ROOT` 仍可供准备与构建共同使用，也可分别给准备传 `--resource-root PATH`、给构建传 `--stage-root PATH/frozen`。参数和环境变量都接受原始入口路径并检查重定向。两侧输入须是互不重叠的普通目录，工具拒绝链接、junction 和路径别名。

```sh
python -m tools.prepare_resources --base-root base/official-build23 --resource-root resources/game
```

若准备时另设 `--cache-root PATH`，构建时用 `--source PATH/mumu-official-2.0.0-build23.apk`。缓存、参考、组合 Lua 和打包输出需与两侧的固定输入目录分开，输出目录和输入目录互不包含。例如资源在 `resources/game` 时，`--cache-root ./resources` 会被拒绝。

只研究底包还原时，也可直接调用目录化工具，输出路径须尚不存在：

```sh
python -m tools.apk_directory restore --manifest base/official-build23/manifest.json --asset-root resources/game/base/official-build23 --output .local/restore/original.apk
```

日常构建使用 `tools.prepare_resources`，由它校验两份固定清单、管理缓存和生成参考。准备器继续支持旧 schema 1 的分段输入和 schema 2 的单目录输入。需要原样复现 schema 2 基线时，使用[历史固定标签](directory-base-acceptance.md#固定复现基线)及该标签内的手册。

## 3. 运行检查

### 源码检查

GitHub Actions 的 `Source checks` 使用 Python 3.13、Lua 5.4 和小型测试夹具。运行同一批本地测试时可使用尚未初始化子模块的工作树。以下为 Bash 写法，PowerShell 可把参数写在同一行。

```sh
python -m pytest -q -rs --tb=short \
  tests/test_package_apk.py tests/test_resource_chunks.py tests/test_apk_directory.py \
  tests/test_prepare_resources.py tests/test_progress_site.py \
  tests/test_packed_runtime.py tests/test_packed_store.py \
  tests/test_build_packed.py::test_large_offsets_keep_exact_integers_and_the_original_video_entry \
  tests/test_build_packed.py::test_duplicate_packed_key_is_rejected \
  tests/test_build_packed.py::test_append_verifies_unityfs_prefix_and_the_input_digest \
  tests/test_build_packed.py::test_first_entry_is_stored_at_128_and_preserves_original_payloads \
  tests/test_build_packed.py::test_login_stub_stays_in_the_textasset_slot \
  tests/test_build_packed.py::test_packed_cli_keeps_outputs_outside_fixed_resources \
  tests/test_build_packed.py::test_packed_cli_emits_stub_in_output_parent_of_resources \
  tests/test_build_packed.py::test_packed_cli_protects_the_program_base
```

### 本地全量测试

资源准备完成后，装齐 Lua、Android SDK、JDK 和 LLVM，再运行全套测试。`-rs` 会列出跳过项及原因，汇报结果时注明。全量测试增加真实冻结资源、原版 Lua 消费者、JVM、原生宿主和 Android 签名对齐夹具等校验。

```sh
python -m pytest -q -rs --tb=short
```

## 4. 本地构建和签名

```sh
python -m tools.compose_packed_runtime
python -m tools.build_packed --build --runtime-source-file .local/packed-build/standalone.lua
```

核心输出为 `.local/packed-build/starfall-packed-unsigned.apk` 和同目录的 `inventory.json`。复现时用相同源码、资源和工具版本构建，核对未签名包清单中的资源卷、APK 条目、原六个 DEX 和 38 个原生库的压缩载荷散列。原官方底包仍在缓存目录。以下用本机开发证书和 Android 工具生成 `dist/starfall-standalone-home.apk`。

PowerShell 示例使用第 1 节配置的 SDK 和 JDK。`keytool` 仅在首次创建开发密钥时运行，交互读取口令。后续本地升级继续使用同一把开发密钥。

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
if ($LASTEXITCODE) { throw 'apksigner sign failed' }
& (Join-Path $buildTools 'apksigner.bat') verify --verbose --print-certs $signed
if ($LASTEXITCODE) { throw 'apksigner verify failed' }
& (Join-Path $buildTools 'zipalign.exe') -c -P 16 4 $signed
if ($LASTEXITCODE) { throw 'zipalign verification failed' }
python -m tools.build_packed --verify-apk $signed --runtime-source-file .local/packed-build/standalone.lua
```

在 Linux 上调用 SDK 同目录下的 `zipalign`、`apksigner`，使用同样的参数与顺序。最后一条应显示 `assets/standalone.lua` 仍从 APK 第 128 字节开始且内容匹配。最终 APK 的文件散列随证书和签名工具而变。自己生成的开发证书有独立身份，覆盖升级需要与现有安装使用同一签名。密钥、口令与本地 APK 都留在本机。

签名校验是宿主证据。安装后另行验收独立包名、断网首次准备和冷启、原界面导航实点及存档重启。已有 [MuMu 验收记录](standalone-home-acceptance.md) 标出当时的 APK 散列，`dist` 和 `.local` 下的文件与设备详细证据由维护者本地保存。
