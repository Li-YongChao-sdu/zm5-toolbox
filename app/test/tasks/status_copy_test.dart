import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/services/function_open_catalog.dart';
import 'package:zm5/tasks/registry.dart';
import 'package:zm5/tasks/service/executability_engine.dart';
import 'package:zm5/tasks/task.dart';

/// **`docs/TASK-FACES.md` 硬规则：每个日常任务必须显式给「六面」里的文案。**
///
/// 六面 = 四态（🟢可执行 / 🔵已完成 / 🟡待完成 / 🔴不可执行）+ 详情（ⓘ 弹层）+ 日志 + 任务提示
/// （标题右侧问号 = `TaskInfo.description`）。全量对照表见 `docs/TASK-FACES.md`。
/// 状态词由引擎按规则合成；后缀优先取规则的 `inlineDetail`，没给就用任务声明的
/// `TaskStatusCopy`（`ready` / `done` / `blocked`，**三段都可以是空串**）。
/// 所以这里**钉死**：注册表里每个任务都得有 [TaskStatusCopy] **和一句非空的任务提示**，
/// 且每个任务都能产出一个合法状态词（漏写 / 超长 / 清单漂移全红）。
///
/// 迁移期例外：`daily_registry._statusCopyFallback` 里那几条（任务文件没写文案的），
/// 但**这个清单被冻结** —— 新任务不许再往里加（下方测试把它钉死）。
const Set<String> _emptyCopyFallback = <String>{
  'limit_shop',
  'speed_grow_shop',
};

