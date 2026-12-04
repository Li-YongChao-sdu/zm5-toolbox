import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/gameinfo.dart';
import 'package:zm5/gameinfo/cg1.dart';
import 'package:zm5/gameinfo/service.dart';
import 'package:zm5/gameinfo/snapshot.dart';
import 'package:zm5/gameinfo/source.dart';

/// 线上链路探针 —— **只读**，默认不跑。
///
/// ```powershell
/// $env:ZM5_LIVE = '1'; flutter test test\gameinfo\live_test.dart
/// ```
/// 跑：游戏页 → 入口页 → 主 SWF(取清单名) → 资源清单 → cg1 → 解 22 张热表。
void main() {
  test('线上配置获取链（ZM5_LIVE=1 才跑）', () async {
    if (Platform.environment['ZM5_LIVE'] != '1') {
      return;
    }
    final dir = Directory.systemTemp.createTempSync('zm5_gi_live_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final stages = <String>[];
    final service = GameInfoService(
      store: GameInfoStore(dir.path),
      source: GameInfoSource(),
      log: Logger(),
      clock: const SystemClock(),
      baseline: (_) async => <String, Object?>{},
    );
    service.update.addListener(() {
      final u = service.update.value;
      final line = '${u.stage.name} ${(u.fraction * 100).round()}% ${u.detail}';
      if (stages.isEmpty || stages.last != line) stages.add(line);
    });

    await service.init();
    await service.refresh();

    for (final s in stages) {
      stdout.writeln('  $s');
    }
    final snap = service.snapshot.value;
    stdout.writeln('版本 ${snap?.display} · 资源 ${snap?.resourceDate} · ${snap?.swfName}');
    for (final e in service.tableSizes.entries) {
      stdout.writeln('  ${e.key.padRight(24)} ${e.value}');
    }

    expect(service.update.value.stage, GameInfoStage.done,
        reason: service.update.value.error ?? '');
    expect(snap?.version, isNotEmpty);
    // 热表清单随版本增长（写死数字会隔几天就红）：比的是「清单里的表全解出来了」。
    expect(service.tableSizes.length, greaterThanOrEqualTo(Cg1Bundle.hotTables.length));
    service.dispose();
  });
}
