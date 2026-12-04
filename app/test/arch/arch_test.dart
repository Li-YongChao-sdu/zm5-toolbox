import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 架构约束（DEV.md §5）—— 一个文件，长期有效。
///
/// 多数约束**只扫 `import` 行**；A3 / A4 / A8–A12 / A24 需要读整份源码文本（但仍不用 analyzer 插件）。
/// 违反任何一条都会立刻在 `flutter test` 里红。
void main() {
  final libDir = Directory('lib');
  final sources = libDir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  List<(String, List<String>)> importsOf(File f) {
    final out = <(String, List<String>)>[];
    for (final line in f.readAsLinesSync()) {
      final m = RegExp(r'''^\s*import\s+['"]([^'"]+)['"]''').firstMatch(line);
      if (m != null) out.add((m.group(1)!, <String>[]));
    }
    return out;
  }

  String rel(File f) => f.path.replaceAll(r'\', '/');

  test('A1 内核纯净：core/ protocol/ transport/ domain/ 不得 import flutter', () {
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      final isCore = RegExp(r'^lib/(core|protocol|transport|domain)/')
          .hasMatch(p);
      if (!isCore) continue;
      for (final (uri, _) in importsOf(f)) {
        if (uri.startsWith('package:flutter/')) {
          bad.add('$p → $uri');
        }
      }
    }
    expect(bad, isEmpty, reason: '内核层混入了 Flutter：\n${bad.join('\n')}');
  });

  test('A2 引擎解耦：engine/ 只能 import tasks/task.dart 与 tasks/registry.dart', () {
    final allowed = <String>{
      'package:zm5/tasks/task.dart',
      'package:zm5/tasks/registry.dart',
      '../tasks/task.dart',
      '../tasks/registry.dart',
    };
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/engine/')) continue;
      for (final (uri, _) in importsOf(f)) {
        if (!uri.contains('tasks/')) continue;
        if (!allowed.contains(uri)) bad.add('${rel(f)} → $uri');
      }
    }
    expect(bad, isEmpty, reason: '引擎直接依赖了具体任务：\n${bad.join('\n')}');
  });

  test('A3 平台收口：除 platform/ 外不得出现 Platform.isX', () {
    final bad = <String>[];
    for (final f in sources) {
      if (rel(f).startsWith('lib/platform/')) continue;
      final text = f.readAsStringSync();
      if (RegExp(r'Platform\.is[A-Z]').hasMatch(text)) {
        bad.add(rel(f));
      }
    }
    expect(bad, isEmpty, reason: 'Platform 判断散落到了 platform/ 之外：\n$bad');
  });

  test('A4 isolate 派发：Isolate.run/spawn 只能出现在顶层函数里', () {
    // 闭包定义在类的方法里会连带捕获 this（async 方法尤甚）：一旦那个实例持有
    // HttpClient（真下载后有 keep-alive 空闲连接），拷不过去，
    // Isolate.run 直接抛 unsendable。gameinfo 线上拉取就是这么炸的（V47.6）。
    final bad = <String>[];
    for (final f in sources) {
      var inClass = false;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (RegExp(r'^(abstract\s+)?(class|mixin|enum|extension)\s')
            .hasMatch(line)) {
          inClass = true;
        } else if (line.isNotEmpty &&
            !line.startsWith(' ') &&
            !line.startsWith('\t') &&
            // 顶层函数/入口：列 0 且形如 `<类型> name(...)`。
            RegExp(
                    r'^[A-Za-z_][A-Za-z0-9_<>,\s]*\s+[A-Za-z_][A-Za-z0-9_]*\s*\(')
                .hasMatch(line)) {
          inClass = false;
        }
        if (RegExp(r'\bIsolate\.(run|spawn)\s*\(').hasMatch(line.trim()) &&
            inClass) {
          bad.add('${rel(f)}:${i + 1}');
        }
      }
    }
    expect(bad, isEmpty,
        reason: 'Isolate.run/spawn 的闭包在类里会捕获 this：\n${bad.join('\n')}');
  });

  test('A5 兄弟层收口：game/ 不得 import auth/', () {
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/game/')) continue;
      for (final (uri, _) in importsOf(f)) {
        if (uri.contains('auth/')) bad.add('${rel(f)} → $uri');
      }
    }
    expect(bad, isEmpty, reason: 'game/ 不该反向依赖 auth/（并列层）：\n${bad.join('\n')}');
  });

  test('A6 引擎不下沉玩法：engine/ 不得 import battle/', () {
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/engine/')) continue;
      for (final (uri, _) in importsOf(f)) {
        if (uri.contains('battle/')) bad.add('${rel(f)} → $uri');
      }
    }
    expect(bad, isEmpty, reason: 'engine/ 不该依赖具体玩法层 battle/：\n${bad.join('\n')}');
  });

  test('A7 UI 分层收口：ui/ 不得 import 具体任务 / engine / game / battle / gameinfo', () {
    // 为什么：页面只经「服务层」拿数据；直接 import 某个任务的实现，会把页面
    // 跟那份任务的协议细节绑死（改任务就动页面）。A2 已把 engine 收口到「只认
    // tasks/task.dart 与 tasks/registry.dart」这两个顶层契约 —— ui/ 同口径放行它俩。
    // services / domain / platform 本就是允许的依赖，不在禁列，天然放行。
    final forbid = RegExp(r'(^|/)(tasks|engine|game|battle|gameinfo)/');
    final allow = RegExp(r'(^|/)tasks/(task|registry)\.dart$');
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/ui/')) continue;
      for (final (uri, _) in importsOf(f)) {
        if (forbid.hasMatch(uri) && !allow.hasMatch(uri)) {
          bad.add('${rel(f)} → $uri');
        }
      }
    }
    expect(bad, isEmpty, reason: 'ui/ 越层 import 了具体实现：\n${bad.join('\n')}');
  });

  test('A8 确定性随机：tasks/ 除 task.dart 外禁 Random(；battle/ 只准 _default* 注入态', () {
    // 为什么：随机源必须可注入，否则「同一份代码每次结果不同」—— 测试只敢写宽
    // 区间、边界测不到、还会偶发红。tasks/ 的唯一注入点是 `TaskContext.rng`
    // （就在 task.dart），别处不得裸 `Random(`；battle/ 的正当例外是「注入默认值」
    // 形态：`Random(` 只出现在名为 `_default*` 的函数体里（生产走它，调用方可注入覆盖）。
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (p.startsWith('lib/tasks/') && p != 'lib/tasks/task.dart') {
        final lines = _stripComments(f.readAsStringSync()).split('\n');
        for (var i = 0; i < lines.length; i++) {
          if (lines[i].contains('Random(')) bad.add('$p:${i + 1}');
        }
      } else if (p.startsWith('lib/battle/')) {
        bad.addAll(_battleNakedRandoms(f));
      }
    }
    expect(bad, isEmpty, reason: '裸用 Random()（应走注入的 rng）：\n${bad.join('\n')}');
  });

  test('A9 颜色令牌：Color(0x…) 只准出现在 ui/tokens.dart 与 ui/theme.dart', () {
    // 为什么：色值必须集中一处（tokens 语义色 / theme 主题），别处硬编码色号会在
    // 另一套主题下读不清，也让换肤无从下手。UI-3 守的是 ui/ 下的具名色写法，
    // A9 补上 `Color(0x…)` 这种数字写法，让「只此两处」成为硬约束。
    final allow = <String>{'lib/ui/tokens.dart', 'lib/ui/theme.dart'};
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (allow.contains(p)) continue;
      if (_stripComments(f.readAsStringSync()).contains('Color(0x')) bad.add(p);
    }
    expect(bad, isEmpty,
        reason: '硬编码 Color(0x…) 只准在 tokens.dart / theme.dart：\n${bad.join('\n')}');
  });

  test('A10 内核纯净：domain/ 不得 import dart:io', () {
    // 为什么：domain/ 是纯 data class（DEV.md §3.1），一旦 import dart:io 就沾了
    // 平台 IO —— 单测要真起文件 / 网络，跨平台也不干净。IO 留在 data/ 与 platform/。
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/domain/')) continue;
      for (final (uri, _) in importsOf(f)) {
        if (uri == 'dart:io') bad.add('${rel(f)} → $uri');
      }
    }
    expect(bad, isEmpty, reason: 'domain/ 混入了平台 IO：\n${bad.join('\n')}');
  });

  test('A11 默认不联网：test/ 不得发起面向公网的真网络调用', () {
    // 为什么：L1 测试只钉行为，不该依赖任何外部服务 —— 一联网就慢、就偶发红、
    // 还受运行环境差异影响。本地回环（起个 127.0.0.1 的假服务端测超时 / cookie）
    // 不是公网调用；线上探针 test/gameinfo/live_test.dart 用 ZM5_LIVE 环境变量
    // 门控（默认直接 return），属正当例外，整文件放行。
    final bad = <String>[];
    final files = Directory('test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      final text = f.readAsStringSync();
      if (text.contains('Platform.environment')) continue; // 已门控，放行
      // 直连型网络原语（`Socket.connect(` 也覆盖 Raw/WebSocket 的子串）。
      for (final m
          in RegExp(r'HttpClient\(|Socket\.connect\(').allMatches(text)) {
        bad.add('${rel(f)} → ${m.group(0)}');
      }
      // 起服务端：只准绑回环 / localhost；绑到别处 = 可能对外。
      for (final m in RegExp(r'HttpServer\.bind\(\s*([^,\)]+)').allMatches(text)) {
        final arg = m.group(1)!;
        if (!RegExp(r'loopback|localhost|127\.0\.0\.1').hasMatch(arg)) {
          bad.add('${rel(f)} → HttpServer.bind($arg)');
        }
      }
    }
    expect(bad, isEmpty, reason: 'test/ 里的公网调用：\n${bad.join('\n')}');
  });

  test('A12 关检查无理由：ui/ 不得用 ignore_for_file 关掉 protected member 检查', () {
    // 为什么：`State.setState` 是 `@protected`，在界面 `State` 类之外（用 `extension`
    // 打补丁）调它，analyzer 会报 `invalid_use_of_protected_member` —— 曾经的解法是
    // 整文件 `// ignore_for_file: …` 把这条检查关掉。本轮把业务逻辑从界面 `State`
    // 抽进 StateNotifier 控制器后，不再需要 `extension` 补丁，**关掉检查就没有理由了**；
    // 留着这条 ignore 等于放行「在 State 之外碰 setState」的越界写法。
    //
    // ⚠ 判定按「行首 `//` 指令」，不能 `_stripComments` 去注释后再扫 —— 这条指令本身
    // 就是**注释**，去注释会把真指令一并抹掉、检查恒绿。而 pane.dart 等处的**文档注释**
    // 只是「提到」这几个字（`/// … 不需要 // ignore_for_file: …`），它不是 analyzer 认的
    // 指令、不该拦：行首锚点正好把「真指令 / 注释里提一嘴」分开。
    final re =
        RegExp(r'^\s*//\s*ignore_for_file\s*:.*invalid_use_of_protected_member');
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/ui/')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (re.hasMatch(lines[i])) bad.add('${rel(f)}:${i + 1}');
      }
    }
    expect(bad, isEmpty,
        reason: '逻辑抽进控制器后不再需要关掉这条检查（指令应删除，不是放宽）：\n${bad.join('\n')}');
  });

  test('A13 引擎不碰服务：engine/ 不得 import services/', () {
    // 为什么：engine/ 是「编排」（DEV.md §3.1）—— 它只调 Task 顶层契约与请求门，
    // 认识不到任何业务服务；services/ 在它之上（UI 的唯一入口）。engine 一旦
    // import services/ 就成了「下层反向依赖上层」，等于把编排和业务服务焊死。
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/engine/')) continue;
      for (final (uri, _) in importsOf(f)) {
        if (RegExp(r'(^|/)services/').hasMatch(uri)) {
          bad.add('${rel(f)} → $uri');
        }
      }
    }
    expect(bad, isEmpty, reason: 'engine/ 越层 import 了 services/：\n${bad.join('\n')}');
  });

  test('A14 任务不碰界面：tasks/ 不得 import ui/', () {
    // 为什么：依赖单向向下（DEV.md §3.1）—— tasks/ 是实现层、ui/ 是展示层，
    // 中间隔着 services/。tasks/ 一旦 import ui/，任务就依赖到具体界面控件，
    // 既毁掉「加日常只加文件」，也让任务再无法脱离 Flutter 单测。
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/tasks/')) continue;
      for (final (uri, _) in importsOf(f)) {
        if (RegExp(r'(^|/)ui/').hasMatch(uri)) bad.add('${rel(f)} → $uri');
      }
    }
    expect(bad, isEmpty, reason: 'tasks/ 反向 import 了 ui/：\n${bad.join('\n')}');
  });

  test('A15 UI 状态层不下沉：ui/state/ 不得 import game/·battle/·gameinfo/·tasks/service/', () {
    // 为什么：ui/ 只经 services/·domain/·core/ 拿数据（与 A7 同口径），ui/state/
    // 的页面控制器（StateNotifier）更该只认「服务层 + 值对象」—— 直接 import
    // game/（会话/存档）· battle/（战斗模拟）· gameinfo/（配置表）· tasks/service/
    // （任务内部规则），等于把界面跟底层实现绑死、又给 UI 单测招来重依赖。
    // 同层 ui/（nav.dart 等）与顶层契约 tasks/task.dart 是允许的依赖，不在禁列。
    final forbid = RegExp(r'(^|/)(game|battle|gameinfo)/|(^|/)tasks/service/');
    final bad = <String>[];
    for (final f in sources) {
      if (!rel(f).startsWith('lib/ui/state/')) continue;
      for (final (uri, _) in importsOf(f)) {
        if (forbid.hasMatch(uri)) bad.add('${rel(f)} → $uri');
      }
    }
    expect(bad, isEmpty, reason: 'ui/state/ 越层 import 了底层实现：\n${bad.join('\n')}');
  });

  test('A16 服务收口：只有 ui/ 与组合根能 import services/', () {
    // 为什么：services/ 是 UI 的唯一入口（DEV.md §3.1），它之上才是界面；它之下
    // （core/ transport/ protocol/ auth/ game/ domain/ tasks/ engine/ data/ battle/
    // gameinfo/ platform/）一律不许反向 import services/，否则分层倒挂。
    // 组合根（lib/main.dart / lib/bootstrap.dart）是**顶层装配点** —— 它读 Provider、
    // 把 services 接进 UI，属顶层而非下层，故放行。
    // ⚠ 判据按「import 方所在目录」判（不是按 uri 字符串就下结论）：
    // services/run_service.dart 里 `import '../services/function_open_catalog.dart'`
    // 是**同层自引用**、不算违例 —— 靠「跳过 services/ 目录下的文件」排除它。
    final svc = RegExp(r'(^|/)services/');
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (p.startsWith('lib/ui/') || p.startsWith('lib/services/')) continue;
      if (p == 'lib/main.dart' || p == 'lib/bootstrap.dart') continue; // 组合根
      for (final (uri, _) in importsOf(f)) {
        if (svc.hasMatch(uri)) bad.add('$p → $uri');
      }
    }
    expect(bad, isEmpty, reason: '下层反向 import 了 services/：\n${bad.join('\n')}');
  });

  test('A17 存档单一权威源：禁止「把 entry 抄进 SlotInfo」的旧写法回潮', () {
    // 为什么（DEV.md §0.3「存档内容只有一处」）：存档内容（整档 `info` / 背包 `bag`）
    // 只许有一份 —— `SessionRegistry` 持有的会话镜像 `SaveState`
    // （`registry.saveState(id)`）。历史上这里是**三份副本 + 每步手工同步**，
    // 是「刷新不及时 / 变更判定算错」这类 bug 的共同温床（2026-10-17 收口）。
    // 判据只看**代码**（注释与字符串已剔除 —— 注释里为讲清历史会提到旧名）。
    final copyEntry = RegExp(r'fillInfoFromEntry|fillBagFromEntry');
    final slotCopy = RegExp(
      r'\bslot[!?]?\.\s*(?:info|bag)\b'
      r'|slotOrNull\([^)]*\)[!?]?\.\s*(?:info|bag)\b',
    );
    final bad = <String>[];
    for (final f in sources) {
      final code = _stripComments(f.readAsStringSync());
      if (copyEntry.hasMatch(code)) bad.add('${rel(f)}：抄副本入口（两个 helper 已删）');
      if (slotCopy.hasMatch(code)) bad.add('${rel(f)}：读 SlotInfo 上的存档副本');
    }
    expect(
      bad,
      isEmpty,
      reason: '存档内容一律直读会话镜像（`registry.saveState(id)`）：\n${bad.join('\n')}',
    );
  });

  test('A18 SlotInfo 只留元数据：不得新增存档内容字段', () {
    // 为什么：`SlotInfo` 是「账号卡片元数据」（状态 / 角色名 / 等级 / 师徒 / 方案）；
    // 整档与背包**不属于它**（唯一权威源是会话镜像，DEV.md §0.3）。谁要再往这里塞一份
    // `info` / `bag` / `bagAt`，就是又把副本引回来 —— 这条断言当场拦下。
    final text = _stripComments(File('lib/domain/account.dart').readAsStringSync());
    final decl = RegExp(
      r'^\s*(?:Map<\s*String\s*,\s*Object\?\s*>|Object\?|dynamic)\??\s+(?:info|bag|bagAt)\s*;',
      multiLine: true,
    );
    final hits = decl
        .allMatches(text)
        .map((m) => text.substring(0, m.start).split('\n').length)
        .map((line) => 'lib/domain/account.dart:$line')
        .toList();
    expect(hits, isEmpty, reason: 'SlotInfo 里又出现了存档内容字段：\n${hits.join('\n')}');
  });

  test('A19 存档变更单点订阅：mirrorChanges 只许「权威源 + 组合根」两处', () {
    // 为什么（P4「一条变化走一条路」）：存档内容（会话镜像）变了，只许**一条通道**
    // 通知到读侧 —— 权威源 `SaveState._bump` 发（`session_registry` 声明那条流），
    // 组合根 `bootstrap.dart` 的 `MirrorRevisionNotifier` 一处收，读侧
    // `ref.watch(mirrorRevisionProvider)`。
    // 过去是「存档变了 → 重建账号列表 → 界面**顺带**重算」的借道写法：漏发通知、
    // 或哪天 `accounts()` 改成复用实例（身份相等就不再向下传），界面就**静默**停在
    // 旧值 —— 2026-10-17 用户报的「UI 刷新不及时」正是这么来的。这条断言挡住它回潮。
    final allow = <String>{
      'lib/services/session_registry.dart', // 权威源：声明这条流 + 一处发出
      'lib/bootstrap.dart', // 组合根：唯一消费者（版本号 provider）
    };
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (allow.contains(p)) continue;
      if (_stripComments(f.readAsStringSync()).contains('mirrorChanges')) {
        bad.add(p);
      }
    }
    expect(bad, isEmpty,
        reason: '存档变更通知多了一处订阅 / 借道（应改走 mirrorRevisionProvider）：\n${bad.join('\n')}');
  });

  test('A20 读镜像必订阅版本号：lib/ui 里读会话镜像的文件必须引 mirrorRevisionProvider', () {
    // 为什么（P4 + 2026-10-17 缺陷）：存档镜像是**可变对象** —— 读它的人自己判断不出
    // 手里那份已经过期，只能靠订阅版本号（`mirrorRevisionProvider`）才在「镜像变了」
    // 时重算。忘了订阅 = 界面**静默**停在旧值：编译不报、单测不报、运行不报，
    // 用户看到的就是「刷新不及时」。2026-10-17 那个 bug 的同款成因（面板事实更新
    // 这一路没接进通知链）在**未来新增读点**时会原样重演，只有这条断言能提前拦下。
    final readsMirror = RegExp(
      r'\bsave\.(?:info|bag|entered|buildContext|snapshot)\b'
      r'|saveState\([^)]*\)\s*\.\s*(?:info|bag|entered)\b',
    );
    // 豁免（每一条都要写清依据，别把它当后门）：分片文件本身不是一个独立部件，
    // 重建由**父级** `pages/bag_page.dart` 的订阅驱动。
    const exempt = <String>{'lib/ui/widgets/bag/items.dart'};
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/ui/')) continue;
      if (exempt.contains(p)) continue;
      final code = _stripComments(f.readAsStringSync());
      if (!code.contains('saveState(')) continue;
      if (!readsMirror.hasMatch(code)) continue;
      if (!code.contains('mirrorRevisionProvider')) bad.add(p);
    }
    expect(bad, isEmpty,
        reason: '读了会话镜像却没订阅镜像版本号（界面会静默停在旧值）：\n${bad.join('\n')}');
  });

  test('A21 累计在线型任务的进度数学只许一处实现（online_progress.dart）', () {
    // 为什么（P4「单一事实源」+ 2026-10-17 用户拍板）：在线时长类任务（周末在线 /
    // 永久时装 / 盛典福利"累计在线"…）的「够没够 / 还差多久」只许有一套数学，
    // 否则各写各的必然漂（本轮就是两份近似实现各算各的）。新任务接进来只调它。
    final def = RegExp(
      r'\b(?:int|int\?)\s+(derivedSec|derivedStatus|gapMinutes)\s*\(',
    );
    const allowed = 'lib/tasks/service/online_progress.dart';
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (p == allowed) continue;
      if (def.hasMatch(_stripComments(f.readAsStringSync()))) bad.add(p);
    }
    expect(bad, isEmpty,
        reason: '累计在线进度数学被复制到了别处（应只走 online_progress.dart）：\n${bad.join('\n')}');
  });

  test('A22 UI 不得持有"会随会话整份替换的可变态"（二级密码会话态）', () {
    // 为什么（2026-10-17 事故）：会话态实例会随登出 / 断线 / 重登被**整份替换**
    // （`forgetSecondPassword` 删旧的 + `secondPasswordOf` 新建）。UI 一旦拿到**实例**
    // 并缓存（如按 uid 缓存的 `Provider.family`），就会一直对"被淘汰的旧实例"读写 ——
    // 解锁写进旧实例、发包判定用新实例 → 用户报的「点了解锁不生效、上不了锁」。
    // 故 `lib/ui` 只许经门面拿「值 + 动作」（`SecondPasswordGate`），不得出现实例类型。
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/ui/')) continue;
      // 先抹掉"把 SecondPassword 当词根用的更长标识符"（`hasSecondPassword` /
      // `toggleSecondPassword` / `onToggleSecondPassword` / `SecondPasswordGate` …），
      // 剩下的才是"直接当类型用"的 —— 那才是危险信号。
      final src = _stripComments(f.readAsStringSync()).replaceAll(
          RegExp(r'[A-Za-z0-9_$]+SecondPassword|SecondPassword[A-Za-z0-9_$]+'),
          ' ');
      if (src.contains('SecondPassword')) bad.add('$p（引用了会话态实例类型）');
      if (src.contains('game/session.dart')) bad.add('$p（直接 import 了 game/session.dart）');
    }
    expect(bad, isEmpty,
        reason: 'UI 层持有/依赖了会话态可变态（登出后会指向被淘汰的旧实例）：\n${bad.join('\n')}');
  });

  test('A23 缓存型 provider（Provider.family）只许在 UI 层，服务层门面一律现查', () {
    // 为什么：服务层暴露的多是"会随生命周期整份替换"的东西；在服务层做缓存
    // （`Provider.family` 按参数缓存且无依赖不重算）必然拿到被淘汰的旧对象。
    // 服务层只做门面：给「值 + 动作」，每次现查（见 `services/second_password.dart`）。
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/services/')) continue;
      if (_stripComments(f.readAsStringSync()).contains('Provider.family')) bad.add(p);
    }
    expect(bad, isEmpty,
        reason: '服务层出现了缓存型 provider（应只给"值 + 动作"、每次现查）：\n${bad.join('\n')}');
  });

  test('A24 UI 不起周期定时器：lib/ui/ 不得出现 Timer.periodic(', () {
    // 为什么：界面上的「随时间自动刷新」统一走服务层那一个自动执行调度 Timer
    // （`services/automation_scheduler.dart`）+ 在线心跳，页面自己再起周期定时器
    // 就会各刷各的、页面销毁后还活着（漏 cancel 直接泄漏）。一次性 `Timer(` 不在
    // 禁令内（防抖 / 延后一次），只拦 `Timer.periodic(`。
    // 宠物采集弹窗已改为跟随全局每分钟刷新（2026-10-24），不再有白名单。
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/ui/')) continue;
      final code = _stripComments(f.readAsStringSync());
      if (code.contains('Timer.periodic(')) bad.add(p);
    }
    expect(bad, isEmpty,
        reason: 'ui/ 里起了周期定时器（应走服务层调度，页面只订阅通知）：\n${bad.join('\n')}');
  });

  test('A25 公共模块单向：lib/ 只认 packages/zm5_shared，不把 tools/ 当库用', () {
    // 为什么：`packages/zm5_shared` 是两侧共用的**唯一**共享面（协议字节、路由字典、
    // 副本名表、脱敏名单）。如果哪天有人图省事直接 import 抓包工具里的实现，
    // 「一份事实」就又裂成两份，而且 tools/ 会被 app 的依赖拖着走。
    // 反向（shared → app/tools）在 `packages/zm5_shared/test/architecture_test.dart` 里钉。
    final bad = <String>[];
    for (final f in sources) {
      for (final (uri, _) in importsOf(f)) {
        if (uri.contains('route_sniffer') || uri.startsWith('package:zm5_shared/src/')) {
          bad.add('${rel(f)} → $uri');
        }
      }
    }
    expect(bad, isEmpty, reason: '越界引用共享实现：\n${bad.join('\n')}');
  });

  test('A26 材料计数只走 Stock：任务与规则不许直读 bagItemCount / warehouseItemCount / effectiveCount', () {
    // 为什么（P4 单一事实源 + 2026-11-06 用户报「材料消耗不准 / 四态对不上」）：
    // 「某件道具有几个」曾经有四个入口（只看背包 / 只看仓库 / 两者合计 / 自写遍历），
    // 每个调用点自己挑一个，于是强化认为够、刷图喝药认为不够；再把 `null` 当 0，
    // 「判不了」就被说成「没有」。从 `domain/stock.dart` 起只留一个入口：
    // `ctx.stock`（或 `Stock.of(info)`），"够不够"一律交给 `planSpend`。
    //
    // **未迁移清单已清空**（2026-11-07）：`daily_task` / `equip_ops` /
    // `title_max_power` 全部改走 `Stock`，这里不再留例外。
    //
    // 名单同时扩到**已删除的旧判定函数**：它们曾经是"第二套口径"的外壳
    // （`equip_wash` 调 `equResetShortageOf` 自己数一遍，A26 只认符号名所以漏掉了）。
    // 现在这些名字一个都不许回来。
    const pending = <String>{};
    const re = r'\b(bagItemCount|warehouseItemCount|effectiveCount|'
        r'equResetShortageOf|refineAffordable|advanceMaterialsEnough|'
        r'advanceMaterialsStateOf|magicWeaponOpsNeedsEnough|hasEnoughMaterials)\b';
    final pattern = RegExp(re);
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/tasks/')) continue;
      if (pending.contains(p)) continue;
      if (pattern.hasMatch(_stripComments(f.readAsStringSync()))) bad.add(p);
    }
    expect(
      bad,
      isEmpty,
      reason: '材料计数/判定又出现了第二个入口（应改走 domain/stock.dart 与 planSpend）：\n${bad.join('\n')}',
    );
  });

  test('A27 口径唯一：domain 里除 spend_plan 外不许定义"材料够不够"的函数', () {
    // 为什么：`planSpend` 是唯一答案。领域层再出现 `xxxShortage` / `xxxAffordable`，
    // 任务就会去调它（A26 只认库存符号，认不出"换个名字再算一遍"）。
    // 时间类判定（`fairyTrialEnoughTime`）不在禁列 —— 它问的不是材料。
    final pattern = RegExp(
      r'^(?:[\w<>?,\.\[\]]+\s+)?(\w*(?:Shortage|Affordable)\w*)\s*\(',
      multiLine: true,
    );
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/domain/')) continue;
      if (p.endsWith('domain/spend_plan.dart')) continue;
      final m = pattern.firstMatch(_stripComments(f.readAsStringSync()));
      if (m != null) bad.add('$p → ${m.group(1)}');
    }
    expect(
      bad,
      isEmpty,
      reason: '领域层出现了第二套"够不够"（应改走 planSpend）：\n${bad.join('\n')}',
    );
  });

  test('A29 库存只从一个工厂造：Stock( 只许出现在 domain/stock.dart', () {
    // 为什么：每个调用点自己拼 Stock，就能自己决定范围 / 账本 / 8-9 位兜底 ——
    // 口径从这里开始分叉（以前有 5 处）。一律 `Stock.of(...)`。
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (p.endsWith('domain/stock.dart')) continue;
      final body = _stripComments(f.readAsStringSync());
      if (RegExp(r'\bStock\s*\(').hasMatch(body)) bad.add(p);
    }
    expect(bad, isEmpty, reason: '又有人自己拼 Stock 了（应改走 Stock.of）：\n${bad.join('\n')}');
  });

  test('A30 账本只有一份：tasks 里除 task.dart 外不许自建 RunLedger', () {
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/tasks/')) continue;
      if (p.endsWith('tasks/task.dart')) continue;
      if (RegExp(r'\bRunLedger\s*\(').hasMatch(_stripComments(f.readAsStringSync()))) {
        bad.add(p);
      }
    }
    expect(
      bad,
      isEmpty,
      reason: '任务里又出现自建账本（应统一用 TaskContext.ledger）：\n${bad.join('\n')}',
    );
  });

  test('A31 四态不读配置：四态规则默认禁止 stepParams（白名单只留跑前检查）', () {
    // 用户 2026-11-07 拍板：**四态本来就是「还没配置任务」时的显示** ——
    // 配置根本不存在，从何读起？四态的输入只有**存档镜像 + 游戏配置表**。
    //
    // 架构收口有两道：
    // 1. 方案清单 / 任务库的四态上下文**不带步骤参数**（`daily_page._listPane`、
    //    `content.dart`）—— 就算规则想读也读不到；
    // 2. 本条守卫：`lib/tasks/service/` 里禁止出现 `stepParams`，白名单只留
    //    「跑前检查」用的老规则（pipeline 每步前用该步自己的参数再判一次，
    //    那是「这一步现在能不能跑」，不是四态芯片）。**新规则不许再进白名单**；
    //    养成族（rules/grow.dart / heart_advance.dart）已全部只读存档。
    const allow = <String>{
      // 跑前检查（step.params 是这一步自己的配置，不是四态）：
      'lib/tasks/service/rules/dungeon.dart',
      'lib/tasks/service/rules/dungeon_item.dart',
      'lib/tasks/service/rules/boss.dart',
      'lib/tasks/service/rules/fairy_trial.dart',
      'lib/tasks/service/rules/fairy_feed.dart',
      'lib/tasks/service/rules/pet_collect.dart',
      'lib/tasks/service/rules/garden.dart',
      'lib/tasks/service/rules/bag_manage.dart',
      'lib/tasks/service/rules/feather_wash.dart',
      'lib/tasks/service/rules/formation_wash.dart',
      'lib/tasks/service/rules/magic_weapon_wash.dart',
      'lib/tasks/service/rules/rune_wash.dart',
    };
    final pattern = RegExp(r'\bstepParams(ByType)?\b');
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/tasks/service/')) continue;
      if (allow.contains(p)) continue;
      if (pattern.hasMatch(_stripComments(f.readAsStringSync()))) bad.add(p);
    }
    expect(
      bad,
      isEmpty,
      reason: '四态规则读到了任务参数（配置不属于四态；跑前检查的白名单也不许再扩）：\n'
          '${bad.join('\n')}',
    );
  });

  test('A32 高换低只有一个实现：兑换包只在 exchange_exec.dart 里发', () {
    // 为什么（2026-11-08 用户报「装备进阶 / 炼丹炉必须手动把材料放进背包」）：
    // 「材料不够 → 用同类更高阶材料 1:1 兑换」曾经有 4 份实现
    // （`equip_ops.advanceExchange*` / `magic_weapon_ops` / `stove_compose` /
    // `stove_level_three`），每一份自己决定「数量从哪来」，于是「只看背包」
    // 这种口径写了一遍又一遍。现在：
    //   * 预演 = `domain/exchange_plan.dart::planExchange`（只读 `Stock` + 兑换表）；
    //   * 发包 = `tasks/exchange_exec.dart::runExchangePlan`（先取料再兑换）。
    //
    // 白名单只有「按阶段计划全换」的地下城掉落处理：它换的是**本轮掉落账**
    // （`gained`），不是「缺口补齐」，语义不同（也不读库存）。
    const allow = <String>{
      'lib/tasks/dungeon_material_plan.dart',
      'lib/battle/material_deal.dart',
    };
    final pattern = RegExp(r"'tId'\s*:");
    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      if (!p.startsWith('lib/')) continue;
      if (p == 'lib/tasks/exchange_exec.dart') continue;
      if (allow.contains(p)) continue;
      final src = _stripComments(f.readAsStringSync());
      if (pattern.hasMatch(src) && src.contains("'sId'")) bad.add(p);
    }
    expect(
      bad,
      isEmpty,
      reason: '又有人自己拼兑换包了（应改走 planExchange + runExchangePlan）：\n'
          '${bad.join('\n')}',
    );
  });

  test('A33 兑换数量只来自 Stock：domain/mechanics 不许再直读 bag 桶', () {
    // 2026-11-08：`StoveCatalog.materialCount` 以前遍历 `bag.item`，
    // 「一键入库」把炼丹材料存进仓库后，炉子一律判「材料不足」。
    // 现在它只接受 `Stock`（A26 的邻居条款 —— A26 只扫 `lib/tasks/`，扫不到 mechanics）。
    final f = sources.firstWhere(
      (e) => rel(e) == 'lib/domain/mechanics/stove_catalog.dart',
    );
    final src = _stripComments(f.readAsStringSync());
    expect(
      src.contains('bagEntriesOfBucket'),
      isFalse,
      reason: '炉子的材料数量必须走 Stock（背包 + 仓库），不许自己遍历桶',
    );
  });

  test('A34 分层矩阵：每个目录只许向下依赖白名单里的目录', () {
    // 为什么：DEV.md §3.1 的分层表靠人工维护，新目录（曾经的 infra/、battle/、
    // gameinfo/）加进来时没人同步它 —— 结果是「新目录默认放行」。这里把
    // 「谁可以 import 谁」写成一张表：新增目录不登记、或跨层 import 未登记项，立刻红。
    // 组合根（lib/main.dart、lib/bootstrap.dart）不在此列（顶层装配点）。
    const allowed = <String, Set<String>>{
      'core': <String>{},
      'transport': <String>{'core'},
      'protocol': <String>{'core', 'transport'},
      'domain': <String>{'core'},
      'gameinfo': <String>{'core', 'domain'},
      'battle': <String>{'core', 'domain'},
      'game': <String>{'core', 'domain', 'protocol', 'transport'},
      'auth': <String>{'core', 'platform'},
      'platform': <String>{'core'},
      'data': <String>{'core', 'domain'},
      'tasks': <String>{'core', 'domain', 'battle', 'game'},
      'engine': <String>{'core', 'domain', 'tasks'},
      'services': <String>{
        'core',
        'transport',
        'protocol',
        'auth',
        'game',
        'domain',
        'tasks',
        'engine',
        'data',
        'battle',
        'gameinfo',
        'platform',
      },
      'ui': <String>{'core', 'domain', 'platform', 'services'},
    };

    String? targetOf(String fromPath, String uri) {
      final String path;
      if (uri.startsWith('package:zm5/')) {
        path = 'lib/${uri.substring('package:zm5/'.length)}';
      } else if (uri.startsWith('.')) {
        final base = fromPath.substring(0, fromPath.lastIndexOf('/'));
        path = _normalizePath('$base/$uri');
      } else {
        return null; // dart: / package:flutter / package:zm5_shared …
      }
      if (!path.startsWith('lib/')) return null;
      final rest = path.substring('lib/'.length);
      final slash = rest.indexOf('/');
      return slash < 0 ? '' : rest.substring(0, slash); // '' = lib 根
    }

    final bad = <String>[];
    for (final f in sources) {
      final p = rel(f);
      final rest = p.substring('lib/'.length);
      final slash = rest.indexOf('/');
      if (slash < 0) continue; // 组合根
      final fromDir = rest.substring(0, slash);
      final allow = allowed[fromDir];
      if (allow == null) {
        bad.add('$p：目录 $fromDir 未登记进 A34 分层矩阵');
        continue;
      }
      for (final (uri, _) in importsOf(f)) {
        final target = targetOf(p, uri);
        if (target == null || target.isEmpty || target == fromDir) continue;
        if (fromDir == 'ui' && target == 'tasks') {
          // ui 只放行任务顶层契约（与 A7 同口径）。
          if (!RegExp(r'(^|/)tasks/(task|registry)\.dart$').hasMatch(uri)) {
            bad.add('$p → $uri（ui 只许 tasks/task.dart 与 tasks/registry.dart）');
          }
          continue;
        }
        if (!allow.contains(target)) {
          bad.add('$p → $uri（$fromDir 不许依赖 $target）');
        }
      }
    }
    expect(bad, isEmpty, reason: '分层矩阵越界：\n${bad.join('\n')}');
  });

  test('A35 路由字面量：lib/ 里写出的路由必须在路由总表里', () {
    // 为什么：路由名拼错只会在真连服务器那一刻才暴露（P0 核心链路）。
    // 判据：字符串字面量里含 `Handler`、形状像 pomelo 路由（a.b.c…），
    // 就必须出现在 `tools/routes/routes_prod.json` 的 routes 键里。
    final routesFile = File('../tools/routes/routes_prod.json');
    expect(routesFile.existsSync(), isTrue, reason: '找不到路由总表 ${routesFile.path}');
    final known = <String>{
      for (final m
          in RegExp(r'"([^"]+)":\s*\d').allMatches(routesFile.readAsStringSync()))
        m.group(1)!,
    };
    final shape = RegExp(r'^[a-z][A-Za-z0-9]*(?:\.[A-Za-z0-9_]+)+$');
    final bad = <String>[];
    var checked = 0;
    for (final f in sources) {
      final src = _stripComments(f.readAsStringSync());
      for (final m in RegExp(r"'([^'\n]*)'").allMatches(src)) {
        final lit = m.group(1)!;
        if (!lit.contains('Handler') || !shape.hasMatch(lit)) continue;
        checked++;
        if (!known.contains(lit)) bad.add('${rel(f)}: $lit');
      }
    }
    // 防呆：正则若失配，这条断言会变成「永远绿」的空转。
    expect(checked, greaterThan(100), reason: '只扫到 $checked 个路由字面量，扫描规则可能失效');
    expect(bad, isEmpty, reason: '这些路由不在 tools/routes/routes_prod.json 里：\n'
        '${bad.join('\n')}');
  });

  test('A36 洗练只有一套模型与叶子控件：羽毛复用 WashRule，弹窗复用 WashAttrDropdown', () {
    // 为什么：羽毛 / 法宝 / 符魂 / 阵旗的「保留条件 + 命中就锁」是同一套判断，
    // 各写一份只会让文案与落盘格式分叉（B-1/B-2 已合并）。
    // 判据：模型只许 domain/wash.dart 定义；羽毛只许 typedef 别名；
    //       弹窗只许用 ui/widgets/wash/fields.dart 的下拉框与数值框。
    final modelOwner = RegExp(r'\bclass\s+(WashKeep|WashRule|WashConfig)\b');
    final leafOwner = RegExp(r'\bclass\s+(WashAttrDropdown|WashKeepIntField)\b');
    final featherDup = RegExp(r'\bclass\s+Feather(Keep|Rule)\b');
    final bad = <String>[];
    for (final f in sources) {
      final src = _stripComments(f.readAsStringSync());
      final p = f.path.replaceAll(r'\', '/');
      if (modelOwner.hasMatch(src) && !p.endsWith('lib/domain/wash.dart')) {
        bad.add('$p: 洗练模型只许 domain/wash.dart 定义');
      }
      if (leafOwner.hasMatch(src) && !p.endsWith('lib/ui/widgets/wash/fields.dart')) {
        bad.add('$p: 洗练叶子控件只许 ui/widgets/wash/fields.dart 定义');
      }
      if (featherDup.hasMatch(src)) {
        bad.add('$p: FeatherKeep/FeatherRule 必须是 WashKeep/WashRule 的别名');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });
}

/// 规范化 `a/b/../c` 形式的相对路径（只做 `.` / `..` 折叠，不碰盘符）。
String _normalizePath(String path) {
  final out = <String>[];
  for (final part in path.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (out.isNotEmpty) out.removeLast();
      continue;
    }
    out.add(part);
  }
  return out.join('/');
}

/// 去掉 `//` 行注释与 `/* */` 块注释（保留换行，字符串里的 `//` 不动）。
String _stripComments(String s) {
  final out = StringBuffer();
  var i = 0;
  var inStr = false;
  var inLine = false;
  var inBlock = false;
  var quote = '';
  while (i < s.length) {
    final c = s[i];
    final n = i + 1 < s.length ? s[i + 1] : '';
    if (inLine) {
      if (c == '\n') {
        inLine = false;
        out.write(c);
      } else {
        out.write(' ');
      }
      i++;
      continue;
    }
    if (inBlock) {
      if (c == '*' && n == '/') {
        out.write('  ');
        i += 2;
        inBlock = false;
        continue;
      }
      out.write(c == '\n' ? '\n' : ' ');
      i++;
      continue;
    }
    if (inStr) {
      out.write(c);
      if (c == r'\' && n.isNotEmpty) {
        out.write(n);
        i += 2;
        continue;
      }
      if (c == quote) inStr = false;
      i++;
      continue;
    }
    if (c == '/' && n == '/') {
      inLine = true;
      out.write('  ');
      i += 2;
      continue;
    }
    if (c == '/' && n == '*') {
      inBlock = true;
      out.write('  ');
      i += 2;
      continue;
    }
    if (c == '"' || c == "'") {
      inStr = true;
      quote = c;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

/// battle/ 文件里「裸用」`Random(` 的位置（`文件:行`）。
///
/// 合法 = 「注入默认值」形态：`Random(` 落在名为 `_default*` 的函数体内。作用域判定
/// 不靠「同一行」这种脆判 —— 块体 `{ … }` 用花括号深度跟踪（多行的函数体也认），
/// 表达式体 `… => …;` 从其声明起、到终止分号止（跨行也认）。这样只认 `_default`
/// 注入这一种写法，新写的裸 `Random()` 一律拦下。
List<String> _battleNakedRandoms(File f) {
  final p = f.path.replaceAll(r'\', '/');
  final bad = <String>[];
  final lines = _stripComments(f.readAsStringSync()).split('\n');
  var depth = 0;
  final blockDepths = <int>[];
  var inDefaultExpr = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final blockDecl =
        RegExp(r'\b_default\w*\s*\([^)]*\)[^{;]*\{').hasMatch(line);
    final exprDecl = RegExp(r'\b_default\w*\s*\([^)]*\)\s*=>').hasMatch(line);
    final before = depth;
    if (blockDecl) blockDepths.add(before);
    if (exprDecl && !line.contains('{')) inDefaultExpr = true;
    if (line.contains('Random(') &&
        blockDepths.isEmpty &&
        !inDefaultExpr) {
      bad.add('$p:${i + 1}');
    }
    for (var j = 0; j < line.length; j++) {
      final c = line.codeUnitAt(j);
      if (c == 0x7B) {
        depth++; // {
      } else if (c == 0x7D) {
        depth--; // }
      } else if (c == 0x3B && depth == before && inDefaultExpr) {
        inDefaultExpr = false; // 表达式体的终止分号
      }
    }
    while (blockDepths.isNotEmpty && blockDepths.last >= depth) {
      blockDepths.removeLast();
    }
  }
  return bad;
}
