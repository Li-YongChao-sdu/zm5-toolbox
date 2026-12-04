import 'task.dart';

/// 师徒授课（师傅给徒弟上课）。
const List<String> _routes = <String>[
  'scene.apprenticeshipHandler.giveLessons',
];

class ApprenticeLessonTask implements Task {
  @override
  TaskInfo get info => const TaskInfo(
        type: 'apprentice_lesson',
        title: '师徒授课',
        description: '',
        group: '每日',
        sub: '社交',
        routes: _routes,
        // 授课发的是 buff。
        bagRewards: BagRewards.none(),
        functionOpenName: 'teacherStudent',
        statusCopy: TaskStatusCopy(
          // 已完成后缀（`今日已授课 N 次`）由详情规则给；这里只定性「不可执行」。
          blocked: '未收徒',
        ),
      );

  @override
  Future<TaskResult> run(TaskContext ctx) async {
    for (final route in _routes) {
      await call(ctx, route);
    }
    final got = ctx.gainedSummary;
    final tail = got == null ? '' : '：$got';
    return ctx.failures.isEmpty
        ? TaskResult.ok('全部成功$tail')
        : TaskResult.fail('${ctx.summarize()}$tail');
  }
}
