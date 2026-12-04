import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/ui/window_size.dart';

/// Material 3 window size classes 的断点值。官方规范，见
/// https://m3.material.io/foundations/layout/applying-layout/window-size-classes
void main() {
  group('windowSizeClassOf —— Material 3 窗口尺寸分档', () {
    test('compact: < 600', () {
      expect(windowSizeClassOf(0), WindowSizeClass.compact);
      expect(windowSizeClassOf(320), WindowSizeClass.compact);
      expect(windowSizeClassOf(411), WindowSizeClass.compact, reason: '手机竖屏');
      expect(windowSizeClassOf(599.9), WindowSizeClass.compact);
    });

    test('medium: 600 ~ 840（不含 840）', () {
      expect(windowSizeClassOf(600), WindowSizeClass.medium);
      expect(windowSizeClassOf(839), WindowSizeClass.medium);
      expect(windowSizeClassOf(839.9), WindowSizeClass.medium);
    });

    test('expanded: 840 ~ 1200（不含 1200）', () {
      expect(windowSizeClassOf(840), WindowSizeClass.expanded);
      expect(windowSizeClassOf(914), WindowSizeClass.expanded, reason: '手机横屏');
      expect(windowSizeClassOf(1000), WindowSizeClass.expanded);
      expect(windowSizeClassOf(1199.9), WindowSizeClass.expanded);
    });

    test('桌面测试窗口 1440 属于 large（>= 1200）', () {
      // 现有 433 条 widget 测试都泵在 1440x900，落在 large 档 —— 导航仍是
      // 左侧 rail，与改之前一致。
      expect(windowSizeClassOf(1440), WindowSizeClass.large);
      expect(useNavRail(1440), isTrue);
    });

    test('large: >= 1200', () {
      expect(windowSizeClassOf(1200), WindowSizeClass.large);
      expect(windowSizeClassOf(2560), WindowSizeClass.large);
    });
  });

  group('useNavRail —— 导航放左侧还是底部（Material 3）', () {
    test('compact / medium 用底部导航栏', () {
      expect(useNavRail(320), isFalse);
      expect(useNavRail(411), isFalse, reason: '手机竖屏');
      expect(useNavRail(600), isFalse);
      expect(useNavRail(839), isFalse);
    });

    test('expanded / large 用左侧导航栏', () {
      expect(useNavRail(840), isTrue);
      expect(useNavRail(914), isTrue, reason: '手机横屏 —— 与旧的 900 阈值行为一致');
      expect(useNavRail(1440), isTrue);
      expect(useNavRail(2560), isTrue);
    });

    test('与旧阈值 900 相比，只有 840~899 这段会变（方向是变得更合理）', () {
      // 这段是唯一的行为变化点：旧 900 判窄屏，新 840 判宽屏。
      expect(useNavRail(840), isTrue);
      expect(useNavRail(899), isTrue);
      expect(useNavRail(900), isTrue);
      // 窄侧与宽侧完全一致
      for (final w in <double>[320, 411, 600, 800, 839]) {
        expect(useNavRail(w), w >= 900, reason: '宽度 $w 不该有变化');
      }
      for (final w in <double>[900, 914, 1440, 2560]) {
        expect(useNavRail(w), true, reason: '宽度 $w 不该有变化');
      }
    });
  });

  group('useTwoPane —— 列表+详情是否并排（list-detail 规范）', () {
    test('expanded 及以上两栏并排，其余单栏', () {
      expect(useTwoPane(411), isFalse, reason: '手机竖屏必须单栏');
      expect(useTwoPane(800), isFalse);
      expect(useTwoPane(840), isTrue);
      expect(useTwoPane(914), isTrue, reason: '手机横屏直接用桌面双栏');
      expect(useTwoPane(1440), isTrue);
    });
  });

  group('forcedLandscape —— 「启用横屏」= 布局也要横屏（用户 2026-10-23）', () {
    test('判档宽度抬到 medium 断点：小屏横屏也走宽屏布局', () {
      // 小屏手机横屏物理宽度常见 640~780，不开开关时落在 medium（还是底部导航
      // + 单栏）—— 用户报的 bug；开了开关后判档宽度按 840 算。
      expect(effectiveLayoutWidthOf(780), 780);
      expect(effectiveLayoutWidthOf(780, forcedLandscape: true), 840);
      expect(effectiveLayoutWidthOf(914, forcedLandscape: true), 914,
          reason: '本来就够宽的横屏不受影响');
      expect(effectiveLayoutWidthOf(411, forcedLandscape: true), 840,
          reason: '竖屏下开关也不会把宽度变小（数据不会说谎，布局交给物理旋转）');
    });

    test('强制横屏 → 导航变左侧 rail', () {
      expect(useNavRail(780, forcedLandscape: true), isTrue);
      expect(useNavRail(411, forcedLandscape: true), isTrue);
      // 没开开关 → 原行为不变。
      expect(useNavRail(780, forcedLandscape: false), isFalse);
      expect(useNavRail(411, forcedLandscape: false), isFalse);
    });

    test('强制横屏 → 列表+详情两栏并排', () {
      expect(useTwoPane(780, forcedLandscape: true), isTrue);
      expect(useTwoPane(411, forcedLandscape: true), isTrue);
      expect(useTwoPane(780, forcedLandscape: false), isFalse);
    });

    test('分档整体至少 expanded', () {
      expect(windowSizeClassOf(780, forcedLandscape: true),
          WindowSizeClass.expanded);
      expect(windowSizeClassOf(780), WindowSizeClass.medium,
          reason: '不开开关行为不变');
    });
  });
}