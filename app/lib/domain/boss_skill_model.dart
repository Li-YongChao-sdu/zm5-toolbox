import 'dart:convert';
import 'dart:math';

double _n(Object? v) => double.tryParse('$v') ?? 0;
Map _m(Object? v) => v is Map ? v : const {};
List<double> _numbers(Object? v) =>
    (v is List ? v : '$v'.split(';')).map(_n).toList();
double _level(Object? v, int level, {int offset = 0}) {
  final a = _numbers(v);
  return a.isEmpty ? 0 : a[(level - offset).clamp(0, a.length - 1)];
}

/// Python WorldBossModel 的面板与技能时间线模型。面板由调用方完整属性计算提供。
/// 这是客户端本地伤害模型；最终计伤与奖励以服务端回包和推送为准。
class BossSkillModel {
  BossSkillModel({
    required this.panel,
    required this.player,
    required this.boss,
    required this.skillTable,
    required this.expTable,
    required this.bar,
    this.cdField = 'worldBossCD',
    Random? random,
  }) : random = random ?? Random() {
    for (final key in [
      'atk',
      'hpMax',
      'mpMax',
      'phyDef',
      'critical',
      'lucky',
      'reHP',
      'reMP',
      'level',
    ]) {
      if (!panel.containsKey(key) || !_n(panel[key]).isFinite)
        throw ArgumentError('完整面板缺少$key');
    }
    if (_n(panel['atk']) <= 0 || _n(boss['level']) <= 0)
      throw ArgumentError('角色或Boss属性未就绪');
    normalId = bar.isEmpty
        ? 1101010
        : int.parse('${bar.first}'.substring(0, 4) + '010');
    for (final id in {...bar, normalId}) {
      _add(id);
    }
    final pexp = _m(expTable['${panel['level']}']);
    final bexp = _m(expTable['${boss['level']}']);
    double ratio(double value, Object? max) =>
        _n(max) > 0 ? value / _n(max) : 0;
    critRate =
        (ratio(_n(panel['critical']), bexp['criticalMax']) -
                ratio(_n(boss['toughness']), pexp['toughnessMax']))
            .clamp(0, 1);
    critMultiplier =
        1 +
        (1 +
                ratio(_n(panel['lucky']), bexp['luckyMax']) -
                ratio(_n(boss['guardian']), pexp['guardianMax']))
            .clamp(0, 2);
    aliveSeconds =
        max(
          6,
          _n(panel['hpMax']) /
              max(
                _n(boss['atk']) - _n(panel['phyDef']) - _n(panel['reHP']),
                50,
              ),
        ) *
        _uniform(.7, 1.3);
    reset();
  }
  final Map panel, player, boss, skillTable, expTable;
  final List<int> bar;
  final String cdField;
  final Random random;
  final skills = <int, Map<String, Object?>>{};
  final ready = <int, double>{};
  late final int normalId;
  late final double critRate, critMultiplier, aliveSeconds;
  double mp = 0, normalNext = 0, actionReady = 0;
  double _uniform(double low, double high) =>
      low + random.nextDouble() * (high - low);
  void reset() {
    mp = _n(panel['mpMax']);
    ready.clear();
    normalNext = 0;
    actionReady = 0;
  }

  (Map, double, double) _values(int id, int level) {
    final raw = _m(skillTable['$id']);
    if (raw.isEmpty) throw StateError('技能$id配置缺失');
    final cap = _n(raw['skillAddLevelMax']).toInt();
    var effective = max(level - 1, 0);
    if (cap > 0) effective = min(cap, effective);
    return (
      raw,
      _n(raw['skillDefault']) + _n(raw['skillAdd']) * effective,
      _level(raw['skillCountAdd'], level, offset: 1),
    );
  }

  void _add(int id) {
    final level = max(1, _n(_m(player['skill'])['$id']).toInt());
    final (raw, coefficient, fixed) = _values(id, level);
    var parameter = raw['param'];
    if (parameter is String) parameter = jsonDecode(parameter);
    final segments = _m(parameter)['s'];
    var hits = 0;
    var stiff = 0.0;
    final subs = <(double, double, int)>[];
    if (segments is List)
      for (final value in segments) {
        final s = _m(value);
        final count = _n(s['atkMax']).toInt();
        if (count <= 0 || ![1, 2, 5].contains(s['type'])) continue;
        stiff = max(stiff, _n(s['stiff']));
        final sub = _n(s['skillid']).toInt();
        if (sub > 0) {
          final (_, c, f) = _values(sub, level);
          if (c > 0 || f > 0) subs.add((c, f, count));
        } else {
          hits += count;
        }
      }
    var cd = _level(raw[cdField], level);
    if (cd <= 0 && cdField != 'worldBossCD')
      cd = _level(raw['worldBossCD'], level);
    if (cd <= 0) cd = id == normalId ? 1.2 : 1.5;
    skills[id] = {
      'coef': id == normalId && coefficient <= 0 && fixed <= 0
          ? 1.0
          : max(coefficient, 0.0),
      'fixed': fixed,
      'hits': max(1, hits),
      'subs': subs,
      'cd': cd,
      'mp': id == normalId ? 0.0 : _level(raw['consumeMP'], level),
      'stiff': stiff > 0 ? stiff : .3,
    };
  }

  double estimate(int id) {
    final s = skills[id]!;
    final net = max(_n(panel['atk']) - _n(boss['phyDef']), 1);
    var amount = _n(s['hits']) * (_n(s['fixed']) + net * _n(s['coef']));
    for (final (c, f, count) in s['subs'] as List<(double, double, int)>) {
      amount += count * (f + net * c);
    }
    return amount <= 0
        ? 0
        : max(amount, 1) * (1 + critRate * (critMultiplier - 1));
  }

  int? choose(double now) {
    if (now < actionReady) return null;
    int? best;
    var damage = 0.0;
    for (final id in bar) {
      final s = skills[id]!;
      if (now < (ready[id] ?? 0) || mp < _n(s['mp'])) continue;
      final value = estimate(id);
      if (value > damage) {
        damage = value;
        best = id;
      }
    }
    return best ?? (now >= normalNext ? normalId : null);
  }

  (int, double) cast(int id, double now) {
    if (now < actionReady ||
        now < (id == normalId ? normalNext : ready[id] ?? 0))
      throw StateError('技能冷却中');
    final s = skills[id];
    if (s == null || mp < _n(s['mp'])) throw StateError('技能不可用');
    final net = max(_n(panel['atk']) - _n(boss['phyDef']), 1);
    var amount = 0.0;
    for (var i = 0; i < _n(s['hits']); i++) {
      amount += _n(s['fixed']) + net * _uniform(.95, 1.05) * _n(s['coef']);
    }
    for (final (c, f, count) in s['subs'] as List<(double, double, int)>) {
      for (var i = 0; i < count; i++) {
        amount += f + net * _uniform(.95, 1.05) * c;
      }
    }
    if (random.nextDouble() < critRate) amount *= critMultiplier;
    final cd = _n(s['cd']);
    double gap;
    if (id == normalId) {
      normalNext = now + cd * _uniform(.95, 1.05);
      gap = cd;
    } else {
      ready[id] = now + cd * _uniform(.95, 1.05);
      gap = max(.2, _n(s['stiff']) + _uniform(.1, .4));
      mp = max(0, mp - _n(s['mp']));
    }
    final maxMp = _n(panel['mpMax']);
    final regen = _n(panel['reMP']) > 0 ? _n(panel['reMP']) : maxMp * .01;
    mp = min(maxMp, mp + regen * gap);
    actionReady = now + gap;
    return (max(amount.toInt(), 1), gap);
  }
}
