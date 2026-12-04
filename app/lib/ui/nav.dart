import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../platform/capability.dart';

/// 根导航 key（`MaterialApp.navigatorKey`）：非页面代码要 push 路由时用它
/// （比如浏览器内核登录窗由 `LoginBrowser` 的处理器从这里弹出）。
final GlobalKey<NavigatorState> rootNavKey = GlobalKey<NavigatorState>();

/// 导航页序号顺序（与 `ui/shell.dart` 的 `_dests` / `pages` 一一对应）：
/// **0 账号 · 1 提醒 · 2 日常 · 3 批量 · 4 多人 · 5 后台 · 6 背包 · 7 模板 · 8 设置 · 9 工具箱**。
///
/// 提醒页是**插在索引 1**（不是末尾追加），多人页插在「批量」之后，所以任何写死的
/// 序号都要按这张表核对。只有跨文件被引用的序号提成常量
/// （[kBatchPageIndex] / [kMultiplayerPageIndex] / [kBackgroundPageIndex] /
/// [kBagPageIndex] / [kTemplatesPageIndex]）；其余就地写数字。
const int kBatchPageIndex = 3;

/// 多人页序号（批量之后、后台之前）。
///
/// **注意**：这一页现在顶栏不给入口（`ui/shell.dart` 的 `kMultiplayerTabVisible`），
/// 序号整张表**没有前移** —— 别再把这里当成能跳到的页。
const int kMultiplayerPageIndex = 4;

/// 背包页序号。
const int kBagPageIndex = 6;

/// 模板页序号。
const int kTemplatesPageIndex = 7;

/// Python 工具箱迁入功能的独立入口。
const int kToolboxPageIndex = 9;

/// 后台页序号（导航 / 状态栏 / 后台页跳转共用）。
const int kBackgroundPageIndex = 5;

/// 当前导航页（见上表）。
///
/// 初始值读 `ZM5_START_PAGE` 环境变量（测试/排障时直接跳页）。
final navIndexProvider = StateProvider<int>(
  (ref) => PlatformCapability.startPageIndex().clamp(0, kToolboxPageIndex),
);

/// 后台异常红点的「已看签名」（纯内存，不落盘）：进入后台页即把当前
/// `BackgroundService.issueSignature` 记在这里；签名再变（新异常 / 新原因）才重新亮。
final backgroundSeenProvider = StateProvider<String>((ref) => '');

/// 日常页易失状态（切页保留）：搜索词、选中方案 id。页面 initState 读回、dispose 写回。
final dailySearchProvider = StateProvider<String>((ref) => '');
final dailyPlanIdProvider = StateProvider<String>((ref) => '');

/// 批量页易失状态（切页保留）：选中的一键方案 id。
final batchJobIdProvider = StateProvider<String?>((ref) => null);

/// 从批量页跳到多人页时要选中的方案 id（消费后由多人页自行忽略）。
final multiplayerJobIdProvider = StateProvider<String?>((ref) => null);
