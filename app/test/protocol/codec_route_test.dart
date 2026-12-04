import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/protocol/codec.dart';

/// 压缩路由（bit0=1，路由是 2 字节数字码）的解码。
///
/// 官方 `Message.decode` 在「非请求」时用 `Routedict.getName(code)` 把码还原成路由名；
/// 我们用握手字典还原，否则下游 `applyPush` 按名字比对会整条失效。
void main() {
  /// [flag][code:2 BE][body] 形式的推送帧。
  List<int> pushWithCode(int code, Object? body) {
    final raw = utf8.encode(jsonEncode(body ?? const <String, Object?>{}));
    return <int>[
      (msgPush << msgTypeShift) | compressRouteMask,
      (code >> 8) & 0xff,
      code & 0xff,
      ...raw,
    ];
  }

  test('压缩路由：给了字典就还原成路由名', () {
    final m = decodeMessage(
      pushWithCode(42, const <String, Object?>{'a': 1}),
      routeByCode: <int, String>{42: 'onQuestFinish'},
    );
    expect(m.type, msgPush);
    expect(m.route, 'onQuestFinish');
  });

  test('压缩路由：没字典时保留数字码（不崩、不误判）', () {
    final m = decodeMessage(pushWithCode(42, const <String, Object?>{'a': 1}));
    expect(m.route, 42);
  });

  test('未压缩路由（字符串）不受字典影响', () {
    final bytes = encodeMessage(0, msgNotify, 'scene.userHandler.clientClick',
        const <String, Object?>{});
    final m = decodeMessage(bytes, routeByCode: <int, String>{42: 'x'});
    expect(m.route, 'scene.userHandler.clientClick');
  });
}
