import 'dart:convert';
import 'dart:math' as math;

Map? riverObject(Object? raw) {
  if (raw is String) {
    try {
      raw = jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }
  return raw is Map ? raw : null;
}

int? riverInt(Object? raw) => int.tryParse('$raw');
num? _number(Object? raw) {
  final n = num.tryParse('$raw');
  return n != null && n.isFinite ? n : null;
}

enum RiverCargo { any, heaven, earth, either }

class RiverRobOptions {
  const RiverRobOptions({
    this.seaOnly = false,
    this.fullRewardOnly = true,
    this.cargo = RiverCargo.any,
    this.chainTwice = true,
    this.maxWaitSeconds = 600,
    this.battleWaitSeconds = 25,
    this.maxBattles = 4,
  });
  final bool seaOnly;
  final bool fullRewardOnly;
  final RiverCargo cargo;
  final bool chainTwice;
  final int maxWaitSeconds;
  final int battleWaitSeconds;
  final int maxBattles;
  void validate() {
    if (maxWaitSeconds < 1 ||
        maxWaitSeconds > 3600 ||
        battleWaitSeconds < 1 ||
        battleWaitSeconds > 300 ||
        maxBattles < 1 ||
        maxBattles > 4) {
      throw ArgumentError('最长等待须为1至3600秒，战斗等待1至300秒，本次1至4次');
    }
  }
}

/// 候选按船主和出发时间绑定，不能把同一船主的新航次当作原船连抢。
class RiverVoyage {
  RiverVoyage({
    required this.id,
    required this.name,
    required this.level,
    required this.power,
    required this.goodId,
    required this.start,
    required this.end,
    required this.robbed,
  });
  final String id;
  final String name;
  final int level;
  final num power;
  final int goodId;
  final int start;
  final int end;
  int robbed;
  int successes = 0;
  int nextAttempt = 0;
  bool chain = false;
  int get tier => goodId % 1000;
  int get readyAt => start + 60100;
  (String, int) get key => (id, start);

  static RiverVoyage? from(Object? raw) {
    final row = riverObject(raw);
    final player = riverObject(row?['userdata']);
    final id = '${row?['uid'] ?? ''}';
    final level = riverInt(player?['level']);
    final power = _number(player?['fightPower']);
    final good = riverInt(row?['goodId']);
    final start = riverInt(row?['startTime']);
    final end = riverInt(row?['endTime']);
    final events = riverEvents(row?['robEvents'] ?? const []);
    if (id.isEmpty ||
        level == null ||
        level <= 0 ||
        power == null ||
        power <= 0 ||
        good == null ||
        good % 1000 < 1 ||
        good % 1000 > 4 ||
        start == null ||
        end == null ||
        start < 0 ||
        end <= start ||
        events == null)
      return null;
    return RiverVoyage(
      id: id,
      name: '${player?['name'] ?? '船主'}',
      level: level,
      power: power,
      goodId: good,
      start: start,
      end: end,
      robbed: events.length,
    );
  }
}

List? riverEvents(Object? raw) {
  if (raw is String) {
    try {
      raw = jsonDecode(raw);
    } on FormatException {
      return null;
    }
  }
  return raw is List ? raw : null;
}

Map<int, num> riverRewardRates(Object? table) {
  final rows = riverObject(table);
  final row = riverObject(rows?['1'] ?? rows?[1]);
  final out = <int, num>{};
  for (final pair in '${row?['robLevelReward'] ?? ''}'.split(';')) {
    final parts = pair.split(',');
    if (parts.length != 2) throw StateError('通天河等级奖励配置未就绪');
    final delta = riverInt(parts[0]);
    final rate = _number(parts[1]);
    if (delta == null || rate == null || rate <= 0)
      throw StateError('通天河等级奖励配置异常');
    out[delta] = rate;
  }
  if (out.isEmpty) throw StateError('通天河等级奖励配置未就绪');
  return out;
}

Set<int> riverCargoGoods(Object? table, RiverCargo cargo) {
  if (cargo == RiverCargo.any) return {};
  final rows = riverObject(table);
  if (rows == null || rows.isEmpty) throw StateError('通天河货物配置未就绪');
  final desired = switch (cargo) {
    RiverCargo.heaven => {'101042005'},
    RiverCargo.earth => {'101042006'},
    RiverCargo.either => {'101042005', '101042006'},
    RiverCargo.any => <String>{},
  };
  final ids = <int>{};
  for (final entry in rows.entries) {
    final row = riverObject(entry.value);
    final id = riverInt(entry.key) ?? riverInt(row?['id']);
    if (id == null || id % 1000 != 4) continue;
    final items = '${row?['target_subType'] ?? ''}'
        .split(';')
        .map((v) => v.trim())
        .toSet();
    if (items.intersection(desired).isNotEmpty) ids.add(id);
  }
  if (ids.isEmpty) throw StateError('未找到所选海舰货物配置，停止自动抢船');
  return ids;
}

bool riverVoyageAllowed(
  RiverVoyage v, {
  required int ownUid,
  required int level,
  required num power,
  required int now,
  required RiverRobOptions options,
  required Map<int, num> rates,
  required Set<int> cargoGoods,
}) {
  if (v.id.split('_').first == '$ownUid' ||
      (v.level - level).abs() > 10 ||
      power <= 0 ||
      !power.isFinite ||
      math.min(power, v.power) / math.max(power, v.power) < .6 ||
      v.robbed >= 2 ||
      v.end - now <= 240000 + options.battleWaitSeconds * 1000 ||
      (options.seaOnly && v.tier != 4) ||
      (options.cargo != RiverCargo.any && !cargoGoods.contains(v.goodId)))
    return false;
  if (options.fullRewardOnly) {
    if (rates.isEmpty) throw StateError('通天河等级奖励配置未就绪');
    if ((rates[level - v.level] ?? 0) < rates.values.reduce(math.max))
      return false;
  }
  return true;
}

class RiverCandidatePool {
  final voyages = <(String, int), RiverVoyage>{};
  final rejected = <(String, int)>{};

  void merge(Iterable<RiverVoyage> incoming) {
    for (final ship in incoming) {
      if (rejected.contains(ship.key)) continue;
      final old = voyages.values.where((v) => v.id == ship.id).toList();
      if (old.any((v) => v.start > ship.start)) continue;
      for (final v in old.where((v) => v.start < ship.start)) remove(v);
      final same = voyages[ship.key];
      if (same == null) {
        voyages[ship.key] = ship;
      } else if (same.goodId != ship.goodId ||
          same.end != ship.end ||
          same.level != ship.level ||
          same.power != ship.power) {
        remove(same);
      } else {
        same.robbed = math.max(same.robbed, ship.robbed);
      }
    }
  }

  void remove(RiverVoyage ship) {
    voyages.remove(ship.key);
    rejected.add(ship.key);
  }

  RiverVoyage? select(int now) {
    final ready = voyages.values
        .where((v) => now >= v.readyAt && now >= v.nextAttempt)
        .toList();
    ready.sort((a, b) {
      if (a.chain != b.chain) return a.chain ? -1 : 1;
      final tier = b.tier.compareTo(a.tier);
      if (tier != 0) return tier;
      final robbed = a.robbed.compareTo(b.robbed);
      return robbed != 0 ? robbed : a.start.compareTo(b.start);
    });
    if (ready.isEmpty) return null;
    final next = ready.first;
    final imminent = voyages.values.any(
      (v) => v.tier == 4 && v.readyAt > now && v.readyAt - now <= 1000,
    );
    return imminent && !next.chain && next.tier < 4 ? null : next;
  }
}
