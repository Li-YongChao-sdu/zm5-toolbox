import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zm5/core/clock.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/gameinfo.dart';
import 'package:zm5/gameinfo/cg1.dart';
import 'package:zm5/gameinfo/service.dart';
import 'package:zm5/gameinfo/snapshot.dart';
import 'package:zm5/gameinfo/source.dart';
import 'package:zm5/gameinfo/version.dart';

import 'repo_root.dart';

/// 游戏页样本：本作那条（ftp22/csya/20170622/1）+ 同页另一个「造梦」（ftp15）。
const String _gamePage = '''
<a href="https://sda.4399.com/4399swf/upload_swf/ftp15/csya/20150127/1/v5850r.htm">别作</a>
<a href="https://sda.4399.com/4399swf/upload_swf/ftp22/csya/20170622/1/v4750m.htm">本作</a>
''';

const String _baseDir =
    'https://sda.4399.com/4399swf/upload_swf/ftp22/csya/20170622/1/';

/// 离线假来源：按 URL 直接给内容，不做真实网络。
class _FakeSource extends GameInfoSource {
  _FakeSource(this.texts, this.binaries);

  final Map<String, String> texts;
  final Map<String, Uint8List> binaries;

  /// 下载（二进制）次数 —— 用来验证「版本没变就一个字节都不下」。
  int downloads = 0;

  @override
  Future<Uint8List> get(String url, {DownloadProgress? onProgress}) async {
    downloads++;
    final b = binaries[url];
    if (b == null) throw GameInfoException('假来源没有二进制：$url');
    onProgress?.call(b.length, b.length);
    return b;
  }

  @override
  Future<String> getText(String url) async {
    final t = texts[url];
    if (t == null) throw GameInfoException('假来源没有文本：$url');
    return t;
  }

  @override
  void close() {}
}

