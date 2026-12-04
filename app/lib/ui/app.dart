import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bootstrap.dart';
import 'nav.dart';
import 'shell.dart';
import 'theme.dart';

class Zm5App extends ConsumerWidget {
  const Zm5App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'zm5日常助手',
      debugShowCheckedModeBanner: false,
      navigatorKey: rootNavKey,
      theme: buildLightTheme(),
      darkTheme: buildDarkTheme(),
      themeMode: mode,
      home: const Shell(),
    );
  }
}
