/// `cg1_<资源日期>_<序号>.swf` 配置包解析。
///
/// **它其实不是 SWF**：魔数 `0A 0B 01 05` = 裸 **AMF3**（清单里 `type=fz`，`.swf` 是幌子），
/// 所以这里**不做任何 SWF 容器解码**。
///
/// 布局（客户端 `AssetLoader.parseFz`，见 `docs/GAME-REF.md` §5）：
/// ```
/// head = readObject()            # {fn: 397}
/// for _ in range(fn):
///     entry = readObject(); entry.inflate()      # zlib
///     w = entry.readObject()                     # {ver, data, prefixName}
///     ver==2: data.uncompress("lzma") -> readObject()   # 实测 397/397 全是 ver==2
///     else:   data.uncompress()       -> toString()
/// ```
library;

import 'dart:convert';
import 'dart:typed_data';

import 'amf3.dart';
import 'lzma.dart';
import 'table_codec.dart';

/// 一包配置表。
class Cg1Bundle {
  Cg1Bundle._(this.tables, this.entryCount, this.failures);

  /// `prefixName` → 表数据（`Map` / `List` / `String`）。
  final Map<String, Object?> tables;
  final int entryCount;
  final Map<String, String> failures;

  /// 历史清单，供离线导出和旧调用方选择子集。运行时完整解析配置包。
  static const List<String> hotTables = [
    'Activity',
    'BlackMarket',
    'BlackMarket_activity',
    'BuffScene',
    'Challenge',
    'ChallengeApply',
    'ClimbHigh',
    'CloudLadder',
    // 炼丹炉配方 / 等级（`domain/mechanics/stove_catalog`、丹药/羽毛/宝石合成任务）。
    'Compose',
    'ComposeLevel',
    'CloudLadderHelp',
    'Collect',
    'Common',
    'ConsumeConfig',
    'CreateRole',
    'Card',
    'Emoji',
    'Fairy',
    'Fashion',
    'MonthCard',
    'Monster',
    'MonsterCard',
    'PetBattleFuLu',
    'PetElf',
    'Skill',
    'UnionWarehouse',
    'WeaponSpirit',
    'WorldBoss',
    'DailyTask',
    'DailyTaskHelper',
    'DailyTaskReward',
    'DailyTaskSignIn',
    'DemonTowerChallenge',
    // 双十一神汪卡：每日可抽次数（Double11Common）/ 卡名与存量键（Double11Dog）。
    'Double11Common',
    'Double11Dog',
    'DragonTreasureGuess',
    'DragonTreasureHelper',
    'DragonTreasureMap_0',
    'DragonTreasureMap_1',
    'DragonTreasureMap_11',
    'DragonTreasureMap_12',
    'DragonTreasureMap_13',
    'DragonTreasureMap_2',
    'DragonTreasureMap_3',
    'DragonTreasureTask',
    'Dungeon',
    'DungeonGrade',
    'DungeonHelper',
    'DungeonTower',
    'DungeonTreasureShare',
    'Drop',
    // 装备进阶表：材料阶段 → 套名（material_deal.StageCatalog）。
    'EquAdvance',
    // 装备表：id → 装备名（StageCatalog 取目标装备名）。
    'Equipment',
    // 装备强化表：series + refineLev → 强化石阶段（精英「补强化石」，dungeon_refine.RefineIndex）。
    'EquRefine',
    // 装备普通洗练表：按装备 id 列材料 id 与数量（equip_wash 门槛）。
    'EquReset',
    // 角色升级经验表：按 level 行的 upgradeEXP 逐级升级（save_state 经验合并，对齐官方 UserVO.updateExp）。
    'EXP',
    'FairyExp',
    'FairyFeed',
    'FairySend',
    'FairySendHelp',
    'Feather',
    // 羽毛进阶（`feather_compose`）：高阶羽毛合成配方。
    'FeatherAdvance',
    'FormationFlag',
    'FunctionOpen',
    // 联盟药园（`tasks/garden.dart`）：总配置 / 地块解锁 / 19 种作物。
    'Garden',
    'GardenLand',
    'GardenPlant',
    'GlobalBuy',
    // 心法（`tasks/heart_advance.dart`）：初阶心法上限 / 每重灵魂消耗。
    'Heart',
    'HeartLev',
    // 成长挑战等级奖励（`tasks/growth_challenge.dart`）：id = levelType*1000 + level。
    'GrowthChallengeReward',
    'GrowthChallengeTask',
    'GrowthHelper',
    // 成长版新手有礼（`tasks/new_player_gift.dart`）：`GrowthNewPlayerTask`（label 83）。
    'GrowthNewPlayerTask',
    'HolidayWelfare',
    'HolidayWelfareHelper',
    'HolidayWelfareTask',
    'LandingReward',
    'LandingReward15',
    'LandingReward15Helper',
    'LevelBag',
    'Liveness',
    'LivenessReward',
    'Magicweapon',
    'MagicweaponAdvance',
    'MagicweaponEments',
    'MagicweaponLev',
    'Mail',
    // 丹药服用配置（`pill_compose`、十殿养心法）：每颗丹药上限/对应心法/每颗加多少。
    'Medical',
    // 星斗幻境（`tasks/star_maze.dart`）：章节配置 / 事件选项 / 商店 / 道具等级 / 温泉。
    'MazeDeploy',
    'MazeEvent',
    'MazeGoods',
    'MazeProp',
    'MazeReward',
    'MonsterCardLottery',
    // 神秘商店：每日免费购买额度 + 格子配置（`tasks/mystery_shop.dart`）。
    'MysteryShop',
    // 新手有礼（`tasks/new_player_gift.dart`）：`NewPlayerTask`（label 98）。
    'NewPlayerTask',
    'ObjectType',
    'OnlineReward',
    'OpenPack',
    'Pet',
    'PetChallengeLayer',
    'PetChallengDungeon',
    'PetElfLottery',
    'PowerAttribute',
    'Prop',
    // 材料兑换表：subType → type/level（material_deal.PropExchangeIndex）。
    'PropExchange',
    'QualityColor',
    'Reward',
    'Rune',
    'Scene',
    // 藏宝商店（`ShopMore[15]`，`Shop` 表 `type==8`；任务 `treasure_shop`）。
    'Shop',
    'SpeedDevelop',
    'Sweep',
    'TaskType',
    // 称号配置 / 解锁条件（`title_max_power`）。
    'Title',
    'TitleOpen',
    'Teacher',
    'TeacherLearn',
    'TimeEnergy',
    'VIP',
    'WhiteDragonHelper',
    'WhiteDragonReward',
    'WhiteDragonTask',
    'Wish',
    'WishCommon',
    // 翅膀（`tasks/grow/wing_grow.dart`：解锁 / 穿戴 / 进阶 / 镶嵌都查 `Wing` 表）。
    // 漏了它 → 翅膀任务永远「数据未就绪」（2026-11-07 用户报）。
    'Wing',
    // 羽织（翅膀外观）配置（`feather_compose` 商店兑换）。
    'WingFacade',
    'WorldBossHelper',
  ];

