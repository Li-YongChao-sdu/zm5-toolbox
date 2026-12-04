# 造五工具箱 · Android Flutter 分支

本分支单独保存安卓版源码，版本 **1.100.3+287**。电脑版 Python 工程保留在仓库默认的 `main` 分支；两者不共用工作目录，也没有合并到主分支。

基于已获授权的 [zm5日常助手 Flutter 工程](https://gitee.com/yangrcaaa/zm5) 继续移植工具箱功能。原项目说明保留在 [README.upstream.md](README.upstream.md)，原代码署名和字体等依赖许可证保留；本分支不新增或变更许可证授权。

## 源码结构

- `app/lib/`：Flutter 应用与 Dart 业务代码。
- `app/android/`：Android 原生工程；`packages/zm5_shared/`：本地公共依赖。
- `app/assets/`：应用内置资源和配置基线；完整配置由应用按现有机制下载到设备私有目录。
- `app/test/`：离线回归测试；`docs/`：原工程开发和玩法参考文档。

## 本地构建

使用满足 `app/pubspec.yaml` 中 Dart `^3.13.4` 约束的 Flutter SDK、JDK 17，以及 Flutter 要求的 Android SDK/NDK。不要提交本机的 `local.properties`、签名文件或运行数据。

```powershell
cd app
flutter pub get
flutter build apk --debug -t lib/main.dart
```

若锁定的 flutter_inappwebview_android 与 AGP 9 出现旧 ProGuard 文件错误，可在项目根运行 `scripts/patch-inappwebview.ps1`，并通过 `-PubCache` 指定自己的 Pub 缓存目录；然后重新构建。详见 [Android 设置说明](docs/SETUP-ANDROID.md)。

当前 Android 配置沿用调试签名用于本机安装验证；不包含私钥，也没有配置正式分发签名。此次已验证的普通界面 APK 包含 ARM32、ARM64、x86_64，最小 Android API 24。

## 测试与配置

原工作区最后一次产品回归为3900项通过，静态检查无错误、无警告，仍有297项提示。本分支不包含联机测试入口及其专用符魂筛选测试，避免把测试账号标识和开发工具一起发布。干净分支目录复核：3896项通过、1项可选测试跳过；未使用原工作区源码作为回退。

部分完整配置集成测试需要公共游戏配置快照，该可再生缓存不入库。可以在自己设备上解析公开配置包：

```powershell
cd app
dart run tool/prepare_test_config.dart <cg1文件> <快照目录> <配置版本>
$env:ZM5_CONFIG_DIR = '<快照目录>'
flutter test --no-pub
```

未提供快照时，真实配置相关测试会缺少前置数据。测试夹具中的协议 token 为合成样本，不是登录凭据。

## 数据边界

账号、密码、Cookie、Token、用户存档、抓包、完整联机快照、构建缓存、签名私钥和大体积 APK 均不放进 Git。正式界面从 `app/lib/main.dart` 启动，未附带自动登录或自动执行的审计入口。
