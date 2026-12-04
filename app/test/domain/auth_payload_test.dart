import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/util.dart';
import 'package:zm5/domain/snapshot.dart';
import 'package:zm5/game/archive.dart';

/// 回归：线上真实事故 —— auth 成功后
/// `type 'String' is not a subtype of type 'num?' in type cast`。
/// 服务器会把 uid / 存档槽字段下发成**字符串**，解析必须宽容。
void main() {
  group('asInt 服务器字段安全转换', () {
    test('num 直取、数字串解析、其余回退', () {
      expect(asInt(7), 7);
      expect(asInt(7.9), 7);
      expect(asInt('42'), 42);
      expect(asInt('42.9'), 42);
      expect(asInt(null), 0);
      expect(asInt('abc'), 0);
      expect(asInt(true), 0);
      expect(asInt('abc', orElse: 5), 5);
    });
  });

  group('Snapshot 数值也要容错（服务器会把数字下发成字符串）', () {
    test('fromAuth：字符串数值照样读到', () {
      final s = Snapshot.fromAuth(<String, Object?>{
        'code': 200,
        'user': <String, Object?>{'ticket': '500', 'yuanbao': '7'},
      });
      expect(s.ticket, 500);
      expect(s.yuanbao, 7);
    });

    test('fromEntry：vip.level / p1.level / fightPower 字符串也认', () {
      final s = Snapshot.fromEntry(<String, Object?>{
        'code': 200,
        'info': <String, Object?>{
          'vip': <String, Object?>{'level': '5'},
          'p1': <String, Object?>{'level': '66', 'fightPower': '12345'},
        },
      });
      expect(s.vipLevel, 5);
      expect(s.roleLevel, 66);
      expect(s['fightPower'], 12345);
    });
  });

  group('AuthPayload.parse', () {
    test('数值字段全是字符串时不炸（线上事故形状）', () {
      final p = AuthPayload.parse(<String, Object?>{
        'code': 200,
        'user': <String, Object?>{
          'uid': '1711481427',
          'name': 'boxer_721395064pc',
          'recordCount': '2',
          'records': <Object?>[
            <String, Object?>{
              'index': '0',
              'status': '1',
              'createTime': '1690000000',
              'lastLoginTime': '1691111111',
              '_id': 'slot-a',
            },
            <String, Object?>{
              'index': 1,
              'status': 0,
              'createTime': 0,
              'lastLoginTime': 0,
            },
          ],
        },
      });
      expect(p.uid, 1711481427);
      expect(p.name, 'boxer_721395064pc');
      expect(p.slots, hasLength(2));
      expect(p.slots[0].index, 0);
      expect(p.slots[0].status, 1);
      expect(p.slots[1].index, 1);
      expect(p.slots[1].status, 0);
    });

    test('畸形值回退默认，不炸', () {
      final p = AuthPayload.parse(<String, Object?>{
        'user': <String, Object?>{
          'uid': null,
          'records': <Object?>[
            <String, Object?>{
              'index': 'x',
              'status': true,
              'createTime': null,
              '_id': 12345,
            },
          ],
        },
      });
      expect(p.uid, 0);
      expect(p.slots.single.index, 0); // 非数字串 → orElse=i
      expect(p.slots.single.status, 0);
    });

    test('records 缺失/非列表回退空槽', () {
      final p = AuthPayload.parse(null);
      expect(p.uid, 0);
      expect(p.slots, isEmpty);
    });

    test('p1 角色信息：探测时就能拿到角色名/等级（不用等执行）', () {
      final p = AuthPayload.parse(<String, Object?>{
        'user': <String, Object?>{
          'uid': 1,
          'records': <Object?>[
            <String, Object?>{
              'index': 0,
              'status': 1,
              'p1': <String, Object?>{'name': '悟空', 'level': 12},
            },
            <String, Object?>{'index': 1, 'status': 1, 'p1': null},
            <String, Object?>{'index': 2, 'status': 0},
          ],
        },
      });
      expect(p.slots[0].roleName, '悟空');
      expect(p.slots[0].roleLevel, 12);
      expect(p.slots[1].roleName, '');
      expect(p.slots[1].roleLevel, 0);
      expect(p.slots[2].roleName, '');
    });

    test('p1 字段类型宽容（level 是字符串也不炸）', () {
      final p = AuthPayload.parse(<String, Object?>{
        'user': <String, Object?>{
          'records': <Object?>[
            <String, Object?>{
              'index': 0,
              'status': 1,
              'p1': <String, Object?>{'name': '悟净', 'level': '7'},
            },
          ],
        },
      });
      expect(p.slots.single.roleName, '悟净');
      expect(p.slots.single.roleLevel, 7);
    });

    test('p2 副角色：档内第二个角色也要解析（档0 = 瑶瑶+二郎神）', () {
      final p = AuthPayload.parse(<String, Object?>{
        'user': <String, Object?>{
          'records': <Object?>[
            <String, Object?>{
              'index': 0,
              'status': 1,
              'p1': <String, Object?>{'name': '瑶瑶', 'level': 24},
              'p2': <String, Object?>{'name': '二郎神', 'level': '9'},
            },
            <String, Object?>{
              'index': 1,
              'status': 1,
              'p1': <String, Object?>{'name': '悟空', 'level': 1},
              'p2': null,
            },
            <String, Object?>{'index': 2, 'status': 0},
          ],
        },
      });
      expect(p.slots[0].roleName2, '二郎神');
      expect(p.slots[0].roleLevel2, 9); // 字符串 level 容错
      expect(p.slots[1].roleName2, '');
      expect(p.slots[1].roleLevel2, 0);
      expect(p.slots[2].roleName2, '');
      // 角色汇总文案：p1 + p2
      expect(p.slots[0].rolesLabel, '瑶瑶、二郎神');
      expect(p.slots[1].rolesLabel, '悟空');
      expect(p.slots[2].rolesLabel, '');
    });

    test('createTime：records 的存档创建时间解析为 DateTime（数字串也容错）', () {
      final p = AuthPayload.parse(<String, Object?>{
        'user': <String, Object?>{
          'records': <Object?>[
            <String, Object?>{
              'index': 0,
              'status': 1,
              'createTime': 1734338056917, // 2024-12-16
            },
            <String, Object?>{
              'index': 1,
              'status': 1,
              'createTime': '1734338056917', // 服务端可能下发字符串
            },
            <String, Object?>{
              'index': 2,
              'status': 0,
              'createTime': 0, // 空槽无创建时间
            },
          ],
        },
      });
      expect(p.slots[0].createdAt,
          DateTime.fromMillisecondsSinceEpoch(1734338056917));
      expect(p.slots[1].createdAt,
          DateTime.fromMillisecondsSinceEpoch(1734338056917));
      expect(p.slots[2].createdAt, isNull);
    });

    test('status=3 封号：解析 blockTime（永久 / 到期）', () {
      final p = AuthPayload.parse(<String, Object?>{
        'user': <String, Object?>{
          'records': <Object?>[
            <String, Object?>{
              'index': 0,
              'status': 3,
              'blockTime': 32503651200000,
            },
            <String, Object?>{
              'index': 1,
              'status': '3',
              'blockTime': '1767225600000',
            },
          ],
        },
      });
      expect(p.slots[0].status, 3);
      expect(p.slots[0].blockTime, DateTime.fromMillisecondsSinceEpoch(32503651200000));
      expect(p.slots[1].status, 3);
      expect(p.slots[1].blockTime, DateTime.fromMillisecondsSinceEpoch(1767225600000));
    });

    test('user.status == 0 = 全区封停：所有档位强制 status=3 + 永久', () {
      final p = AuthPayload.parse(<String, Object?>{
        'user': <String, Object?>{
          'status': 0,
          'records': <Object?>[
            <String, Object?>{'index': 0, 'status': 1},
            <String, Object?>{'index': 1, 'status': 0},
          ],
        },
      });
      expect(p.slots.map((s) => s.status), <int>[3, 3]);
      expect(p.slots.every((s) => s.blockTime!.year >= 3000), isTrue);
    });

    test('SaveSlot toJson/fromJson 保留 p2', () {
      final s = SaveSlot.fromJson(<String, Object?>{
        'index': 0,
        'status': 1,
        'p1': <String, Object?>{'name': 'A', 'level': 1},
        'p2': <String, Object?>{'name': 'B', 'level': 2},
      });
      final back = SaveSlot.fromJson(s.toJson());
      expect(back.roleName2, 'B');
      expect(back.roleLevel2, 2);
    });
  });

  group('SaveSlot.fromJson', () {
    test('全字符串字段安全', () {
      final s = SaveSlot.fromJson(<String, Object?>{
        'index': '2',
        'status': '1',
      });
      expect(s.index, 2);
      expect(s.status, 1);
    });
  });
}
