# 安卓（Android）工具链与环境 —— SETUP 分册

> 主册 [SETUP.md](SETUP.md)（Windows 构建 / 环境入口 / 克隆）。本文是原 SETUP §9 的展开，**章节号沿用 §9.x**（代码与脚本里的 `SETUP-ANDROID.md §9.6` 之类引用都指这里）。
> 安卓全套都塞在 `toolchain\` 下（该目录被根 `.gitignore` 忽略）。

```
toolchain\
├── flutter\  pub-cache\  nuget.exe     Flutter/Dart SDK 与依赖缓存
├── jdk17\          完整 JDK 17（Temurin，zip 解压即用）。AGP 编译要 javac
├── android-sdk\    platform-tools(adb) / platforms;android-34,36 / build-tools / ndk
├── gradle-home\    GRADLE_USER_HOME：wrapper 发行包 + 全部依赖缓存落这里，不污染 C 盘
├── ffdec\  jre17\  SWF 反编译工具（ffdec + 它用的 JRE）
├── dl\             安装包下载缓存（JDK / cmdline-tools / Gradle / ffdec 发行包）
└── env.local.ps1   机器专属环境（Python 路径等；不进 git）
```

> **JRE ≠ JDK**：`toolchain\jre17` 里那个是 **JRE**（只有 `java.exe`，给 ffdec 跑反编译用，
> 位置写死在 `swf/scripts/paths.py`，**别动**）。安卓编译必须用这里的**完整 JDK**（`toolchain\jdk17`）。

`scripts\env.ps1` 已含安卓段（目录不存在就整体跳过，纯 Windows 机器不装也不报错）：
设 `JAVA_HOME` / `ANDROID_HOME` / `ANDROID_SDK_ROOT` / `GRADLE_USER_HOME`，
并把 `jdk17\bin`、`platform-tools`（adb）、`cmdline-tools\latest\bin` 进 PATH。

## 9.1 重建步骤（新机器照抄）

```powershell
# 仓库根执行；以下路径按 SETUP §3 原则不写盘符
mkdir toolchain\dl, toolchain\jdk17, toolchain\android-sdk\cmdline-tools | Out-Null

# 1) JDK 17（清华 Adoptium 镜像，约 182MB）
curl.exe -L --fail -o toolchain\dl\jdk17.zip `
  "https://mirrors.tuna.tsinghua.edu.cn/Adoptium/17/jdk/x64/windows/OpenJDK17U-jdk_x64_windows_hotspot_17.0.20.1_1.zip"
tar -xf toolchain\dl\jdk17.zip -C toolchain\jdk17 --strip-components=1

# 2) Android cmdline-tools（dl.google.com 直连可用，约 136MB）
curl.exe -L --fail -o toolchain\dl\cmdline-tools.zip `
  "https://dl.google.com/android/repository/commandlinetools-win-13114758_latest.zip"
tar -xf toolchain\dl\cmdline-tools.zip -C toolchain\android-sdk\cmdline-tools
Move-Item toolchain\android-sdk\cmdline-tools\cmdline-tools toolchain\android-sdk\cmdline-tools\latest

# 3) 装组件 + 接受协议（协议落在 android-sdk\licenses\，项目级）
. .\scripts\env.ps1
(y..y) 30 | Set-Content -Encoding ascii $env:TEMP\zm5-yes.txt
cmd /c "`"toolchain\android-sdk\cmdline-tools\latest\bin\sdkmanager.bat`" --sdk_root=`"$env:ANDROID_HOME`" --licenses < `"$env:TEMP\zm5-yes.txt`""
cmd /c "`"toolchain\android-sdk\cmdline-tools\latest\bin\sdkmanager.bat`" --sdk_root=`"$env:ANDROID_HOME`" `"platform-tools`" `"platforms;android-36`" `"build-tools;36.0.0`""

# 4) Gradle 发行包预置（官方源被墙，走腾讯镜像）
curl.exe -L --fail -o toolchain\dl\gradle-9.3.1-all.zip `
  "https://mirrors.cloud.tencent.com/gradle/gradle-9.3.1-all.zip"
$d = 'toolchain\gradle-home\wrapper\dists\gradle-9.3.1-all\9ot9r568e8zfvvd4mn8rbu1j0'
mkdir $d -Force | Out-Null
tar -xf toolchain\dl\gradle-9.3.1-all.zip -C $d
Copy-Item toolchain\dl\gradle-9.3.1-all.zip $d\gradle-9.3.1-all.zip
# 完成标记：让 wrapper 认为「已下载」，不再碰网络
New-Item -ItemType File -Force -Path "$d\gradle-9.3.1-all.zip.ok" | Out-Null

# 5) 插件镜像 + 插件补丁（见 §9.2 / §9.3），最后验证
flutter doctor          # 期望：Android toolchain [√]
cd app; flutter build apk --debug   # 期望：Built build\app\outputs\flutter-apk\app-debug.apk
```

