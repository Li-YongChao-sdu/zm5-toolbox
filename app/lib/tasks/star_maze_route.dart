/// 星斗幻境的**一次性全局路线规划**（用户 2026-10-25 拍板）。
///
/// 口径：
/// * **能看到整张地图**（`map` 是每一行能走到下一行的哪几列，`event` 是每个
///   节点的类型），**看不到节点奖励** —— 所以只看节点类型评分，不预读奖励；
/// * 每张图（每章）**只在开局 / 半途接手时规划一次**，不逐格贪心；
/// * 目标是**妖王 `203`**；上一行的任何一格都能走，走完一行必须落到下一行的
///   某一格（`map[row][col]` 就是这一格能去的下一行列号）。
///
/// 评分（[starMazeNodeValue]）：
/// * 温泉 `401` 最高（+25 体力，能多走 5 格）；
/// * 问号 `101` 次高（免费选一件秘宝）；精英 `202` 紧随（奖励池更好）；
/// * 宝箱 `500/501` 也是免费选一件；
/// * 商店 `301` 加分，**每章最后两行**与**第 3 章**再加一档（用户：尽量在每层
///   结尾和第三层进商店）；
/// * 小怪 `201` 中性偏正（也有过关奖励）；
/// * `type == 0 && param != 0` 强罚 —— `MazeGenerate.event_0` 里这些格子是
///   「待定 / 不明事件」（`MazeProp 10101` 的名字就叫「待定」），可能卡住，
///   能绕就绕（唯一通路时仍会走）。
///
/// 体力：每格固定扣 5（`MazeDeploy.deleteProp = "101,5"`），路线长度是**固定**
/// 的（每走一步只下移一行），所以开局只算一次「剩下的体力 + 沿途温泉 ≥ 5 × 步数」；
/// 不够时优先选**温泉更多**的路线（DP 的第三维就是温泉个数）。
library;

import '../core/util.dart';
import 'star_maze_priority.dart' show kStarMazeStaminaReserve;


/// 节点类型（`scene.mazeHandler.getMapData` 的 `event[row][col][0]`）。
const int kMazeNodeEmpty = 0;
const int kMazeNodeQuiz = 101;
const int kMazeNodeMonster = 201;
const int kMazeNodeElite = 202;
const int kMazeNodeBoss = 203;
const int kMazeNodeShop = 301;
const int kMazeNodeHotSpring = 401;
const int kMazeNodeBoxA = 500;
const int kMazeNodeBoxB = 501;

/// 温泉回多少体力（`MazeReward 40101` 的 `must = "101,25"`）。
const int kMazeHotSpringStamina = 25;

/// 走一格扣多少体力（`MazeDeploy.deleteProp = "101,5"`）。
const int kMazeStepStamina = 5;

/// 一个格子（`row` = 第几行，`col` = 这一行的第几列）。
class StarMazeNode {
  const StarMazeNode(this.row, this.col);

  final int row;
  final int col;

  @override
  bool operator ==(Object other) =>
      other is StarMazeNode && other.row == row && other.col == col;

  @override
  int get hashCode => Object.hash(row, col);

  @override
  String toString() => '($row,$col)';
}

/// 规划结果。
class StarMazePlan {
  const StarMazePlan({
    required this.path,
    required this.score,
    required this.steps,
    required this.hotSprings,
    required this.battles,
    required this.staminaShort,
  });

  /// 从当前位置起的**下一步开始的节点序列**（不含脚下那一格）。
  final List<StarMazeNode> path;

  /// 沿路节点评分之和（只用于比较，不是收益）。
  final int score;

  /// 还要走几格（= [path].length）。
  final int steps;

  /// 沿途温泉个数（`401`）。
  final int hotSprings;

  /// 沿途战斗个数（`201/202/203`）。
  final int battles;

  /// true = 体力撑不到（连温泉都算上也差）→ 调用方开跑前就要报「体力不足」。
  final bool staminaShort;

  bool get isEmpty => path.isEmpty;
}

/// 把回包里的 `map` / `event` 转成 `List<List<List<int>>>`；
/// 形状不对（不是三层列表）→ null。
List<List<List<int>>>? starMazeGrid(Object? raw) {
  if (raw is! List) return null;
  final out = <List<List<int>>>[];
  for (final row in raw) {
    if (row is! List) return null;
    final r = <List<int>>[];
    for (final cell in row) {
      if (cell is! List) return null;
      r.add(<int>[for (final v in cell) asInt(v)]);
    }
    out.add(r);
  }
  return out;
}

/// 某格的事件类型（越界 → 0）。
int starMazeTypeAt(List<List<List<int>>> events, int row, int col) {
  if (row < 0 || row >= events.length) return 0;
  final r = events[row];
  if (col < 0 || col >= r.length) return 0;
  final e = r[col];
  return e.isEmpty ? 0 : e[0];
}

