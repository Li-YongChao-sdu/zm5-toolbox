import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/pet_training.dart';
import 'package:zm5/domain/pet_training_mirror.dart';
import 'package:zm5/services/pet_training/runner.dart';
import 'package:zm5/services/pet_training/store.dart';
import 'package:zm5/tasks/task.dart';

class MemoryTrainingStore implements PetTrainingStore {
  final List<Map<String, Object?>> saved = [];
  @override
  Future<void> save(PetTrainingBatch batch) async =>
      saved.add(batch.snapshot());
  @override
  Future<List<PetTrainingBatch>> load(String accountId, int slot) async => saved
      .map(PetTrainingBatch.fromJson)
      .where((b) => b.accountId == accountId && b.slot == slot)
      .toList();
}

Map<String, Object?> pet(String id, {int passive = 0, int level = 1}) => {
  'entityId': id,
  'id': 170111101,
  'capacity': 4,
  'level': level,
  'petEXP': 0,
  'skill': {
    'passivity': {if (passive > 0) '10': passive},
  },
};

void main() {
  for (final outcome in [0, null, 1]) {
    test('普通未捕获回包与矛盾回包：$outcome', () async {
      final info = {
        'bag': {'pet': {}, 'petMaxNum': 10},
        'p1': {'level': 100, 'equipments': {}},
      };
      var gourds = 2, exits = 0;
      final runner = PetTrainingRunner(
        accountId: 'a',
        slot: 0,
        store: MemoryTrainingStore(),
        bindingMatches: () => true,
        ctx: TaskContext(
          log: Logger(),
          saveInfo: () => info,
          bagCount: (_) => gourds,
          onRequest: (route, body) async {
            if (route.endsWith('getUserInfo'))
              return {
                'code': 200,
                'user': {'ticket': 0},
              };
            if (route.endsWith('capture')) {
              gourds--;
              return {
                'code': 200,
                'error': '没有捕捉到该宠物!',
                if (outcome != null) 'success': outcome,
              };
            }
            if (route.endsWith('finishSingleCopy')) exits++;
            return {'code': 200, 'rnd': 100};
          },
        ),
      );
      final result = await runner.run(
        const PetTrainingConfig(batchSize: 1, maxAttempts: 1),
      );
      expect(result.ok, isFalse);
      if (outcome == 1) {
        expect(exits, 0);
        expect(runner.current!.pending, isNotNull);
      } else {
        expect(exits, 1);
        expect(runner.current!.pending, isNull);
        expect(runner.current!.attempts, 1);
        expect(result.message, contains('捕捉尝试上限'));
      }
    });
  }
  test('资格、早停和最新地图按服务端事实判定', () {
    expect(trainingQualifies(pet('new')), isTrue);
    expect(trainingQualifies({...pet('new'), 'capacity': 3}), isFalse);
    expect(
      trainingEarlyReason(
        pet('new', passive: 3),
        const PetTrainingConfig(),
        45,
      ),
      '潜能达标',
    );
    expect(
      trainingEarlyReason(pet('new', level: 45), const PetTrainingConfig(), 45),
      '已到等级上限',
    );
    expect(
      trainingLatestMap({
        'dungeon': {
          '60': {'id': 60},
          '61': {'id': 61},
          '78': {'id': 78},
          '80': {'id': 80},
          '101': {'id': 101},
        },
      }),
      78,
    );
  });
  test('批次序列化保护账号存档与原有宠物', () {
    final batch = PetTrainingBatch(
      id: 'test',
      accountId: 'a',
      slot: 6,
      initialIds: {'old'},
      original: {0: 'equipped'},
      config: const {},
    );
    batch.caught['new'] = pet('new');
    final restored = PetTrainingBatch.fromJson(batch.snapshot());
    expect(restored.accountId, 'a');
    expect(restored.slot, 6);
    expect(restored.owns('old'), isFalse);
    expect(restored.owns('equipped'), isFalse);
    expect(restored.owns('new'), isTrue);
  });
  test('镜像捕捉、出战、升级、卸下、遗忘与放生更新同一份宠物', () {
    final info = <String, Object?>{
      'bag': {'pet': <String, Object?>{}},
      'p1': {'equipments': <String, Object?>{}},
    };
    applyPetTrainingResponse(info, 'scene.petHandler.capture', {
      'code': 200,
      'give': [
        {'type': 'pet', 'data': pet('new')},
      ],
    }, {});
    applyPetTrainingResponse(
      info,
      'scene.characterHandler.putOnEquip',
      {'code': 200, 'equipEntityId': 'new', 'index': 0},
      {'type': 'pet', 'entityId': 'new', 'index': 0},
    );
    expect(trainingEquipped(info, 0)['entityId'], 'new');
    applyPetTrainingPush(info, 'onPetUpgrade', {
      'data': pet('new', passive: 3, level: 10),
    });
    expect(trainingBestPassive(trainingPets(info)['new']), 3);
    applyPetTrainingResponse(
      info,
      'scene.characterHandler.takeOffEquip',
      {'code': 200},
      {'part': 'pet', 'index': 0},
    );
    applyPetTrainingResponse(
      info,
      'scene.petHandler.removePassivitySkill',
      {'code': 200},
      {'entityId': 'new', 'skillId': 10},
    );
    expect(trainingPassives(trainingPets(info)['new']), isEmpty);
    applyPetTrainingResponse(
      info,
      'scene.petHandler.free',
      {'code': 200},
      {'entityId': 'new'},
    );
    expect(trainingPets(info), isEmpty);
  });
  for (final captureNotice in [false, true]) {
    test('完整新批抓宠培养保留，含提示回包$captureNotice', () async {
      final info = <String, Object?>{
        'bag': {'pet': <String, Object?>{}, 'petMaxNum': 10},
        'p1': {
          'level': 100,
          'equipments': {'pet': pet('old', passive: 3)},
        },
        'dungeon': {
          '78': {'id': 78},
        },
      };
      var gourds = 2;
      final calls = <String>[];
      final store = MemoryTrainingStore();
      final ctx = TaskContext(
        log: Logger()..minLevel = LogLevel.error,
        saveInfo: () => info,
        bagCount: (id) => id == '101017001' ? gourds : 0,
        sleep: (_) async {},
        onRequest: (route, body) async {
          calls.add(route);
          final req = petTrainingMap(body);
          final reply = <String, Object?>{'code': 200};
          if (route.endsWith('getUserInfo')) reply['user'] = {'ticket': 10};
          if (route.endsWith('createSinglePlayerCopy')) reply['rnd'] = 100;
          if (route.endsWith('capture')) {
            gourds--;
            reply.addAll({
              if (!captureNotice) 'success': 1,
              if (captureNotice) 'error': '恭喜你！宠物捕捉成功!',
              'give': [
                {'type': 'pet', 'data': pet('new')},
              ],
            });
          }
          if (route.endsWith('putOnEquip'))
            reply.addAll({
              'equipEntityId': req['entityId'],
              'index': req['index'],
            });
          applyPetTrainingResponse(info, route, reply, body);
          return reply;
        },
      );
      final runner = PetTrainingRunner(
        ctx: ctx,
        accountId: 'a',
        slot: 0,
        store: store,
        bindingMatches: () => true,
        trainRound: (_, _) async {
          applyPetTrainingPush(info, 'onPetUpgrade', {
            'data': pet('new', passive: 3, level: 10),
          });
        },
      );
      final result = await runner.run(const PetTrainingConfig(batchSize: 1));
      expect(result.ok, isTrue, reason: result.message);
      expect(trainingEquipped(info, 0)['entityId'], 'old');
      expect(runner.current!.retained, {'new'});
      expect(calls.where((r) => r.endsWith('free')), isEmpty);
      expect(store.saved.last['pending'], isNull);
    });
  }
  test('捕捉超时保留 pending，续跑不重发', () async {
    final info = {
      'bag': {'pet': {}, 'petMaxNum': 10},
      'p1': {'level': 100, 'equipments': {}},
    };
    var captures = 0;
    final store = MemoryTrainingStore();
    final ctx = TaskContext(
      log: Logger()..minLevel = LogLevel.error,
      saveInfo: () => info,
      bagCount: (_) => 10,
      onRequest: (route, body) async {
        if (route.endsWith('getUserInfo'))
          return {
            'code': 200,
            'user': {'ticket': 10},
          };
        if (route.endsWith('capture')) {
          captures++;
          throw StateError('timeout');
        }
        return {'code': 200, 'rnd': 100};
      },
    );
    final runner = PetTrainingRunner(
      ctx: ctx,
      accountId: 'a',
      slot: 0,
      store: store,
      bindingMatches: () => true,
    );
    expect(
      (await runner.run(const PetTrainingConfig(batchSize: 1))).ok,
      isFalse,
    );
    expect(runner.current!.pending, isNotNull);
    expect(
      (await runner.run(
        const PetTrainingConfig(batchSize: 1),
        resume: runner.current,
      )).ok,
      isFalse,
    );
    expect(captures, 1);
  });
  test('切档、空格不足和免费材料不足均不捕捉', () async {
    for (final caseId in [0, 1, 2]) {
      final calls = <String>[];
      final info = {
        'bag': {'pet': {}, 'petMaxNum': caseId == 1 ? 0 : 10},
        'p1': {'level': 100},
      };
      final runner = PetTrainingRunner(
        ctx: TaskContext(
          log: Logger()..minLevel = LogLevel.error,
          saveInfo: () => info,
          bagCount: (_) => 0,
          onRequest: (r, b) async {
            calls.add(r);
            return {
              'code': 200,
              'user': {'ticket': 10},
            };
          },
        ),
        accountId: 'a',
        slot: 0,
        store: MemoryTrainingStore(),
        bindingMatches: () => caseId != 0,
      );
      expect(
        (await runner.run(const PetTrainingConfig(batchSize: 1))).ok,
        isFalse,
      );
      expect(calls.any((r) => r.endsWith('capture')), isFalse);
    }
  });
}
