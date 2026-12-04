import '../core/util.dart';
import '../domain/mirror.dart';
import 'task.dart';

/// 「善法堂点赞」—— 给各职业战力榜首**随机**送一颗爱心，顺手拿回礼。
///
/// 官方机制（反编译 + 配置 + 参考实现 `ref/zm5-assistant/shanfa_*.py` 实跑确认）：
/// * 善法堂是**场景**（`Scene` 表同名 5 条线：13~17，`level=42`）——**不在场景里读
///   榜单会回「由于网络原因你已离线」**，所以先 `enterScene`；
/// * 榜单 `scene.rankHandler.getAllTop1 {}` → `data.type_1..type_8`，键后缀就是
///   **职业序号**；`type_0` 是宠物榜（数组），没有可点的对象，跳过；
/// * 送爱心 `scene.userHandler.criticiseTop1Like {uid, type}` —— `type` 传**序号字符串**
///   （`"5"`，即键 `type_5` 的后缀；客户端 `ManRank.as:230-236` 传的就是 `_index`）；
/// * 回包带 `everyDaySetting.criticiseTop1`（今日已赠次数）与 `give[]`（回礼）；
/// * 每天 1 次：上限 `Common.loveGiftFreeNum`（当前 1），已用 `everyDaySetting.criticiseTop1`
///   （客户端悬停提示 `ManRank.as:194-196` 就是 `loveGiftFreeNum - criticiseTop1`）。
///
/// **本任务只做一次**（P1：不重试）：进场景 → 读榜单 → 随机挑一个 → 送爱心 → 回原场景。
/// 用户 2026-10-30 拍板：点完**回到进善法堂之前的场景**（客户端点完就走；不把角色
/// 丢在善法堂）；原场景读不到（`info.sceneId` 缺失）就**不猜、不回**，日志里说明。
const List<String> shanfaLikeRoutes = <String>[
  'scene.userHandler.enterScene',
  // 红线②：这条是**新增的只读路由**（榜单），已在 `docs/DEVIATIONS.md` 登记。
  'scene.rankHandler.getAllTop1',
  'scene.userHandler.criticiseTop1Like',
];

/// 善法堂的场景名（`Scene.name`）。
const String kShanfaSceneName = '善法堂';

class ShanfaLikeTask implements Task {
  const ShanfaLikeTask();

  @override
  TaskInfo get info => const TaskInfo(
    type: 'shanfa_like',
    title: '善法堂点赞',
    description: '进入善法堂，给随机一位各职业战力榜首赠送爱心（每天 1 次），领取回礼；'
        '点完回到原来的场景',
    group: '每日',
    sub: '社交',
    routes: shanfaLikeRoutes,
    // 回礼是掉落表随机出的，事前算不出（服务端 `give[]` 说了算）。
    bagRewards: BagRewards.deferred(),
    params: <TaskParam>[],
    // 已完成态那句说清「今天点过了」，可执行时的「剩几次」由规则的 inlineDetail 给。
    statusCopy: TaskStatusCopy(done: '今日已赠送过爱心'),
  );

  @override
  Future<TaskResult> run(TaskContext ctx) => runShanfaLike(ctx);
}

/// 一个可送爱心的对象（`getAllTop1` 的一条）。
class ShanfaTarget {
  const ShanfaTarget({
    required this.type,
    required this.uid,
    this.name = '',
    this.score = 0,
    this.leagueName = '',
  });

  /// 职业序号（`type_N` 的 N）—— 送爱心时 `type` 字段传它。
  final int type;
  final Object? uid;
  final String name;
  final int score;
  final String leagueName;

  /// 日志里怎么称呼它：有名字用名字，没有就用 `type_N`。
  String get label => name.isNotEmpty ? name : 'type_$type';
}

/// `Scene` 表里的善法堂场景 id（按 id 升序）。缺表 / 没有 → 空。
List<int> shanfaSceneIds(Object? Function(String)? tables) {
  final table = tables?.call('Scene');
  if (table is! Map) return const <int>[];
  final out = <int>{};
  for (final e in table.entries) {
    final v = e.value;
    if (v is! Map) continue;
    if ('${v['name'] ?? ''}' != kShanfaSceneName) continue;
    final id = asInt(v['id'], orElse: asInt(e.key, orElse: 0));
    if (id > 0) out.add(id);
  }
  final list = out.toList()..sort();
  return list;
}

/// 善法堂的**进入等级**（`Scene.level`，五条线同值；读不到 → 0 = 不判）。
int shanfaSceneLevel(Object? Function(String)? tables) {
  final table = tables?.call('Scene');
  if (table is! Map) return 0;
  for (final e in table.entries) {
    final v = e.value;
    if (v is! Map) continue;
    if ('${v['name'] ?? ''}' != kShanfaSceneName) continue;
    final lv = asInt(v['level'], orElse: 0);
    if (lv > 0) return lv;
  }
  return 0;
}

/// 每天能送几颗爱心（`Common.loveGiftFreeNum`）；读不到 → null（**不猜**）。
int? shanfaFreeNum(Object? commonTable) {
  if (commonTable is! Map) return null;
  final row = commonTable['1'] ?? commonTable[1];
  if (row is! Map) return null;
  final n = asInt(row['loveGiftFreeNum'], orElse: 0);
  return n > 0 ? n : null;
}

/// 今日爱心配额（[used] 来自 `everyDaySetting.criticiseTop1`）。
typedef ShanfaQuota = ({int used, int free, int remaining});

