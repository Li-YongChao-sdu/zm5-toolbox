import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/gameinfo.dart';
import 'package:zm5/gameinfo/snapshot.dart';

/// 快照（配置表缓存）的写盘暂存必须落在**指定的 tmp 目录**，
/// 而不是和 `state.json` / `v<版本>\` 混在一起 —— 否则构建脚本区分
/// 「产物 / 用户数据 / 暂存」时没有边界（DEV.md §24）。
void main() {
  test('同版本缓存可升级，编码失败保留最后一份完整缓存', () async {
    final dir = Directory.systemTemp.createTempSync('zm5_gi_upgrade_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = GameInfoStore(dir.path);
    GameInfoState state(int count) => GameInfoState(
      version: '4750',
      display: 'V47.5',
      resourceDate: '20261008',
      swfName: 'v4750.swf',
      fetchedAt: DateTime(2026, 11, 25),
      tableCount: count,
    );
    await store.writeLatest(state: state(0), tables: const {'Activity': {}});
    await store.writeLatest(
      state: state(2),
      tables: const {
        'Activity': {},
        'ExtraTable': [1, 2],
      },
    );
    final before = await store.readBundleRaw();
    final cycle = <String, Object?>{};
    cycle['self'] = cycle;
    await expectLater(
      store.writeLatest(state: state(3), tables: {'broken': cycle}),
      throwsA(isA<JsonCyclicError>()),
    );
    final reopened = GameInfoStore(dir.path);
    await reopened.load();
    expect(reopened.state?.tableCount, 2);
    expect(await reopened.readBundleRaw(), before);
    expect((jsonDecode(before!) as Map)['ExtraTable'], [1, 2]);
  });

  test('writeLatest 的暂存目录不落在快照目录里，重启仍能读回', () async {
    final dir = Directory.systemTemp.createTempSync('zm5_gi_store_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final staging = Directory('${dir.path}${Platform.pathSeparator}tmp')
      ..createSync(recursive: true);

    final store = GameInfoStore(dir.path, tmpDir: staging.path);
    await store.writeLatest(
      state: GameInfoState(
        version: '4750',
        display: 'V47.5',
        resourceDate: '20261008',
        swfName: 'v4750.swf',
        fetchedAt: DateTime(2026, 10, 12),
      ),
      tables: const {
        'Activity': <String, Object?>{'1': 'x'},
      },
    );

    expect(
      dir.listSync().where((e) => e.path.endsWith('.tmp')),
      isEmpty,
      reason: '快照目录里只该有 state.json 与 v4750.bundle.json，不该有 .tmp',
    );
    expect(staging.listSync(), isEmpty, reason: '暂存内容应被整体 rename 进快照目录');
    expect(
      File('${dir.path}${Platform.pathSeparator}state.json').existsSync(),
      isTrue,
    );

    final reopened = GameInfoStore(dir.path, tmpDir: staging.path);
    await reopened.load();
    expect(reopened.state?.version, '4750');
    final raw = await reopened.readBundleRaw();
    expect(raw, isNotNull);
    final bundle = jsonDecode(raw!) as Map<String, Object?>;
    expect(bundle['Activity'], isA<Map<Object?, Object?>>());
  });

  test('load 清掉暂存目录里的残留', () async {
    final dir = Directory.systemTemp.createTempSync('zm5_gi_store2_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final staging = Directory('${dir.path}${Platform.pathSeparator}tmp')
      ..createSync(recursive: true);
    File('${staging.path}${Platform.pathSeparator}gameinfo_bundle.tmp')
        .writeAsStringSync('{}');
    File('${staging.path}${Platform.pathSeparator}state.json.tmp')
        .writeAsStringSync('{}');

    final store = GameInfoStore(dir.path, tmpDir: staging.path);
    await store.load();
    expect(
      File('${staging.path}${Platform.pathSeparator}gameinfo_bundle.tmp')
          .existsSync(),
      isFalse,
      reason: '上次崩溃残留的 bundle 暂存应被清掉',
    );
    expect(
      File('${staging.path}${Platform.pathSeparator}state.json.tmp')
          .existsSync(),
      isFalse,
      reason: '上次崩溃残留的 state 暂存应被清掉',
    );
  });
}