> 第 4 步目录名 `9ot9r568e8zfvvd4mn8rbu1j0` 是 wrapper 按 `distributionUrl` 算出的哈希。
> **换 Gradle 版本时先随便跑一次 `flutter build apk`，让它自己建目录并失败一次，
> 再看 `toolchain\gradle-home\wrapper\dists\gradle-<版本>\` 下生成的目录名**，照着放即可。
> NDK / platform 34 等由 AGP 在首次构建时自动下载，落进 `toolchain\android-sdk\`，无需手动。

## 9.2 插件镜像（`toolchain\gradle-home\init.d\mirror.gradle`）

本机访问 `plugins.gradle.org` / `services.gradle.org` / `maven.google.com` 超时，
但 `dl.google.com` / `repo.maven.apache.org` / 阿里云镜像可达。
`init.d\mirror.gradle` 只给**插件仓库**补阿里云镜像（放最前，命中即停），
依赖仓库仍由各 build 文件自己声明。官方源恢复可达后删掉该文件即可回到原样。

> 坑：不能用 `settings.dependencyResolutionManagement`，会与 Flutter 的
> `settings.gradle.kts`（prefer settings repositories）冲突报错。

新机器重建，把下面内容存成 `toolchain\gradle-home\init.d\mirror.gradle`：

```groovy
beforeSettings { settings ->
    settings.pluginManagement {
        repositories {
            maven { url 'https://maven.aliyun.com/repository/gradle-plugin' }
            maven { url 'https://maven.aliyun.com/repository/google' }
            maven { url 'https://maven.aliyun.com/repository/public' }
            gradlePluginPortal()
        }
    }
}

allprojects {
    buildscript {
        repositories {
            maven { url 'https://maven.aliyun.com/repository/gradle-plugin' }
            maven { url 'https://maven.aliyun.com/repository/google' }
            maven { url 'https://maven.aliyun.com/repository/public' }
            gradlePluginPortal()
        }
    }
}
```

## 9.3 插件补丁：`flutter_inappwebview_android 1.1.3` × AGP 9

该包 `build.gradle` 用了 `getDefaultProguardFile('proguard-android.txt')`，
AGP 9 已移除此 API（官方迁移路径是 `proguard-android-optimize.txt`）。
包 2024-10 后未再发版，无上游修复，**不打补丁则 `flutter build apk` 必失败**。

```powershell
powershell -ExecutionPolicy Bypass -File scripts\patch-inappwebview.ps1   # 幂等，可反复执行
```

补丁改的是 `toolchain\pub-cache\` 里的文件（本机目录，不动仓库）。
`flutter pub get` 升级/重下该包后需重跑此脚本。

## 9.4 安卓分支的交付判据

Windows 三条不变（`flutter analyze --no-pub` 0 + `flutter test` 全绿 + `flutter build windows --release`），
**另加**：

```powershell
cd app
flutter build apk --debug    # 期望：Built build\app\outputs\flutter-apk\app-debug.apk
```

> `flutter build` 会把 javac 警告打到 stderr，PowerShell 可能误报 `Exited with code 1`；
> **以「是否出现 `Built ...app-debug.apk`」为准**，产物在 `app\build\app\outputs\flutter-apk\`。

## 9.5 模拟器（AVD）—— 文件同样全落项目

模拟器的**二进制与系统镜像**由 sdkmanager 装进 `toolchain\android-sdk\`
（`emulator\` 与 `system-images\android-36\google_apis\x86_64\`）；
**adb 密钥 / debug 签名密钥 / AVD 数据 / 模拟器配置**默认写 `C:\Users\<你>\.android\`，
`env.ps1` 用四个环境变量把它们全部重定向进 `toolchain\android-home\.android\`：

| 变量 | 指向 | 收编了什么 |
|------|------|-----------|
| `ANDROID_USER_HOME` | `toolchain\android-home\.android` | adb 密钥、debug.keystore（新变量，直接就是 .android 内容） |
| `ANDROID_SDK_HOME` | `toolchain\android-home` | 同上的**父目录**（老工具会自己拼 `\.android`） |
| `ANDROID_EMULATOR_HOME` | `toolchain\android-home\.android` | 模拟器配置 |
| `ANDROID_AVD_HOME` | `toolchain\android-home\.android\avd` | AVD 虚拟机数据 |

> **两个变量必须同时指同一物理目录**：新工具读 `ANDROID_USER_HOME`、老工具读
> `ANDROID_SDK_HOME`（后者是父目录），只设一个会出现「一半文件进项目、一半留 C 盘」。
> 迁移时把已有的 `%USERPROFILE%\.android\` 下 `adbkey` / `adbkey.pub` / `debug.keystore`
> 移进项目目录，**debug.keystore 就是 APK 的签名身份，移了以后换机器也能升级安装**（不移则新机器换了签名，装不上覆盖包）。

**前置条件：Windows 虚拟化必须开着**（这是唯一挪不进项目的系统级依赖，要管理员+可能重启）。
本机已实测开着（`HypervisorPresent=True` 且 `WHPX ... is installed and usable`）。
没开时 `emulator -accel-check` 会报 no acceleration → 需开「Hyper-V / Windows 虚拟机监控程序平台」。

重建步骤（`env.ps1` 已加载、模拟器与镜像已装好为前提）：

```powershell
. .\scripts\env.ps1

