import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../core/app_version.dart';
import '../../domain/gameinfo.dart';
import '../../domain/ticket.dart';
import '../../platform/autostart_guide.dart';
import '../../platform/capability.dart';
import '../../platform/desktop_lifecycle.dart';
import '../../platform/keep_alive.dart';
import '../../platform/log_share.dart';
import '../../platform/login_browser.dart';
import '../../platform/open.dart';
import '../../platform/screen_orientation.dart';
import '../theme.dart';
import '../widgets/hint_icon.dart';
import '../widgets/section_header.dart';
import '../widgets/toast.dart';
import '../widgets/zm5_button.dart';
import '../widgets/zm5_switch.dart';
import 'changelog_page.dart';

/// 设置：执行参数 + 平台能力 + 数据目录。
///
/// `ConsumerStatefulWidget`：每个控件都**直接读 `SettingsRepo` 的实时值**，
/// 改完必须 `setState` 让本页重读一次。早年是纯 `ConsumerWidget`，写设置不
/// 通知 UI → 开关的 value 停在旧值上，拖动/点击后「弹回原位」像改不了。
class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

/// 「每日请求上限」允许填的最大值（一亿）。
///
/// 与任务参数的 `max: 1000000`（= 不设限）同一思路，只是这里再放宽两个数量级：
/// 它就是个熔断阈值，用户想设多大都该让他设。**别再写回 100000**：那是默认值
/// 不是上限 —— 写死会让人设大值时被静默夹回，输入框却还显示原数，
/// 切页回来又「变回去」（2026-11-09 用户报的就是这个）。
const int kDailyLimitMax = 100000000;

