import 'package:flutter_test/flutter_test.dart';
import 'package:zm5_shared/zm5_shared.dart';

void main() {
  group('蛮荒关卡表', () {
    test('13 关，首尾与生僻字都对', () {
      expect(kManhuangMaps, hasLength(13));
      expect(kManhuangMaps[1400101], '九江穴');
      expect(kManhuangMaps[1400107], '极渊');
      expect(kManhuangMaps[1400108], '北极柜山');
      expect(kManhuangMaps[1400110], '圭阝山');
      expect(kManhuangMaps[1400113], '北冥');
      expect(kManhuangModeName, '蛮荒');
    });

    test('识别只看区间，名字查不到时返回 null 让调用方兜底', () {
      expect(isManhuangDungeon(1400101), isTrue);
      expect(isManhuangDungeon(1400113), isTrue);
      expect(isManhuangDungeon(1400114), isFalse);
      expect(isManhuangDungeon(1500101), isFalse, reason: '十绝阵不是蛮荒');
      expect(isManhuangDungeon(null), isFalse);

      expect(manhuangMapName(1400108), '北极柜山');
      expect(manhuangMapName(1400114), isNull);
      expect(manhuangMapName(null), isNull);
    });

    test('表里的 id 全部落在识别区间内（防止两处口径跑偏）', () {
      for (final id in kManhuangMaps.keys) {
        expect(
          isManhuangDungeon(id),
          isTrue,
          reason: '$id 在表里却不在区间，识别与名字会对不上',
        );
      }
    });
  });
}
