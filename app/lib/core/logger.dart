import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zm5_shared/zm5_shared.dart';

import 'clock.dart';
import 'log_events.dart';
import 'util.dart';

/// 日志级别。
enum LogLevel { debug, info, warn, error }

extension LogLevelLabel on LogLevel {
  String get label => switch (this) {
        LogLevel.debug => 'DEBUG',
        LogLevel.info => 'INFO ',
        LogLevel.warn => 'WARN ',
        LogLevel.error => 'ERROR',
      };

  /// 数值越大越严重，用于过滤。
  int get severity => index;
}

/// 「进行中」行的两种角色（用户 2026-11-12）：进度在上、结算在下，同生同灭。
///
/// 两者都**只进 UI 流**（原地刷新、不进历史、不落盘），共用一个 id：
/// 任务跑完一起删，由引擎那条结果行接手。
enum LiveKind { progress, settle }

/// 一条日志。
class LogRecord {
  const LogRecord({
    required this.at,
    required this.level,
    required this.tag,
    required this.message,
    this.progressId,
    this.ended = false,
    this.live = LiveKind.progress,
  });

  final DateTime at;
  final LogLevel level;
  final String tag;
  final String message;

  /// 非空 = 这条记录属于 UI 上那条「进行中」行（按 id + [live] 原地替换 / 删除）。
  /// [Logger.progress] / [Logger.settle] 是刷新；对应的 `*End` 是**收尾删除**
  /// （[ended]=true）。
  final String? progressId;

  /// true = 收尾信号：UI 据此**删掉**那条进行中行（不进历史、不落盘）。
  final bool ended;

  /// 这一行是进度还是结算（见 [LiveKind]）。
  final LiveKind live;

  /// 「进行中」含义：有 id 且还没收尾（UI 用行首标记 + 主题色渲染它）。
  bool get isInProgress => progressId != null && !ended;

  /// 结算行：跟进度行同屏、排在它下面（用户 2026-11-12）。
  bool get isSettle => isInProgress && live == LiveKind.settle;

  /// `22:41:33 [WARN ] [gate] xxx`
  String line() => '${clockOf(at)} [${level.label}] [$tag] $message';

  Map<String, Object?> toJson() => {
        'at': at.toIso8601String(),
        'level': level.name,
        'tag': tag,
        'message': message,
      };
}

/// 分级 + 脱敏 + 环形缓冲 + 可选落盘 + Stream 供 UI。
///
/// 不用任何第三方日志库：UI 需要的只是「一个能订阅的有序列表」。
class Logger {
  Logger({this.capacity = 2000, Clock? clock}) : _clock = clock ?? const SystemClock();

  /// 环形缓冲容量（UI 日志窗口保留的最大条数）。
  final int capacity;
  final Clock _clock;

  final List<LogRecord> _buffer = <LogRecord>[];
  final StreamController<LogRecord> _controller =
      StreamController<LogRecord>.broadcast();
  RandomAccessFile? _raf;
  String? _path;

  // --- 异步批量写盘 -------------------------------------------------------
  // 旧实现逐条 writeStringSync + flushSync，跑图时每秒数条，UI 线程反复等磁盘。
  // 现在：行先进内存队列，定时（1s）或定量（20 行）批量异步写一次。
  final List<String> _pendingLines = <String>[];
  Timer? _writeTimer;
  bool _flushing = false;

  /// 批量写盘的时间间隔。
  static const Duration flushInterval = Duration(seconds: 1);

  /// 攒够多少行立即写一次。
  static const int flushCount = 20;

  /// 最低输出级别。
  LogLevel minLevel = LogLevel.debug;

  /// 日志流，UI 订阅它。
  Stream<LogRecord> get stream => _controller.stream;

  /// 已有的历史（打开日志窗口时先渲染一遍）。
  List<LogRecord> recent() => List.unmodifiable(_buffer);

