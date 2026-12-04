# zm5日常助手（造梦西游5）

一个用协议通讯模拟《造梦西游5》官方客户端的工具，在它之上跑「一键日常」批量任务。

> **底座先于功能**：客户端本身（登录 / 握手 / 路由 / 存档状态机）与官方**同构**，
> 日常任务只是跑在它之上的上层应用。详见 [docs/DEV.md](docs/DEV.md)。

## 能做什么

- 4399 **免密 / 密码登录**，连上游戏长连接并保持在线（心跳保活）。
- 读取账号的**存档槽 / 角色 / 背包 / 资产**，按 **方案（Plan）** 编排日常步骤。
- **一键日常**：多账号 · 多存档 · 多方案，并发闸 + 限流 + 熔断 + 危险路由保护。
- Windows 桌面为主；架构上跨三端，iOS 仅预留（不编译不测试）。

## 仓库结构

```
app/          Flutter 生产工程（lib/ 源码 + test/ 单测 + assets/ 配置表）
docs/         文档：DEV（唯一依据）· SETUP · STYLE · ARCHIVE（历史）· WORKSPACE · README/ROUTES（生成）
tools/        Python 工具：probe / caps / docs / golden / parity / refimpl / routes
swf/          SWF 反编译工作台（脚本进 git；反编译数据在 swf/ 下的忽略子目录）
scripts/      入口脚本：env.ps1（环境）· build.ps1 / run.ps1 · 安卓构建
opencode.jsonc · .opencode/   agent 与并行工作区（worktree）配置
toolchain/    所有第三方工具 / 依赖（忽略，按 SETUP 重建）
ref/          参考资料：外部克隆（zmBox）+ 历史转存（忽略）
worktrees/    并行工作区 git worktree（忽略）
tmp/          临时品与归档（忽略）
dist/         构建产物（忽略），一个平台一个目录：windows/（Win 包，data/ 是用户数据、重建不删）、android/（APK + 启动脚本）
```

## 快速开始

```powershell
# 1. 环境（首次）：按 docs/SETUP.md 装 Flutter / VS / 重建 toolchain
. .\scripts\env.ps1           # 仓库根执行；按脚本自身位置自动算根目录，不写盘符

# 2. 构建发布包（产物在 dist\，不再需要翻 app\build\...；dist\data\ 里的用户数据每次保留）
scripts\build.ps1

# 3. 运行
scripts\run.ps1

# 开发：单测 + 静态检查
cd app; flutter analyze --no-pub; flutter test
```

## 文档导航

| 想知道… | 看 |
|---|---|
| 项目定义 / 设计原则 / 现行实现依据 | [docs/DEV.md](docs/DEV.md) |
| 代码 · 命名 · 提交约束 | [docs/STYLE.md](docs/STYLE.md) |
| 环境搭建 / 异地部署（Windows） | [docs/SETUP.md](docs/SETUP.md) |
| 安卓工具链 / 模拟器 / 真机 | [docs/SETUP-ANDROID.md](docs/SETUP-ANDROID.md) |
| **工作区结构 / 多子 agent 协作** | [docs/WORKSPACE.md](docs/WORKSPACE.md) |
| 历史拍板 / 已完成阶段 / 偏差回写 | [docs/ARCHIVE.md](docs/ARCHIVE.md) |
| 游戏设定 / 副本 / 掉落 / 隐藏关机制 | [docs/GAME-REF.md](docs/GAME-REF.md) |
| **地图 / 传送门 / 隐藏关**（怎么进另一关） | [docs/MAP-REF.md](docs/MAP-REF.md) |
| 游戏能做什么（能力地图，生成物） | [docs/gen/README.md](docs/gen/README.md) |
| 某条协议干什么（路由总表，生成物） | [docs/gen/ROUTES.md](docs/gen/ROUTES.md) |
| 历史方案（已实现，存档） | [docs/archive/](docs/archive/)（`DAILY-PLAN.md` / `DUNGEON-PLAN.md`） |

> 参与开发（含 AI Agent）先读根目录 [AGENTS.md](AGENTS.md) 与 [docs/DEV.md](docs/DEV.md)。