/// **该有任务提示（标题右侧问号）的任务**（用户拍板 2026-10-15）。
///
/// 提示只留给**需要补充说明**的任务（如报名时段、每场间隔秒数、消耗什么）；
/// 其余任务的四态芯片已经够说清，`description` **必须留空**（清单外为空也由下方测试钉死）。
/// 新增任务若要提示，连同这份清单一起更新（对照表见 `docs/TASK-FACES.md` §5）。
const Set<String> _withHint = <String>{
  'turkey_bounty',
  'mail',
  'clean_stones',
  'clean_materials',
  'forum_signin',
  'climb_high',
  'black_market',
  'limit_shop',
  'speed_grow_shop',
  'weekend_online',
  'weekend_online_buff',
  'arena',
  'arena_apply',
  'pet_arena',
  'pet_arena_apply',
  'dragon_treasure',
  // 双十一神汪卡：需要说明「先激活、送一次换一次抽卡机会、面板可立即操作」。
  'double11_dog',
  'holiday_welfare',
  'daily_task_gift',
  // 福禄寿三关共用一句「分数」提示（`FuLuShouTask.info.description`）。
  'fu_lu_shou_fu',
  'fu_lu_shou_lu',
  'fu_lu_shou_shou',
  // 许愿池：需要说明「只碰优先级里的道具 / 每天 3 池、24 点结算」。
  'wish_pool',
  // 幻兽喂养：需要说明「消耗灵魂 / 到目标等级就停 / 不超过角色等级」。
  'fairy_feed',
  // 四种洗练：四态芯片只说「有没有次数」，机制（只花免费次数 / 顺序逐件洗 /
  // 达不达标停不停 / 能不能保留原属性）必须补充一句（用户 2026-10-22）。
  'feather_wash',
  'formation_wash',
  'magic_weapon_wash',
  'rune_wash',
  // 灵宠采集：需要说明「先领后采」和「运行不会召回正在采集的宠物」。
  'pet_collect',
  // 幻兽试炼：需要说明「先派再刷 / 领奖会换一条新任务」这条反直觉的策略。
  'fairy_trial',
  // 星斗幻境：三章全通才领最高档 / 异常一次都不领的口径已随副本 tab 提示
  // 一并删除（用户 2026-11-09：副本 tab 的任务提示全部没必要）。
  // 善法堂点赞：需要说明「进场景读榜单 / 随机挑一个 / 点完回原场景」（用户 2026-10-30）。
  'shanfa_like',
  // 称号进阶 / 称号装备（2026-11-07 拆分）：问号说清「这条只管进阶还是穿戴」。
  'title_advance',
  'title_wear',
  // 2026-11-07 二次拆分：养成一步一条，每条的问号说清「这条只管哪一步」。
  'equip_wear',
  'equip_strengthen',
  'equip_advance',
  'equip_wash',
  // 宝石镶嵌（2026-11-10）：问号说清「只镶 1p / 开着宝石算法会用别处更强的」。
  'gem_inlay',
  'magic_compose',
  'magic_wear',
  'magic_levelup',
  'magic_rune',
  'wing_unlock',
  'wing_wear',
  'wing_advance',
  'wing_feather_inlay',
  // 初阶心法进阶：需要说明「只升用灵魂升级的初阶心法」。
  'heart_advance',
  // 炼丹炉合成：描述已删（用户 2026-11-10：不要提示和副标题）。
  'pill_use',
  // 精英日常任务**不挂提示**：弹窗正文就是勾选清单，四态芯片也够说清
  // （2026-10-30 用户嫌标题下那行说明占地方，`description` 已清空）。
  // 联盟药园的策略说明已挪进配置弹窗的问号提示（琼浆浇灌 / 后台循环），
  // 标题旁不再挂一句 description（用户 2026-10-27）。
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = ExecutabilityEngine(FunctionOpenCatalog());

  /// 空上下文（什么都不给）：规则一律「不拦」，用来验证每个任务都能产出状态词。
  DailyContext emptyCtx() => DailyContext(
    slot: SlotInfo(index: 0),
    serverTime: DateTime(2026, 10, 14, 12),
    catalog: FunctionOpenCatalog(),
    questMap: const {},
    passedLevels: const {},
    monthCardData: null,
    liveness: 0,
  );

  test('注册表里每个任务都必须表态三段后缀文案（漏写直接红）', () {
    final silent = <String>[
      for (final e in taskRegistry.entries)
        if (getDailyTaskInfo(e.key)?.statusCopy == null) e.key,
    ];
    expect(
      silent,
      isEmpty,
      reason:
          '''
这些任务没有三段后缀文案（`TaskInfo.statusCopy` 或 daily_registry 的兜底表里都没写）：
  $silent
加法：新建任务时在 `info()` 里写 `statusCopy: TaskStatusCopy(ready:…, done:…, blocked:…)`
（简单任务显式写 `TaskStatusCopy.plain` = 三段皆空即可）。''',
    );
  });

  test('三段后缀：一句话、≤14 字、可为空串（非空时不许带换行）', () {
    for (final e in taskRegistry.entries) {
      final copy = getDailyTaskInfo(e.key)!.statusCopy!;
      for (final kv in <(String, String)>[
        ('ready', copy.ready),
        ('done', copy.done),
        ('blocked', copy.blocked),
      ]) {
        expect(
          kv.$2.length,
          lessThanOrEqualTo(14),
          reason: '${e.key} 的 ${kv.$1}「${kv.$2}」超过 14 字，状态芯片会挤变形',
        );
        expect(
          kv.$2.contains('\n'),
          isFalse,
          reason: '${e.key} 的 ${kv.$1} 带了换行（后缀是芯片上那一句，不能多行）',
        );
      }
    }
  });

  test('任务提示只给需要补充说明的：清单内的必须有、清单外的必须为空', () {
    final missing = <String>[];
    final extra = <String>[];
    for (final e in taskRegistry.entries) {
      final desc = (getDailyTaskInfo(e.key)?.description ?? '').trim();
      if (_withHint.contains(e.key)) {
        if (desc.isEmpty) missing.add(e.key);
      } else if (desc.isNotEmpty) {
        extra.add(e.key);
      }
    }
    expect(
      missing,
      isEmpty,
      reason:
          '''
这些任务该有任务提示（标题右侧问号）却空了：
  $missing
需要补充说明就写一句 `description`，否则把它从 `_withHint` 清单里去掉。''',
    );
    expect(
      extra,
      isEmpty,
      reason:
          '''
这些任务不该有任务提示（问号）却写了 description：
  $extra
六面硬规则（`docs/TASK-FACES.md` §5）：提示只留给**需要补充说明**的任务；
其余任务四态芯片已经够说清，`description` 要留空。真要提示，就把 type 加进 `_withHint`。''',
    );
  });

  test('每个任务都能产出一个状态词（六面不空转）', () {
    const words = <String>{'可执行', '已完成', '不可执行', '待完成'};
    for (final e in taskRegistry.entries) {
      final info = getDailyTaskInfo(e.key)!;
      final r = engine.evaluate(info, emptyCtx());
      expect(
        words.contains(r.stateWord),
        isTrue,
        reason: '${e.key} 的状态词「${r.stateWord}」不是四态之一',
      );
      expect(
        r.chipText,
        startsWith(r.stateWord),
        reason: '${e.key} 芯片文案应以状态词打头',
      );
    }
  });

  test('页游签到礼包（web_signin_gift）已删除，不在注册表', () {
    expect(taskRegistry.containsKey('web_signin_gift'), isFalse);
    expect(getDailyTaskInfo('web_signin_gift'), isNull);
  });

  test('空文案占位清单已冻结（新任务不许再往里加）', () {
    // 免得这条规则被「加个豁免」慢慢架空：这几条是迁移期占位，不是永久豁免。
    final fallbacks = <String>[
      for (final e in taskRegistry.entries)
        if (_isEmptyOnly(e.key)) e.key,
    ]..sort();
    expect(fallbacks, _emptyCopyFallback.toList()..sort());
  });

  test('任务自带的三段文案优先于兜底表（兜底只补没表态的）', () {
    // 例如师徒学艺的「未拜师」必须来自自己的 `TaskInfo`。
    final info = getDailyTaskInfo('apprentice_data')!.statusCopy!;
    expect(info.blocked, '未拜师');
    expect(getDailyTaskInfo('apprentice_lesson')!.statusCopy!.blocked, '未收徒');
  });

  test('ExecutabilityResult.fail 合成「不可执行 · 原因」', () {
    final r = ExecutabilityResult.fail(<String>['未拜师']);
    expect(r.stateWord, '不可执行');
    expect(r.suffix, '未拜师');
    expect(r.chipText, '不可执行 · 未拜师');
  });
}

/// 这条任务的后缀文案是不是**只有**兜底表那份空 `plain`（= 任务文件自己没表态）。
bool _isEmptyOnly(String type) {
  final copy = getDailyTaskInfo(type)?.statusCopy;
  if (copy == null) return false;
  final own = buildDailyTask(type)?.info.statusCopy;
  return own == null &&
      copy.ready == TaskStatusCopy.plain.ready &&
      copy.done == TaskStatusCopy.plain.done &&
      copy.blocked == TaskStatusCopy.plain.blocked;
}