  void debug(String tag, String msg) => _add(LogLevel.debug, tag, msg);

  final Set<String> _debugOnceKeys = <String>{};

  /// 同一个 [key] 只打一次 debug（静态/重复的提示用，别把日志刷满）。
  void debugOnce(String key, String tag, String msg) {
    if (_debugOnceKeys.add(key)) debug(tag, msg);
  }

  void info(String tag, String msg) => _add(LogLevel.info, tag, msg);
  void warn(String tag, String msg) => _add(LogLevel.warn, tag, msg);
  void error(String tag, String msg) => _add(LogLevel.error, tag, msg);

  /// 按级别写一条（调用方动态选级别时用）。
  void write(LogLevel level, String tag, String msg) => _add(level, tag, msg);

  /// 「进行中」行的固定 tag（UI 用行首标记代替级别；它**不进文件**）。
  static const String progressTag = 'run';

  /// 刷新一条「进行中」的日志行（[id] = 同一行的稳定身份）。
  ///
  /// 用户 2026-10-15 拍板：日志里**只有一条**「进行中」行会原地刷新 —— 同一 [id]
  /// 反复调它，由 UI **替换**那行（**不追加历史行**）。因此这条记录：
  /// * **只发 UI 流**，不进 [recent]（历史）、不落盘；
  /// * 收尾用 [progressEnd] **删掉**它。
  void progress(String id, String text) {
    final rec = LogRecord(
      at: _clock.now(),
      level: LogLevel.info,
      tag: progressTag,
      message: _prepare(LogLevel.info, text),
      progressId: id,
    );
    if (rec.level.severity < minLevel.severity) return;
    _emit(rec);
  }

  /// 收尾**删除** [id] 那条「进行中」行（用户 2026-11-12）。
  ///
  /// * 不写文本、不进 [recent]、不落盘；
  /// * UI 收到这条就把那行删掉 —— 任务跑完只留引擎写的那一条结果行。
  void progressEnd(String id) {
    _emit(LogRecord(
      at: _clock.now(),
      level: LogLevel.info,
      tag: progressTag,
      message: '',
      progressId: id,
      ended: true,
    ));
  }

  /// 刷新「结算行」：这一趟到目前为止**攒到了什么**（获得 / 消耗 / 失败数）。
  ///
  /// 与 [progress] 同一个 [id]、同样的取舍（只进 UI 流）；UI 把它排在进度行**下面**
  /// （用户 2026-11-12：进度在上、结算在下）。
  void settle(String id, String text) {
    final rec = LogRecord(
      at: _clock.now(),
      level: LogLevel.info,
      tag: progressTag,
      message: _prepare(LogLevel.info, text),
      progressId: id,
      live: LiveKind.settle,
    );
    if (rec.level.severity < minLevel.severity) return;
    _emit(rec);
  }

  /// 收尾**删除** [id] 那条「结算行」（与 [progressEnd] 成对；二者总是一起删）。
  void settleEnd(String id) {
    _emit(LogRecord(
      at: _clock.now(),
      level: LogLevel.info,
      tag: progressTag,
      message: '',
      progressId: id,
      ended: true,
      live: LiveKind.settle,
    ));
  }

  /// 落库前的**统一处理**：先脱敏（凭据），再对**用户可见行**做净化
  /// （剥裸路由名 / 把传输层异常换成一句人话，见 `log_events.dart::userText`）。
  /// debug 不净化 —— 那是给内部排查用的原始事实。
  static String _prepare(LogLevel level, String msg) {
    final redacted = redact(msg);
    return level == LogLevel.debug ? redacted : userText(redacted);
  }

  void _add(LogLevel level, String tag, String message) {
    if (level.severity < minLevel.severity) return;
    final rec = LogRecord(
      at: _clock.now(),
      level: level,
      tag: tag,
      message: _prepare(level, message),
    );
    _buffer.add(rec);
    if (_buffer.length > capacity) {
      _buffer.removeRange(0, _buffer.length - capacity);
    }
    _writeFile(rec);
    _emit(rec);
  }

