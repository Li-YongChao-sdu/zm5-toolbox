import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/challenge_preview.dart';
import 'package:zm5/domain/challenge_target.dart';
import 'package:zm5/ui/widgets/param_dialog_shell.dart';
import 'package:zm5/ui/widgets/zm5_button.dart';

void main() {
  testWidgets('查询完成后启用确认；切换目标立即禁用', (tester) async {
    final refresh = ValueNotifier<int>(0);
    final queries = <Completer<Object?>>[];
    final preview = ChallengePreview(
      type: 'arena',
      actor: () => 1,
      unavailable: () => null,
      changed: () => refresh.value++,
      send: (_, _) {
        final query = Completer<Object?>();
        queries.add(query);
        return query.future;
      },
    );
    Map<String, Object?>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () async {
                result = await showTaskParamDialog(
                  context,
                  title: '对手资料',
                  okLabel: '运行',
                  initial: const {'opponent': 'recommend'},
                  refresh: refresh,
                  canSubmit: (v) => preview.readyFor(v['opponent']),
                  body: (_, values, setD) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(preview.message),
                      for (final mode in ['default', 'backup2'])
                        TextButton(
                          onPressed: () {
                            values['opponent'] = mode;
                            unawaited(preview.select(mode));
                            setD(() {});
                          },
                          child: Text(mode),
                        ),
                    ],
                  ),
                );
              },
              child: const Text('打开'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey<String>('param-dialog-ok'));
    await tester.tap(find.text('default'));
    await tester.pump();
    expect(tester.widget<Zm5Button>(confirm).onPressed, isNull);
    queries[0].complete({
      'code': 200,
      'userData': {'rid': kChallengeOpponents['default']!.rid, 'name': '默认玩家'},
    });
    await tester.pumpAndSettle();
    expect(tester.widget<Zm5Button>(confirm).onPressed, isNotNull);
    expect(find.textContaining('默认玩家'), findsOneWidget);
    await tester.tap(find.text('backup2'));
    await tester.pump();
    expect(tester.widget<Zm5Button>(confirm).onPressed, isNull);
    queries[1].complete({'code': 500});
    await tester.pumpAndSettle();
    expect(tester.widget<Zm5Button>(confirm).onPressed, isNull);
    expect(result, isNull);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    preview.dispose();
    refresh.dispose();
    expect(tester.takeException(), isNull);
  });
}
