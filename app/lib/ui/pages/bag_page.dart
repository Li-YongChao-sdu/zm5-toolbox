import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap.dart';
import '../widgets/bag_pane.dart';
import '../widgets/empty_state.dart';

/// 背包页：**当前存档**的 背包 + 资产（数据来自会话内存镜像，§0.3）。
///
/// 存档的切换只在「账号」页做；这里只读当前存档。
class BagPage extends ConsumerWidget {
  const BagPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(currentAccountProvider);
    final slot = ref.watch(currentSlotProvider);
    // 存档镜像（背包/资产）变了 → 重算（P4：权威源一处发通知，这里一处收）。
    ref.watch(mirrorRevisionProvider);
    if (a == null) {
      return const Card(
        child: EmptyState(
          message: '还没有选择账号和存档',
          icon: Icons.backpack_outlined,
        ),
      );
    }
    return Card(child: BagPane(account: a, slotIndex: slot?.index));
  }
}