  /// 落盘：只把行放进队列，由 [_scheduleFlush] 批量异步写（不阻塞 UI）。
  void _writeFile(LogRecord rec) {
    if (_raf == null) return;
    _pendingLines.add('${rec.line()}\n');
    _scheduleFlush();
  }

  /// 安排一次批量写：够量立即写，否则 1 秒后写。
  void _scheduleFlush() {
    if (_flushing || _raf == null) return;
    if (_pendingLines.length >= flushCount) {
      unawaited(_flushPending());
      return;
    }
    _writeTimer ??= Timer(flushInterval, () => unawaited(_flushPending()));
  }

  /// 把队列里的行批量写盘并刷一次。失败静默（不影响运行）。
  Future<void> _flushPending() async {
    final raf = _raf;
    if (raf == null || _pendingLines.isEmpty) {
      _flushing = false;
      _writeTimer = null;
      return;
    }
    _flushing = true;
    _writeTimer?.cancel();
    _writeTimer = null;
    final text = _pendingLines.join();
    _pendingLines.clear();
    try {
      await raf.writeString(text);
      await raf.flush();
    } on Object {
      /* 写盘失败不影响运行；这批行丢弃，避免无限堆积 */
    } finally {
      _flushing = false;
      // 等待期间又有新行进队列 → 接着写。
      if (_pendingLines.isNotEmpty && _raf != null) {
        unawaited(_flushPending());
      }
    }
  }

  /// 主动把队列里的日志刷盘（掉线、应用退出时调用）。
  Future<void> flushFile() async {
    _writeTimer?.cancel();
    _writeTimer = null;
    await _flushPending();
  }

  void _emit(LogRecord rec) {
    if (!_controller.isClosed) _controller.add(rec);
  }

  /// 日志文件上限：超过就在启动时轮换成 `<path>.1`（只留一份历史）。
  static const int maxBytes = 2 * 1024 * 1024;

  /// 落盘（追加模式，逐条同步写）。失败不影响运行。
  ///
  /// 启动时若旧日志超过 [maxBytes] → 轮换成 `<path>.1`（覆盖更旧的那份），
  /// 免得 `data/logs/zm5.log` 无限长。
  void attachFile(String path) {
    try {
      File(path).parent.createSync(recursive: true);
      final f = File(path);
      if (f.existsSync() && f.lengthSync() > maxBytes) {
        final prev = File('$path.1');
        if (prev.existsSync()) prev.deleteSync();
        f.renameSync(prev.path);
      }
      _raf = File(path).openSync(mode: FileMode.append);
      _path = path;
    } on Object {
      _raf = null;
    }
  }

  String? get logPath => _path;

  Future<void> close() async {
    // 先把内存队列里的日志落盘，再关文件。
    await _flushPending();
    final r = _raf;
    _raf = null;
    try {
      await r?.close();
    } on Object {
      /* ignore */
    }
    _writeTimer?.cancel();
    _writeTimer = null;
    await _controller.close();
  }

  // ------------------------------------------------------------------
  // 脱敏
  // ------------------------------------------------------------------

  // 名单与正则都在公共模块（`zm5_shared/redact`）：抓包导出、日志、校验工具
  // 必须共用同一份「什么算凭据」的认知，各写一份就会「导出干净了、日志还漏」。

  /// 把 [input] 里的凭据替换掉（token 形状、`password=` 一类赋值）。
  static String redact(String input) => redactCredentials(input);

  /// 便捷：把任意对象转成可写进日志的字符串。
  static String dump(Object? v) {
    if (v == null) return 'null';
    if (v is String) return v;
    try {
      return const JsonEncoder.withIndent(null).convert(v);
    } catch (_) {
      return v.toString();
    }
  }
}
