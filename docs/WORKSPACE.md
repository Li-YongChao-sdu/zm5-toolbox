# 工作区与子 agent 协作（WORKSPACE）

> **可操作流程（怎么建 / 怎么分派 / 怎么合并）在 [`docs/skills/zm5-workspace.md`](skills/zm5-workspace.md)** —— 动手前先读它。
> 本文只作**目录 / 数据契约**与人类参考。
>
> 配套：[`DEV.md`](DEV.md) §11（SWF/tools 分层）、[`SETUP.md`](SETUP.md) §3（环境重建）、根 `AGENTS.md`（开工纪律）。

## 1. 两条铁律

1. **脚本进 git，可再生的数据不进。**
2. **一个域 = 代码 + 数据同居一处。** 不再出现「代码在 A、数据在 tmp」。

## 2. 目录契约

进 git（代码 / 规则 / 脚本）：

```
app/ packages/ docs/ scripts/ swf/ tools/ .opencode/  AGENTS.md  README.md  opencode.jsonc
```

忽略（本机资源与可再生数据，根 `.gitignore` 只忽略目录）：

```
toolchain/   第三方工具 / 依赖（Flutter / JDK / Android / ffdec …），按工具名平铺
ref/         参考资料（外部克隆 + 历史转存）
tmp/         scratch/（手工临时脚本）+ archive/（历史归档）
worktrees/   并行工作区（git worktree）
dist/        构建产物：windows/ · android/
```

各域自己的数据子目录（可整目录再生）：

```
swf/{downloads,decompiled,decompiled_prev,work,out,tmx}/
tools/out/
```

### 2.1 `swf/` —— 反编译工作台（脚本进 git，数据不进）

```
swf/                      ★ 脚本进 git
├─ VERSION · README.md
├─ scripts/{paths.py, diff_versions.py, gen_gameinfo.py, gen_official_names.py,
│           gen_dungeon_route.py, gen_dungeon_area.py, hot_sizes.py, read_inetcache.ps1}
│                       唯一路径源 + 各生成器
├─ downloads/  decompiled/  decompiled_prev/  work/  out/  tmx/   ✗ 不进 git（可再生数据）
```

- **`swf/scripts/paths.py` 是 SWF 侧唯一路径源**（`SWF/SWF_TMP/DOWNLOADS/DECOMPILED/...` +
  `read_version()` + `java_bin()`）；它区分 `ROOT`（当前工作区，脚本/版本）与 `SHARED`（主检出，
  数据/工具链，见 §4）。`swf/scripts/*` 取路径一律 `from paths import ...`。
- 反编译命令与流程见 `swf/README.md` 与 `zm5-swf-update` skill；配置表提取见 `gen_gameinfo.py` 与 `zm5-gameinfo` skill。

### 2.2 `tools/` —— Python 工具

```
tools/                     ★ 脚本进 git；数据（out/）按需 ignore
├─ probe/     探针与调试（只留 DEV §10/P2 的 4 个只读握手探针）
├─ caps/      能力地图生成（输出 tools/out/capabilities.json，供 docs/ 消费）
├─ docs/      v2 文档生成（build_docs.py + docs_data/）
├─ golden/    协议黄金样本生成（产物 app/test/fixtures/golden.json）
├─ parity/    Python↔Dart 校验（route_audit.py）
├─ refimpl/   Python 协议参考实现（原 zm5_daily：pomelo/client/auth/… + runners/）
├─ routes/    路由表域（dump_routes.py + routes_prod.json 单一事实源）
└─ out/       ✗ 生成中间件与运行产物
```

### 2.3 `packages/` —— Dart 公共模块（两侧共用）

```
packages/zm5_shared/   ★ 纯 Dart；lib/ 不 import Flutter，dependencies 段为空
├─ lib/src/pomelo/      包头 / varint / msgType / deflate / 编解码 / 包缓冲
├─ lib/src/route_dict/  路由字典（握手 sys.dict 学习 + 跨连接兜底）
├─ lib/src/game_tables/ 副本 id → 关卡名、玩法 id 区间
└─ lib/src/redact/      身份字段名单（导出删字段）、凭据正则（日志打码）
```

`app/` 与 `tools/route-sniffer/` 都以 `path:` 依赖它，**依赖方向单向**
（`zm5_shared` ← 两侧），反向由该包的 `test/architecture_test.dart` 与 app 的 **A25** 钉住。
正文见 [`packages/zm5_shared/README.md`](../packages/zm5_shared/README.md)。

## 3. `app/assets/` 只放「编译进程序」的东西

| 资产 | 运行时？ | 说明 |
|---|---|---|
| `assets/gameinfo/*.json` | 是 | 配置表基线（rootBundle 读） |
| `assets/props/*.json` | 是 | 道具 / 职业 / 功能开放表（rootBundle 读） |
| `assets/routes/guard.json` | 是 | 危险路由保护表（bootstrap 读） |

开发 / 测试用的快照**不进 assets**：路由事实源在 `tools/routes/routes_prod.json`，
黄金样本在 `app/test/fixtures/golden.json`。

生成链路（生成器**直接写**进目标，没有手工拷贝）：

```
swf/downloads/cg1_*.swf ─ gen_gameinfo.py ─┬→ app/assets/gameinfo/*.json   [编译进程序]
                                           ├→ app/assets/props/*.json      [编译进程序]
                                           └→ swf/out/gameinfo/*.json      [开发期全量表]
线上握手 dict ─ dump_routes.py ─→ tools/routes/routes_prod.json ─ gen_guard.dart ─→ assets/routes/guard.json
tools/golden/gen_golden.py ─→ app/test/fixtures/golden.json                [仅测试]
```

## 4. 共享根（多工作区共用重依赖）

- **工作区根**（`ZM5_ROOT`）= 当前代码所在的那份检出。
- **共享根**（`ZM5_SHARED`）= 主检出。`scripts/env.ps1` 用
  `git rev-parse --git-common-dir` 的上一级算出；`swf/scripts/paths.py`、`tools/*`、
  `app/test/gameinfo/repo_root.dart` 都从它取数据。
- **共享**：`toolchain/`、`ref/`、`swf/` 的反编译数据、`tools/out/`、`tools/routes/`。
- **独立**：git 分支、代码、`app/build`、`dist`。

于是 21 GB 工具链只有一份，任意多个工作区自动共用，不复制、不做目录联接。

## 5. 怎么建 / 分派 / 合并

→ **见 [`docs/skills/zm5-workspace.md`](skills/zm5-workspace.md)**（可操作流程的唯一出处：工作区建/列/删、任务分派、worker 规矩、审计、合并红线）。

速记：工作区由 opencode 内置能力建（`opencode.jsonc` 配 `worktree.directory = worktrees`）→ 落在 `worktrees/<name>/`；
主 agent（`.opencode/agents/orchestrator.md`）只**分派 / 审计 / 合并**，实现在 `worker`（`.opencode/agents/worker.md`）的工作区里。
