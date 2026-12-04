import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/domain/challenge_preview.dart';
import 'package:zm5/domain/challenge_target.dart';

Object reply(String rid, {bool pet = false}) => {
  'code': 200,
  pet ? 'data' : 'userData': {
    'rid': rid,
    'name': '测试对手',
    'power': 123,
    'pets': [{}, {}, {}],
  },
};

void main() {
  for (final type in ['arena', 'pet_arena', 'card_house']) {
    test('$type 选择自动查询一次，只有查询成功才可确认', () async {
      final calls = <(String, Object?)>[];
      final preview = ChallengePreview(
        type: type,
        actor: () => 'account-slot',
        unavailable: () => null,
        changed: () {},
        send: (route, body) async {
          calls.add((route, body));
          return type == 'card_house'
              ? {
                  'code': 200,
                  'data': {
                    'entityId': kDefaultCaveCode,
                    'userdata': {'defensiveLevel': 8},
                  },
                }
              : reply(
                  kChallengeOpponents['default']!.rid,
                  pet: type == 'pet_arena',
                );
        },
      );
      final pending = preview.select('default');
      expect(preview.readyFor('default'), isFalse);
      await pending;
      expect(preview.readyFor('default'), isTrue);
      expect(
        preview.message,
        contains(
          type == 'card_house'
              ? kDefaultCaveCode
              : kChallengeOpponents['default']!.rid,
        ),
      );
      expect(calls, hasLength(1));
      expect(calls.single.$1, switch (type) {
        'arena' => 'scene.arenaHandler.getArenaTargetInfo',
        'pet_arena' => 'scene.petArenaHandler.getArenaUserData',
        _ => 'scene.cardHandler.getPublishLandform',
      });
      expect(calls.single.$2, {
        type == 'card_house' ? 'id' : 'targetId': type == 'card_house'
            ? kDefaultCaveCode
            : kChallengeOpponents['default']!.rid,
      });
    });
  }

  test('快速换目标，迟到回包不覆盖当前确认资料', () async {
    final first = Completer<Object?>();
    final second = Completer<Object?>();
    var calls = 0;
    final preview = ChallengePreview(
      type: 'arena',
      actor: () => 1,
      unavailable: () => null,
      changed: () {},
      send: (_, _) => ++calls == 1 ? first.future : second.future,
    );
    final old = preview.select('default');
    final current = preview.select('backup2');
    second.complete(reply(kChallengeOpponents['backup2']!.rid));
    await current;
    first.complete(reply(kChallengeOpponents['default']!.rid));
    await old;
    expect(preview.readyFor('default'), isFalse);
    expect(preview.readyFor('backup2'), isTrue);
    expect(preview.message, contains(kChallengeOpponents['backup2']!.rid));
  });

  test('切档后旧查询失效，切回来也不能恢复旧确认', () async {
    var actor = 1;
    final pending = Completer<Object?>();
    final preview = ChallengePreview(
      type: 'arena',
      actor: () => actor,
      unavailable: () => null,
      changed: () {},
      send: (_, _) => pending.future,
    );
    final query = preview.select('default');
    actor = 2;
    preview.recheck();
    actor = 1;
    pending.complete(reply(kChallengeOpponents['default']!.rid));
    await query;
    expect(preview.readyFor('default'), isFalse);
  });

  test('失败不重试，身份不匹配不能确认', () async {
    var calls = 0;
    final preview = ChallengePreview(
      type: 'arena',
      actor: () => 1,
      unavailable: () => null,
      changed: () {},
      send: (_, _) async {
        calls++;
        return reply('wrong_rid');
      },
    );
    await preview.select('backup');
    expect(preview.readyFor('backup'), isFalse);
    expect(calls, 1);
  });

  test('运行中不发查询；查询成功后开始运行也作废', () async {
    var busy = true;
    var calls = 0;
    final preview = ChallengePreview(
      type: 'arena',
      actor: () => 1,
      unavailable: () => busy ? '正在运行' : null,
      changed: () {},
      send: (_, _) async {
        calls++;
        return reply(kChallengeOpponents['default']!.rid);
      },
    );
    await preview.select('default');
    expect(calls, 0);
    expect(preview.readyFor('default'), isFalse);
    busy = false;
    await preview.select('default');
    expect(preview.readyFor('default'), isTrue);
    busy = true;
    preview.recheck();
    busy = false;
    expect(preview.readyFor('default'), isFalse);
  });

  test('推荐模式不发查询，关闭后迟到回包不触发刷新', () async {
    var changes = 0;
    var calls = 0;
    final pending = Completer<Object?>();
    final preview = ChallengePreview(
      type: 'arena',
      actor: () => 1,
      unavailable: () => null,
      changed: () => changes++,
      send: (_, _) {
        calls++;
        return pending.future;
      },
    );
    await preview.select('recommend');
    expect(calls, 0);
    expect(preview.readyFor('recommend'), isTrue);
    final query = preview.select('default');
    preview.dispose();
    final before = changes;
    pending.complete(reply(kChallengeOpponents['default']!.rid));
    await query;
    expect(changes, before);
  });
}
