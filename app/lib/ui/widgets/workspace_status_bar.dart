import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../../core/app_version.dart';
import '../nav.dart';
import '../theme.dart';

/// 底部状态栏：**只读**显示「当前账号 · 当前存档 · 在线」，右下角是程序版本。
///
/// 切换只在「账号」页做；这里只显示，点击=去「账号」页。
/// 右下角显示的是**zm5日常助手自己的版本号**（[kAppVersion]）；游戏配置版本在
/// 设置页「配置更新」里看。
class WorkspaceStatusBar extends ConsumerWidget {
  const WorkspaceStatusBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cur = ref.watch(currentAccountProvider);
    final slotInfo = ref.watch(currentSlotProvider);
    final rt = ref.read(runtimeProvider);
    final online = cur != null && rt.registry.isOnline(cur.id);

    final roles = slotInfo?.rolesLabel ?? '';
    final lv = slotInfo?.roleLevel ?? 0;

    final account = cur?.label ?? '未选择账号';
    final slot = slotInfo == null
        ? (online ? '未选档 —— 去「存档」点一个档进入' : '')
        : '档${slotInfo.index}'
              '${roles.isEmpty ? '' : ' · $roles'}'
              '${lv > 0 ? ' Lv.$lv' : ''}';
    final status = cur == null ? '' : (online ? '在线' : '未登录');
    final text = [
      account,
      if (slot.isNotEmpty) slot,
      if (status.isNotEmpty) status,
    ].join(' · ');

    return ListenableBuilder(
      listenable: rt.background,
      builder: (context, _) {
        final bgCount =
            rt.background.scheduleStates.length +
            rt.background.queueItems.length;
        return Material(
          color:
              Theme.of(context).appBarTheme.backgroundColor ??
              Theme.of(context).colorScheme.surface,
          child: InkWell(
            onTap: () => ref.read(navIndexProvider.notifier).state = 0,
            child: SizedBox(
              height: kStatusBarHeight,
              child: Row(
                children: [
                  const SizedBox(width: 10),
                  Icon(
                    online ? Icons.circle : Icons.circle_outlined,
                    size: 9,
                    color: online ? context.zc.ok : context.zc.muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: Zm5Text.bodySm,
                        color: context.zc.muted,
                      ),
                    ),
                  ),
                  // 有定时/后台队列时补一个「⏱N」；点击直接去后台页。
                  // 行高不变（22），只是多一小段文字。
                  if (bgCount > 0)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => ref.read(navIndexProvider.notifier).state =
                          kBackgroundPageIndex,
                      child: Tooltip(
                        message: '查看后台任务',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            '· ⏱$bgCount',
                            style: TextStyle(
                              fontSize: Zm5Text.bodySm,
                              color: context.zc.muted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  // 程序版本（一键日常自身）。游戏配置版本挪到设置页「配置更新」。
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(
                      'v$kAppVersion',
                      style: TextStyle(
                        fontSize: Zm5Text.caption,
                        color: context.zc.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
