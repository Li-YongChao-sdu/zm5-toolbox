# zm5-swf-update

> **用途**：拉新 SWF → ffdec 反编译 → 与上一版比对 → 报告路由差异。游戏更新、或要刷新 SWF / 反编译源时用。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-swf-update/SKILL.md` 指向本文件）。

拉新 SWF → 反编译 → 版本比对 → 报告路由差异。**只读网络与只读文件，不发任何游戏业务包。**

## 目录约定（见 docs/WORKSPACE.md §2.1）

```
swf/                    ★ 脚本进 git；反编译数据不进（整目录 ignore）
├─ scripts/          收口后的工具脚本（paths.py = ★单一路径源）
├─ VERSION           当前版本号
├─ README.md
├─ downloads/        [忽略] 下载的 .swf 原始包
├─ decompiled/       [忽略] 当前版本反编译输出（唯一有效）
├─ decompiled_prev/  [忽略] 上一版本反编译输出（用于 diff）
├─ work/  out/       [忽略] 临时工作区 / 产物
└─ tmx/              [忽略] 地图缓存
```

反编译产物在 `swf/decompiled/`、`swf/decompiled_prev/`；ffdec 在 `toolchain/ffdec/`，
JRE 在 `toolchain/jre17/`。取路径一律用 `swf/scripts/paths.py`，**不要硬编码盘符绝对路径**。
（这些数据目录在**共享根**（主检出）下，多个并行工作区共用同一份。）

## 步骤

1. **确认版本**：读 `swf/VERSION`。要刷新/核对线上版本走 `zm5-gameinfo`（**版本号不从公告取**——
   公告滞后；从 `www.4399.com/flash/zmhj2.htm` 的 href 取，见该 skill）。
2. **下载**（一条命令；真实资源根与链路见 `zm5-gameinfo`）：
   ```powershell
   . .\scripts\env.ps1                  # 仓库根执行
   python swf/scripts/gen_gameinfo.py --fetch
   ```
   包落到 `swf/downloads/`（`v<版本>.swf` / `gameresources_*.xml` / `cg1_*.swf`），**不覆盖**旧包。
   （`tmp/scratch/fetch_*.py` 是早期过程脚本、基址已废，别直接用。）
3. **反编译**（已有产物时先跳过这步）。
   `ffdec-cli.exe` 启动器找不到本机 JRE，**必须 `java -jar`**（已实测 17s / 4210 个 `.as`）：
   ```powershell
   . .\scripts\env.ps1                  # 仓库根执行
   $java = python -c "import sys; sys.path.insert(0,'swf/scripts'); from paths import java_bin; print(java_bin())"
   & $java -jar toolchain\ffdec\ffdec-cli.jar -export script swf\decompiled <swf文件>
   ```
4. **搬旧**：把当前 `swf/decompiled/` 改名成 `swf/decompiled_prev/`，新产物进 `swf/decompiled/`。
5. **差异报告**：用 `python swf/scripts/diff_versions.py` 或直接 `git diff --stat` 对比 `scripts/` 下的 `.as`。
   重点看：`zm5.as`（端点/IP）、路由注册、`gate.gateHandler.*`、`connector.entryHandler.*`。
6. **落盘**：把结论写进 `docs/gen/ROUTES.md` 的「版本记录」，并更新 `swf/VERSION`。

## 关键关注点

- **`zm5.as:155` 的 8 台正式服 IP**（现值见 `app/lib/transport/endpoints.dart` 的 `prodHosts`）。
- **路由表是否变化** → 变了就走 `zm5-route-sync`。
- **协议帧格式 / 握手字段是否变化** → 变了就走 `zm5-protocol` 重新生成黄金样本。

## 禁止

- 不改动 `app/` 下任何代码（除非路由表变化，那也要走 `zm5-route-sync`）。
- 不对正式服发任何包。
