# zm5-test

> **用途**：跑 L1 单测与架构约束并解读失败。改过 app/ 之后、或被问到构建是否绿时用。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-test/SKILL.md` 指向本文件）。

L1（无网络单测）是**唯一自动跑的层**。交付判据就是它绿。

## 环境

工具链是**非全局**的（用户硬约束），每次新 shell 都要先注入：

```powershell
. .\scripts\env.ps1            # 仓库根执行；Flutter 3.47.5 / Dart 3.13.4 / pub-cache
```

工作目录 `app\`（bash 工具用 `workdir` 参数，`Set-Location` 无效）。

## 命令

```powershell
flutter analyze --no-pub          # 0 issue 才算过（覆盖 lib/ + test/；tool/ 另跑 dart analyze tool\<文件>）
flutter test                      # 全量
flutter test test/arch/           # 只跑架构约束
flutter test test/protocol/       # 黄金字节 + 半包/粘包
flutter test test/engine/         # gate / pipeline / scheduler
flutter test -r expanded          # 需要看每个用例名字时
```

> **交付判据 = `flutter analyze` 干净 + `flutter test` 全绿**（发布包另用 `scripts/build.ps1`）。
> 中文在控制台乱码是 PowerShell 显示问题，看末尾 `All tests passed!` 即可。

## 架构约束

`app/test/arch/arch_test.dart` —— 全部架构约束（A1 起；清单以测试文件为准，
本 skill 与 `DEV.md` §5 都只留指针、不复述）。
违反时**改代码去满足约束**，不要改测试。

## 失败怎么读

- `Failed to load ... OutsideTestException` → 在 `test()` 之外用了 `expect`，挪进用例里。
- 路由相关失败 → 先跑 `zm5-route-sync`（基线可能没更新）。
- 黄金字节失败 → 先跑 `zm5-protocol`（Dart/Python 编码不一致）。
- 中文在控制台乱码是 PowerShell 显示问题，**不是测试失败**；看末尾 `All tests passed!` / `Some tests failed:`。
