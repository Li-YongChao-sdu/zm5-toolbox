# zm5日常助手（造梦西游5）—— 项目规则（AGENTS）

> 本文件**只放「身份 + 边界 + 红线 + 该读哪份文档 + 判据」** —— 常驻最小上下文；**规则正文一律在 `docs/`**
> （下表指明唯一出处），本文件**不复述正文**、只给指针；与 `docs/` 冲突**以 `docs/` 为准**。

## 身份与边界（P0）

本项目 = **一个用协议通讯模拟的《造梦西游5》客户端**；**zm5日常助手**是跑在它之上的上层应用。
底座（登录 / 握手 / 路由 / **存档状态机**）必须与官方**同构**，功能不许绕开客户端模型走捷径。

**三条红线（仅此 3 条，不得越过）**

1. **不伪造服务端状态**：不回传客户端不会产生的字段、不篡改结果本身。
2. **不凭空多读服务端**：新增「读取类」路由**先登记**（`docs/DEVIATIONS.md`）再实现。
3. **凭据只落本地数据目录**（token / 密码 / cookie）；日志与 UI 一律脱敏。

**判据**：拿不准就问 ——「客户端真机上会不会也发这一条？」会 → 对齐；不会 → 先按红线 2 登记（P0–P5 六条原则正文见 **[`docs/DEV.md`](docs/DEV.md) §0**）。

## 开工纪律（每次对话都适用）

- **先读对应流程 / 机制再动手**（流程正文在 `docs/skills/`，本工具的入口是 `.trae/skills/<name>/SKILL.md`；机制见「该读哪份文档」表）；**不要重挖**已写在 `docs/skills/` / `docs/GAME-REF.md` / `swf/VERSION` 里的事实。
- **机制未知先探针**：玩法 / 路由行为不清楚 → 先出**只读** `app/tool/probe_*.dart` 定案，再实现；**禁止凭猜写协议逻辑**。
- **机制挖到先说清、再问要不要写进文档**：源码 / 探针 / 实测挖出来的**游戏机制与官方口径**，先用大白话说清
  「是什么 / 依据是什么」，**再问我要不要写进 `docs/mech/*` 或 `docs/GAME-REF.md`** —— 我说加才加（附依据：
  `文件:行` 或探针实测结论）；**没依据的不写**。
- **路径不硬编码**：SWF 侧一律 `from paths import ...`（`swf/scripts/paths.py`）；不写盘符绝对路径。
- **说人话（硬要求）**：**结论先行**，再给依据；术语首次出现**必须用一句大白话解释**，不许拿缩写、代号、抽象
  名词（收口、对齐、落点、幂等…）糊过去；能用一句说清就别写三段，多项就摆表格/清单，别写成散文。
  **自检**：念给一个没看过代码的人听 —— 他能说出「发生了什么 / 为什么 / 接下来做什么」吗？说不出就重写。（产品文案另有约束：不写操作步骤、不出现内部说法。）
- **禁止用 PowerShell 读写源码文件**（会按 GBK 解码弄坏中文）—— 一律用编辑工具；读日志用 `Get-Content -Encoding UTF8 -Tail`（只转存临时文件再读）。
- 每次 shell 先在**仓库根**执行 `. .\scripts\env.ps1`；构建发布默认走 `scripts\build.ps1`（助手）/
  `scripts\pack-release.ps1`（助手发布包）、`scripts\build-route-sniffer.ps1` +
  `scripts\pack-route-sniffer.ps1`（抓包工具，产物进 `release\`）、
  `scripts\build-zm5-tools.ps1` + `scripts\pack-zm5-tools.ps1`（只读资料工具，JSON 内置）。
- **多任务先想一下值不值得并行**：只有能拆成 ≥2 个**文件不重叠、无前后依赖、且各自工作量够大**（值得各自独立跑 analyze+test 的独立改动）的子任务时，才适合开子 agent 并行（各自跑绿再合并）；**小改 / 单处 / 耦合改动直接在主线自己做完，别为省事开子 agent**。判据与流程见 [`docs/skills/zm5-workspace.md`](docs/skills/zm5-workspace.md)。

## 该读哪份文档（唯一出处）

| 你要做什么 | 读它（**唯一出处**） |
|---|---|
| 改 `app/`（架构 / 分层 / 管线 / 存档模型） | [`docs/DEV.md`](docs/DEV.md)（**先读 §0 原则**） |
| 界面外观 / 交互 / 任务参数 UI / 三层模型 / 数据目录 | [`docs/APP-ARCH.md`](docs/APP-ARCH.md) |
| 代码风格 / 命名 / 提交 / 构建 / 交付判据 | [`docs/STYLE.md`](docs/STYLE.md) |
| 新增 / 改一个日常任务（**六面**） | [`docs/TASK-FACES.md`](docs/TASK-FACES.md)（**先出六面方案、用户同意再写**）；实现先例 / 事故复盘见 [`docs/TASK-PRECEDENTS.md`](docs/TASK-PRECEDENTS.md) |
| 玩法机制 / 官方名 / 路由 / 配置表 / 存档字段 | [`docs/GAME-REF.md`](docs/GAME-REF.md) + `docs/mech/*` |
| 地图 / 门 / 传送 / 走法实测 | [`docs/MAP-REF.md`](docs/MAP-REF.md) |
| 竞技场 / 斗宠大会参考 | [`docs/ARENA-REF.md`](docs/ARENA-REF.md) |
| 路由总表 / 能力地图（**生成物，勿手改**） | [`docs/gen/README.md`](docs/gen/README.md) · [`docs/gen/ROUTES.md`](docs/gen/ROUTES.md) |
| 多人（上古蛮荒）房间 / 战斗服 / 结算 | [`docs/mech/multiplayer.md`](docs/mech/multiplayer.md) |
| 抓包导出的「一局一条」回放磁带（格式 / 回放契约） | [`docs/ROUTE-RUN.md`](docs/ROUTE-RUN.md) |
| 公共模块（协议字节 / 路由字典 / 副本名表 / 脱敏名单，两侧共用） | [`packages/zm5_shared/README.md`](packages/zm5_shared/README.md) |
| 已登记的「有意行为差异」 | [`docs/DEVIATIONS.md`](docs/DEVIATIONS.md) |
| UI 风格 | [`docs/UI-STYLE.md`](docs/UI-STYLE.md) |
| 工作区 / 子 agent / 合并 | [`docs/skills/zm5-workspace.md`](docs/skills/zm5-workspace.md)（契约见 [`docs/WORKSPACE.md`](docs/WORKSPACE.md)） |
| 环境搭建 / 安卓 | [`docs/SETUP.md`](docs/SETUP.md) / [`docs/SETUP-ANDROID.md`](docs/SETUP-ANDROID.md) |
| **增改 `AGENTS.md` / skill / `docs`**（文档体系约束） | [`docs/DOC-STYLE.md`](docs/DOC-STYLE.md) |
| 历史拍板 / 归档（**追通用，非现行依据**） | [`docs/ARCHIVE.md`](docs/ARCHIVE.md) · [`docs/archive/`](docs/archive/) |

## 硬判据（一句话）

交付 = `flutter analyze --no-pub` 0 + `flutter test` 全绿 + `scripts\build.ps1` 通过（改 `app/` 时）；
面向用户的改动**自动**更新版本号与更新日志（细则见 [`docs/STYLE.md`](docs/STYLE.md) §8）。
