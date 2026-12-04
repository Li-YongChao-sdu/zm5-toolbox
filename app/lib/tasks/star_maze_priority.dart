import '../core/util.dart';

/// 星斗幻境「幻境秘宝」的**优先级配置表**（用户 2026-10-25 拍板）。
///
/// 排序口径是「**加伤害多不多**」，不是道具价值：
/// * **S** —— 用户点名的 10 件：白虎圣器、欧鳇手镯、化魔咒、渊邪、时空之轮、
///   东皇密令、噬魂、苍穹号角、牛魔披风、阴尸雷；
/// * **A** —— 强专属（各职业加伤害 / 召唤 / 技能强化的 q4）+ 强通用功能
///   （召唤、爆炸、吸血、霸体、无双加速这类能直接抬伤害的）；
/// * **B** —— 大量暴击 / 幸运（含高攻 + 暴击的专属与神石）；
/// * **C** —— 弱专属 / 纯生存与位移（防御、回血回蓝、跳跃、复活）；
/// * **D** —— 魔石 / 玉 / 神石（只加单项属性，不吃伤害乘法）；
/// * **E** —— **永不选**：临时状态（MazeProp `type == 4`，几场战斗后消失）、
///   扣体力 / 扣星币（`type == 5` 且数值为负）。
///
/// 两个例外：
/// * **馒头 / 星币**平时是 D（[kStarMazeScoreBread] / [kStarMazeScoreCoin]），
///   体力吃紧时会被 [starMazePickScore] 抬到 S 之上（[kStarMazeScoreBreadBoost]）；
/// * **不能叠级的（`lvMax == 1`）且本趟已经拿到** → 分数归零（用户拍板：
///   「不可叠等级的如果已经拿到的话，就不再选择」）。可叠级的（`lvMax > 1`）
///   拿到也**不降分**（用户明确说不要给可叠级装备加分；只是不排除）。
///
/// 为什么要内嵌：官方客户端**不给**候选优先级，玩家得自己判断；我们按用户
/// 给的分档表逐件定价，运行时只读 `subType` + `MazeProp` 的 `lvMax/type`，
/// 不猜、不读额外服务端。
const int kStarMazeScoreS = 1000;
const int kStarMazeScoreA = 700;
const int kStarMazeScoreB = 500;
const int kStarMazeScoreC = 300;
const int kStarMazeScoreD = 150;
const int kStarMazeScoreE = 0;

/// 馒头（5001/5002/5003）平时按 D 处理；体力吃紧时加这个权重 → 优先于 S。
const int kStarMazeScoreBread = kStarMazeScoreD;
const int kStarMazeScoreBreadBoost = 900;

/// 星币（7003 星币+200 / 7004 星币+300）：比普通 D 高一点（能换商店道具）。
const int kStarMazeScoreCoin = 200;

/// 体力吃紧的判据：剩余体力 < 每格 5 点 × 剩余步数 + [kStarMazeStaminaReserve]。
const int kStarMazeStaminaReserve = 15;

/// 馒头 id（`MazeProp.type == 5` 且 `dataType == 101`、数值为正）。
const Set<int> kStarMazeBreadIds = <int>{5001, 5002, 5003};

/// 星币 id（`type == 5` 且 `dataType == 100`、数值为正）。
const Set<int> kStarMazeCoinIds = <int>{7003, 7004};

/// S 档 —— 用户点名的 10 件（`MazeProp.id`）。
const Set<int> kStarMazeS = <int>{
  10025, // 欧鳇手镯（50% 概率攻击 +100%）
  10039, // 时空之轮（技能冷却变 0）
  10042, // 白虎圣器（+100% 攻击 30 秒）
  10047, // 渊邪（+150% 攻击 / +100% 暴击 30 秒）
  10053, // 牛魔披风（召唤牛魔王协助战斗）
  10057, // 化魔咒（伤害转 MP，开场 30 秒持续输出）
  10061, // 东皇密令（召唤东皇太一·噬天）
  10064, // 阴尸雷（击杀爆炸 + 中毒）
  10070, // 噬魂（开局攻击/暴击 +100%）
  10074, // 苍穹号角（攻击扣血 + 暴击 +100%）
};

