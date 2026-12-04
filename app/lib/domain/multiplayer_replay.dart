/// 战斗服**按键 / 路由回放**的接口（v1 只留接口，不发送）。
///
/// 背景：官方战斗是实时动作游戏，客户端在按键时用 pomelo `notify` 发
/// `copy.copyHandler.keyOperation`（`{keys:[键码], objs:[...]}`，无回调、无固定频率；
/// 服务端按 30fps 广播 `onSendFrame`）。参考实现（`halo_solo.py`）完全不发按键，
/// 只发 `enter` → `battleExit` 也能结算 —— 所以 v1 不流式发帧。
///
/// 以后：用抓包工具在真服录一局，导出文件 → 本程序导入 → 按记录的时间偏移
/// **回放这些包**（route + body 原样，不改字段）。实现只需提供 [BattleReplaySource]，
/// 由 `BattleLink` 调 `notify` 发出去；业务层不感知。
library;

/// 一条待回放的包。
class ReplayPacket {
  const ReplayPacket({
    required this.at,
    required this.route,
    this.body,
    this.notify = true,
  });

  /// 相对战斗开始的时间偏移。
  final Duration at;

  /// 原样的路由（如 `copy.copyHandler.keyOperation`）。
  final String route;

  /// 原样的 body（抓包里的 JSON，不做改写）。
  final Object? body;

  /// true = `notify`（无回调，官方按键就是这种）；false = `request`（要等回包）。
  final bool notify;
}

/// 回放数据源。v1 没有实现（`null` = 不发）。
abstract class BattleReplaySource {
  /// 读取一份回放数据（文件解析由以后的导入功能实现）。
  Future<List<ReplayPacket>> load();
}

/// 一次按键操作（官方 `QCSendKey` 的 body 形状）。
class KeyOperation {
  const KeyOperation({required this.keys, this.objs = const <Object?>[]});

  /// 键码列表（按下原值，松开 +300）。
  final List<int> keys;

  /// 同帧携带的对象（掉落 / 道具等）。
  final List<Object?> objs;

  Map<String, Object?> toBody() => <String, Object?>{
        'keys': keys,
        'objs': objs,
      };
}