class _SettingsPageState extends ConsumerState<SettingsPage>
    with WidgetsBindingObserver {
  /// 「高级」折叠区默认收起：技术参数（请求间隔 / 领取并发）平时不占地方。
  bool _advanced = false;

  /// 保活自检结果（**future 必须缓存**）。
  ///
  /// 如果在 build 里现造 future，FutureBuilder 每次重建都会看到"换了一个 future"
  /// → 完成 → 重建 → 再造一个 …… 变成不停查询的死循环。所以这里存一份，
  /// 只在从系统设置页回来 / 点完授权后主动刷新。
  Future<KeepAliveStatus?>? _kaStatus;

  /// 厂商名（原生 `Build.MANUFACTURER`）：只用来选「后台启动」的菜单路径文案。
  String _manufacturer = '';

  /// 「后台启动」跳转后给用户的一句结果（**不代表已开启** —— 厂商没有读取接口）。
  String? _autoStartTip;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(
      KeepAliveBridge.manufacturer().then((m) {
        if (mounted) setState(() => _manufacturer = m);
      }),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 从系统设置页 / 授权框回来时自动复查，用户不用手动刷新。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshKeepAlive();
  }

  void _refreshKeepAlive() {
    if (!mounted) return;
    setState(() => _kaStatus = KeepAliveBridge.status());
  }

  /// 系统弹框是异步的：等用户点完再复查一次。
  Future<void> _waitAndRefresh() async {
    await Future<void>.delayed(const Duration(milliseconds: 900));
    _refreshKeepAlive();
  }

  /// 设置改动后：从 SettingsRepo 重新读值重建本页。
  void _changed() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final rt = ref.watch(runtimeProvider);
    final s = rt.settings;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _section(context, '外观'),
        _card(
          children: [
            _themeModeTile(context, ref),
            // 只有手机有可旋转的屏幕：桌面（Windows / macOS / Linux）连这一项都不渲染，
            // 免得用户以为「开了没反应」。
            if (PlatformCapability.isMobile)
              _switch(
                context,
                ref,
                '启用横屏',
                '固定横屏显示；关掉跟随手机自动旋转（桌面无效）',
                s.landscape,
                (v) {
                  s.landscape = v;
                  // 立即生效，不必重启：`SystemChrome` 会当场改当前 Activity 的方向。
                  applyScreenOrientation(landscape: v);
                  // 同步运行时镜像：布局分档（导航形态 / 双栏）当场切换到横屏布局。
                  ref.read(landscapeProvider.notifier).state = v;
                  _changed();
                },
              ),
          ],
        ),
        // 安卓：后台保活（桌面进程本来就不会被冻；iOS 没有前台服务，不渲染点了没反应的开关）。
        if (PlatformCapability.isAndroid) ...[
          const SizedBox(height: 10),
          _section(context, '手机后台'),
          _card(
            children: [
              _switch(
                context,
                ref,
                '后台保持在线',
                '有账号在线就一直保持连接：切后台 / 锁屏也不掉线，在线时长继续累计'
                    '（安卓通知栏会常驻一条提示；关掉则进程可能被系统冻结，'
                    '回前台时会自动重连一次）',
                rt.settings.onlineKeepAlive,
                (v) {
                  rt.settings.onlineKeepAlive = v;
                  rt.keepAlive.enabled = v;
                  unawaited(rt.keepAlive.sync());
                  _changed();
                },
              ),
              _keepAliveCheck(context),
              _autoStartGuideRow(context),
            ],
          ),
        ],
        // 托盘 / 开机自启只对桌面有意义：手机上不渲染这两项（不做「点了没反应」的开关）。
        if (PlatformCapability.isDesktop) ...[
          const SizedBox(height: 10),
          _section(context, '启动与关闭'),
          _card(
            children: [
              _switch(
                context,
                ref,
                '关闭窗口时最小化到托盘',
                '点关闭按钮时提供「最小化到托盘」选项；关闭后程序留在托盘继续跑定时 / 候领 / 循环',
                s.closeToTray,
                (v) {
                  s.closeToTray = v;
                  unawaited(setCloseToTray(v));
                  _changed();
                },
              ),
              _switch(
                context,
                ref,
                '开机自启',
                '登录 Windows 后自动启动本程序',
                s.autoStart,
                (v) {
                  // 先落设置再写系统自启项：注册表失败时用户至少能看到开关状态。
                  s.autoStart = v;
                  unawaited(setAutoStart(v));
                  _changed();
                },
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        _section(context, '执行'),
        _card(
          children: [
            _switch(
              context,
              ref,
              '危险步骤跑前二次确认',
              '日常清单里命中危险路由（点券 / 不可逆）时，跑之前弹一次总确认框',
              s.confirmDanger,
              (v) {
                s.confirmDanger = v;
                _changed();
              },
            ),
            _num(
              context,
              ref,
              '并发账号数',
              '同时跑几个账号（1–10）；同一账号的多个存档始终串行（避免顶号）',
              s.concurrency,
              1,
              10,
              (v) => s.concurrency = v,
            ),
            _num(
              context,
              ref,
              '每日请求上限',
              '按账号按天计数：达到后本账号当天不再发包（熔断，默认 100000）',
              s.dailyLimit,
              100,
              kDailyLimitMax,
              (v) => s.dailyLimit = v,
            ),
            // 点券 = 开关 + 一份数值（用户 2026-10-26 定稿）。
            // 开（禁止使用点券，默认）→ 注入 0：任何扣费当场熔断；
            // 关（允许使用）→ 注入下面的「点券使用上限」。预算与熔断走同一个数。
            Zm5SwitchTile(
              key: const ValueKey<String>('auto-ticket-policy'),
              title: const Text(
                '禁止使用点券',
                style: TextStyle(fontSize: Zm5Text.body),
              ),
              value: s.spendMode == SpendMode.freeOnly,
              onChanged: (v) {
                s.spendMode = v ? SpendMode.freeOnly : SpendMode.dailyBudget;
                s.save();
                _changed();
              },
            ),
            _num(
              context,
              ref,
              '点券使用上限',
              '',
              s.dailyTicketLimit,
              0,
              10000,
              (v) => s.dailyTicketLimit = v,
              // 禁止使用时这格不生效，置灰；关掉开关（允许使用）后才可编辑。
              enabled: s.spendMode != SpendMode.freeOnly,
            ),
          ],
        ),
        const SizedBox(height: 10),
        _advancedPane(context, ref),
        const SizedBox(height: 10),
        _section(context, '登录'),
        _card(
          children: [
            _switch(
              context,
              ref,
              '隐身浏览器登录（推荐）',
              '无窗口用浏览器内核登录（真指纹）；限流时才询问是否开可见窗口',
              s.silentBrowserLogin,
              (v) {
                s.silentBrowserLogin = v;
                LoginBrowser.setSilentEnabled(v);
                _changed();
              },
            ),
            // 对齐官方客户端：启动不做登录、零校验，点「登录」才登录 ——
            // 「启动自动登录」开关已删除。
          ],
        ),
        const SizedBox(height: 10),
        _section(context, '配置更新'),
        _card(children: [_gameInfo(context, ref)]),
        const SizedBox(height: 10),
        _section(context, '数据'),
        _card(
          children: [
            ListTile(
              dense: true,
              title: const Text(
                '数据目录',
                style: TextStyle(fontSize: Zm5Text.body),
              ),
              subtitle: Text(
                rt.dataDir,
                style: const TextStyle(
                  fontSize: Zm5Text.caption,
                  fontFamily: 'Consolas',
                  fontFamilyFallback: <String>[kAppFontFamily, 'monospace'],
                ),
              ),
              trailing: const Icon(Icons.folder_open, size: 18),
              onTap: () async {
                await _open(rt.dataDir, ref, context);
              },
            ),
            if (rt.log.logPath != null)
              if (PlatformCapability.isAndroid)
                // 安卓没有文件管理器可打开：改为系统分享导出（含上一份 .1，头部带版本/设备）。
                ListTile(
                  dense: true,
                  title: const Text(
                    '导出日志',
                    style: TextStyle(fontSize: Zm5Text.body),
                  ),
                  subtitle: Text(
                    '把日志分享到微信 / QQ / 邮件等，便于排查掉线等问题',
                    style: TextStyle(
                      fontSize: Zm5Text.captionSm,
                      color: context.zc.muted,
                    ),
                  ),
                  trailing: const Icon(Icons.ios_share, size: 18),
                  onTap: () async {
                    final logPath = rt.log.logPath!;
                    final ok = await shareLogFile(
                      path: logPath,
                      prevPath: '$logPath.1',
                      version: kAppVersion,
                    );
                    if (!context.mounted) return;
                    if (!ok) {
                      showTopToast(context, '导出失败：暂无日志文件', danger: true);
                    }
                  },
                )
              else
                ListTile(
                  dense: true,
                  title: const Text(
                    '日志文件',
                    style: TextStyle(fontSize: Zm5Text.body),
                  ),
                  subtitle: Text(
                    rt.log.logPath!,
                    style: const TextStyle(
                      fontSize: Zm5Text.caption,
                      fontFamily: 'Consolas',
                      fontFamilyFallback: <String>[kAppFontFamily, 'monospace'],
                    ),
                  ),
                  trailing: const Icon(Icons.article_outlined, size: 18),
                  onTap: () => _open(rt.log.logPath!, ref, context),
                ),
            ListTile(
              dense: true,
              title: Text(
                '危险路由：${rt.guard.spendTicket.length} 条点券 / '
                '${rt.guard.irreversible.length} 条不可逆',
                style: const TextStyle(fontSize: Zm5Text.body),
              ),
              subtitle: const Text(
                'assets/routes/guard.json',
                style: TextStyle(fontSize: Zm5Text.caption),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _section(context, '关于'),
        _card(
          children: [
            ListTile(
              dense: true,
              title: const Text(
                '更新日志',
                style: TextStyle(fontSize: Zm5Text.body),
              ),
              subtitle: Text(
                '当前版本 v$kAppVersion',
                style: TextStyle(
                  fontSize: Zm5Text.captionSm,
                  color: context.zc.muted,
                ),
              ),
              trailing: const Icon(Icons.chevron_right, size: 18),
              onTap: () => showChangelogPage(context),
            ),
            ListTile(
              dense: true,
              title: const Text(
                '执行参数摘要',
                style: TextStyle(fontSize: Zm5Text.body),
              ),
              subtitle: Text(
                '并发 ${s.concurrency} · 每日请求 ${s.dailyLimit} · '
                '限流 ${s.minIntervalMs}ms · '
                '点券${s.spendMode == SpendMode.dailyBudget ? '上限 ${s.dailyTicketLimit}' : '禁止'} · '
                '领取并发 ${s.dropClaimConcurrency} · '
                '危险确认${s.confirmDanger ? '开' : '关'}',
                style: const TextStyle(fontSize: Zm5Text.captionSm),
              ),
            ),
            const ListTile(
              dense: true,
              title: Text('数据与隐私', style: TextStyle(fontSize: Zm5Text.body)),
              subtitle: Text(
                '账号、清单、日志全部只存本机数据目录，不上传任何服务器。',
                style: TextStyle(fontSize: Zm5Text.captionSm),
              ),
            ),
            // 「开发约定」（docs/DEV.md 的 P0/P1/P2/P3）已按用户要求删掉：
            // 那是给开发看的内部约定，用户看不懂也不需要。
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Future<void> _open(String path, WidgetRef ref, BuildContext context) async {
    final ok = await openPath(path);
    if (!context.mounted) return;
    if (!ok) {
      showTopToast(context, '打开失败：$path', danger: true);
    }
  }

  // ------------------------------------------------------------------

  Widget _themeModeTile(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return ListTile(
      dense: true,
      title: _label(context, '主题模式', '浅色 / 深色 / 跟随系统；Windows 标题栏一起变'),
      trailing: SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        style: const ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        segments: const [
          ButtonSegment(value: ThemeMode.system, label: Text('系统')),
          ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
          ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
        ],
        selected: <ThemeMode>{mode},
        onSelectionChanged: (s) =>
            ref.read(themeModeProvider.notifier).set(s.first),
      ),
    );
  }

  Widget _section(BuildContext context, String t, {Widget? trailing}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(Gaps.xs, Gaps.sm, Gaps.xs, 6),
        child: SectionHeader(t, trailing: trailing),
      );

  Widget _card({required List<Widget> children}) => Card(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: children),
    ),
  );

  /// 标题 + 问号提示：**长说明不占整行**（`subtitle` 只留给动态数据）。
  ///
  /// 问号走共用控件 [HintIcon] —— 点一下（手机）/ 悬停（桌面）都能弹出说明，
  /// 热区 ≥28dp 手指点得中（原来 13dp 的图标在手机上点不到）。
  Widget _label(BuildContext context, String title, String hint) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: Text(
          title,
          style: const TextStyle(fontSize: Zm5Text.body),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      // 没有说明就不画问号（空 Tooltip 只剩一个摆设图标）。
      if (hint.trim().isNotEmpty) ...[
        const SizedBox(width: Gaps.xs),
        HintIcon(hint),
      ],
    ],
  );

  Widget _switch(
    BuildContext context,
    WidgetRef ref,
    String title,
    String hint,
    bool value,
    ValueChanged<bool> set,
  ) => Zm5SwitchTile(
    title: _label(context, title, hint),
    value: value,
    onChanged: (v) {
      set(v);
      ref.read(runtimeProvider).settings.save();
    },
  );

  /// 「后台自检」：只列** App 能自动检查 / 自动申请**的三项。
  ///
  /// 厂商的「应用启动管理 / 速冻 / 锁后台」没有公开接口，App 既查不到也改不了，
  /// 这里不列、不引导（列了也只能让用户自己去翻系统设置）。
  ///
  /// 每一项都是「系统真的允许了吗」，不是「我们有没有申请」—— 显示与事实一致，
  /// 断线排查时用户截图就能对上。
  Widget _keepAliveCheck(BuildContext context) => FutureBuilder<KeepAliveStatus?>(
    future: _kaStatus ??= KeepAliveBridge.status(),
    builder: (context, snap) {
      final st = snap.data;
      if (snap.connectionState != ConnectionState.done) {
        return _kaTile(context, status: '正在检查后台状态…');
      }
      if (st == null) {
        return _kaTile(context, status: '查不到系统状态（不影响任务运行）');
      }
      return Column(
        children: [
          _kaTile(
            context,
            title: '保活通知',
            hint: '有账号在线时通知栏会常驻一条提示；关掉通知不影响连接，只是看不到它。',
            status: st.notifications ? '已允许' : '未允许 —— 看不到保活提示',
            action: st.notifications ? null : '去允许',
            onAction: () async {
              await KeepAliveBridge.requestNotifications();
              await _waitAndRefresh();
            },
          ),
          _kaTile(
            context,
            title: '允许后台联网',
            hint: '系统灭屏静止一段时间后会掐后台网络；加入白名单后后台才一直连得上。',
            status: st.batteryIgnored
                ? '已加入白名单'
                : '未加入 —— 灭屏久了可能断线',
            action: st.batteryIgnored ? null : '去允许',
            onAction: () async {
              await KeepAliveBridge.requestBatteryExemption();
              await _waitAndRefresh();
            },
          ),
          _kaTile(
            context,
            title: '后台流量',
            hint: '系统开了「省流量 / 限制后台流量」时，切到后台会被直接断网。',
            status: st.dataRestricted
                ? '已被系统限制 —— 切后台可能断网'
                : '不受限制',
            action: st.dataRestricted ? '去设置' : null,
            onAction: KeepAliveBridge.openBackgroundDataSettings,
          ),
          // 只有真被限制时才出现：这种情况提示了也只能在应用信息里关，没有直达入口。
          if (st.backgroundRestricted)
            _kaTile(
              context,
              title: '后台运行',
              hint: '「应用信息 → 限制后台运行」被勾上了，系统随时可能冻结本应用；'
                  '需要到应用信息里手动取消。',
              status: '被系统限制',
            ),
        ],
      );
    },
  );

  /// 「后台启动」：厂商系统设置里的一项，**App 查不到也改不了**。
  ///
  /// 只做两件事：给菜单路径（认不出厂商就给通用路径）+ 一个「去开启」直达按钮
  /// （先试厂商页面，失败退应用详情页）。状态永远不写"已开启"，因为无从得知。
  Widget _autoStartGuideRow(BuildContext context) => _kaTile(
    context,
    title: '后台启动（系统设置）',
    hint: '这里查不到是否已开启（系统没有开放检查入口），只能带你去设置里手动打开。',
    // 菜单路径直接显示出来（不塞进问号里）：这是用户唯一能照做的指引。
    status: _autoStartTip ?? autoStartMenuPath(autoStartVendorOf(_manufacturer)),
    action: '去开启',
    onAction: _openAutoStart,
  );

  Future<void> _openAutoStart() async {
    final r = await KeepAliveBridge.openAutoStartSettings();
    ref.read(runtimeProvider).log.debug('keepalive', '打开后台启动页：$r');
    if (!mounted) return;
    setState(() {
      _autoStartTip = switch (r) {
        'startup' => '已打开系统设置页面；开启后返回即可（这里无法自动确认）',
        'details' => '没有直达页面，已打开应用详情页，请从「电池 / 权限」里打开后台运行',
        _ => '没找到对应的系统设置页，请到「设置 → 应用」里手动找本应用',
      };
    });
  }

  /// 自检的一行：[title] 为空则整行显示 [status] 这一句话（加载中 / 查不到）。
  Widget _kaTile(
    BuildContext context, {
    String? title,
    String status = '',
    String hint = '',
    String? action,
    Future<void> Function()? onAction,
  }) => ListTile(
    dense: true,
    title: title == null
        ? Text(status, style: const TextStyle(fontSize: Zm5Text.body))
        : _label(context, title, hint),
    subtitle: title == null
        ? null
        : Text(
            status,
            style: TextStyle(fontSize: Zm5Text.micro, color: context.zc.muted),
          ),
    trailing: (action == null || onAction == null)
        ? null
        : Zm5Button(
            label: action,
            kind: Zm5ButtonKind.ghost,
            onPressed: onAction,
          ),
  );

  /// 数值输入行。[enabled] = false 时输入框置灰（值照旧显示，但改不了）。
  Widget _num(
    BuildContext context,
    WidgetRef ref,
    String title,
    String hint,
    int value,
    int min,
    int max,
    ValueChanged<int> set, {
    bool enabled = true,
  }) => ListTile(
    dense: true,
    title: _label(context, title, _numHint(hint, min, max)),
    trailing: SizedBox(
      width: 110,
      child: TextFormField(
        initialValue: '$value',
        key: ValueKey('$title-$value'),
        enabled: enabled,
        textAlign: TextAlign.right,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(isDense: true),
        onFieldSubmitted: (t) => _applyNum(t, min, max, set, ref, commit: true),
        onChanged: (t) => _applyNum(t, min, max, set, ref),
      ),
    ),
  );

  /// 数值项的提示文案：原有说明 + 取值范围。
  ///
  /// **hint 为空 → 连范围也不加**（返回空串 = 不画问号）。点券两行是用户
  /// 2026-10-26 明确要求「不带问号」的，不能因为加范围提示又冒出个问号。
  ///
  /// 没有范围提示时，用户输入超上限只能看到「值没生效」，判不出是上限卡住
  /// （每日请求上限 1000000 被夹回 100000 那次就是这样）。
  String _numHint(String hint, int min, int max) {
    if (hint.trim().isEmpty) return '';
    return '$hint\n可填 $min ~ $max';
  }

  void _applyNum(
    String text,
    int min,
    int max,
    ValueChanged<int> set,
    WidgetRef ref, {
    bool commit = false,
  }) {
    final v = int.tryParse(text.trim());
    if (v == null) return;
    if (v < min || v > max) {
      // **越界不在打字途中落盘**：否则会把用户正在输入的大数悄悄写成上限，
      // 而输入框还显示原样（`onChanged` 不重建）→ 切个页面回来「变回去」。
      // 提交（回车）时再夹回并重建，把真实生效值显示出来。
      if (commit) {
        set(v < min ? min : max);
        ref.read(runtimeProvider).settings.save();
        _changed();
      }
      return;
    }
    set(v);
    ref.read(runtimeProvider).settings.save();
    // 提交（回车）时重建：把夹持后的值显示出来，并同步「执行参数摘要」。
    // 逐键打字不重建 —— 那会换 key 换掉输入框、丢焦点。
    if (commit) _changed();
  }

  /// 「高级」折叠区：技术参数（请求间隔 / 掉落领取并发），默认收起。
  ///
  /// 整行都是点击区 —— 共用控件 `CollapsibleHeader`（与刷图编辑器同一条带子）。
  Widget _advancedPane(BuildContext context, WidgetRef ref) {
    final s = ref.watch(runtimeProvider).settings;
    return _card(
      children: [
        CollapsibleHeader(
          key: const ValueKey<String>('settings-advanced-toggle'),
          title: '高级',
          expanded: _advanced,
          onToggle: () => setState(() => _advanced = !_advanced),
        ),
        if (_advanced) ...[
          _num(
            context,
            ref,
            '单请求最小间隔（毫秒）',
            '两条请求之间至少隔这么久，避免发太快被服务器限流',
            s.minIntervalMs,
            0,
            3000,
            (v) => s.minIntervalMs = v,
          ),
          _num(
            context,
            ref,
            '掉落领取并发',
            '同一时刻最多几件掉落领取在飞（默认 256；1 = 一件一件领，很慢）。'
                '越大刷图越快，但更吃网络',
            s.dropClaimConcurrency,
            1,
            256,
            (v) => s.dropClaimConcurrency = v,
          ),
        ],
      ],
    );
  }

  /// 「配置更新」：当前版本 / 进度条 / 检查更新 / 全量拉取。
  ///
  /// 一条链、零启发式（`docs/archive/DAILY-PLAN.md` §7）；失败 = 保持现状。
  Widget _gameInfo(BuildContext context, WidgetRef ref) {
    final gi = ref.read(runtimeProvider).gameInfo;
    return ValueListenableBuilder<GameInfoUpdate>(
      valueListenable: gi.update,
      builder: (context, u, _) => ValueListenableBuilder<GameInfoState?>(
        valueListenable: gi.snapshot,
        builder: (context, snap, _) {
          final sub = snap == null
              ? '${gi.originLabel}（未联网更新过）'
              : '${gi.originLabel} · 资源 ${snap.resourceDate} · '
                    '${_time(snap.fetchedAt)}';
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                dense: true,
                title: Text(
                  '当前版本 ${gi.displayVersion}',
                  style: const TextStyle(fontSize: Zm5Text.body),
                ),
                subtitle: Text(
                  sub,
                  style: TextStyle(
                    fontSize: Zm5Text.micro,
                    color: context.zc.muted,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Zm5Button(
                      label: '检查更新',
                      kind: Zm5ButtonKind.ghost,
                      onPressed: u.busy ? null : gi.check,
                    ),
                    const SizedBox(width: Gaps.xs),
                    Zm5Button(
                      label: '全量拉取',
                      kind: Zm5ButtonKind.tonal,
                      onPressed: u.busy ? null : gi.refresh,
                    ),
                  ],
                ),
              ),
              if (u.stage != GameInfoStage.idle)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (u.busy)
                        LinearProgressIndicator(
                          value: u.fraction > 0 ? u.fraction : null,
                        ),
                      Text(
                        u.failed ? '${u.detail}：${u.error}' : u.detail,
                        style: TextStyle(
                          fontSize: Zm5Text.micro,
                          color: u.failed
                              ? Theme.of(context).colorScheme.error
                              : context.zc.muted,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static String _time(DateTime t) {
    final l = t.toLocal();
    String two(int v) => '$v'.padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }
}