/// 算今日配额；配置表读不到 / 没进档 → null（判不了就别拦）。
ShanfaQuota? shanfaQuota(DailyContext ctx) {
  final free = shanfaFreeNum(ctx.tables?.call('Common'));
  if (free == null) return null;
  final used = asInt(ctx.everyDay['criticiseTop1']);
  final remaining = free - used;
  return (used: used, free: free, remaining: remaining > 0 ? remaining : 0);
}

/// `getAllTop1` 回包的 `data` → 可点赞目标（`type_1..type_8`）。
///
/// 只收「值是对象、带 uid、键形如 `type_N`」的条目 —— `type_0` 是宠物榜（数组），
/// 自然被跳过（不是特判，是**没有可点的对象**）。
List<ShanfaTarget> shanfaTargetsOf(Object? data) {
  if (data is! Map) return const <ShanfaTarget>[];
  final out = <ShanfaTarget>[];
  for (final e in data.entries) {
    final key = '${e.key}';
    if (!key.startsWith('type_')) continue;
    final type = int.tryParse(key.substring('type_'.length));
    if (type == null) continue;
    final v = e.value;
    if (v is! Map) continue;
    final uid = v['uid'];
    if (uid == null || '$uid'.isEmpty) continue;
    out.add(
      ShanfaTarget(
        type: type,
        uid: uid,
        name: '${v['name'] ?? ''}'.trim(),
        score: asInt(v['score'], orElse: 0),
        leagueName: '${v['leagueName'] ?? ''}'.trim(),
      ),
    );
  }
  out.sort((a, b) => a.type.compareTo(b.type));
  return out;
}

/// 当前场景 id（进档 `info.sceneId`）；读不到 → 0（**不猜**）。
int shanfaSceneOf(DailyContext? daily) {
  final info = daily?.rawInfo;
  if (info is! Map) return 0;
  return asInt(info['sceneId'], orElse: 0);
}

/// 执行入口（导出给单测）。
Future<TaskResult> runShanfaLike(TaskContext ctx) async {
  final daily = ctx.daily;
  final quota = daily == null ? null : shanfaQuota(daily);
  if (quota != null && quota.remaining <= 0) {
    return TaskResult.ok('今日已赠送过爱心（${quota.used}/${quota.free}），不再点赞');
  }

  final scenes = shanfaSceneIds(ctx.tables);
  if (scenes.isEmpty) return TaskResult.fail('缺 Scene 配置，找不到善法堂');

  final before = shanfaSceneOf(daily);
  final alreadyThere = scenes.contains(before);
  var movedIn = false;
  if (!alreadyThere) {
    // 五条线里某条满员可能进不去 —— 按 id 顺序试到能进为止（与参考实现同口径）。
    String? why;
    for (final id in scenes) {
      final r = await call(
        ctx,
        'scene.userHandler.enterScene',
        <String, Object?>{'sceneId': id},
      );
      if (successBodyOf(r) != null) {
        movedIn = true;
        break;
      }
      why = serverError(r) ?? '无有效回包';
    }
    if (!movedIn) return TaskResult.fail('进入善法堂失败（${why ?? '无有效回包'}）');
  }

  // 读榜单（只读，红线②已登记）。
  final topRaw = await call(ctx, 'scene.rankHandler.getAllTop1');
  final topBody = successBodyOf(topRaw);
  if (topBody == null) {
    final back = await _backToScene(ctx, before, movedIn);
    return TaskResult.fail(
      '榜单读取失败（${serverError(topRaw) ?? '无有效回包'}）'
      '${back ? '' : '；返回原场景失败'}',
    );
  }
  final targets = shanfaTargetsOf(topBody['data']);
  if (targets.isEmpty) {
    final back = await _backToScene(ctx, before, movedIn);
    return TaskResult.fail(
      '榜单为空，没有可点赞的对象${back ? '' : '；返回原场景失败'}',
    );
  }

  // **随机**挑一个（走 ctx.rng：可测；生产就是真随机）。
  final target = targets[ctx.rng.nextInt(targets.length)];
  ctx.progress(label: '善法堂', phase: '给 ${target.label} 赠送爱心');

  final likeRaw = await call(
    ctx,
    'scene.userHandler.criticiseTop1Like',
    <String, Object?>{'uid': '${target.uid}', 'type': '${target.type}'},
  );
  final likeBody = successBodyOf(likeRaw);
  final back = await _backToScene(ctx, before, movedIn);
  ctx.finishProgress();

  if (likeBody == null) {
    return TaskResult.fail(
      '给 ${target.label} 赠送爱心失败（${serverError(likeRaw) ?? '无有效回包'}）'
      '${back ? '' : '；返回原场景失败'}',
    );
  }
  final gain = ctx.gainedSummary;
  final parts = <String>[
    '给 ${target.label} 赠送爱心',
    if (gain != null && gain.isNotEmpty) '获得 $gain',
    if (!back) '返回原场景失败',
    if (movedIn && before <= 0) '原场景未知，未返回（角色留在善法堂）',
  ];
  final msg = parts.join('；');
  if (ctx.failures.isNotEmpty) return TaskResult.fail(msg);
  return TaskResult.ok(msg);
}

/// 点完回原场景（`enterScene` 原 sceneId）。没进去 / 原场景未知 → 什么都不做。
Future<bool> _backToScene(TaskContext ctx, int sceneId, bool movedIn) async {
  if (!movedIn || sceneId <= 0) return true;
  final r = await call(
    ctx,
    'scene.userHandler.enterScene',
    <String, Object?>{'sceneId': sceneId},
  );
  return successBodyOf(r) != null;
}