/// A 档 —— 强专属 + 强通用功能。
const Set<int> kStarMazeA = <int>{
  // ---- 通用（不限定职业）----
  10017, // 天梵净莲：攻击获得的能量 +50%
  10040, // 黄金甲：霸体
  10041, // 遁形袍：隐身 + 破隐一击高伤
  10046, // 白骨冥甲：减伤 + 伤害反弹 + 回血
  10049, // 太虚神甲：受击触发霸体 + 减伤
  10050, // 火凰翎：燃血，攻击附带点燃
  10051, // 混沌珠：灵珠环绕持续伤害
  10052, // 牛魔鼻环：牛头冲撞
  10054, // 诛邪刺：中毒可叠 10 层
  10055, // 毒蟾甲：剧毒光环
  10056, // 蛇杖：召唤小蛇协助战斗
  10060, // 两仪伞骨：天女散花
  10063, // 玄女秘符：召唤九天玄女
  10067, // 紫金红葫芦：聚怪
  10068, // 玄风棕扇：飓风
  10077, // 转轮王的哀嚎：召唤转轮王晕眩
  10078, // 惊魂鼓：击杀叠伤害
  10081, // 双镜：召唤分身
  10082, // 风廉羽扇：旋风
  10088, // 青龙剑：召唤青龙
  // ---- 强专属（悟空）----
  20031, // 净世火云：烈焰闪冷却 0 + 点燃
  20032, // 烈焰天荒：烈焰风暴附带冲击
  20033, // 焚天血魔球：升龙斩/血魔咆哮附带火球
  20064, // 九霄棍：魔影法相/神移幻影 +100% 伤害
  20065, // 离火披风：燃魂/怒火 Lv+2
  // ---- 强专属（龙女）----
  20010, // 神行飞剑：龙影刃伤害 +100%、魔耗 0
  20034, // 潜蛟刃：破隐必暴 + 攻击 +10%
  20035, // 龙影扣：龙之舞附带龙影刃
  20036, // 回魂珠：回龙击投掷回魂球
  20068, // 镇魂刃：幻龙天诛/破魂龙刃 +100% 伤害
  20069, // 暗夜披风：惊龙诀/魔刃诅咒 Lv+2
  // ---- 强专属（唐僧）----
  20017, // 伏魔金刚杵：正法金刚/正法之轮 Lv+2
  20018, // 聚魂书：水魔爆伤害 +100%
  20037, // 正法之轮：正法之轮 +100% 伤害
  20038, // 幻影镜：水幻影触碰伤害 + 冰冻
  20039, // 旃檀：攻击 +35% 30 秒
  20066, // 傲雪杖：九天晶霜/旃檀神掌 +100% 伤害
  20067, // 圣光披风：寒冰盾/无量灭法 Lv+2
  // ---- 强专属（二郎神）----
  20024, // 幻灭枪：+40% 攻击 15 秒
  20040, // 风云仙绫：风卷残云召唤双龙卷
  20041, // 破风罩：范围减风抗
  20042, // 鸣魂幡：恐惧光环
  20070, // 天玄枪：风魔眼/无尽幻影 +100% 伤害
  20071, // 流云披风：风之守护/黑暗腐蚀 Lv+2
  // ---- 强专属（八戒）----
  20029, // 燃血咒：土魔轮/千钧锤伤害 +100%
  20043, // 摩多屠戮耙：反戈盾易伤 + 必暴
  20044, // 乾土鼎：泰山压顶地震持续伤害
  20045, // 净坛钟：天崩地裂回血（长线生存）—— 见 C 档说明，此处按强功能计入
  20072, // 混元钯：土魔刺/狂战巨碑 +100% 伤害
  20073, // 玄金披风：震地波/战意怒吼 Lv+2
  // ---- 强专属（沙僧）----
  20049, // 太极流光：灼烧 + 冰冻
  20050, // 月华：毒雾爆 +50% 技能伤害
  20052, // 金水菩提：半月旋/破月流星 Lv+2
  20053, // 紫金磐龙甲：蓄力减伤 + 护盾
  20054, // 五彩娃娃：傀儡娃娃持续伤害
  20074, // 古藤铲：嗜毒魔种/疾风箭羽 +100% 伤害
  20075, // 苍木披风：回元异草/破镜 Lv+2
  // ---- 强专属（白龙）----
  20058, // 龙渊剑：虚空剑阵/雷魔刺 +100% 伤害
  20061, // 龙魂令：剑魂积蓄 +300%
  20062, // 镇雷幡：范围减雷抗
  20063, // 御雷珠：满电荷需求 −30%
  20076, // 诸天剑：魔龙噬斩/斩金截玉 +100% 伤害
  20077, // 逆鳞披风：矫若惊龙/天雷诀 Lv+2
  // ---- 强专属（瑶瑶）----
  20081, // 故梦留香囊：倚伞归元反弹狐火弹
  20084, // 月胧听风伞：风刃天舞 20% 易伤
  20085, // 灵犀坠：暗狐逐影烬夜砸地两次
  20086, // 天命狐火：命中降 30 全属性抗性
  20087, // 妈妈送的伞：千伞风涡/狐影天袭 +100% 伤害
  20088, // 灵狐披风：芳菲垂雨/炎狐颂佑 Lv+2
};