/// 某格的事件参数（越界 → 0）。
int starMazeParamAt(List<List<List<int>>> events, int row, int col) {
  if (row < 0 || row >= events.length) return 0;
  final r = events[row];
  if (col < 0 || col >= r.length) return 0;
  final e = r[col];
  return e.length > 1 ? e[1] : 0;
}

/// 单个节点的**路线评分**（见文件头）。
///
/// [hotBonus] = 体力吃紧时给温泉的额外权重（由 [starMazePlanRoute] 现算）。
int starMazeNodeValue({
  required int type,
  required int param,
  required int row,
  required int rows,
  required int chapter,
  bool hotBonus = false,
}) {
  switch (type) {
    case kMazeNodeHotSpring:
      return 70 + (hotBonus ? 80 : 0);
    case kMazeNodeQuiz:
      return 60;
    case kMazeNodeElite:
      return 55;
    case kMazeNodeBoxA:
    case kMazeNodeBoxB:
      return 40;
    case kMazeNodeMonster:
      return 20;
    case kMazeNodeShop:
      // 每章最后两行 / 第 3 章：商店更重要（补体力、买高优先级秘宝）。
      return (row >= rows - 2 || chapter >= 3) ? 60 : 30;
    case kMazeNodeBoss:
      return 0;
    case kMazeNodeEmpty:
      return param == 0 ? 0 : -60;
    default:
      return -80;
  }
}

