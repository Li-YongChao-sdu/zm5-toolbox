import 'package:flutter/material.dart';

import '../../core/app_version.dart';
import '../../core/changelog.dart';
import '../theme.dart';
import '../widgets/empty_state.dart';

/// 更新日志页（设置 → 关于 → 更新日志）：按版本倒序列出改了些什么。
///
/// 数据来自内置资产 `assets/changelog.json`（[loadChangelog]）：日志读不出来
/// 就显示一句空态，不弹错误 —— 它只是说明文字。
class ChangelogPage extends StatefulWidget {
  const ChangelogPage({super.key});

  @override
  State<ChangelogPage> createState() => _ChangelogPageState();
}

class _ChangelogPageState extends State<ChangelogPage> {
  List<Release>? _releases;

  @override
  void initState() {
    super.initState();
    loadChangelog().then((r) {
      if (mounted) setState(() => _releases = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final releases = _releases;
    return Scaffold(
      appBar: AppBar(
        title: const Text('更新日志'),
        // 窄屏（手机）详情页要给返回按钮留位置 —— AppBar 自带，无需额外处理。
      ),
      body: releases == null
          ? const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : releases.isEmpty
              ? const EmptyState(
                  message: '没有可显示的更新日志',
                  icon: Icons.inbox_outlined,
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(
                      Gaps.md, Gaps.sm, Gaps.md, Gaps.xl),
                  itemCount: releases.length + 1,
                  itemBuilder: (context, i) => i == 0
                      ? _header(context)
                      : _release(context, releases[i - 1]),
                ),
    );
  }

  Widget _header(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: Gaps.md),
        child: Row(
          children: [
            Text(
              '当前版本 v$kAppVersion',
              style: const TextStyle(fontSize: Zm5Text.body, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      );

  Widget _release(BuildContext context, Release r) => Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gaps.md, Gaps.md, Gaps.md,
              Gaps.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 版本行：版本号 + 日期（窄屏会换行，用 Wrap 不用 Row，免得挤爆）。
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Gaps.sm,
                runSpacing: Gaps.xs,
                children: [
                  Text(
                    'v${r.version}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    r.date,
                    style: TextStyle(fontSize: Zm5Text.captionSm, color: context.zc.muted),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                r.title,
                style: const TextStyle(fontSize: Zm5Text.body, height: 1.35),
              ),
              if (r.features.isNotEmpty)
                _section(context, '新增功能', r.features, context.zc.info),
              if (r.fixes.isNotEmpty)
                _section(context, 'bug修复', r.fixes, context.zc.fail),
              if (r.improvements.isNotEmpty)
                _section(context, '功能优化', r.improvements, context.zc.muted),
            ],
          ),
        ),
      );

  /// 一节（小标题 + 条目）。**空的节根本不画** —— 免得留个没内容的空标题。
  Widget _section(
    BuildContext context,
    String title,
    List<String> items,
    Color color,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 9, bottom: 2),
            child: Text(
              title,
              style: TextStyle(
                fontSize: Zm5Text.bodySm,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
          for (final it in items) _bullet(context, it),
        ],
      );

  Widget _bullet(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5, right: 6),
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  color: context.zc.muted,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: Zm5Text.bodySm,
                  height: 1.4,
                  color: context.zc.muted,
                ),
              ),
            ),
          ],
        ),
      );
}

/// 打开更新日志页（设置页入口用；`Navigator.push` 一行收口）。
Future<void> showChangelogPage(BuildContext context) => Navigator.of(context)
    .push<void>(MaterialPageRoute<void>(builder: (_) => const ChangelogPage()));