/// B 档 —— 大量暴击 / 幸运（含「高攻 + 暴击」的专属与神石）。
const Set<int> kStarMazeB = <int>{
  10020, // 番天印：+30% 暴击（开场 30 秒）
  10026, // 宣花坠：+15% 攻击
  10071, // 如意：开局随机一项大属性
  10072, // 水玲珑：+20% 暴击
  10073, // 地魁花篮：+10% 攻击 + 低魔回蓝
  10079, // 寒月：闪避 + 月光攻击
  10087, // 灵花葫芦：召唤鬼舞飞柳 + 解控加速
  20002, // 凤翅紫金冠：暴击 +20% / 幸运 +10%
  20003, // 藕丝步云履：攻击 +925
  20004, // 如意金箍棒：攻击 +25% / 幸运 +10%
  20005, // 筋斗云：移动 +30%（开场）
  20007, // 干将莫邪：攻击 +25% / 暴击 +15%
  20009, // 拭剑石：+50% 暴击（开场 30 秒）
  20013, // 九环锡杖：攻击 +25% / 回魔 +15%
  20019, // 嗜血灵针：攻击 +15% + 流血
  20020, // 迷魂香：攻击 +15% + 晕眩
  20023, // 定风珠：攻击 +25%
  20025, // 上宝沁金钯：攻击 +25%
  20030, // 奇门五行令：攻击 +10% / 暴击 +25%
  20046, // 护法灭魔：攻击 +1395 / 暴击 +2100
  20055, // 玲珑玉：暴击 +20% / 回魔 +10%
  20056, // 苍龙戒：攻击 +1418 / 韧性 +2134
  20078, // 好运铃铛：暴击 +15% / 幸运 +15%
  20079, // 青丘祈愿符：攻击 +1450 / 闪避 +2000
  20082, // 千面换形衣：+20% 最终闪避率
};

