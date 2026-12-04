import 'dart:async';
import 'dart:io' show Directory, File;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bootstrap.dart';
import 'core/exit.dart';
import 'platform/captcha_ocr.dart';
import 'platform/desktop_lifecycle.dart';
import 'platform/paths.dart' as platform_paths;
import 'platform/screen_orientation.dart';
import 'services/props_catalog.dart';
import 'ui/app.dart';
import 'ui/tokens.dart';
import 'ui/widgets/exit_dialogs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppRuntime rt;
  try {
    rt = await bootstrap();
  } on Object catch (e, s) {
    // bootstrap 失败发生在日志可用之前：写一个兜底文件，避免"无窗口也无日志"。
    // 优先放数据目录的 logs\（用户找得到、跟着数据走），拿不到再退系统临时目录。
    try {
      final dir = await platform_paths.dataDir();
      final f = File(p.join(dir, 'logs', 'zm5_boot_fail.txt'));
      f.parent.createSync(recursive: true);
      f.writeAsStringSync('$e\n$s', flush: true);
    } on Object {
      try {
        File('${Directory.systemTemp.path}\\zm5_boot_fail.txt')
            .writeAsStringSync('$e\n$s');
      } catch (_) {}
    }
    rethrow;
  }
  // 道具名表预加载（fire-and-forget）：失败时 PropsCatalog 降级空表，
  // 背包页显示 #id，不影响启动。
  unawaited(PropsCatalog.load());
  // 配置更新：**静默**检查（版本号没变就 1 个 5KB 请求），失败保持现状。
  unawaited(rt.gameInfo.check());

  // 任何框架级错误都落日志（灰板/崩溃不再无声）。
  // 注意：FlutterErrorDetails.toString() 在 release 下只回 toStringShort()，
  // 必须显式取 exceptionAsString/stack 才能看到真实异常。
  final prevOnError = FlutterError.onError;
  var lastErr = '';
  var suppressed = 0;
  var semanticsBugLogged = false;
  FlutterError.onError = (details) {
    final msg = details.exceptionAsString();
    final exc = details.exception;
    final stack = details.stack;
    // 上游 Flutter 3.47.x 的语义树空指针（flutter#195316 / #189908），
    // 与业务代码无关；只留一条 WARN，不刷 ERROR。
    if (_isUpstreamSemanticsBug(msg, stack)) {
      if (!semanticsBugLogged) {
        semanticsBugLogged = true;
        rt.log.warn(
          'flutter',
          '已知上游语义树空指针（flutter#195316，已忽略；升级 Flutter 后自动消失）',
        );
      }
      return;
    }
    if (msg == lastErr) {
      suppressed++;
      return;
    }
    if (suppressed > 0) {
      rt.log.error('flutter', '...同上重复错误 x$suppressed');
      suppressed = 0;
    }
    lastErr = msg;
    rt.log.error(
      'flutter',
      'FlutterError: $msg\nexception: $exc\n'
          'stack: ${stack?.toString().split('\n').take(12).join('\n')}',
    );
    prevOnError?.call(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    rt.log.error('flutter', '未捕获异常：$error\n$stack');
    return true;
  };
  // build/layout 抛异常时的兜底：显示错误文案，而不是一块灰。
  ErrorWidget.builder = (details) =>
      _ErrorBox(message: details.exceptionAsString());

  // 手机端在**第一帧之前**就把方向定好：放到 runApp 之后会先闪一下竖屏（桌面直接返回）。
  await applyScreenOrientation(landscape: rt.settings.landscape);

  runApp(
    ProviderScope(
      overrides: <Override>[
        runtimeProvider.overrideWithValue(rt),
        // 「启用横屏」初值来自落盘设置（Provider 默认 false 是给纯 widget 测试的）。
        landscapeProvider.overrideWith((ref) => rt.settings.landscape),
      ],
      child: const Zm5App(),
    ),
  );

  // 第一帧后再启动后台：此时 Shell 已注册「验证码窗口」回调，后台登录遇到
  // 验证码才有人可弹；识别器也先加载好，优先自动过。
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    try {
      await CaptchaOcr.ensureRegistered(log: rt.log);
    } finally {
      // 识别器加载失败也要启后台，不能因为验证码功能把日常卡死。
      rt.background.start();
    }
  });

  // 退出收尾：关窗口时优雅断开全部在线连接、落盘、关日志。
  // （`AppRuntime.close()` 之前全仓无人调用 = DEV 写明的退出路径是死代码。）
  //
  // 桌面端真正的关窗决定由 `desktop_lifecycle` 收（window_manager 拦截关闭按钮），
  // 这里保留的是框架级「请求退出」的兜底（例如系统注销 / 未来的 macOS 入口）。
  WidgetsBinding.instance.addObserver(_ExitHook(rt));

  // 托盘 / 关窗到托盘 / 开机自启：手机上一律 no-op，失败不影响启动。
  unawaited(_initDesktopLifecycle(rt));
}