void main() {
  test('版本号 → 展示名 / 入口页 / 主 SWF 名 / 配置路径', () {
    expect(displayVersion('4750'), 'V47.5');
    expect(displayVersion('4731'), 'V47.3.1');

    final page = parseGamePage(_gamePage)!;
    expect(page.version, '4750');
    expect(page.display, 'V47.5');
    expect(page.baseDir, _baseDir);
    expect(page.entryUrl, '${_baseDir}v4750m.htm');

    expect(
      parseSwfName('<param name="movie" value="v4750.swf" />'),
      'v4750.swf',
    );
    expect(
      configPathOf(
        '<item><name>config</name>'
        '<url>assets/data/cg1_20261008_1.swf</url></item>',
      ),
      'assets/data/cg1_20261008_1.swf',
    );
  });

  test('清单 / 配置包名末尾序号不写死（v4811 起为 _2）', () {
    // 2026-11-17 线上 v4811：主 SWF 里硬编码 `gameresources_20261116_2.xml`、
    // 清单里 config 指向 `cg1_20261116_2.swf` —— 以前写死 `_1` 会报
    // 「主 SWF 里找不到清单名」。
    Uint8List fws(String text) => Uint8List.fromList([
      ...utf8.encode('FWS'),
      ...const <int>[10, 0, 0, 0],
      ...utf8.encode(text),
    ]);
    expect(
      manifestNameOf(fws('x gameresources_20261116_2.xml y')),
      'gameresources_20261116_2.xml',
    );
    expect(
      configPathOf(
        '<item><name>config</name>'
        '<url>assets/data/cg1_20261116_2.swf</url></item>',
      ),
      'assets/data/cg1_20261116_2.swf',
    );
    // 老命名继续认
    expect(
      manifestNameOf(fws('gameresources_20261008_1.xml')),
      'gameresources_20261008_1.xml',
    );
  });

  test('入口页后缀：字母 / 空 / 非字母都认（实测逐版变且无语义）', () {
    // 实测 2026-10-13：v4740z.htm → v4750m.htm → v4760x.htm，每个版本只有一个
    // .htm（同版本其它字母全 404），.swf 永远不带后缀。所以后缀一律不猜形状。
    for (final suffix in const ['m', 'z', 'x', 'r', '', '_1', '-a', '_beta']) {
      final page = parseGamePage(
        '<a href="$_baseDir'
        'v4760$suffix.htm">本作</a>',
      )!;
      expect(page.version, '4760', reason: '后缀 "$suffix"');
      expect(page.display, 'V47.6');
      expect(
        page.entryUrl,
        '${_baseDir}v4760$suffix.htm',
        reason: '后缀 "$suffix"',
      );
    }
    // 版本号也不假设位数。
    expect(
      parseGamePage(
        '<a href="$_baseDir'
        'v123456x.htm">本作</a>',
      )!.version,
      '123456',
    );
    // 全数字时分不了界：数字整段算版本号（真线上没这种命名，规则写死免得摇摆）。
    expect(
      parseGamePage(
        '<a href="$_baseDir'
        'v47609.htm">本作</a>',
      )!.version,
      '47609',
    );
  });

  test('同页多个本作入口：取版本号最大的；同版本重复时选谁都行', () {
    // 页面顺序不表示新旧（按按钮排版排），页面上每款游戏只出现一个入口。
    // 下面这组是**防御分支**：CDN 上同版本两个入口真实存在（v4550d / v4550z），
    // 且还有没有字母的入口（v4600），但它们都不会同时出现在游戏页上。
    final page = parseGamePage('''
<a href="https://sda.4399.com/4399swf/upload_swf/ftp15/csya/20150127/1/v5850r.htm">别作</a>
<a href="${_baseDir}v4550d.htm">同版本其一</a>
<a href="${_baseDir}v4550z.htm">同版本其二</a>
<a href="${_baseDir}v4600.htm">无字母</a>
<a href="${_baseDir}v4760x.htm">现行</a>
''')!;
    expect(page.version, '4760');
    expect(page.entryUrl, '${_baseDir}v4760x.htm');

    // 同版本重复：版本号 / baseDir 相同即等价（v4550 两个入口指向同一份 SWF，
    // ETag 都是 6a0bc4b7-22e823），所以这里只钉住「拿到其中一个、版本号正确」。
    final tie = parseGamePage(
      '<a href="$_baseDir'
      'v4550d.htm">d</a>'
      '<a href="$_baseDir'
      'v4550z.htm">z</a>',
    )!;
    expect(tie.version, '4550');
    expect(tie.baseDir, _baseDir);
    expect(
      tie.entryUrl,
      anyOf('${_baseDir}v4550d.htm', '${_baseDir}v4550z.htm'),
    );
  });

  test('游戏页里没有本作入口时返回 null', () {
    // 版本号 / 后缀都对，但目录不是本作资源根目录 → 不算本作入口。
    expect(
      parseGamePage(
        '<a href="https://sda.4399.com/4399swf/x/1/v4750m.htm">x</a>',
      ),
      isNull,
    );
  });

  test('全量快照版本没变 → 一个文件都不下载', () async {
    final dir = Directory.systemTemp.createTempSync('zm5_gi_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final store = GameInfoStore(dir.path);
    await store.writeLatest(
      state: GameInfoState(
        version: '4750',
        display: 'V47.5',
        resourceDate: '20261008',
        swfName: 'v4750.swf',
        fetchedAt: DateTime(2026, 10, 11),
        tableCount: Cg1Bundle.hotTables.length,
      ),
      tables: <String, Object?>{
        // 快照必须覆盖当前全部热表：缺表会被判「旧快照」→ 强制重拉（见 `init`）。
        for (final t in Cg1Bundle.hotTables) t: const <String, Object?>{},
      },
    );

    final source = _FakeSource({kGamePageUrl: _gamePage}, {});
    final service = GameInfoService(
      store: store,
      source: source,
      log: Logger(),
      clock: const SystemClock(),
      baseline: (_) async => <String, Object?>{},
    );
    await service.init();
    await service.check();

    expect(service.update.value.stage, GameInfoStage.done);
    expect(service.update.value.detail, contains('已是最新'));
    expect(source.downloads, 0, reason: '版本没变不该下载任何文件');
  });

  test('快照缺新加的热表 → 即使版本没变也强制重拉一次', () async {
    final dir = Directory.systemTemp.createTempSync('zm5_gi_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = GameInfoStore(dir.path);
    // 模拟旧快照：只有 Activity 一张（新加的 GrowthChallengeReward 等都不在）。
    await store.writeLatest(
      state: GameInfoState(
        version: '4750',
        display: 'V47.5',
        resourceDate: '20261008',
        swfName: 'v4750.swf',
        fetchedAt: DateTime(2026, 10, 11),
      ),
      tables: const <String, Object?>{
        'Activity': <String, Object?>{'1': 'x'},
      },
    );
    final source = _FakeSource({kGamePageUrl: _gamePage}, {});
    final service = GameInfoService(
      store: store,
      source: source,
      log: Logger(),
      clock: const SystemClock(),
      baseline: (_) async => <String, Object?>{},
    );
    await service.init();
    await service.check();
    // 强制刷新会真的走下载（假来源没有入口页 → 失败并保持现状，但**不再说「已是最新」**）。
    expect(
      service.update.value.stage,
      GameInfoStage.failed,
      reason: '缺表必须重新拉取，不能只说已是最新',
    );
  });

  test('全量拉取（本机有真实资源时才跑）', () async {
    final pool = repoSub('swf/downloads');
    if (!pool.existsSync()) return;
    final files = pool.listSync().whereType<File>().toList();
    String name(File f) => f.uri.pathSegments.last;
    final cg1 = files.where((f) => name(f).startsWith('cg1_')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final swf = files.where((f) => name(f) == 'v4750.swf').toList();
    final manifest = files
        .where((f) => name(f).startsWith('gameresources_20261008'))
        .toList();
    if (cg1.isEmpty || swf.isEmpty || manifest.isEmpty) return;
    final manifestName = name(manifest.last);

    final dir = Directory.systemTemp.createTempSync('zm5_gi2_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final source = _FakeSource(
      {
        kGamePageUrl: _gamePage,
        '${_baseDir}v4750m.htm': '<param name="movie" value="v4750.swf" />',
        '${_baseDir}assets/data/$manifestName': String.fromCharCodes(
          manifest.last.readAsBytesSync(),
        ),
      },
      {
        '${_baseDir}v4750.swf': swf.last.readAsBytesSync(),
        '${_baseDir}assets/data/cg1_20261008_1.swf': cg1.last.readAsBytesSync(),
      },
    );
    final store = GameInfoStore(dir.path);
    final service = GameInfoService(
      store: store,
      source: source,
      log: Logger(),
      clock: const SystemClock(),
      baseline: (_) async => <String, Object?>{},
    );
    await service.init();
    await service.refresh();

    expect(service.update.value.stage, GameInfoStage.done);
    expect(service.table('TeacherLearn'), isA<Map<Object?, Object?>>());
    expect(store.state?.version, '4750');
    expect(store.state?.resourceDate, '20261008');

    // 只留最新一版（bundle 单文件）
    final bundles = dir
        .listSync()
        .whereType<File>()
        .map((f) => f.path.split(Platform.pathSeparator).last)
        .where((n) => n.startsWith('v'))
        .toList();
    expect(bundles, ['v4750.bundle.json']);

    // 重启后仍能读回快照
    final reopened = GameInfoStore(dir.path);
    await reopened.load();
    final raw = await reopened.readBundleRaw();
    expect(jsonDecode(raw!)['VIP'], isA<Map<Object?, Object?>>());
  });

  test('全量拉取：v4811（清单 / 配置包 `_2`）能解出热表（本机有真实资源时才跑）', () async {
    final pool = repoSub('swf/downloads');
    if (!pool.existsSync()) return;
    final swf = File(p.join(pool.path, 'v4811.swf'));
    if (!swf.existsSync()) return;
    final swfBytes = swf.readAsBytesSync();
    final manifestName = manifestNameOf(swfBytes);
    if (manifestName == null) return;
    final manifest = File(p.join(pool.path, manifestName));
    if (!manifest.existsSync()) return;
    final manifestXml = manifest.readAsStringSync();
    final configPath = configPathOf(manifestXml);
    if (configPath == null) return;
    final cg1 = File(p.join(pool.path, p.basename(configPath)));
    if (!cg1.existsSync()) return;

    final dir = Directory.systemTemp.createTempSync('zm5_gi4811_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final source = _FakeSource(
      {
        kGamePageUrl:
            '<a href="$_baseDir'
            'v4811c.htm">本作</a>',
        '${_baseDir}v4811c.htm': '<param name="movie" value="v4811.swf" />',
        '${_baseDir}assets/data/$manifestName': manifestXml,
      },
      {
        '${_baseDir}v4811.swf': swfBytes,
        '$_baseDir$configPath': cg1.readAsBytesSync(),
      },
    );
    final store = GameInfoStore(dir.path);
    final service = GameInfoService(
      store: store,
      source: source,
      log: Logger(),
      clock: const SystemClock(),
      baseline: (_) async => <String, Object?>{},
    );
    await service.init();
    await service.refresh();

    expect(
      service.update.value.stage,
      GameInfoStage.done,
      reason: service.update.value.error ?? '',
    );
    expect(store.state?.version, '4811');
    expect(store.state?.resourceDate, '20261116');
    expect(service.table('Activity'), isA<Map<Object?, Object?>>());
  });

  // 安卓实测（2026-10-12 模拟器日志，每次启动都报）：
  //   配置更新失败（保持现状）：Illegal argument in isolate message:
  //   object is unsendable - Class: _RandomAccessFileOpsImpl
  //   <- _ops in _RandomAccessFile <- _raf in Logger <- log in GameInfoService
  //
  // 根因：解析闭包写在**实例方法**里，Dart 闭包会把 `this` 一起捕获进 context，
  // 于是 GameInfoService → Logger → _raf（打开的文件句柄）被拖进 isolate 消息，
  // 而 RandomAccessFile 不可发送 → 每次真实更新配置必然失败、回落空表。
  // 上面「全量拉取」用例用的是裸 Logger()（没 attachFile），所以一直测不到。
  test('配置更新：Logger 已挂日志文件时，后台解析仍能成功（不拖 instance 进 isolate）', () async {
    final pool = repoSub('swf/downloads');
    if (!pool.existsSync()) return;
    final files = pool.listSync().whereType<File>().toList();
    String name(File f) => f.uri.pathSegments.last;
    final cg1 = files.where((f) => name(f).startsWith('cg1_')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    final swf = files.where((f) => name(f) == 'v4750.swf').toList();
    final manifest = files
        .where((f) => name(f).startsWith('gameresources_20261008'))
        .toList();
    if (cg1.isEmpty || swf.isEmpty || manifest.isEmpty) return;
    final manifestName = name(manifest.last);

    final dir = Directory.systemTemp.createTempSync('zm5_gi3_');
    addTearDown(() => dir.deleteSync(recursive: true));

    final source = _FakeSource(
      {
        kGamePageUrl: _gamePage,
        '${_baseDir}v4750m.htm': '<param name="movie" value="v4750.swf" />',
        '${_baseDir}assets/data/$manifestName': String.fromCharCodes(
          manifest.last.readAsBytesSync(),
        ),
      },
      {
        '${_baseDir}v4750.swf': swf.last.readAsBytesSync(),
        '${_baseDir}assets/data/cg1_20261008_1.swf': cg1.last.readAsBytesSync(),
      },
    );

    // 关键：真实 App 一定会 attachFile，Logger 里就有一个打开的
    // RandomAccessFile —— 正是它让闭包变成「不可发送」。
    final log = Logger()
      ..attachFile('${dir.path}${Platform.pathSeparator}a.log');

    final store = GameInfoStore(dir.path);
    final service = GameInfoService(
      store: store,
      source: source,
      log: log,
      clock: const SystemClock(),
      baseline: (_) async => <String, Object?>{},
    );
    await service.init();
    await service.refresh();

    expect(
      service.update.value.stage,
      GameInfoStage.done,
      reason: '配置更新必须成功，不能因为闭包拖了 Logger 进 isolate 就失败',
    );
    expect(service.update.value.error, isNull);
    expect(service.table('TeacherLearn'), isA<Map<Object?, Object?>>());

    // 松开 Logger 的文件句柄，否则 tearDown 删临时目录会撞
    // PathAccessException（Windows 上文件被占用）。
    await log.close();
  });

  // 安卓实测（2026-10-12 模拟器日志 14:12:50）—— isolate 修好后暴露的下一层：
  //   配置更新失败（保持现状）：PathNotFoundException: Rename failed,
  //   path = '<data>/tmp/gameinfo' (No such file or directory)
  //
  // 根因：[GameInfoStore.writeLatest] 只 `createSync` 了暂存目录
  // `<data>/tmp/gameinfo`，**从不创建目标父目录 `<data>/gameinfo`**，
  // 于是 `tmp.renameSync(target)` 的目标父目录不存在 → ENOENT。
  // 上面的用例 `dir` 是 `createTempSync` 出来的**已存在**目录，恰好绕过。
  test('写入快照：快照目录还不存在时也能落盘（rename 目标父目录需自建）', () async {
    final root = Directory.systemTemp.createTempSync('zm5_gi4_');
    addTearDown(() => root.deleteSync(recursive: true));

    // 故意指向一个**尚不存在**的子目录 —— 模拟全新数据目录（安卓首启）。
    final snapshotDir = p.join(root.path, 'gameinfo');
    final store = GameInfoStore(snapshotDir, tmpDir: p.join(root.path, 'tmp'));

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

    expect(store.state?.version, '4750');
    expect(
      File(p.join(snapshotDir, 'v4750.bundle.json')).existsSync(),
      isTrue,
      reason: '热表要打包落到 <快照目录>/v4750.bundle.json',
    );
    expect(File(p.join(snapshotDir, 'state.json')).existsSync(), isTrue);

    // 重开能读回（证明是完整落盘，不是只写了一半）。
    final reopened = GameInfoStore(
      snapshotDir,
      tmpDir: p.join(root.path, 'tmp'),
    );
    await reopened.load();
    expect(reopened.state?.version, '4750');
    final raw = await reopened.readBundleRaw();
    expect(jsonDecode(raw!)['Activity'], isA<Map<Object?, Object?>>());
  });
}