/// C 档 —— 弱专属 / 纯生存与位移。
const Set<int> kStarMazeC = <int>{
  10018, // 会神珠：−10% MP 技能消耗
  10021, // 天甲：防御/生命 +10%，攻击 −5%
  10022, // 通灵扳指：生命越高闪避越高
  10023, // 无尘靴：+20% 闪避
  10024, // 点睛玉扣：命中 +20% / 暴击 −10%
  10048, // 万里翼：三段跳
  10058, // 生肌环：MP 消耗转化 HP
  10059, // 枯叶灵：受击回元
  10062, // 王母元牌：濒死回复 100% HP
  10065, // 多智青莲：前冲霸体 + 减伤
  10066, // 多宝瓶：击杀掉落蟠桃/蓝壶
  10069, // 杏黄旗：2% 概率沉默
  10075, // 破幻花链：免疫晕眩（开场 30 秒）
  10076, // 混元珍珠伞：受击护盾
  10080, // 破风石：受击沉默
  20001, // 锁子黄金甲：攻击/生命/魔法 +10%
  20006, // 救命猴毛：复活一次
  20008, // 软烟罗锦：闪避 + 三段跳
  20011, // 镇海珠：攻击附带减速
  20012, // 分水星盘：伤害转化 MP
  20014, // 金蝉袈裟：防御 + 法力
  20015, // 无字经：开场无双满，每秒烧血
  20016, // 慈悲：概率免伤
  20021, // 伏龙玉璧：持续回无双
  20022, // 风袋：闪避 + 移速
  20026, // 吸血咒：泰山压顶附带吸血
  20027, // 顽石金刚：防御/生命/回血
  20028, // 煞血阵旗：煞血阵减伤
  20045, // 净坛钟：天崩地裂回血
  20047, // 鬼牙摄魂：回魔 + 魔法
  20048, // 白玉琉璃冠：回血 + 生命
  20051, // 平步青云：三段跳 + 移速 + 闪避
  20057, // 地煞灵戒：攻击附带麻痹减速
  20059, // 金鳞龙甲：减伤 + 回血
  20060, // 跃龙门：移速 + 闪避
  20080, // 相思结：狐火能量翻倍
  20083, // 九尾续魂心：复活 9 次
};

/// D 档 —— 魔石 / 玉 / 神石（只加单项属性）。
const Set<int> kStarMazeD = <int>{
  10001, 10002, 10003, 10004, 10005, 10006, 10007, 10008, // 魔石
  10009, 10010, 10011, 10012, 10013, 10014, 10015, 10016, // 玉
  10019, // 风雷旗：纯抗性
  10027, 10028, 10029, 10030, 10031, 10032, 10033, 10034,
  10035, 10036, 10037, 10038, // 神石
};

/// E 档 —— **永不选**：
/// * `MazeProp.type == 4` 的临时状态（致盲/力竭/诅咒/中毒/顿悟…，几场战斗后消失）；
/// * `type == 5` 且数值为负（扣体力 / 扣星币）。
const Set<int> kStarMazeE = <int>{
  1000, 1001, 1002, 1003, 1004, 1005, 1006, 1007, 1008, 1009, 1010,
  6001, 6002, // 体力 −10 / −25
  7001, 7002, 7005, // 星币 −10 / −20 / −300
};

/// 从 `MazeProp` 表里按 id 取一行（表缺失 / 认不出 → null）。
///
/// 表是 `{ "10001": {...}, ... }`（`app/assets/gameinfo/MazeProp.json`）；
/// 也容忍 `List` 形态，避免 online 快照换结构时直接失效。
Map<Object?, Object?>? starMazePropRow(Object? table, int id) {
  if (table is Map) {
    final v = table['$id'];
    if (v is Map) return v.cast<Object?, Object?>();
    for (final e in table.values) {
      if (e is Map && asInt(e['id']) == id) return e.cast<Object?, Object?>();
    }
    return null;
  }
  if (table is List) {
    for (final e in table) {
      if (e is Map && asInt(e['id']) == id) return e.cast<Object?, Object?>();
    }
  }
  return null;
}

/// 单项**基础分**（只看 id，不看背包 / 体力）。
///
/// [row] = `MazeProp` 那一行：给「表里没有显式分档的新道具」按
/// `type / career / quality` 兜底（认不出就按 E，不瞎选）。
int starMazeBaseScore(int subType, [Map<Object?, Object?>? row]) {
  if (kStarMazeS.contains(subType)) return kStarMazeScoreS;
  if (kStarMazeA.contains(subType)) return kStarMazeScoreA;
  if (kStarMazeB.contains(subType)) return kStarMazeScoreB;
  if (kStarMazeC.contains(subType)) return kStarMazeScoreC;
  if (kStarMazeD.contains(subType)) return kStarMazeScoreD;
  if (kStarMazeE.contains(subType)) return kStarMazeScoreE;
  if (kStarMazeBreadIds.contains(subType)) return kStarMazeScoreBread;
  if (kStarMazeCoinIds.contains(subType)) return kStarMazeScoreCoin;
  // 表里没列到的新道具（游戏更新才会出现）：按字段兜底，别一律当 E。
  final type = asInt(row?['type']);
  if (type == 4) return kStarMazeScoreE;
  if (type == 5) return asInt(row?['number']) > 0 ? kStarMazeScoreCoin : kStarMazeScoreE;
  if (type == 3) {
    if (asInt(row?['career']) > 0) return kStarMazeScoreC;
    if (asInt(row?['quality']) <= 1) return kStarMazeScoreD;
    return kStarMazeScoreB;
  }
  return kStarMazeScoreE;
}