  /// **生成物表**（不来自 cg1 包、也不进线上快照，只吃内置 baseline）：
  /// * `DungeonRoute` —— 主线地图流程表，生成器 `swf/scripts/gen_dungeon_route.py`。
  /// * `DemonTowerBoss` —— 镇妖塔 boss 图 id 集合，生成器
  ///   `swf/scripts/gen_demon_tower_boss.py`（判据是 TMX 的 `manCreater.isBoss`）。
  ///
  /// 加这里就够：`gameinfo/service.dart` 的 `init()` 会照单加载、线上快照刷新时也会**保留**它们。
  static const List<String> generatedTables = [
    'DemonTowerBoss',
    'DungeonArea',
    'DungeonRoute',
  ];

  /// 解析整包。
  /// [only] 仅用于离线子集读取，运行时省略此参数以解析全部表。
  ///
  /// 单条读坏了只跳过那一条（参考实现同样容错），不整包失败。
  static Cg1Bundle parse(Uint8List bytes, {Set<String>? only}) {
    final outer = Amf3Reader(bytes);
    final head = outer.read();
    final fn = (head is Map && head['fn'] is int) ? head['fn'] as int : 0;
    if (fn <= 0) throw const FormatException('配置包表数量无效');

    final out = <String, Object?>{};
    final failures = <String, String>{};
    for (var i = 0; i < fn; i++) {
      Object? entry;
      try {
        entry = outer.read();
      } catch (error) {
        failures['entry$i'] = '$error';
        break;
      }
      final w = _wrapper(entry);
      if (w == null) {
        failures['entry$i'] = '配置表封装无效';
        continue;
      }
      final key = w['prefixName'];
      final data = w['data'];
      if (key is! String || data is! Uint8List) {
        failures['entry$i'] = '配置表名称或数据无效';
        continue;
      }
      if (only != null && !only.contains(key)) continue; // 只解需要的表
      try {
        out[key] = w['ver'] == 2
            ? Amf3Reader(lzmaAlone(data)).read()
            : utf8.decode(zlibDecode(data), allowMalformed: true);
      } catch (error) {
        failures[key] = '$error';
      }
    }
    return Cg1Bundle._(out, fn, failures);
  }

  /// 只取热表（运行时用）。
  Map<String, Object?> hot() => {
    for (final k in hotTables)
      if (tables[k] != null) k: tables[k]!,
  };

  static Map<String, Object?>? _wrapper(Object? entry) {
    Object? decoded = entry;
    if (entry is Uint8List) {
      try {
        decoded = Amf3Reader(zlibDecode(entry)).read();
      } catch (_) {
        return null;
      }
    }
    return decoded is Map ? decoded.cast<String, Object?>() : null;
  }
}

/// 完整解析并编码所有表。离线调用方可通过 [only] 选择子集。
///
/// **顶层函数**（不捕获实例），可在 `Isolate.run` 里跑 → 解析放后台、不卡 UI。
Map<String, String> encodeTables(Uint8List bytes, [Set<String>? only]) {
  final bundle = Cg1Bundle.parse(bytes, only: only);
  if (bundle.failures.isNotEmpty) {
    throw FormatException('配置表解析失败 ${bundle.failures}');
  }
  if (only == null && bundle.tables.length != bundle.entryCount) {
    throw const FormatException('配置包表数量不匹配');
  }
  final encoded = <String, String>{};
  for (final entry in bundle.tables.entries) {
    try {
      encoded[entry.key] = encodeConfigTable(entry.value);
    } on Object catch (error) {
      throw FormatException('配置表 ${entry.key} 无法缓存：$error');
    }
  }
  return encoded;
}
