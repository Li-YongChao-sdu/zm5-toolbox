# 异地部署 / 环境搭建（另一台 Windows 电脑）

> 本文只讲「怎么把仓库跑起来」。开发依据是 [DEV.md](DEV.md)，代码约束见 [STYLE.md](STYLE.md)，
> 执行纪律见根目录 `AGENTS.md`；**安卓部分单独成册**：[SETUP-ANDROID.md](SETUP-ANDROID.md)。

## 0. 仓库里有什么 / 没有什么

仓库**只提交项目代码与结论**：

| 已提交 | 说明 |
|--------|------|
| `app/` | Flutter 工程（`lib/` 源码 + `test/` 单测 + `assets/` 配置表 + `windows/` runner） |
| `tools/` | Python 工具：probe / caps / docs / golden / parity / refimpl（协议参考）/ routes |
| `swf/` | SWF 工作台脚本（`scripts/`「唯一路径源」+ `VERSION` + `README`）；反编译数据在 `swf/` 下的忽略子目录 |
| `docs/` `AGENTS.md` `README.md` `opencode.jsonc` | 文档、规则与 opencode 配置 |
| `scripts/` | 入口脚本：`env.ps1`（环境）+ `build.ps1` / `run.ps1`（Windows）+ `build-android.ps1`（安卓） |
| `.opencode/{skills,agents}/` | opencode 技能与 agent |

| 忽略（本机自行准备，根 `.gitignore` 只忽略目录） | 说明 |
|--------|------|
| `toolchain/` | 全部第三方工具 / 依赖：Flutter、`pub-cache`、安卓 `jdk17` `android-sdk` `gradle-home`（按 [SETUP-ANDROID.md](SETUP-ANDROID.md) 重建）、SWF 反编译 `ffdec` `jre17`、`dl/`（安装包缓存）；机器专属的 `env.local.ps1` |
| `ref/` | 参考资料：`zmBox/`（git clone 的第三方启动器）+ 历史转存 |
| `worktrees/` | 并行工作区（git worktree，见 `docs/WORKSPACE.md`） |
| `tmp/` | 临时品（`scratch/`）与归档（`archive/`） |
| `dist/` | 构建产物，**一个工具一个目录**。`dist\windows\` = `scripts/build.ps1` 的产物（顶层 exe + DLL、`runtime\` = Flutter 运行时包、`data\` = **用户数据，脚本不碰**）；`dist\android\` = `scripts/build-android.ps1` 的产物（release APK + `run.bat` 启动脚本）；`dist\route-sniffer\` = `scripts/build-route-sniffer.ps1` 的产物（抓包程序 + `data\` 抓包导出，**重建不删**）；`dist\zm5-tools\` = `scripts/build-zm5-tools.ps1` 的产物（只读资料工具，JSON 全内置，无用户数据）。四者互不覆盖。 |
| `__pycache__/` | Python 缓存 |

> Flutter 自身的构建缓存由 `app/.gitignore` 与 `app/{android,ios,windows}/.gitignore` 就近管理。

## 1. 前置软件

1. **Flutter SDK 3.47.5 stable**（含 Dart 3.13.4）—— 放在仓库内 `<仓库根>\toolchain\flutter`（非全局安装）。
2. **Visual Studio**（含 **Desktop development with C++** 工作负载）+ **Windows 10/11 SDK** + **CMake** —— `flutter build windows` 必需。
3. **`nuget.exe`** 放到 `<仓库根>\toolchain\`（`flutter_inappwebview_windows` 插件构建需要它在 PATH）。
4. **Windows 开发者模式**（`start ms-settings:developers`）—— **不开则 `flutter build windows` 必失败**（符号链接报 Win32 错误码 **1314**）。校验 `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock` 的 `AllowDevelopmentWithoutDevLicense = 1`。
   > PS 5.1 的 `New-Item -ItemType SymbolicLink` 即便开了该模式仍可能报「需要管理员权限」——那是 PS 不传 `SYMLINK_FLAG_ALLOW_UNPRIVILEGED_CREATE`，**不代表 Flutter 会失败**。
5. 网络：`pub.dev`（依赖）、nuget（插件）、4399/游戏服务端（运行）。
6. **Python 3**（跑 `swf/scripts/`、`tools/` 的生成器）。本机装在 `D:\python`，写进 `toolchain/env.local.ps1` 的 PATH（见 §3）。
7. **PowerShell 执行策略**：Windows 重装后默认是 `Restricted`，直接运行 `scripts\*.ps1` 会报「在此系统上禁止运行脚本」。一次性放行当前用户（不需要管理员）：
   `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`。

## 2. 克隆

```powershell
git clone git@gitee.com:yangrcaaa/zm5.git zm5     # 克隆到当前目录下的 zm5\（也可指定任意位置）
# 或 HTTPS：git clone https://gitee.com/yangrcaaa/zm5.git zm5
```

> **仓库放哪都行**（任何盘符 / 目录名），换位置**不需要改任何文件**：
> `scripts\env.ps1` 按自身位置自动算工作区根（`ZM5_ROOT`），并用 git 的 common-dir 算出共享根
> （`ZM5_SHARED`）；文档与技能统一用相对写法（仓库根执行 `. .\scripts\env.ps1`）；仓库内
> Python/Dart/PowerShell 脚本均按 `__file__` / `$PSScriptRoot` 定位。

## 3. 环境入口 `scripts\env.ps1`（已进 git）与 `toolchain\env.local.ps1`（本机）

环境入口 `scripts\env.ps1` **在 git 里**（换机器不用重建），它：

1. 按自身位置算工作区根 → `ZM5_ROOT`；
2. 用 `git rev-parse --git-common-dir` 算**共享根** → `ZM5_SHARED`（= 主检出；并行工作区据此共用同一份 `toolchain/`）；
3. 把 `<共享根>\toolchain\{flutter,pub-cache,…}` 拼进 PATH / `FLUTTER_ROOT` / `PUB_CACHE`，并设安卓段（见 [SETUP-ANDROID.md](SETUP-ANDROID.md)）；
4. 末尾 source `<共享根>\toolchain\env.local.ps1`（**不进 git**，放机器专属项）。

**换机器只需重建 `toolchain\env.local.ps1`**（把 Python 装在仓库外的路径写进去），例如：

```powershell
# <仓库根>\toolchain\env.local.ps1
foreach ($py in @('D:\python', 'D:\python\Scripts')) {
    if (Test-Path $py) { $env:PATH = $py + ';' + $env:PATH }
}
```

把 Flutter SDK 解压到 `<仓库根>\toolchain\flutter`（目录名固定为 `flutter`，完整路径由 `env.ps1` 自动拼出）。

> **保存编码坑（实测踩过）**：`env.local.ps1` 若含中文注释，务必存成 **UTF-8 + CRLF 换行**（普通编辑器默认）。
> 若存成 **LF-only**：PowerShell 5.1 会把无 BOM 的 UTF-8 按 GBK 误读，汉字尾字节会把行尾换行符「吃掉」，
> 两行并成一行、注释吞掉下一行代码，报「表达式或语句中包含意外的标记 }」。
> `scripts\env.ps1` 已特意写成 **ASCII-only** 的英文注释，避开这个坑。

## 4. 构建与运行

```powershell
. .\scripts\env.ps1         # 仓库根执行；每次新终端先加载