/// 桌面生命周期接线（托盘 + 关窗拦截 + 开机自启）。
Future<void> _initDesktopLifecycle(AppRuntime rt) async {
  try {
    await initDesktopLifecycle(
      dataDir: rt.dataDir,
      // 窗口关闭 / 托盘「退出」都先走同一个确认框；`canTray` 由设置决定。
      onCloseRequested: () => requestAppExit(
        rt,
        canTray: rt.settings.closeToTray && desktopTrayAvailable,
      ),
      onExit: () async {
        await _shutdown(rt);
        // 收尾完成才拆窗口（拆窗口会让进程退出）。
        await quitDesktop();
      },
      onPauseAll: rt.background.pauseAll,
      log: (m) => rt.log.debug('desktop', m),
    );
    // 把落盘的「开机自启」应用到系统（读写注册表，失败忽略）。
    await setAutoStart(rt.settings.autoStart);
  } on Object catch (e) {
    rt.log.warn('desktop', '桌面托盘 / 开机自启初始化失败：$e');
  }
}

/// 全局只跑一次的退出收尾。
///
/// 关窗（window_manager）和框架「请求退出」（[_ExitHook]）可能各来一次 ——
/// `AppRuntime.close()` 不是幂等的（日志关两次、广播流关两次会抛），
/// 所以在这里做单次门闩。
Future<void>? _closing;

Future<void> _shutdown(AppRuntime rt) => _closing ??= _doShutdown(rt);

Future<void> _doShutdown(AppRuntime rt) async {
  try {
    await rt.close();
  } on Object {
    /* 退出路径：收尾失败不挡退出 */
  }
}

/// 监听框架级“请求退出”，在退出前跑一次 [AppRuntime.close]；
/// 顺带把「切后台 / 回前台」这两件事转给连接层与后台调度器。
class _ExitHook extends WidgetsBindingObserver {
  _ExitHook(this.rt);

  final AppRuntime rt;

  /// 回前台的恢复正在跑（避免连续 resume 叠加两份恢复）。
  bool _resuming = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (_resuming) return;
        _resuming = true;
        unawaited(_onResumed());
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        // 切后台：挂起「判死」看门狗（心跳照回）。**不碰后台队列** —— 手机端有前台
        // 服务保活时，后台照常跑（与 Windows 一致）。
        rt.registry.onAppPaused();
      case AppLifecycleState.inactive:
        // 下拉通知栏 / 来电：不算后台，什么都不做。
        break;
    }
  }

  /// 回前台：**先把连接判活 / 恢复跑完，再唤醒后台队列**。
  ///
  /// 顺序不能反：队列一旦先醒，就会在一条已死的连接上开跑，整轮任务全是超时失败。
  Future<void> _onResumed() async {
    try {
      await rt.registry.onAppResumed();
      // 回前台顺手对一次账：保活服务若在后台起失败 / 被停，这里是重试点
      // （只起服务，不重连；不 await，别拖慢后台队列恢复）。
      unawaited(rt.keepAlive.sync());
      rt.background.onAppResumed();
    } on Object catch (e) {
      rt.log.warn('conn', '回到前台恢复异常：$e');
    } finally {
      _resuming = false;
    }
  }

  @override
  Future<ui.AppExitResponse> didRequestAppExit() async {
    // 框架级“请求退出”（系统注销等）也要先问；有托盘时允许改成最小化。
    final action = await requestAppExit(
      rt,
      canTray: rt.settings.closeToTray && desktopTrayAvailable,
    );
    if (action == AppCloseAction.cancel) return ui.AppExitResponse.cancel;
    if (action == AppCloseAction.tray) {
      await hideToTray();
      return ui.AppExitResponse.cancel;
    }
    await _shutdown(rt);
    return ui.AppExitResponse.exit;
  }
}

/// 上游 Flutter 3.47.x 的已知错误：帧末重建无障碍语义树时
/// `_RenderObjectSemantics._buildSemanticsSubtree` 对空节点做 `!`
/// （flutter#195316 / #189908，PR #192724 修复中）。
bool _isUpstreamSemanticsBug(String msg, StackTrace? stack) {
  if (!msg.contains('Null check operator used on a null value')) return false;
  return (stack?.toString() ?? '')
      .contains('_RenderObjectSemantics._buildSemanticsSubtree');
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    // 固定深底、不跟主题：这是 `ErrorWidget.builder` 的兜底，build 抛异常时
    // 主题本身可能都没建起来（理由见 `Zm5Ink.fatalBg`）。
    color: Zm5Ink.fatalBg,
    alignment: Alignment.center,
    padding: const EdgeInsets.all(12),
    child: Text(
      message,
      maxLines: 8,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: Zm5Text.caption,
        color: Zm5Ink.fatalText,
      ),
    ),
  );
}
