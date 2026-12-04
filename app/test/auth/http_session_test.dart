import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/auth/http_session.dart';

void main() {
  test('响应超时：服务端连上但不回包 → 抛 TimeoutException，不无限挂起', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    // 接受连接但**故意不回包**（模拟半开/卡住的服务端）。
    server.listen((req) {});
    addTearDown(() => server.close(force: true));

    final s = HttpSession(timeout: const Duration(milliseconds: 300));
    await expectLater(
      s.get('http://127.0.0.1:${server.port}/'),
      throwsA(isA<TimeoutException>()),
    );
    await s.close();
  }, timeout: const Timeout(Duration(seconds: 5)));

  test('cookie 按域发送：A 设的 host-only cookie 不会发给 B；手动 setCookie 是泛域', () async {
    final a = await HttpServer.bind('localhost', 0);
    final b = await HttpServer.bind('127.0.0.1', 0);
    final gotB = <String?>[];
    a.listen((r) {
      r.response.headers.add('Set-Cookie', 'sess=abc');
      r.response.write('ok');
      r.response.close();
    });
    b.listen((r) {
      gotB.add(r.headers.value('cookie'));
      r.response.write('ok');
      r.response.close();
    });
    addTearDown(() {
      a.close(force: true);
      b.close(force: true);
    });

    final s = HttpSession(timeout: const Duration(seconds: 2));
    await s.get('http://localhost:${a.port}/x');
    await s.get('http://127.0.0.1:${b.port}/x');
    expect(gotB.single, isNull,
        reason: 'A(localhost) 设的 host-only cookie 不该发给 B(127.0.0.1)');

    // 手动灌入（账号里的 webCookies 重灌）= 泛域，应发给所有 host。
    s.setCookie('manual', 'v');
    await s.get('http://127.0.0.1:${b.port}/x');
    expect(gotB.last, contains('manual=v'));
    await s.close();
  }, timeout: const Timeout(Duration(seconds: 10)));
}
