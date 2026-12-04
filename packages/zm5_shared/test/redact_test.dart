import 'package:flutter_test/flutter_test.dart';
import 'package:zm5_shared/zm5_shared.dart';

void main() {
  group('结构化脱敏', () {
    test('身份类字段整条删掉，游戏内容原样留', () {
      final input = <String, Object?>{
        'token': 'abc',
        'uid': 2803138983,
        'useTicket': 3, // 消耗门票，不能当成 ticket 删
        'passNum': 12, // 通关次数，不能当成 pass 删
        'loginIp': '广东电信',
        'info': <String, Object?>{
          'name': '羊肉串aaaa', // 账号昵称：删
          'p1': <String, Object?>{
            'name': '孙悟空', // 角色名：留
            'level': 168,
            'fightPower': 1396601,
          },
        },
      };

      final out = redactJson(input) as Map;
      expect(out.containsKey('token'), isFalse);
      expect(out.containsKey('uid'), isFalse);
      expect(out.containsKey('loginIp'), isFalse);
      expect(out['useTicket'], 3);
      expect(out['passNum'], 12);

      final info = out['info'] as Map;
      expect(info.containsKey('name'), isFalse, reason: 'info/name 是账号昵称');
      final p1 = info['p1'] as Map;
      expect(p1['name'], '孙悟空', reason: 'p1/name 是角色名，必须留');
      expect(p1['level'], 168);
    });

    test('值级清洗：编号被拼进字符串或 map key 时抹掉', () {
      final input = <String, Object?>{
        'uid': '2803138983',
        'entityId': '2803138983_r0_c0',
        'league': <String, Object?>{
          'users': <String, Object?>{
            '2803138983': <String, Object?>{'data': <String, Object?>{'name': '别人的昵称'}},
          },
        },
      };
      final out = redactJson(input) as Map;
      expect(out['entityId'], '${idPlaceholder}_r0_c0');

      final league = out['league'] as Map;
      final users = league['users'] as Map;
      expect(users.length, 1);
      // key 本身是编号 → 换成占位名，成员数据保留结构（昵称照删）。
      expect(users.keys.first, idPlaceholder);
      final member = users.values.first as Map;
      expect((member['data'] as Map).containsKey('name'), isFalse);
    });

    test('off 档原样返回', () {
      final input = <String, Object?>{'token': 'abc', 'uid': 1};
      expect(redactJson(input, mode: RedactionMode.off), same(input));
    });

    test('数组与标量不动结构', () {
      final out = redactJson(<Object?>[1, 'a', null, true]) as List;
      expect(out, <Object?>[1, 'a', null, true]);
    });
  });

  group('文本脱敏（日志用）', () {
    test('打码 password / token 一类赋值', () {
      expect(redactCredentials('password=abc123'), 'password=***');
      // 正则只吃到值，两侧引号原样留着（这是日志打码的既有行为，不改成 JSON 风格）。
      expect(redactCredentials('"token":"abcdef"'), '"token=***"');
      expect(redactCredentials('正常文本'), '正常文本');
      expect(redactCredentials(''), '');
    });

    test('token 形状整条打码，保留第一段（账号段）', () {
      const text =
          'auth 1711481427|yrcaaaaaa|boxer_721395064pc|1790667873741|b8666a1b2c3d4e5f';
      final out = redactCredentials(text);
      expect(out, contains('1711481427|****|****|****|****'));
      expect(out, isNot(contains('yrcaaaaaa')));
    });
  });

  group('主机名', () {
    test('公网地址遮后两段，回环保留', () {
      expect(maskHost('43.143.246.102'), '43.143.*.*');
      expect(maskHost('127.0.0.1'), '127.0.0.1');
      expect(maskHost('localhost'), 'localhost');
      expect(maskHost('43.143.246.102', mode: RedactionMode.off), '43.143.246.102');
    });
  });
}
