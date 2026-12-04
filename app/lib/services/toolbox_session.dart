import 'package:flutter/foundation.dart';

import '../core/logger.dart';
import '../data/repos.dart';
import '../domain/account.dart';
import '../domain/bag.dart';
import '../domain/dungeon_bag.dart';
import '../domain/function_open.dart';
import '../game/session.dart';
import '../gameinfo/service.dart';
import '../tasks/task.dart';
import 'account_service.dart';
import 'run_service.dart';
import 'save_state.dart';
import 'session_registry.dart';

/// 独立工具共用的执行入口：先占用全局执行权限，再登录、进档和装配请求门。
class ToolboxSessionService extends ChangeNotifier {
  ToolboxSessionService({
    required this.repos,
    required this.registry,
    required this.accounts,
    required this.runs,
    required this.log,
    required this.catalog,
    required this.gameInfo,
    required this.busyElsewhere,
  });

  final JsonRepos repos;
  final SessionRegistry registry;
  final AccountService accounts;
  final RunService runs;
  final Logger log;
  final FunctionOpenCatalogBase catalog;
  final GameInfoService gameInfo;
  final bool Function() busyElsewhere;
  bool running = false;
  String? accountId;
  int? slot;

  void stop() {
    if (!running) return;
    runs.stopRequested = true;
    notifyListeners();
  }

  Future<T> execute<T>(
    String id,
    int index,
    Future<T> Function(ToolboxSessionContext) action, {
    Map<String, Object?> params = const {},
    bool requireEntered = false,
  }) async {
    if (running || runs.running || busyElsewhere()) {
      throw StateError('已有任务正在执行');
    }
    if (index < 0 || index > 7) throw ArgumentError('存档槽位无效');
    final matches = repos.accounts().where((a) => a.id == id).toList();
    if (matches.length != 1) throw StateError('请选择有效账号');
    final account = matches.single;
    running = true;
    accountId = id;
    slot = index;
    runs.stopRequested = false;
    notifyListeners();
    try {
      final existing = registry.online(id);
      if (requireEntered &&
          (existing == null || registry.enteredSlot(id) != index)) {
        throw StateError('请先手动登录并进入当前存档');
      }
      final session = existing ?? await registry.login(account);
      final save = registry.saveState(id);
      if (registry.enteredSlot(id) != index) {
        final entered = await accounts.enterSlot(
          account,
          index,
          session: session,
          save: save,
          tables: gameInfo.table,
        );
        if (!entered) throw StateError('进入存档失败');
      }
      bool bindingMatches() =>
          identical(registry.online(id), session) &&
          registry.enteredSlot(id) == index;
      void checkActor() {
        if (!bindingMatches()) throw StateError('账号连接或存档已变化，停止本次任务');
      }

      checkActor();
      final gate = runs.probeGate(
        account: account,
        session: session,
        save: save,
      );
      final slotInfo = account.slotOrNull(index) ?? SlotInfo(index: index);
      final ctx = TaskContext(
        onRequest: (route, body) async {
          checkActor();
          final response = await gate.request(route, body);
          checkActor();
          return response;
        },
        log: log,
        params: params,
        shouldStop: () => runs.stopRequested,
        daily: save.buildContext(
          slotInfo: slotInfo,
          catalog: catalog,
          hasStudent: slotInfo.hasStudent,
          tables: gameInfo.table,
          accountId: id,
        ),
        tables: gameInfo.table,
        saveInfo: () => save.info,
        refreshSaveInfo: () async {
          checkActor();
          final reply = await session.entry(index: index);
          checkActor();
          save.enter(index, reply, authBody: session.authBody);
          return save.info;
        },
        bagCount: (item) => bagItemCount(save.info, item),
        bagFree: () => bagCellsOf(
          save.info,
          classOf: (id) => bagClassOf(gameInfo.table('Prop'), id),
        ),
      );
      return await action(
        ToolboxSessionContext(
          task: ctx,
          session: session,
          save: save,
          checkActor: checkActor,
          bindingMatches: bindingMatches,
        ),
      );
    } finally {
      running = false;
      accountId = null;
      slot = null;
      notifyListeners();
    }
  }
}

class ToolboxSessionContext {
  const ToolboxSessionContext({
    required this.task,
    required this.session,
    required this.save,
    required this.checkActor,
    required this.bindingMatches,
  });
  final TaskContext task;
  final GameSession session;
  final SaveState save;
  final void Function() checkActor;
  final bool Function() bindingMatches;
}
