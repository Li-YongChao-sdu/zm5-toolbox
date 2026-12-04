# 文档 / 规则体系约束（DOC-STYLE）

> 本文约束 **「`AGENTS.md` / skill / `docs` 本身怎么改」** —— 与 [STYLE.md](STYLE.md)（怎么写代码）、
> [UI-STYLE.md](UI-STYLE.md)（怎么写 UI）并列。
> **目的**：让后续 AI / 人增改文档时**保持分层与唯一出处**，不再把同一事实写多处导致漂移。
> **状态**：现行约束。改任何 `AGENTS.md` / `docs/*`（含 `docs/skills/`）/ `.opencode/skills/*` / `.trae/skills/*` **前先读本文**。

## 1. 四条硬约束（先记这四条）

1. **一件事一个唯一出处**：同一规则 / 事实 / 机制**全仓只写在一处**；其它文件**只给指针**，不复述正文。
2. **常驻最小化**：`AGENTS.md` 只放「身份 + 边界 + 红线 + 该读哪份文档 + 判据」，**≤100 行**，不写细则。
3. **分层不混**：规则 → 约束文档；机制 / 事实 → `docs/`；流程 → `docs/skills/`（各 agent 工具的 skill 目录**只留指针**）；生成物 → `docs/gen/`；历史 → `docs/archive/`。
4. **改动要能验收**：能测就测（`analysis_options.yaml` / `arch_test` / `status_copy_test` / `ui_style_test` 是范例）；
   不能测的就**人工列核验清单**（见 §7）。

## 2. 分层（内容放哪一层）

| 层 | 何时进上下文 | 放什么 | 文件 |
|---|---|---|---|
| 常驻 | 每轮 | 身份 / 3 条红线 / 开工纪律 / 加载指针 / 判据 | `AGENTS.md` |
| 按需 | 由任务域触发 | 规则与流程 | `DEV.md`·`STYLE.md`·`UI-STYLE.md`·`TASK-FACES.md`·`TASK-PRECEDENTS.md`·`GAME-REF.md`·`mech/*`·`skills/*`（流程正文） |
| 参考 | 仅检索 | 脚本生成的清单（**勿手改**） | `docs/gen/*` |
| 归档 | 永不自动加载 | 历史拍板 / 已实现方案 | `docs/archive/*`·`ARCHIVE.md` |
| **临时（不入库）** | — | 审计报告 / 草稿 | `tmp/`（**不进 git；别放 `docs/`**） |

判据：**规则进常驻 / 按需，事实进按需 / 参考，历史进归档，临时进 `tmp/`；同一内容只在一个层出现一次。**

## 3. 目录 → 职责（唯一出处矩阵）

| 关注点 | 唯一出处 | 其它文件角色 |
|---|---|---|
| 设计原则（P0–P5） | `DEV.md §0` | `AGENTS.md` 一行摘要 + 指针 |
| 有意行为差异 | `DEVIATIONS.md` | `DEV §0` 一行指针 |
| 代码 / 命名 / 提交 / 构建 / 版本 | `STYLE.md` | `AGENTS.md` 指针 |
| UI 风格 | `UI-STYLE.md` | `STYLE.md` 指针 |
| 任务「六面」 | `TASK-FACES.md` | 逐任务文案 = `TaskInfo`；校验 = `status_copy_test` |
| 任务实现先例 / 事故复盘 | `TASK-PRECEDENTS.md` | `TASK-FACES.md` §14 一行指针（规则仍在 §10–§13） |
| 玩法机制 / 路由 / 存档字段 | `GAME-REF.md`（§1–5,§7）+ `mech/*` | skill 只写「怎么查 / 怎么做」 |
| 路由事实 | `tools/routes/routes_prod.json` | `docs/gen/ROUTES.md`（生成） |
| 配置表 | `lib/gameinfo/cg1.dart::hotTables` + `GAME-REF §5` | `zm5-gameinfo` 指针 |
| 工作区 / 子 agent | `docs/skills/zm5-workspace.md` | `WORKSPACE.md` 只留契约 |
| 环境 | `SETUP*.md` | — |
| **文档怎么改** | **本文** | `AGENTS.md` 指针 |
| 提代码质量 / 架构优化 | [`CODE-QUALITY-PROMPT.md`](CODE-QUALITY-PROMPT.md) | — |
| 整理文档体系 | [`DOC-REFACTOR-PROMPT.md`](DOC-REFACTOR-PROMPT.md) | 本文 §6 提及 |
| 临时 / 一次性文档（审计报告 / 草稿） | `tmp/`（**不进 git**） | **别放 `docs/`** |

