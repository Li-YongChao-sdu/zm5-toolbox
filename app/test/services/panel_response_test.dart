import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/clock.dart';
import 'package:zm5/services/save_state.dart';

/// 面板事实由**回包**更新（官方各 proxy：`MailManager.initData/removeData`、
/// 黑市 `backData`）——跑完不用重拉，UI 判据自动是对的。
void main() {
  SaveState entered() {
    final save = SaveState(FakeClock(DateTime(2026, 10, 8, 10)));
    save.enter(0, <String, Object?>{
      'code': 200,
      'info': <String, Object?>{
        'serverTime': DateTime(2026, 10, 8, 10).millisecondsSinceEpoch,
      },
    });
    return save;
  }

  test('getAllMail → 存列表；getAndRemoveMail → 按本地 mailId 删', () {
    final save = entered();
    save.applyResponse('scene.mailHandler.getAllMail', <String, Object?>{
      'code': 200,
      'mails': <Object?>[
        {'id': 1, 'subType': 'item'},
        {'id': 2, 'subType': 'item'},
      ],
    });
    expect(save.panel.mailWithAttachmentCount, 2);

    save.applyResponse(
      'scene.mailHandler.getAndRemoveMail',
      <String, Object?>{'code': 200},
      request: <String, Object?>{'mailId': 1},
    );
    expect(save.panel.mailWithAttachmentCount, 1);
  });

  test('黑市回包覆盖快照（含活动后缀标记）', () {
    final save = entered();
    save.applyResponse('scene.shopHandler.getBlackMarket', <String, Object?>{
      'code': 200,
      'blackMarket': <String, Object?>{
        'data': <String, Object?>{'201001': 0},
      },
    });
    expect(save.panel.blackMarketIsActivity, isFalse);
    expect(
      (save.panel.blackMarket!['blackMarket'] as Map)['data'],
      {'201001': 0},
    );

    save.applyResponse(
      'scene.shopHandler.buyBlackMarket_activity',
      <String, Object?>{
        'code': 200,
        'blackMarket': <String, Object?>{
          'data': <String, Object?>{'1201001': 1},
        },
      },
    );
    expect(save.panel.blackMarketIsActivity, isTrue);
    expect(
      (save.panel.blackMarket!['blackMarket'] as Map)['data'],
      {'1201001': 1},
    );
  });

  test('失败回包 / 无关路由不动面板', () {
    final save = entered();
    save.applyResponse('scene.mailHandler.getAllMail',
        <String, Object?>{'code': 500, 'mails': <Object?>[]});
    expect(save.panel.mail, isNull);
  });
}
