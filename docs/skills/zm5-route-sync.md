# zm5-route-sync

> **用途**：同步路由表并重新生成 guard.json（危险路由保护）。SWF 更新后路由变化、或某条路由在应用里缺失 / 写错时用。
> **状态**：现行（流程正文）。流程正文唯一出处 = 本文件；各 agent 工具的 skill 目录只留指针（`.opencode/skills/zm5-route-sync/SKILL.md` 指向本文件）。

同步路由 → 一致性检查 → 重新生成 guard.json。

## 事实源（已合并成一份）

| 文件 | 角色 |
|---|---|
| `tools/routes/routes_prod.json` | **唯一事实源**（服务端 dump 778 条，只表示"存在"） |
| `docs/gen/ROUTES.md` | 文档层（生成物，可能滞后） |

> 源与产物已合并：以前是「`zm5_daily` 的 778 源 → `gen_routes.dart` 拷进 assets 的 772 应用基线」，
> 现在只留一份 `tools/routes/routes_prod.json`（778 服务端事实），拷贝步骤与 `gen_routes.dart` 已删除。
> App **不使用**其中 6 条好友路由（ARCHIVE §B）—— 那是"客户端不在用"，不影响路由表本身。

## 步骤

1. **拉事实源**：`python tools/routes/dump_routes.py` —— 连正式服握手 dump `sys.dict` → `tools/routes/routes_prod.json`。
2. **重新生成危险路由表**：
   ```
   . .\scripts\env.ps1                    # 仓库根执行
   cd app; dart run tool/gen_guard.dart   # 读 ../tools/routes/routes_prod.json → assets/routes/guard.json
   ```
   规律：路由名含 `Ticket` / 以 `_ticket` 结尾 → `spendTicket`；再走人工白名单补 `irreversible`。
3. **校验（跑 `flutter test test/tasks/registry_test.dart`）**：
   - 每个任务声明的 `routes` 都在事实源里；
   - `guard.json` 的条目都在事实源里；
   - 每条危险路由都有 `notes` 中文说明；
   - 默认日常方案**不命中**任何危险路由。
4. **文档同步**：把条数与变更写进 `docs/DEV.md` §11 / §12 / §7.1（或 `docs/ARCHIVE.md` §B），`docs/gen/ROUTES.md` 若滞后一并更新。

## 改动面

只碰 `tools/routes/routes_prod.json`、`app/assets/routes/guard.json`、`app/tool/gen_guard.dart`、`docs/*`。
**不碰 `lib/` 业务代码**（路由名是字符串常量，任务里直接写字面量）。