## 4. 新增 / 修改内容的动作（照着做）

1. **先找唯一出处**：要写的这件事，全仓**是否已有**？
   - 有 → 只改**那一处**（**别在第二个文件复述**）。
   - 无 → 挑最合适的文件（按 §2 / §3），并**登记进 `AGENTS.md` 的「该读哪份文档」表**。
2. **不因「完整」堆规则**：能一句话说完就别扩成一段；能靠测试强制就别只写口号。
3. **头部写清**：每份文档开头给「用途 + 状态（现行 / 参考 / 归档）+ 唯一出处声明」。
4. **移动 / 删除 / 合并**：
   - 说明**影响**与**替代**；
   - 全仓搜旧引用并**列清单逐条修**（相对 md 链接）；
   - 删内容前确认它**已在某处存在**（**只搬不造**）。
5. **落盘**：完成同步唯一出处；提交口径见 `STYLE.md §7`。

## 5. 命名约定

| 后缀 / 目录 | 含义 |
|---|---|
| `*-STYLE.md` | 约束类（`STYLE` 代码 · `UI-STYLE` UI · 本文 文档） |
| `mech/<域>.md` | 玩法机制（按域拆分） |
| `gen/` | 脚本生成、**勿手改**（`ROUTES.md` · `README.md` · `features/*`） |
| `archive/` | 归档（历史方案 / 拍板） |
| `*-REF.md` | 参考报告（`GAME-REF` · `MAP-REF` · `ARENA-REF`） |
| `*-PROMPT.md` | 提示词 / 工具（**长期复用**，如两份重构提示词） |
| `docs/skills/<name>.md` | 流程正文（**唯一出处**；各 agent 工具的 skill 目录只留指针） |
| `.opencode/skills/<name>/SKILL.md` | **只留指针**，正文见 `docs/skills/<name>.md` |
| `.trae/skills/<name>/SKILL.md` | **Trae 的指针**，正文见 `docs/skills/<name>.md` |
| `tmp/` | 临时 / 一次性产物（**不进 git；别放 `docs/`**） |

## 6. 何时该整理（触发条件）

出现任一即触发：

- 同一规则出现在 **≥2 个文件**、且已互相不一致；
- 常驻文件开始复述细则 / 超 100 行；
- 某文档膨胀成「大杂烩」（混机制 / 实测 / 未决）；
- **机制文档超 150 行却只有零散加粗段**（没有 H2 章节）→ 补 H2 与目录；
- **单文件超 400 行** → 先评估按主题拆分（核心 / 运行参数 / 扫荡这种切法），
  拆分**只搬不造**，章节号可保留旧编号并在头部注明；
- 出现「并行拷贝」（同内容多份，如曾经的 `.doubao/`）。

→ 触发后用 [`DOC-REFACTOR-PROMPT.md`](DOC-REFACTOR-PROMPT.md) 跑一轮「先出方案、再落地」。

## 7. 核验清单（改完逐条打勾）

- [ ] 没制造第二处「同一事实」
- [ ] 常驻文件 ≤100 行、无细则
- [ ] 移动 / 删除都留了「影响 + 替代」，并修完全仓引用
- [ ] 新事实已登记进 `AGENTS.md`「该读哪份文档」表
- [ ] 能测的已加 / 已跑（lint / arch_test / 相关单测）
- [ ] 临时 / 一次性文档（审计报告 / 草稿）**没放进 `docs/`**（应在 `tmp/`）
- [ ] `AGENTS.md` / skill / `docs` 之间**无冲突表述**