/// 规划一条从当前位置（或入口）到妖王的路线。
///
/// * [from] = `getMapData` 里的 `pos`（**脚下这一格，已站上去**）；
///   `null` = 还没进图，第一行的任意一格都能直接走；
/// * [stamina] = 当前体力（`mazeItem["101"].count`）；
/// * [chapter] = 当前大层（1..3，只影响商店权重）。
///
/// 找不到通路 → null；`from` 已经在妖王行 → 空路线（[StarMazePlan.isEmpty]）。
StarMazePlan? starMazePlanRoute({
  required List<List<List<int>>> map,
  required List<List<List<int>>> events,
  required StarMazeNode? from,
  required int stamina,
  required int chapter,
  int stepCost = kMazeStepStamina,
  int hotSpringGain = kMazeHotSpringStamina,
  bool revisit = false,
}) {
  final rows = map.length;
  if (rows == 0) return null;
  var maxCols = 0;
  for (final r in map) {
    if (r.length > maxCols) maxCols = r.length;
  }
  if (maxCols == 0) return null;

  // revisit = 脚下格没结算，从脚下这一行重走；正常接管从下一行起。
  final startRow = from == null
      ? 0
      : (revisit ? from.row : from.row + 1);
  if (startRow >= rows && !revisit) {
    // 已经站在最后一行：没有可走的下一格了。
    return const StarMazePlan(
      path: <StarMazeNode>[],
      score: 0,
      steps: 0,
      hotSprings: 0,
      battles: 0,
      staminaShort: false,
    );
  }

  // 最后一行的目标格：有妖王就只认妖王（`map` 里其余列可能是空格）。
  final lastRow = rows - 1;
  final bossCols = <int>{
    for (var c = 0; c < map[lastRow].length; c++)
      if (starMazeTypeAt(events, lastRow, c) == kMazeNodeBoss) c,
  };
  final goalCols =
      bossCols.isNotEmpty ? bossCols : <int>{for (var c = 0; c < map[lastRow].length; c++) c};

  final steps = rows - startRow;
  final hotBonus = stamina < stepCost * steps + kStarMazeStaminaReserve;

  // dp[row][col][h] = 从这一格走到妖王、**含这一格**、恰好 h 个温泉时的最高分。
  final maxH = rows;
  final dp = <List<List<int?>>>[];
  final nextCol = <List<List<int>>>[];
  for (var r = 0; r < rows; r++) {
    dp.add(<List<int?>>[
      for (var c = 0; c < maxCols; c++) List<int?>.filled(maxH + 1, null),
    ]);
    nextCol.add(<List<int>>[
      for (var c = 0; c < maxCols; c++) List<int>.filled(maxH + 1, -1),
    ]);
  }

  for (var r = lastRow; r >= startRow; r--) {
    final cols = map[r].length;
    for (var c = 0; c < cols; c++) {
      final type = starMazeTypeAt(events, r, c);
      final param = starMazeParamAt(events, r, c);
      final isHot = type == kMazeNodeHotSpring ? 1 : 0;
      final v = starMazeNodeValue(
        type: type,
        param: param,
        row: r,
        rows: rows,
        chapter: chapter,
        hotBonus: hotBonus,
      );
      if (r == lastRow) {
        if (!goalCols.contains(c)) continue;
        if (isHot > maxH) continue;
        dp[r][c][isHot] = v;
        continue;
      }
      final children = map[r][c];
      for (final rawNc in children) {
        final nc = rawNc;
        if (nc < 0 || nc >= map[r + 1].length) continue;
        for (var h2 = 0; h2 <= maxH; h2++) {
          final child = dp[r + 1][nc][h2];
          if (child == null) continue;
          final h = h2 + isHot;
          if (h > maxH) continue;
          final cand = v + child;
          final cur = dp[r][c][h];
          if (cur == null || cand > cur) {
            dp[r][c][h] = cand;
            nextCol[r][c][h] = nc;
          }
        }
      }
    }
  }

  // 起点：入口 → 第一行随便挑；revisit → 只重走脚下这一格；
  // 正常半途接手 → 只能走脚下这一格的下一行。
  final sources = <StarMazeNode>[];
  if (from == null) {
    for (var c = 0; c < map[0].length; c++) {
      sources.add(StarMazeNode(0, c));
    }
  } else if (revisit) {
    if (from.row < 0 || from.row >= rows) return null;
    if (from.col < 0 || from.col >= map[from.row].length) return null;
    sources.add(from);
  } else {
    final r = from.row;
    if (r < 0 || r >= rows) return null;
    if (from.col < 0 || from.col >= map[r].length) return null;
    if (r + 1 >= rows) return null;
    for (final nc in map[r][from.col]) {
      if (nc >= 0 && nc < map[r + 1].length) sources.add(StarMazeNode(r + 1, nc));
    }
  }
  if (sources.isEmpty) return null;

  StarMazeNode? bestFirst;
  var bestH = -1;
  int? bestScore;
  var fallbackFirst = sources.first;
  var fallbackH = -1;
  int? fallbackScore;
  for (final s in sources) {
    for (var h = 0; h <= maxH; h++) {
      final v = dp[s.row][s.col][h];
      if (v == null) continue;
      // 体力必须够走完剩下的格子；温泉按 25 点折算。
      final enough = stamina + hotSpringGain * h >= stepCost * steps;
      if (!enough) {
        if (fallbackScore == null ||
            v > fallbackScore ||
            (v == fallbackScore && h > fallbackH)) {
          fallbackScore = v;
          fallbackFirst = s;
          fallbackH = h;
        }
        continue;
      }
      if (bestScore == null ||
          v > bestScore ||
          (v == bestScore && h > bestH)) {
        bestScore = v;
        bestFirst = s;
        bestH = h;
      }
    }
  }

  final chosenFirst = bestFirst ?? fallbackFirst;
  final chosenH = bestFirst != null ? bestH : fallbackH;
  if (chosenH < 0) return null; // 没有任何通路

  final path = <StarMazeNode>[];
  var r = chosenFirst.row;
  var c = chosenFirst.col;
  var h = chosenH;
  final guard = rows + 2;
  for (var i = 0; i < guard; i++) {
    path.add(StarMazeNode(r, c));
    if (r == lastRow) break;
    final nc = nextCol[r][c][h];
    if (nc < 0) break;
    final isHot = starMazeTypeAt(events, r, c) == kMazeNodeHotSpring ? 1 : 0;
    h -= isHot;
    r += 1;
    c = nc;
  }

  var hotSprings = 0;
  var battles = 0;
  for (final n in path) {
    final t = starMazeTypeAt(events, n.row, n.col);
    if (t == kMazeNodeHotSpring) hotSprings++;
    if (t == kMazeNodeMonster || t == kMazeNodeElite || t == kMazeNodeBoss) {
      battles++;
    }
  }

  final total = dp[chosenFirst.row][chosenFirst.col][chosenH] ?? 0;
  final staminaShort = stamina + hotSpringGain * hotSprings < stepCost * path.length;
  return StarMazePlan(
    path: path,
    score: total,
    steps: path.length,
    hotSprings: hotSprings,
    battles: battles,
    staminaShort: staminaShort,
  );
}

/// 把 `MazeDeploy` 的 `initialize`（`"100,100;101,100"` → `{100: 100, 101: 100}`）
/// 解析成 道具 id → 初始数量。
Map<int, int> starMazeInitialize(Object? raw) {
  final out = <int, int>{};
  for (final part in '$raw'.split(';')) {
    final kv = part.split(',');
    if (kv.length != 2) continue;
    final id = int.tryParse(kv[0].trim());
    final n = int.tryParse(kv[1].trim());
    if (id != null && n != null) out[id] = n;
  }
  return out;
}

/// 把 `MazeDeploy.deleteProp`（`"101,5"`）解析成「体力每格扣多少」。
int starMazeStepCost(Object? raw) {
  for (final part in '$raw'.split(';')) {
    final kv = part.split(',');
    if (kv.length != 2) continue;
    if (int.tryParse(kv[0].trim()) == 101) {
      return int.tryParse(kv[1].trim()) ?? kMazeStepStamina;
    }
  }
  return kMazeStepStamina;
}