/// 该道具「满级」需要的件数（官方 `MazeDungeonManager.hasMaxLev` 口径）。
///
/// * `lvMax <= 0` → 0 = 不限量（永远不满）；
/// * `20083`（九尾续魂心）官方特判：**有 1 件就算满**（表里写 9 是显示用的）。
int starMazeMaxLevel(int subType, [Map<Object?, Object?>? row]) {
  // 官方的特判在 `lvMax > 0` 分支里，且 20083 的 `lvMax` 恒为 9 →
  // 先认 id：不依赖表也能判「已有 1 件就算满」。
  if (subType == 20083) return 1;
  final lv = asInt(row?['lvMax']);
  if (lv <= 0) return 0;
  return lv;
}

/// 本趟已经拿到的件数是否到了上限（到了就不再选）。
bool starMazeMaxed(
  int subType, {
  Object? propTable,
  required Map<int, int> owned,
}) {
  final row = starMazePropRow(propTable, subType);
  final max = starMazeMaxLevel(subType, row);
  if (max <= 0) return false;
  return (owned[subType] ?? 0) >= max;
}

/// 体力是否吃紧：剩余体力撑不到「每格 5 点 × 剩余步数 + 余量」。
bool starMazeStaminaTight({required int stamina, required int stepsLeft}) =>
    stamina < 5 * stepsLeft + kStarMazeStaminaReserve;

/// **选择分数**：基础分 → 满级归零 → 体力吃紧时把馒头抬到最前。
///
/// [owned] 只统计**本趟**已经拿到的（`getMapData` 不回背包，见
/// `MazeDungeonManager.onGetMapData`：只重建 `mazeItem`/`mazeBuff`），
/// 所以这是「假装看不到已有背包」的口径 —— 用户拍板的前提。
int starMazePickScore({
  required int subType,
  Object? propTable,
  required Map<int, int> owned,
  required int stamina,
  required int stepsLeft,
}) {
  final row = starMazePropRow(propTable, subType);
  final max = starMazeMaxLevel(subType, row);
  if (max > 0 && (owned[subType] ?? 0) >= max) return kStarMazeScoreE;
  var score = starMazeBaseScore(subType, row);
  if (kStarMazeBreadIds.contains(subType) &&
      starMazeStaminaTight(stamina: stamina, stepsLeft: stepsLeft)) {
    score += kStarMazeScoreBreadBoost;
  }
  return score;
}

/// 从候选里挑**分数最高**的下标（同分取下标最小的；全 E 也返回 0）。
///
/// **必须选一个**：客户端 `chooseReward` 成功后才把 `pos.status` 置 1，
/// 不选就会卡在当前节点 —— 所以即使全是满级道具也选第 0 个（官方也是这么弹
/// 「已满级，确定继续？」的）。
int starMazeBestIndex(
  List<int> subTypes, {
  Object? propTable,
  Map<int, int> owned = const <int, int>{},
  int stamina = 0,
  int stepsLeft = 0,
}) {
  if (subTypes.isEmpty) return 0;
  var best = 0;
  var bestScore = -1;
  for (var i = 0; i < subTypes.length; i++) {
    final s = starMazePickScore(
      subType: subTypes[i],
      propTable: propTable,
      owned: owned,
      stamina: stamina,
      stepsLeft: stepsLeft,
    );
    if (s > bestScore) {
      bestScore = s;
      best = i;
    }
  }
  return best;
}
