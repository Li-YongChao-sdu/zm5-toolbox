import 'package:flutter/material.dart';

import 'pet_training_page.dart';
import 'teacher_trial_page.dart';
import 'toolbox_extras_page.dart';

/// 已迁移工具的独立入口，执行状态由运行时服务持有。
class ToolboxPage extends StatelessWidget {
  const ToolboxPage({super.key});

  @override
  Widget build(BuildContext context) => const DefaultTabController(
    length: 3,
    child: Column(
      children: [
        TabBar(
          tabs: [
            Tab(text: '师徒试炼'),
            Tab(text: '益灵花'),
            Tab(text: '其他工具'),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              TeacherTrialPage(),
              PetTrainingPage(),
              ToolboxExtrasPage(),
            ],
          ),
        ),
      ],
    ),
  );
}
