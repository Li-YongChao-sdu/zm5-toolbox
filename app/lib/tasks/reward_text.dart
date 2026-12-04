/// 奖励配置行 → 显示用「奖励内容」——**已下移到 `domain/reward_text.dart`**。
///
/// 为什么在 domain：它是**纯展示函数**（不读 IO、不依赖任务实现），
/// 被 `services/`（`run_service.dart`）与 UI 共用，按 DEV.md §3.1 放到最底层更合适。
///
/// 本文件保留 **re-export**，让尚未迁移的调用方（`ui/pages/daily_page.dart`、
/// `test/tasks/*`）零改动；UI 改从 `services/task_catalog.dart`（或 `domain/reward_text.dart`）
/// 引用后，本文件即可删除。
library;

export '../domain/reward_text.dart';
