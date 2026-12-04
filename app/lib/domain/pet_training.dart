import 'dart:convert';

int petTrainingInt(Object? value, [int fallback = 0]) =>
    int.tryParse('$value') ?? fallback;
Map<String, Object?> petTrainingMap(Object? value) => value is Map
    ? value.map((key, value) => MapEntry('$key', value))
    : <String, Object?>{};

class PetTrainingConfig {
  factory PetTrainingConfig.fromJson(Map<String, Object?> json) => PetTrainingConfig(
    batchSize: petTrainingInt(json['batchSize'], 10),
    cycles: petTrainingInt(json['cycles'], 1),
    maxAttempts: petTrainingInt(json['maxAttempts'], 1000),
    targetPassive: petTrainingInt(json['targetPassive'], 3),
    retainPassive: petTrainingInt(json['retainPassive'], 3),
    maxLevel: petTrainingInt(json['maxLevel'], 45),
    mapId: petTrainingInt(json['mapId']),
    purchaseCount: petTrainingInt(json['purchaseCount'], 100),
    spiritBudget: petTrainingInt(json['spiritBudget']),
    secondsPerRound: petTrainingInt(json['secondsPerRound'], 8),
    dual: json['dual'] != false, harvest: json['harvest'] == true,
    buyGourds: json['buyGourds'] == true,
  );
  const PetTrainingConfig({
    this.batchSize = 10,
    this.cycles = 1,
    this.maxAttempts = 1000,
    this.targetPassive = 3,
    this.retainPassive = 3,
    this.maxLevel = 45,
    this.mapId = 0,
    this.dual = true,
    this.harvest = false,
    this.buyGourds = false,
    this.purchaseCount = 100,
    this.spiritBudget = 0,
    this.secondsPerRound = 8,
  });
  final int batchSize, cycles, maxAttempts, targetPassive, retainPassive;
  final int maxLevel, mapId, purchaseCount, spiritBudget, secondsPerRound;
  final bool dual, harvest, buyGourds;
  String? validate() {
    if (batchSize < 1 || batchSize > 100) return '每批数量须为 1～100';
    if (cycles < 0 || cycles > 1000) return '循环轮数须为 0～1000';
    if (maxAttempts < batchSize || maxAttempts > 100000) return '最大捕捉次数不合理';
    if (![2, 3].contains(targetPassive) || ![2, 3].contains(retainPassive))
      return '潜能等级须为 2 或 3';
    if (maxLevel < 1 || maxLevel > 101 || mapId < 0 || secondsPerRound < 1)
      return '培养参数无效';
    if (buyGourds &&
        (purchaseCount < 1 || purchaseCount > 10000 || spiritBudget < 1))
      return '请设置葫芦补购数量和灵魂预算';
    return null;
  }

  Map<String, Object?> toJson() => {
    'batchSize': batchSize,
    'cycles': cycles,
    'maxAttempts': maxAttempts,
    'targetPassive': targetPassive,
    'retainPassive': retainPassive,
    'maxLevel': maxLevel,
    'mapId': mapId,
    'dual': dual,
    'harvest': harvest,
    'buyGourds': buyGourds,
    'purchaseCount': purchaseCount,
    'spiritBudget': spiritBudget,
    'secondsPerRound': secondsPerRound,
  };
}

Map<String, Map<String, Object?>> trainingPets(Object? info) {
  final data = petTrainingMap(info);
  final pets = <String, Map<String, Object?>>{};
  petTrainingMap(petTrainingMap(data['bag'])['pet']).forEach((key, raw) {
    final pet = petTrainingMap(raw);
    if (pet.isNotEmpty) pets[key] = pet;
  });
  for (final role in ['p1', 'p2']) {
    final pet = petTrainingMap(
      petTrainingMap(petTrainingMap(data[role])['equipments'])['pet'],
    );
    final id = '${pet['entityId'] ?? ''}';
    if (id.isNotEmpty) pets[id] = pet;
  }
  return pets;
}

Map<String, Object?> trainingEquipped(Object? info, int index) =>
    petTrainingMap(
      petTrainingMap(
        petTrainingMap(petTrainingMap(info)['p${index + 1}'])['equipments'],
      )['pet'],
    );
Map<String, Object?> trainingPassives(Object? pet) =>
    petTrainingMap(petTrainingMap(petTrainingMap(pet)['skill'])['passivity']);