# 1) 装模拟器本体 + 系统镜像（google_apis 版可侧载我们的 APK；playstore 版不行）
cmd /c "`"toolchain\android-sdk\cmdline-tools\latest\bin\sdkmanager.bat`" --sdk_root=`"$env:ANDROID_HOME`" `"emulator`" `"system-images;android-36;google_apis;x86_64`""

# 2) 建虚拟机（-d pixel_6 = 按 Pixel 6 的屏幕密度/尺寸生成 config.ini）
cmd /c "`"toolchain\android-sdk\cmdline-tools\latest\bin\avdmanager.bat`" create avd -n zm5 -k `"system-images;android-36;google_apis;x86_64`" -d pixel_6 --force"

# 2b) 建完必须按下面 9.6 调 config.ini 的 GPU 与内存，否则界面渲染不出来

# 3) 启动（-no-snapshot-save = 每次冷启动，不留快照，避免状态污染）
Start-Process -FilePath 'toolchain\android-sdk\emulator\emulator.exe' -ArgumentList '-avd','zm5','-no-snapshot-save','-no-boot-anim'

# 4) 等开机完成 + 装包跑起来（开机约 35s）
$adb = 'toolchain\android-sdk\platform-tools\adb.exe'
& $adb wait-for-device
while ((& $adb shell getprop sys.boot_completed) -ne '1') { Start-Sleep 5 }
& $adb install -r app\build\app\outputs\flutter-apk\app-debug.apk
& $adb shell am start -n com.zm5.zm5/.MainActivity
```

模拟器开关/日常命令：

```powershell
flutter emulators                    # 列出可用虚拟机
flutter emulators --launch zm5       # 启动（走 Flutter，等价于上面第 3 步）
adb devices                          # 确认 emulator-5554 在线
adb uninstall com.zm5.zm5            # 卸载
```

> **签名一致性**：debug 包用 `debug.keystore` 签名，该文件现在在
> `toolchain\android-home\.android\`。删掉它 = 换签名 = 装不上已装过的包（要先卸载）。
> 真机同理：先 USB 连机开「USB 调试」，`adb devices` 看到设备后用同一条 `adb install` 即可。

## 9.6 安卓性能与「黑屏」——2026-10-12 实测结论

`avdmanager create avd` 生成的 `zm5.avd\config.ini` **不能直接用**，其中一项会让界面
永远渲染不出来。以下全部在真机实测过，不是推测。

### ① 绝不能开宿主机 GPU 直通

`hw.gpu.enabled = yes` + `hw.gpu.mode = host`（或启动加 `-gpu host`）时，Flutter
**永久渲染黑屏**：进程活着、窗口有焦点、但一个像素都不画。这一点在三种组合下都复现：

| GPU 模式 | 渲染后端 | 结果 |
|---|---|---|
| host（宿主 Iris Xe） | Impeller | 黑屏 |
| host（宿主 Iris Xe） | Skia（`EnableImpeller=false`） | 黑屏 |
| swiftshader / off（软件渲染） | Impeller | 正常 |

也就是说**根因是 host GPU 直通这条路本身**，跟 Flutter 用哪个渲染器无关。曾怀疑是
Impeller，加 `EnableImpeller=false` 验证后排除（日志确认 opt-out 已生效，仍黑屏），
该改动已还原。

### ② 当前可用配置

`toolchain\android-home\.android\avd\zm5.avd\config.ini`：

```
hw.gpu.enabled = yes
hw.gpu.mode  = swiftshader_indirect   # 软件渲染，但走模拟器进程的翻译层
hw.ramSize   = 2G
```

`swiftshader_indirect` 比默认的 `off` 好：同样是软件渲染，但连**冷启动首帧**都能画出来
（`off` 下首帧常常是黑的，要等一次交互才恢复），开机轮询也从 16 次降到 4~8 次。

### ③ 内存：别给太多

host 只有 15.8 GB，`hw.ramSize=4G` 会让 QEMU 独占 4 GB、系统内存**超额提交到 26.9 GB**，
只剩 1.9 GB 可用 → 系统不停压缩换页，**连 System UI 都被拖到 ANR**、`adb shell` 也开始
变慢。降到 2G 后宿主机可用内存回到 4.28 GB。**内存大小要跟着宿主余量走**，不是越大越好。

### ④ 为什么「卡」：这是硬件天花板，不是配置问题

实测（同一套固定操作）：

| 指标 | 数值 |
|---|---|
| `qemu-system-x86_64.exe` 内存 | 3.1~4.1 GB |
| QEMU CPU（10 秒墙钟内） | 12.3 CPU·秒 ≈ 1.2 个核持续满载 |
| 宿主机总 CPU | 持续 100% |
| App 自身 CPU（20.5 秒固定操作） | 11.4 秒 |

软渲染把 CPU 全占满，而本机只有 4 核 / 8 线程、Iris Xe 集显、无独显。**模拟器在这个
机器上就是吃力的**，能做的事：① 验证 App 能否跑起来、协议/存档/崩溃类问题；② 看布局
适配的明显溢出。不要用它评估流畅度。

> 测渲染帧率别用 `dumpsys gfxinfo`：Flutter 画在自己的 Surface 上，安卓 HWUI 统计抓不到
> 它的帧，页面明明在动也会报 `Total frames rendered: 0`。要看 App 的 CPU 代价用
> `scripts\measure-android-perf.ps1`。

### ⑤ 布局适配：已完成

以前这里记的是「1080×2400 竖屏 + 桌面三栏布局会溢出，属已知待办」；**2026-10-13 已适配**，
现在 411×914 dp 下不溢出（回归用例 `app/test/ui/narrow_layout_test.dart`）。
现行规则（断点 600/840/1200、`AdaptiveSplit` / `AdaptiveStack` 两种规范、左右滑切 Tab 等）见
[`UI-STYLE.md`](UI-STYLE.md) §9；落地记录归档在 [`archive/ANDROID-UI.md`](archive/ANDROID-UI.md)。

## 9.7 真机必踩：release 包默认没有 INTERNET 权限（2026-10-12 真机实测）

**现象**：release 包装上真机后，手机信号满格但一切网络请求都失败，日志刷：

```
SocketException: Failed host lookup: 'cz.4399.com'
(OS Error: No address associated with hostname, errno = 7)
```

登录必然失败、配置版本也请求不到，界面只剩内置基线（右下角仍显示 `V47.5`，极具迷惑性——
那是打包进去的基线，不是线上取到的）。

**根因：Flutter 官方模板的权限分配坑。**

| 清单 | 声明 `android.permission.INTERNET`？ |
|---|---|
| `app/android/app/src/debug/AndroidManifest.xml` | ✅ 有（注释写着"开发期要，好让 Flutter 工具连上应用做断点/热重载"） |
| `app/android/app/src/profile/AndroidManifest.xml` | ✅ 有（同上） |
| `app/android/app/src/main/AndroidManifest.xml` | ❌ **默认没有** |

release 包**只合并 `src/main`**，所以它一个网络权限都没有；debug 包因为白拿了
debug 清单的注入，一直"看起来正常"。这个坑在**模拟器上会更难发现**——模拟器本来就可能
没网（前面 `gameinfo` 那条 `Failed host lookup: 'www.4399.com'` 一开始就被我误判成
"模拟器断网"，其实是同一个原因）。

**已修**：`src/main/AndroidManifest.xml` 显式声明了该权限，并用
`app/test/platform/android_manifest_test.dart` 锁死（少了它就红，防止再被清掉）。
校验手段：`aapt2 dump permissions dist\android\zm5日常助手-release.apk` 必须列出
`uses-permission: name='android.permission.INTERNET'`。