# ── Windows 版 ──────────────────────────────────────────────
# 构建发布包 → 产物落 dist\windows\（exe + DLL、runtime\ 运行时、data\ 用户数据）
scripts\build.ps1
scripts\run.ps1

# ── 安卓版 ──────────────────────────────────────────────────
# release APK → dist\android\（含 run.bat 启动脚本，双击即可）
scripts\build-android.ps1
dist\android\run.bat              # 拉起模拟器 → 装 release 包 → 启动
scripts\measure-android-perf.ps1 # 量化模拟器性能（App CPU 代价）

# ── 路由抓包（独立小程序） ───────────────────────────────────
# 编译 → 打包到 dist\route-sniffer\（data\ 里的抓包导出不会被删）
scripts\build-route-sniffer.ps1

# 直接用 Flutter 也可（产物在深目录 app\build\windows\x64\runner\Release\）
cd app
flutter pub get                   # 首次
flutter build windows --release
```

> `dist\` 下**一个工具一个目录**：`build.ps1` 只碰 `dist\windows\`，`build-android.ps1`
> 只碰 `dist\android\`，`build-route-sniffer.ps1` 只碰 `dist\route-sniffer\`，
> 三者互不删除、也不会互相覆盖。用户数据在
> `dist\windows\data\`（贴着 exe，portable）；旧布局遗留在 `dist\data\` 的会被
> `build.ps1` **自动搬过去**（含账号凭据，不会删）。安卓的 GPU/内存注意事项见 [SETUP-ANDROID.md](SETUP-ANDROID.md) §9.6。

## 5. 测试与静态检查（workdir `app`）

```powershell
. .\scripts\env.ps1
cd app
flutter analyze --no-pub          # 期望：No issues found
flutter test                      # 期望：全绿
```

## 6. 接口级联测（可选，需真实账号）

不开 exe、直接打接口：

```powershell
cd app
dart run tool/probe_chain.dart [--data <数据目录>] [--label <账号标签>]
dart run tool/probe_chain.dart --mint [--label <账号标签>]   # 只测免密通道
```

> 账号/凭据只落本地数据目录（`tools/out/` 或 exe 旁 `data/`），**不入库**。

## 7. SWF 工作台（仅改 SWF 时需要）

拉 SWF → 反编译 → diff 见 `swf/README.md` 与 `zm5-swf-update` skill；
ffdec + JRE、反编译源全部落在 `swf/` 下的忽略子目录（可从 SWF 完整再生，不进 git）。

## 8. 常用约定

开工纪律（先读 DEV / 先写能红的测试 / 禁用 PowerShell 读写源码）不在这里复述 ——
**唯一出处是根目录 [`AGENTS.md`](../AGENTS.md)「开工纪律」一节**。

## 9. 安卓（Android）工具链

→ 见 **[SETUP-ANDROID.md](SETUP-ANDROID.md)**（工具链重建 §9.1 / 插件镜像 §9.2 / 插件补丁 §9.3 /
交付判据 §9.4 / 模拟器 §9.5 / 性能与黑屏 §9.6 / 真机权限 §9.7）。
