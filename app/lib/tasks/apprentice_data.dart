import '../core/util.dart';
import '../domain/mirror.dart';
import 'task.dart';

/// 师徒学艺（徒弟向师傅做**普通（免费）学艺**）—— 客户端同构。
///
/// 与官方完全一致（`docs/archive/DAILY-PLAN.md` §8.3 #7）：
/// 1. 拉**完整**师徒数据（官方「打开学艺面板」动作 `TSProxy.getInfo`
///    → `getApprenticeshipData`），从 `master` 算出 `myTeacherLikingAll`；
/// 2. 按 `TeacherLearn` 表 id 升序取首个 `likingAll >= 师值` 的行 = 学艺档位；
/// 3. 免费次数 = 配置 `Teacher.learnNum_free` − 存档
///    `everyDaySetting.personFreeLearnNum`（`TeacherVo.as:63`）——
///    **不现拉**，进档即得；用尽就不发；
/// 4. 发 `{type: 0, id: <档位>}`（`LearnMediator.as:26-30`，**只做免费档**）。
///
/// `myTeacherGiveLesson` 官方恒为 true（`TSManager.as:350-353`）→ 不判断。
const String _routeData = 'scene.apprenticeshipHandler.getApprenticeshipData';
const String _routeLearn = 'scene.apprenticeshipHandler.getBuffer';
const List<String> _routes = <String>[_routeData, _routeLearn];

class ApprenticeDataTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'apprentice_data',
        title: '师徒学艺',
        description: '',
        group: '每日',
        sub: '社交',
        routes: _routes,
        // 学艺发的是 buff（不是背包道具）。
        bagRewards: BagRewards.none(),
        functionOpenName: 'teacherStudent',
        statusCopy: TaskStatusCopy(
          // 可执行后缀（`剩余免费学艺 N 次`）由详情规则给；这里只定性「不可执行」。
          blocked: '未拜师',
        ),
        // 档位由客户端按师值**确定性**挑选（官方无随机）→ 无需用户手填参数。
        params: <TaskParam>[],
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    // 1. 官方打开面板：完整师徒数据（含 master 的师值明细）。
    final data = successBodyOf(await call(ctx, _routeData));
    if (data == null) return TaskResult.fail('师徒数据获取失败');

    // 2. 师值 → TeacherLearn 档位（官方 `TSManager.teacherLearnVo`，确定性、无随机）。
    final likingAll = teacherLikingAllOf(data);
    final learnId = pickTeacherLearnId(ctx.tables?.call('TeacherLearn'), likingAll);
    if (learnId == null) {
      return TaskResult.fail('TeacherLearn 表无匹配档位（师值 $likingAll）');
    }

    // 3. 免费次数 = 配置上限 − 存档已用（进档即得，不现拉）。
    final remain = remainFreeLearnNum(
      ctx.tables?.call('Teacher'),
      ctx.daily?.everyDay['personFreeLearnNum'],
    );
    if (remain == null) {
      return TaskResult.fail('缺 Teacher 配置表，无法确定免费学艺上限');
    }
    if (remain <= 0) {
      return TaskResult.ok('今日免费学艺次数已用完');
    }

    // 4. 普通（免费）学艺。
    await call(ctx, _routeLearn, <String, Object?>{'type': 0, 'id': learnId});
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return ctx.failures.isEmpty
        ? TaskResult.ok('全部成功$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}

/// `myTeacherLikingAll`：`master.userdata` 里每个兄弟 `apprentice[uid].liking` 之和。
///
/// 官方 `TSManager.initMyBrotherVos`（`TSManager.as:135-165`）。
int teacherLikingAllOf(Map<String, Object?> data) {
  final master = data['master'];
  if (master is! Map) return 0;
  final userdata = master['userdata'];
  final apprentice = master['apprentice'];
  if (userdata is! Map || apprentice is! Map) return 0;
  var sum = 0;
  for (final e in userdata.entries) {
    final key = '${e.key}';
    final v = e.value;
    final uid = v is Map
        ? asInt(v['uid'], orElse: int.tryParse(key) ?? -1)
        : int.tryParse(key) ?? -1;
    final a = apprentice['$uid'] ?? apprentice[uid] ?? apprentice[key];
    if (a is Map) sum += asInt(a['liking']);
  }
  return sum;
}

/// 按 `TeacherLearn` 表 id 升序取首个 `likingAll >= 师值` 的行 id。
///
/// 官方 `TSManager.teacherLearnVo`（`TSManager.as:283-296`）；表里没有满足的
/// 行时官方返回 null → 这里同样返回 null（调用方失败，不猜档位）。
int? pickTeacherLearnId(Object? table, int likingAll) {
  if (table is! Map) return null;
  final rows = <Map<Object?, Object?>>[];
  for (final v in table.values) {
    if (v is Map) rows.add(v.cast<Object?, Object?>());
  }
  rows.sort((a, b) => asInt(a['id']).compareTo(asInt(b['id'])));
  for (final r in rows) {
    if (likingAll <= asInt(r['likingAll'], orElse: -1)) return asInt(r['id']);
  }
  return null;
}

/// `remainLearnFreeNum = Teacher.learnNum_free − everyDaySetting.personFreeLearnNum`
/// （`TeacherVo.as:63`）。取不到表 → null（调用方失败，不猜）。
int? remainFreeLearnNum(Object? teacherTable, Object? usedCount) {
  if (teacherTable is! Map) return null;
  final row = teacherTable['1'];
  if (row is! Map || !row.containsKey('learnNum_free')) return null;
  return asInt(row['learnNum_free']) - asInt(usedCount);
}
