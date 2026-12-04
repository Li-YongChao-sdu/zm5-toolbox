import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/gameinfo/service.dart';
import 'package:zm5/gameinfo/snapshot.dart';
import 'package:zm5/gameinfo/source.dart';

import 'repo_root.dart';

Future<GameInfoService>? _loaded;

/// 与手机复用 GameInfoStore 和 GameInfoService，测试只读取已准备的本地快照。
Future<GameInfoService> loadLocalConfig() => _loaded ??= _load();

Future<GameInfoService> _load() async {
  final dir =
      Platform.environment['ZM5_CONFIG_DIR'] ??
      p.join(sharedRoot().path, 'data', 'gameinfo');
  final service = GameInfoService(
    store: GameInfoStore(dir),
    source: GameInfoSource(),
    log: Logger(),
    clock: SystemClock(),
    baseline: (name) async => (jsonDecode(
      await File(p.join('assets', 'gameinfo', '$name.json')).readAsString(),
    ) as Map).cast<String, Object?>(),
  );
  await service.init();
  if (!service.hotTablesReady.value) {
    service.dispose();
    throw StateError(
      '配置快照缺失。使用设置页下载配置，或运行 '
      'tool/prepare_test_config.dart 准备本地快照，'
      'ZM5_CONFIG_DIR 可指定其目录。当前目录 $dir',
    );
  }
  // init 只读快照。单测不调用联网检查，关闭其未使用的下载客户端。
  service.source.close();
  return service;
}
