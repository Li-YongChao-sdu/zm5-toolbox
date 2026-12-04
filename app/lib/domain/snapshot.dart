/// 资产快照 —— 数据面板与**点券保护**的数据来源。
///
/// 不建账本表（DEV.md §3.3），只存「某个时刻的若干数值」；
/// 两次快照相减就是变化量。
library;

/// 一个时刻的资源数值。
class Snapshot {
  const Snapshot({
    required this.at,
    required this.amounts,
  });

  final DateTime at;

  /// 稳定字段名 → 数值。
  final Map<String, int> amounts;

  int operator [](String key) => amounts[key] ?? 0;

  int get ticket => this['ticket']; // 点券
  int get yuanbao => this['yuanbao']; // 元宝
  int get energy => this['energy']; // 时光能量
  int get sweepEnergy => this['sweepEnergy']; // 扫荡体力
  int get power => this['power']; // 战力
  int get vipLevel => this['vipLevel'];
  int get roleLevel => this['roleLevel'];

  Map<String, Object?> toJson() => {
        'at': at.toIso8601String(),
        'amounts': amounts,
      };

  factory Snapshot.fromJson(Map<String, Object?> j) => Snapshot(
        // `at` 只作快照的**采样时刻**（展示 + `merged` 里的先后排序），不参与
        // 数值判定；坏/缺失时退到「现在」即可 —— 为一条坏时间戳丢掉整份快照不值当。
        at: DateTime.tryParse(j['at'] as String? ?? '') ?? DateTime.now(),
        amounts: ((j['amounts'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), _asNum(v) ?? 0)),
      );

  // ------------------------------------------------------------------
  // 解析
  // ------------------------------------------------------------------

  /// `connector.entryHandler.auth` 返回。
  ///
  /// 形状：`{code:200, user:{uid,name,ticket,yuanbao,rechargeMoney,...}}`
  factory Snapshot.fromAuth(Object? body, {DateTime? at}) {
    final m = body is Map ? body : const <String, Object?>{};
    final user = m['user'];
    final u = user is Map ? user : const <String, Object?>{};
    return Snapshot(
      // 未传 [at] 就取「现在」= 采样时刻；只用于展示与差分基准，不参与数值判定。
      at: at ?? DateTime.now(),
      amounts: _pick(u, const [
        'ticket',
        'yuanbao',
        'baoQuan',
        'childMoney',
        'jingshu',
        'rechargeMoney',
        'totalRechargeMoney',
        'recordCount',
      ]),
    );
  }

  /// `connector.entryHandler.entry` 返回（整份存档）。
  ///
  /// 形状：`{code:200, info:{...125 个 key}}`。
  /// `ticket/yuanbao` 在 entry 里没有 —— 会话镜像会在进入档时用 `auth.user`
  /// 覆盖进来（官方 `StartGameCmd.as:40-47`），所以这里一并读取。
  factory Snapshot.fromEntry(Object? body, {DateTime? at}) {
    final m = body is Map ? body : const <String, Object?>{};
    final info = m['info'];
    final i = info is Map ? info : const <String, Object?>{};
    final p1 = i['p1'];
    final role = p1 is Map ? p1 : const <String, Object?>{};
    final vip = i['vip'];
    final vipMap = vip is Map ? vip : const <String, Object?>{};

    final amounts = <String, int>{
      ..._pick(i, const [
        'ticket',
        'yuanbao',
        'energy',
        'sweepEnergy',
        'spirit',
        'power',
        'arenaMoney',
        'petArenaMoney',
        'fairyMoney',
        'workersMoney',
        'yuanxiaoMoney',
        'teacherMoney',
        'studentMoney',
        'lingyu',
        'gutou',
        'quxiefu',
        'newRank',
        'achievementPoints',
        'gmLevel',
      ]),
    };
    void put(String key, Object? raw) {
      final n = _asNum(raw);
      if (n != null) amounts[key] = n;
    }

    put('vipLevel', vipMap['level']);
    put('roleLevel', role['level']);
    put('fightPower', role['fightPower']);

    return Snapshot(
      // 同上：未传 [at] 取「现在」，仅作采样时刻（展示 / 排序用）。
      at: at ?? DateTime.now(),
      amounts: amounts,
    );
  }

  static Map<String, int> _pick(Map src, List<String> keys) {
    final out = <String, int>{};
    for (final k in keys) {
      final n = _asNum(src[k]);
      if (n != null) out[k] = n;
    }
    return out;
  }

  /// 数值容错：`num` 直取、数字串（含小数串）解析，其余 null。
  ///
  /// 服务器会把数值下发成**字符串**（线上事故，见 `test/domain/auth_payload_test.dart`）。
  static int? _asNum(Object? v) {
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? double.tryParse(v)?.toInt();
    return null;
  }

  /// 合并 auth 与 entry 两份快照（entry 的键覆盖同名键）。
  ///
  /// 用途：资产展示与点券保护基准要同时有 auth 的点券/元宝和
  /// entry 的时光能量/战力/VIP —— 单用 `fromEntry` 会让点券恒 0。
  factory Snapshot.merged({required Snapshot auth, required Snapshot entry}) =>
      Snapshot(
        at: entry.at.isAfter(auth.at) ? entry.at : auth.at,
        amounts: {...auth.amounts, ...entry.amounts},
      );

  /// `to - this`：从自己到 [to] 的变化量（只列出变化的项）。
  Map<String, int> diffTo(Snapshot to) {
    final keys = <String>{...amounts.keys, ...to.amounts.keys};
    final out = <String, int>{};
    for (final k in keys) {
      final d = to[k] - this[k];
      if (d != 0) out[k] = d;
    }
    return out;
  }
}
