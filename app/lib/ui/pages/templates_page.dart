import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/templates_page_controller.dart';
import '../tokens.dart';
import '../widgets/compact_tab_bar.dart';
import '../widgets/templates/defaults_templates_pane.dart';
import '../widgets/templates/plan_templates_pane.dart';

/// 高级页：二级 Tab「方案模板 / 刷图设置」。
class TemplatesPage extends ConsumerWidget {
  const TemplatesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(
      templatesPageControllerProvider.select((s) => s.tab),
    );
    final ctl = ref.read(templatesPageControllerProvider.notifier);
    return Padding(
      padding: const EdgeInsets.all(Gaps.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          CompactTabBar(
            keyPrefix: 'template-tab',
            items: const <CompactTabItem>[
              CompactTabItem(key: 'plan', label: '方案模板'),
              CompactTabItem(key: 'defaults', label: '刷图设置'),
            ],
            selectedKey: switch (tab) {
              TemplateTab.plan => 'plan',
              TemplateTab.defaults => 'defaults',
            },
            onSelected: (k) => ctl.selectTab(
              k == 'defaults' ? TemplateTab.defaults : TemplateTab.plan,
            ),
          ),
          const SizedBox(height: Gaps.sm),
          Expanded(
            child: switch (tab) {
              TemplateTab.plan => const PlanTemplatesPane(),
              TemplateTab.defaults => const DefaultsTemplatesPane(),
            },
          ),
        ],
      ),
    );
  }
}
