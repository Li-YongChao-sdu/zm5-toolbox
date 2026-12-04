import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/battle/battle_sim.dart';
import 'package:zm5/data/repos.dart';
import 'package:zm5/data/store.dart';
import 'package:zm5/domain/account.dart';
import 'package:zm5/domain/ticket.dart';

void main() {
  late Directory tmp;
  late String path;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zm5_test');
    path = '${tmp.path}${Platform.pathSeparator}store.json';
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } on Object {
      /* Windows 上偶发占用，忽略 */
    }
  });

  group('JsonStore', () {
    test('分文件：只落本文件负责的键，读入即丢旧版垃圾键', () async {
      final p = '${tmp.path}${Platform.pathSeparator}accounts.json';
      await File(p).writeAsString(
        jsonEncode(<String, Object?>{
          'version': 1,
          'accounts': [
            <String, Object?>{'id': 'a1'},
          ],
          'settings': <String, Object?>{'themeMode': 'dark'},
          'snapshots': <String, Object?>{'a1:0': 'x'},
        }),
      );

      final s = JsonStore(p, keys: {'accounts'});
      await s.load();
      expect(
          s.data.keys.toSet(),
          {
            'version',
            'accounts',
          },
          reason: '只留本文件负责的键：settings / snapshots 丢弃');
      expect(s.listOf('accounts').single['id'], 'a1');

      await s.save();
      final back = jsonDecode(await File(p).readAsString()) as Map;
      expect(
          back.keys.toSet(),
          {
            'version',
            'accounts',
          },
          reason: '落盘也不写别人的键 / 旧垃圾键');
    });

    test('文件不存在时用默认值', () async {
      final s = JsonStore(path);
      await s.load();
      expect(s.data['version'], 1);
      expect(s.listOf('accounts'), isEmpty);
      expect(s.settings, isA<Map<String, Object?>>());
    });

    test('保存后能原样读回', () async {
      final s = JsonStore(path);
      await s.load();
      s.data['accounts'] = [
        <String, Object?>{'id': 'a1', 'label': '号1'},
      ];
      await s.save();

      final s2 = JsonStore(path);
      await s2.load();
      expect(s2.listOf('accounts').first['id'], 'a1');
      expect(File(path).existsSync(), isTrue);
      expect(File('$path.tmp').existsSync(), isFalse, reason: 'tmp 应被清掉');
    });

    test('指定 tmpDir 时暂存文件只落暂存目录，不落在目标旁边', () async {
      final staging = Directory('${tmp.path}${Platform.pathSeparator}tmp');
      final s = JsonStore(path, tmpDir: staging.path);
      await s.load();
      s.data['accounts'] = [
        <String, Object?>{'id': 'a1'},
      ];
      await s.save();

      expect(File(path).existsSync(), isTrue);
      expect(File('$path.tmp').existsSync(), isFalse,
          reason: '目标旁边不该有暂存文件（暂存统一收进 tmp 目录）');
      expect(
        staging.listSync().where((e) => e.path.endsWith('.tmp')),
        isEmpty,
        reason: 'save 成功后暂存文件应被 rename 走',
      );
    });

    test('指定 tmpDir 时 load 清掉暂存目录里的半截文件', () async {
      final staging = Directory('${tmp.path}${Platform.pathSeparator}tmp')
        ..createSync(recursive: true);
      final stale =
          File('${staging.path}${Platform.pathSeparator}store.json.tmp')
            ..writeAsStringSync('{"半截');
      final s = JsonStore(path, tmpDir: staging.path);
      await s.load();
      expect(stale.existsSync(), isFalse, reason: '上次崩溃残留应被清掉');
    });

    test('并发 save 必须串行排队：完成顺序 = 调用顺序（防 tmp 互撞/丢更新）', () async {
      final s = JsonStore(path);
      await s.load();
      // 多账号并发跑时 putAccount 会同时触发 save —— 旧实现多路并行：抢写同
      // 一个 store.json.tmp（write/rename 互撞，Windows errno 32，全量测试
      // 实测炸过）且并行落盘互相覆盖丢更新。这里断言 save 是排队的：
      // 大载荷在前、小载荷在后，若并行则小的必然先完成（顺序翻乱）。
      final done = <int>[];
      final big = List<String>.filled(200000, '数据').join();

      s.data['accounts'] = [
        <String, Object?>{'id': 'a1', 'label': '第1次', 'blob': big},
      ];
      final f1 = s.save().then((_) => done.add(1));
      s.data['accounts'] = [
        <String, Object?>{'id': 'a1', 'label': '第2次', 'blob': big},
      ];
      final f2 = s.save().then((_) => done.add(2));
      s.data['accounts'] = [
        <String, Object?>{'id': 'a1', 'label': '最新'},
      ];
      final f3 = s.save().then((_) => done.add(3));
      await Future.wait<void>([f1, f2, f3]);

      expect(
        done,
        [1, 2, 3],
        reason: 'save 必须排队执行：并发写同一 tmp 会互撞，'
            '且并行落盘会让旧数据最后落、丢更新',
      );

      final s2 = JsonStore(path);
      await s2.load();
      expect(
        s2.listOf('accounts').first['label'],
        '最新',
        reason: '最后落盘的是最后一次 save 的状态',
      );
      expect(File('$path.tmp').existsSync(), isFalse, reason: 'tmp 应被清掉');
    });

    test('损坏的文件被改名留证，不抛异常', () async {
      File(path).writeAsStringSync('{"accounts": [  这不是 json');
      final s = JsonStore(path);
      await s.load();
      expect(s.data['version'], 1);
      final bad = tmp.listSync().where((e) => e.path.endsWith('.bad')).toList();
      expect(bad, hasLength(1), reason: '坏文件留下一份证据（store.json.bad）');

      // 再坏一次：仍只有一份（固定名覆盖），不在 data 里堆 .bad.*
      File(path).writeAsStringSync('又坏了');
      await JsonStore(path).load();
      final bad2 =
          tmp.listSync().where((e) => e.path.endsWith('.bad')).toList();
      expect(bad2, hasLength(1));
    });
  });

  group('JsonRepos', () {
    test('账号增删改查', () async {
      final store = JsonStore(path);
      await store.load();
      final repos = JsonRepos(store);

      final a = Account(id: 'a1', label: '号1', username: 'u1');
      await repos.putAccount(a);
      expect(repos.accounts().length, 1);
      expect(repos.account('a1')!.label, '号1');

      a.label = '改名';
      await repos.putAccount(a);
      expect(repos.accounts().length, 1, reason: '不该重复插入');
      expect(repos.account('a1')!.label, '改名');

      await repos.removeAccount('a1');
      expect(repos.accounts(), isEmpty);
    });

    test('槽位运行时态不落盘：会话内保留、JSON 不含、重启即丢', () async {
      final store = JsonStore(path);
      await store.load();
      final repos = JsonRepos(store);

      final a = Account(id: 'a1', label: '号1', username: 'u1');
      a.ensureSlot(0)
        ..status = 1
        ..roleName = '悟空'
        ..roleLevel = 30
        ..hasStudent = true
        ..createdAt = DateTime(2024, 12, 16);
      await repos.putAccount(a);

      // 1) 会话内重读保留（overlay）—— 只保留**元数据**；存档内容（整档/背包）
      //    不在账号槽里（唯一权威源是会话镜像 `SaveState`，2026-10-17 收口）。
      final read = repos.account('a1')!;
      expect(read.slotOrNull(0)!.status, 1);
      expect(read.slotOrNull(0)!.roleName, '悟空');
      expect(read.slotOrNull(0)!.hasStudent, isTrue);
      // 建档时间(createdAt) 也是运行时元数据，必须随 overlay 保留（回归：
      // 曾漏进 `_SlotLive`，导致重读后建档时间变 null、UI 显示占位「—」）。
      expect(read.slotOrNull(0)!.createdAt, DateTime(2024, 12, 16),
          reason: '建档时间须跨会话内重读保留');

      // 2) 落盘的 JSON 不含运行时字段
      final json = jsonDecode(File(path).readAsStringSync()) as Map;
      final slotJson =
          ((json['accounts'] as List).first as Map)['slots'] as List;
      expect((slotJson.first as Map).keys.toSet(),
          {'index', 'plans', 'slotSettings'});
      expect((slotJson.first as Map).containsKey('status'), isFalse);
      expect((slotJson.first as Map).containsKey('roleName'), isFalse);
      expect((slotJson.first as Map).containsKey('createdAt'), isFalse,
          reason: '建档时间不落盘');

      // 3) 模拟重启（新 repos 读同一文件）→ 运行时态丢失，回未探测
      final restarted = JsonStore(path);
      await restarted.load();
      final read2 = JsonRepos(restarted).account('a1')!;
      expect(read2.slotOrNull(0)!.status, -1, reason: '重启未探测');
      expect(read2.slotOrNull(0)!.roleName, '');
      // 用户配置仍在：默认方案保留
      expect(read2.slotOrNull(0)!.plans, isNotEmpty);
    });
  });

  group('SettingsRepo 默认值', () {
    test('全部有默认值且能写回', () async {
      final store = JsonStore(path);
      await store.load();
      final s = SettingsRepo(store);

      expect(s.dailyLimit, 100000);
      expect(s.minIntervalMs, 200);
      expect(s.dailyTicketLimit, 0, reason: '默认 0（禁止使用点券时不生效，开了再自己填）');
      expect(s.spendMode, SpendMode.freeOnly,
          reason: '自动任务点券策略默认只走免费次数');
      expect(s.concurrency, 3);
      expect(s.dropClaimConcurrency, 256, reason: '领取并发默认 256（用户指定）');
      expect(s.confirmDanger, isTrue);

      s.dailyLimit = 400;
      await store.save();
      expect(SettingsRepo(JsonStore(path)..data = store.data).dailyLimit, 400);
    });

    test(
        '旧 settings.json 里的已删键（gateOverride/logLevel/reconnectOnce/'
        'showDisabledTasks）不碍事', () async {
      // 老版本的设置文件里留着这几个键：删了 getter 之后必须**照样能加载**、
      // 不报错、不写坏 —— 用户升级不该被历史数据卡住。
      final store = JsonStore(path);
      await store.load();
      store.settings['gateOverride'] = '1.2.3.4:3010';
      store.settings['logLevel'] = 'error';
      store.settings['reconnectOnce'] = true;
      store.settings['showDisabledTasks'] = true;
      await store.save();

      final restarted = JsonStore(path);
      await restarted.load();
      final s = SettingsRepo(restarted);
      expect(s.concurrency, 3, reason: '照常读得到其它设置');
      expect(restarted.settings['gateOverride'], '1.2.3.4:3010',
          reason: '不做迁移分支：旧键原样留着，只是没人读');
    });

    test('领取并发默认值 = battle_sim 的 kDropClaimConcurrency（改单边会红）', () async {
      final store = JsonStore(path);
      await store.load();
      expect(SettingsRepo(store).dropClaimConcurrency, kDropClaimConcurrency);
      expect(kDropClaimConcurrency, 256, reason: '用户指定默认 256');
      // 能写回
      SettingsRepo(store).dropClaimConcurrency = 4;
      await store.save();
      expect(
          SettingsRepo(JsonStore(path)..data = store.data).dropClaimConcurrency,
          4);
    });

    test('类型不符时回退默认值', () async {
      final store = JsonStore(path);
      await store.load();
      store.settings['dailyLimit'] = 'not a number';
      expect(SettingsRepo(store).dailyLimit, 100000);
      store.settings['confirmDanger'] = 'yes';
      expect(SettingsRepo(store).confirmDanger, isTrue);
    });

    test('landscape 默认关（跟随自动旋转）；写入后回读', () async {
      final store = JsonStore(path);
      await store.load();
      final s = SettingsRepo(store);
      expect(s.landscape, isFalse, reason: '默认不锁横屏，交回系统自动旋转');

      s.landscape = true;
      await store.save();
      expect(
        SettingsRepo(JsonStore(path)..data = store.data).landscape,
        isTrue,
        reason: '手机重启后要能读回上次的选择',
      );
    });

  });

  group('store 内容是合法 JSON', () {
    test('jsonEncode 不炸', () async {
      final store = JsonStore(path);
      await store.load();
      final repos = JsonRepos(store);
      await repos.putAccount(
        Account(id: 'a', label: '中文标签', username: 'u', token: 'x|y|z|1|ab'),
      );
      final text = jsonEncode(store.data);
      expect(jsonDecode(text), isA<Map<String, Object?>>());
    });
  });
}
