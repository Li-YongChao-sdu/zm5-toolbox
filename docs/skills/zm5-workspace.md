# zm5-workspace

> **用途**：并行工作区与子 agent 协作流程（git worktree + 共享根 + orchestrator 分派 / 审计 / 合并）。任务能拆成多个互不冲突的独立子任务并行做、要开子 agent 干活、或要把子 agent 的成果合并回 master 时用。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-workspace/SKILL.md` 指向本文件）。

**什么时候用**：任务能拆成 **≥2 个互不冲突的独立子任务**（改不同模块 / 不同文件）时；或用户明确要求用子 agent 并行。**并行不是默认 —— 先判断适不适合**（见铁律 0）。
**只改一处的小活不用开工作区** —— 直接在主线做更省事。

## 铁律（每次都适用）

0. **并行要先判断、不硬套**：能拆成 ≥2 个独立子任务时，**先想清楚适不适合并行** —— 适合（文件不重叠、无前后依赖、共享文件少，**且各块工作量够大、值得各自独立跑 analyze+test**）才开子 agent 并行；不适合（耦合紧 / 改动很小 / 单处 / 有先后顺序依赖）**直接在主线自己做完**。子 agent 的固定开销（建工作区 + 分派 prompt + 审计合并）常超过小活本身 —— **不要为了并行而并行，也别为省事开子 agent。**
1. **主工作区 agent（orchestrator）只做分派 + 审计 + 合并**；实现在 `worker` 子 agent 的工作区里完成。
2. **共享重依赖与全局参考，只独立「代码 / 分支 / 构建产物」**：
   - **共享**（所有工作区同一份）：`toolchain/`（21GB SDK）、`ref/`、`swf/` 的反编译数据、`tools/out`、`tools/routes`。
   - **独立**（每工作区各一份）：git 分支、代码、`app/build`、`dist`。
3. 合并前必须在该工作区**跑绿**：`flutter analyze --no-pub` 0 + `flutter test` 全绿（改了 `app/tool` 另跑 `dart analyze tool\<文件>`）。**没跑测试不许合并。**
4. 不伪造 / 覆盖 worker 的提交（提交 / 推送口径统一见 `docs/STYLE.md` §7）。

## 共享根（不用 junction、不用复制 toolchain）

- **工作区根**（`ZM5_ROOT`）= 当前代码所在的检出。
- **共享根**（`ZM5_SHARED`）= 主检出；`scripts/env.ps1` 用 `git rev-parse --git-common-dir` 的上一级算出。
- `swf/scripts/paths.py`、`tools/*`、`app/test/gameinfo/repo_root.dart` 都从它取数据 → 任意多个工作区自动共用同一份重依赖。

## 建 / 用 / 收工作区

- **建**：OpenCode 内置 `worktree_create(name)` → 落在 `worktrees/<name>/`（由根 `opencode.jsonc` 的 `worktree.directory` 指定）。
- **列 / 删**：`worktree_list()` / `worktree_remove(directory)`。
- **派活**：把 worker 子会话 `session_move` 进 `worktrees/<name>/`，再下任务。
- 手工等价：`git worktree add worktrees/<name> -b ws/<name> master`（内置工具默认建 detached HEAD，需要分支就自己 `switch -c`）。

## 分派 → 干活 → 审计 → 合并

1. **分派（orchestrator）**：把任务切成**文件级不重叠**的单元；每个单元一个工作区 + 一个 worker；给 worker 写明「改哪些文件、验收标准、要跑哪些测试」。
2. **干活（worker）**：先 `. .\scripts\env.ps1`；改 `app/` 前读 `docs/DEV.md`（尤其 §0）+ `docs/STYLE.md`；**测试先行**；只改分派范围内的文件；在本分支提交（提交 / 推送口径见 `docs/STYLE.md` §7）。
3. **审计（orchestrator）**：看 `git diff master..ws/<name>` —— 改动面是否只含分派范围、有没有顺手改无关文件、测试是**新增**还是删掉。
4. **合并（orchestrator）**：在该工作区跑 L1（analyze + test）→ 绿了再 `git merge --no-ff ws/<name>` 并回 `master`；冲突由 orchestrator 解。

## 角色定义

| 角色 | 文件 | 职责 |
|---|---|---|
| `orchestrator`（主 agent） | `.opencode/agents/orchestrator.md`（primary，禁改文件） | 分派、审计、合并 |
| `worker`（子 agent） | `.opencode/agents/worker.md`（subagent） | 在工作区写码、自测、提交 `ws/*` |

## 目录 / 数据契约（人类参考见 `docs/WORKSPACE.md`）

- `app/assets/` 只放**编译进程序**的运行时资产；路由表在 `tools/routes/`、黄金样本在 `app/test/fixtures/`、SWF 数据在 `swf/`。
- 根 `.gitignore` **只忽略目录**：`toolchain/ ref/ tmp/ worktrees/ dist/` + 各域数据子目录。

## 反例（别这么干）

- 单文件小改也开工作区 → 得不偿失。
- 两个 worker 改**同一个文件** → 必冲突；分派时保证文件不重叠。
- 合并前不跑测试、或删掉别人新增的测试。
