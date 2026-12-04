import 'dart:io';

import 'package:zm5/domain/gameinfo.dart';
import 'package:zm5/gameinfo/cg1.dart';
import 'package:zm5/gameinfo/snapshot.dart';
import 'package:zm5/gameinfo/table_codec.dart';

/// 将本地配置原包解析成与手机相同的快照，供离线集成测试使用。
Future<void> main(List<String> args) async {
  if (args.length != 3) {
    stderr.writeln(
      'Usage: dart run tool/prepare_test_config.dart <cg1> <snapshot-dir> <version>',
    );
    exitCode = 2;
    return;
  }
  final bundle = Cg1Bundle.parse(await File(args[0]).readAsBytes());
  if (bundle.failures.isNotEmpty || bundle.tables.length != bundle.entryCount) {
    throw StateError('全量配置解析失败 ${bundle.failures}');
  }
  await GameInfoStore(args[1]).writeLatest(
    state: GameInfoState(
      version: args[2],
      display: args[2],
      resourceDate: '',
      swfName: '',
      fetchedAt: DateTime.now(),
      tableCount: bundle.tables.length,
    ),
    tables: {
      for (final e in bundle.tables.entries) e.key: encodeConfigTable(e.value),
    },
  );
  stdout.writeln('Prepared ${bundle.tables.length} tables in ${args[1]}');
}