int trainingBestPassive(Object? pet) => trainingPassives(pet).values.fold(
  0,
  (int best, value) =>
      petTrainingInt(value) > best ? petTrainingInt(value) : best,
);
bool trainingQualifies(Object? pet) {
  final data = petTrainingMap(pet);
  return const {'170111101', '170121101'}.contains('${data['id']}') &&
      petTrainingInt(data['capacity']) >= 4;
}

String? trainingEarlyReason(
  Object? pet,
  PetTrainingConfig config,
  int roleCeiling,
) {
  final data = petTrainingMap(pet);
  if (trainingBestPassive(pet) >= config.targetPassive) return '潜能达标';
  final capacity = petTrainingInt(data['capacity']);
  if (capacity > 0 && trainingPassives(pet).length >= capacity) return '潜能格已满';
  if (petTrainingInt(data['level']) >= roleCeiling) return '已到等级上限';
  return null;
}

int trainingLatestMap(Object? info) {
  final dungeon = petTrainingMap(petTrainingMap(info)['dungeon']);
  final ids =
      dungeon.entries
          .where((e) {
            final id = petTrainingInt(e.key);
            return id > 0 &&
                id <= 100 &&
                id != 61 &&
                id != 80 &&
                petTrainingMap(e.value)['id'] != null;
          })
          .map((e) => petTrainingInt(e.key))
          .toList()
        ..sort();
  if (ids.isEmpty) throw StateError('已开放主线数据未就绪');
  return ids.last;
}

/// 只持久化操作进度；账号凭据、二级密码从不进入清单。
class PetTrainingBatch {
  PetTrainingBatch({
    required this.id,
    required this.accountId,
    required this.slot,
    required this.initialIds,
    required this.original,
    required this.config,
  });
  final String id, accountId;
  final int slot;
  final Set<String> initialIds;
  final Map<int, String?> original;
  final Map<String, Object?> config;
  final Map<String, Map<String, Object?>> caught = {};
  final Set<String> trained = {}, released = {}, retained = {};
  final List<Map<String, Object?>> records = [];
  Map<String, Object?>? pending;
  String stage = 'capture', status = 'ready', message = '';
  int attempts = 0, flowers = 0, spiritSpent = 0, rounds = 0;
  bool owns(String id) =>
      caught.containsKey(id) &&
      !initialIds.contains(id) &&
      !original.values.contains(id);
  Map<String, Object?> toJson() => {
    'version': 1,
    'id': id,
    'accountId': accountId,
    'slot': slot,
    'initialIds': initialIds.toList(),
    'original': original.map((k, v) => MapEntry('$k', v)),
    'config': config,
    'caught': caught,
    'trained': trained.toList(),
    'released': released.toList(),
    'retained': retained.toList(),
    'records': records,
    'pending': pending,
    'stage': stage,
    'status': status,
    'message': message,
    'attempts': attempts,
    'flowers': flowers,
    'spiritSpent': spiritSpent,
    'rounds': rounds,
  };
  factory PetTrainingBatch.fromJson(Map<String, Object?> json) {
    Set<String> ids(Object? raw) =>
        raw is List ? raw.map((e) => '$e').toSet() : {};
    final batch = PetTrainingBatch(
      id: '${json['id']}',
      accountId: '${json['accountId']}',
      slot: petTrainingInt(json['slot'], -1),
      initialIds: ids(json['initialIds']),
      original: petTrainingMap(json['original'])
          .map((k, v) => MapEntry(int.parse(k), v == null ? null : '$v')),
      config: petTrainingMap(json['config']),
    );
    petTrainingMap(json['caught'])
        .forEach((id, pet) => batch.caught[id] = petTrainingMap(pet));
    batch.trained.addAll(ids(json['trained']));
    batch.released.addAll(ids(json['released']));
    batch.retained.addAll(ids(json['retained']));
    if (json['records'] is List)
      batch.records.addAll((json['records'] as List).map(petTrainingMap));
    batch.pending = json['pending'] is Map
        ? petTrainingMap(json['pending'])
        : null;
    batch.stage = '${json['stage']}';
    batch.status = '${json['status']}';
    batch.message = '${json['message'] ?? ''}';
    batch.attempts = petTrainingInt(json['attempts']);
    batch.flowers = petTrainingInt(json['flowers']);
    batch.rounds = petTrainingInt(json['rounds']);
    batch.spiritSpent = petTrainingInt(json['spiritSpent']);
    if (batch.initialIds.intersection(batch.caught.keys.toSet()).isNotEmpty) {
      throw const FormatException('批次混入原有宠物');
    }
    return batch;
  }
  Map<String, Object?> snapshot() =>
      (jsonDecode(jsonEncode(toJson())) as Map).cast<String, Object?>();
}
