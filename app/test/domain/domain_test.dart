import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/plan.dart';
import 'package:zm5/domain/run.dart';
import 'package:zm5/domain/snapshot.dart';

void main() {
  group('Account', () {
    test('json 往返', () {
      final a = Account(
        id: 'a1',
        label: '主力号',
        username: 'u1',
        password: 'p',
        uid: 12345,
        token: 'a|b|c|1|d',
        roleName: '悟空',
        lastRunAt: DateTime(2026, 9, 30, 8, 30),
      );
      final b = Account.fromJson(jsonOf(a.toJson()));
      expect(b.id, 'a1');
      expect(b.label, '主力号');
      expect(b.uid, 12345);
      expect(b.lastRunAt, DateTime(2026, 9, 30, 8, 30));
      expect(b.canConnect, isTrue);
    });

    test('没有 token 就不能连', () {
      expect(Account(id: 'x', label: 'x', username: 'u').canConnect, isFalse);
      expect(
        Account(id: 'x', label: 'x', username: 'u', uid: 1).canConnect,
        isFalse,
      );
    });

    test('webCookies：往返保留，旧 store 没这个字段时是空', () {
      final a = Account(
        id: 'x',
        label: 'x',
        username: 'u',
        webCookies: const {'USESSIONID': 'abc', 'v': '1'},
      );
      final b = Account.fromJson(jsonOf(a.toJson()));
      expect(b.webCookies, {'USESSIONID': 'abc', 'v': '1'});
      final old = jsonOf(a.toJson())..remove('webCookies');
      expect(Account.fromJson(old).webCookies, isEmpty);
    });

    test('mergeSlots：探测带回角色信息回填（UI 不再是「角色未知」）', () {
      final a = Account(id: 'x', label: 'x', username: 'u');
      a.mergeSlots(
        const [
          (index: 0, status: 1, roleName: '悟空', roleLevel: 12,
              roleName2: '', roleLevel2: 0, createdAt: null, blockTime: null),
        ],
        at: DateTime(2026, 10, 1),
      );
      final s = a.slotOrNull(0)!;
      expect(s.roleName, '悟空');
      expect(s.roleLevel, 12);
      expect(s.status, 1);
      expect(s.probedAt, DateTime(2026, 10, 1));
    });

    test('mergeSlots：探测没带回角色信息时保留旧值（执行后刷新也走这里）', () {
      final a = Account(id: 'x', label: 'x', username: 'u');
      final old = a.ensureSlot(0)
        ..roleName = '旧名'
        ..roleLevel = 3
        ..dailies.add(PlanStep(taskType: 'mail'));
      a.mergeSlots(
        const [            (index: 0, status: 1, roleName: '', roleLevel: 0,
            roleName2: '', roleLevel2: 0, createdAt: null, blockTime: null)],
        at: DateTime(2026, 10, 2),
      );
      final s = a.slotOrNull(0)!;
      expect(s.roleName, '旧名');
      expect(s.roleLevel, 3);
      expect(s.dailies, old.dailies);
      expect(s.dailies, isNotEmpty);
    });

    test('SlotInfo 运行时态不落盘：toJson 只有 index+plans', () {
      final s = SlotInfo(index: 0, status: 1, roleName: '悟空', roleLevel: 30)
        ..hasStudent = true
        ..slotSettings = const SlotSettings(bagWarehouse: true);
      final j = s.toJson();
      // 用户配置（index + plans）才落盘；状态 / 角色名 / 师徒都是会话内存态。
      // （存档内容整档 / 背包已不在槽位里 —— 唯一权威源是会话镜像，2026-10-17 收口。）
      expect(j.keys.toSet(), {'index', 'plans', 'slotSettings'});
      expect(j.containsKey('status'), isFalse);
      expect(j.containsKey('roleName'), isFalse);
      expect(j.containsKey('hasStudent'), isFalse);

      final back = SlotInfo.fromJson(jsonOf(j));
      expect(back.status, -1, reason: '重启后未探测');
      expect(back.roleName, '');
      expect(back.slotSettings.bagWarehouse, isTrue, reason: '存档设置随档往返');
    });

    test('mergeSlots 保留旧 hasStudent（auth 探测不带师徒关系）', () {
      final a = Account(id: 'x', label: 'x', username: 'u');
      a.ensureSlot(0).hasStudent = true;
      a.mergeSlots(
        const [            (index: 0, status: 1, roleName: '悟空', roleLevel: 33,
            roleName2: '', roleLevel2: 0, createdAt: null, blockTime: null)],
        at: DateTime(2026, 10, 2),
      );
      expect(a.slotOrNull(0)!.hasStudent, isTrue);
      // 但 hasStudent 是运行时态，不落盘：重启（fromJson）后回 false。
      expect(SlotInfo.fromJson(a.slotOrNull(0)!.toJson()).hasStudent, isFalse);
    });
  });

  group('SlotPlan 方案模型（账号 ▸ 槽 ▸ 方案）', () {
    test('toJson 只写 plans，往返保留多方案', () {
      final s = SlotInfo(
        index: 0,
        plans: [
          SlotPlan(id: 'p-daily', name: '日常',
              steps: [PlanStep(taskType: 'mail_claim')]),
          SlotPlan(id: 'p-weekly', name: '周常',
              steps: [PlanStep(taskType: 'boss')]),
        ],
      );
      final j = s.toJson();
      expect(j.containsKey('plans'), isTrue);
      expect(j.containsKey('dailies'), isFalse, reason: '新格式不再写旧 key');
      final back = SlotInfo.fromJson(jsonOf(j));
      expect(back.plans.map((p) => p.id), ['p-daily', 'p-weekly']);
      expect(back.plans.map((p) => p.name), ['日常', '周常']);
      expect(back.dailies.single.taskType, 'mail_claim',
          reason: '过渡 getter = 首个方案');
    });

    test('没有 plans 的数据 → 一个空的默认方案', () {
      final s = SlotInfo.fromJson(const {'index': 0});
      expect(s.plans, hasLength(1));
      expect(s.dailies, isEmpty);
    });

    test('显式空 plans 数组 → 如实保留 0 个方案（不再补默认）', () {
      final s = SlotInfo.fromJson(const {'index': 0, 'plans': <Object?>[]});
      expect(s.plans, isEmpty, reason: '有 plans 键但为空 → 0 个方案，要如实保留');
      expect(s.dailies, isEmpty,
          reason: '0 方案时 dailies 安全返回空，不因 plans.first 崩');
      // 往返：存了 [] 读回来还是 0 个（存档里能装下「0 方案」）。
      expect(SlotInfo.fromJson(jsonOf(s.toJson())).plans, isEmpty);
    });

    test('mergeSlots 保留方案，回填 p2 角色', () {
      final a = Account(id: 'x', label: 'x', username: 'u');
      final old = a.ensureSlot(0)..dailies.add(PlanStep(taskType: 'mail'));
      a.mergeSlots(
        const [
          (index: 0, status: 1, roleName: '瑶瑶', roleLevel: 24,
              roleName2: '二郎神', roleLevel2: 9, createdAt: null, blockTime: null),
        ],
        at: DateTime(2026, 10, 3),
      );
      final s = a.slotOrNull(0)!;
      expect(s.roleName, '瑶瑶');
      expect(s.roleName2, '二郎神');
      expect(s.roleLevel2, 9);
      expect(s.rolesLabel, '瑶瑶、二郎神');
      expect(s.dailies.single.taskType, 'mail');
      expect(s.plans.single.id, old.plans.single.id, reason: '方案 id 稳定');
    });

    test('mergeSlots 回填 createdAt（不变的量：新值优先、空保留旧值）', () {
      final a = Account(id: 'x', label: 'x', username: 'u');
      a.ensureSlot(0);
      a.mergeSlots(
        const [
          (index: 0, status: 1, roleName: '瑶瑶', roleLevel: 24,
              roleName2: '', roleLevel2: 0, createdAt: null, blockTime: null),
        ],
        at: DateTime(2026, 10, 3),
      );
      expect(a.slotOrNull(0)!.createdAt, isNull, reason: '首次无创建时间');
      a.mergeSlots(
        [
          (index: 0, status: 1, roleName: '瑶瑶', roleLevel: 24,
              roleName2: '', roleLevel2: 0, createdAt: DateTime(2024, 12, 16), blockTime: null),
        ],
        at: DateTime(2026, 10, 4),
      );
      expect(a.slotOrNull(0)!.createdAt, DateTime(2024, 12, 16),
          reason: '第二次带回创建时间 → 回填');
    });
  });

  group('LoginState 凭据态', () {
    test('loginState/loginMessage 是运行时态：toJson 不含、fromJson 忽略旧键'
        '（对齐官方 isLogin 不持久化：重启即未登录、启动零校验）', () {
      final a = Account(
        id: 'x',
        label: 'x',
        username: 'u',
        loginState: LoginState.ok,
        lastLoginAt: DateTime(2026, 10, 1, 8),
        loginMessage: '免密换 token 成功',
      );
      final j = a.toJson();
      expect(j.containsKey('loginState'), isFalse,
          reason: '登录态不落盘 —— 每次启动都从「未登录」开始');
      expect(j.containsKey('loginMessage'), isFalse);
      // 旧 store.json 残留的键一律忽略 → 重启后恒 none。
      final b = Account.fromJson({
        ...j,
        'loginState': 'ok',
        'loginMessage': '旧消息',
      });
      expect(b.loginState, LoginState.none);
      expect(b.loginMessage, '');
      expect(b.lastLoginAt, DateTime(2026, 10, 1, 8),
          reason: 'lastLoginAt 是「上次登录」历史展示，照常落盘');
    });

    test('旧 store 没有该字段时是 none', () {
      final j = <String, Object?>{'id': 'x', 'label': 'x', 'username': 'u'};
      expect(Account.fromJson(j).loginState, LoginState.none);
      expect(Account.fromJson(j).lastLoginAt, isNull);
    });
  });

  group('Plan', () {
    test('json 往返保留顺序与启用状态', () {
      final p = Plan(
        id: 'p1',
        name: '日常',
        confirmDanger: false,
        steps: [
          PlanStep(taskType: 'mail_claim'),
          PlanStep(taskType: 'quest_commit', enabled: false),
        ],
      );
      final q = Plan.fromJson(jsonOf(p.toJson()));
      expect(q.id, 'p1');
      expect(q.steps.map((s) => s.taskType), ['mail_claim', 'quest_commit']);
      expect(q.steps[1].enabled, isFalse);
      expect(q.enabledStepCount, 1);
      expect(q.confirmDanger, isFalse);
    });
  });

  group('Run / StepResult', () {
    test('汇总与 json 往返', () {
      final r = Run(
        id: 'r1',
        planId: 'p',
        planName: '日常',
        accountId: 'a',
        accountLabel: '号',
        startedAt: DateTime(2026, 9, 30, 10),
      );
      r.steps.add(StepResult(
        taskType: 'mail',
        title: '邮件',
        ok: true,
        message: '全部成功',
        at: DateTime(2026, 9, 30, 10),
        tookMs: 12,
      ));
      r.finishedAt = DateTime(2026, 9, 30, 10, 0, 30);

      expect(r.okCount, 1);
      expect(r.failCount, 0);
      expect(r.summary, contains('成功 1'));
      expect(r.took.inSeconds, 30);
      expect(r.isRunning, isFalse);

      final back = Run.fromJson(jsonOf(r.toJson()));
      expect(back.steps.length, 1);
      expect(back.steps.first.title, '邮件');
      expect(back.steps.first.tookMs, 12);
      expect(back.planName, '日常');
    });

    test('TaskResult 语义', () {
      const ok = TaskResult.ok();
      const bad = TaskResult.fail('挂了');
      expect(ok.ok, isTrue);
      expect(ok.message, '完成');
      expect(bad.ok, isFalse);
      expect(bad.message, '挂了');
    });

    test('RunTarget 可携带方案身份（planId/planName 默认空 = 旧目标）', () {
      final a = Account(id: 'x', label: 'x', username: 'u');
      final t0 = RunTarget(account: a, slot: 0);
      expect(t0.planId, '');
      expect(t0.planName, '');
      expect(t0.steps, a.dailiesOf(0));
      final t1 =
          RunTarget(account: a, slot: 0, planId: 'p-weekly', planName: '周常');
      expect(t1.planId, 'p-weekly');
      expect(t1.planName, '周常');
      expect(t1.key, 'x:0');
    });
  });

  group('Snapshot', () {
    final auth = <String, Object?>{
      'code': 200,
      'user': <String, Object?>{
        'uid': 1,
        'name': '悟空',
        'ticket': 120,
        'yuanbao': 3000,
        'recordCount': 2,
      },
    };

    test('fromAuth 提取点券/元宝', () {
      final s = Snapshot.fromAuth(auth, at: DateTime(2026, 9, 30));
      expect(s.ticket, 120);
      expect(s.yuanbao, 3000);
    });

    test('diffTo 只列变化项', () {
      final before = Snapshot.fromAuth(auth, at: DateTime(2026, 9, 30));
      final after = Snapshot.fromAuth(
        {
          'code': 200,
          'user': {
            'uid': 1,
            'name': '悟空',
            'ticket': 100, // -20
            'yuanbao': 3100, // +100
            'recordCount': 2,
          },
        },
        at: DateTime(2026, 9, 30, 11),
      );
      final d = before.diffTo(after);
      expect(d, {'ticket': -20, 'yuanbao': 100});
    });

    test('fromEntry 解析 vip/等级', () {
      final s = Snapshot.fromEntry({
        'code': 200,
        'info': {
          'p1': {'name': '悟空', 'level': 45},
          'vip': {'level': 3},
          'energy': 88,
        },
      }, at: DateTime(2026, 9, 30));
      expect(s.roleLevel, 45);
      expect(s.vipLevel, 3);
      expect(s.energy, 88);
    });

    test('fromEntry 解析灵魂', () {
      final s = Snapshot.fromEntry({
        'info': {'spirit': 4321},
      }, at: DateTime(2026, 9, 30));
      expect(s['spirit'], 4321);
    });

    test('json 往返', () {
      final s = Snapshot.fromAuth(auth, at: DateTime(2026, 9, 30));
      final back = Snapshot.fromJson(jsonOf(s.toJson()));
      expect(back.ticket, 120);
    });

    test('merged：auth 的点券/元宝 + entry 的体力/战力（修资产恒 0）', () {
      final a = Snapshot.fromAuth(auth, at: DateTime(2026, 9, 30));
      final e = Snapshot.fromEntry({
        'code': 200,
        'info': {
          'p1': {'name': '悟空', 'level': 45},
          'vip': {'level': 3},
          'energy': 88,
          'power': 12345,
        },
      }, at: DateTime(2026, 9, 30, 11));
      final m = Snapshot.merged(auth: a, entry: e);
      expect(m.ticket, 120, reason: '点券只在 auth');
      expect(m.yuanbao, 3000, reason: '元宝只在 auth');
      expect(m.energy, 88, reason: '体力只在 entry');
      expect(m.power, 12345);
      expect(m.vipLevel, 3);
      expect(m.roleLevel, 45);
    });
  });
}

Map<String, Object?> jsonOf(Map<String, Object?> m) =>
    Map<String, Object?>.from(m);
