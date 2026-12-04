import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/core/logger.dart';
import 'package:zm5/domain/pet_training.dart';
import 'package:zm5/services/pet_training/runner.dart';
import 'package:zm5/services/pet_training/store.dart';
import 'package:zm5/tasks/task.dart';

class _Store implements PetTrainingStore {
  @override
  Future<void> save(PetTrainingBatch batch) async {}
  @override
  Future<List<PetTrainingBatch>> load(String accountId, int slot) async => [];
}

void main() {
  test('确认唯一新宠后先新进图退图，仅处理不合格新宠而不重发捕捉', () async {
    final old = {'entityId': 'old', 'id': 170111101};
    final newlyCaught = {
      'entityId': 'new',
      'id': 170111101,
      'level': 1,
      'capacity': 1,
    };
    final pets = <String, Object?>{'old': old, 'new': newlyCaught};
    final info = <String, Object?>{
      'bag': {'pet': pets, 'petMaxNum': 10},
      'p1': {'level': 100, 'equipments': {}},
    };
    final batch = PetTrainingBatch(
      id: 'test',
      accountId: 'a',
      slot: 0,
      initialIds: {'old'},
      original: {0: null},
      config: {},
    );
    batch.records.add({'event': 'capture_entered', 'rnd': 10, 'clientRnd': 2});
    batch.pending = {
      'route': 'scene.petHandler.capture',
      'body': {'itemId': 101017001, 'petId': 170111101},
      'before': {
        'gourds': 10,
        'ids': ['old'],
      },
    };
    final calls = <String>[];
    final runner = PetTrainingRunner(
      accountId: 'a',
      slot: 0,
      store: _Store(),
      bindingMatches: () => true,
      ctx: TaskContext(
        log: Logger(),
        saveInfo: () => info,
        refreshSaveInfo: () async => info,
        bagCount: (_) => 9,
        onRequest: (route, body) async {
          calls.add(route);
          if (route.endsWith('getUserInfo'))
            return {
              'code': 200,
              'user': {'ticket': 0},
            };
          if (route.endsWith('free')) pets.remove((body as Map)['entityId']);
          return {'code': 200, 'rnd': 30};
        },
      ),
    );
    expect((await runner.reconcile(batch)).ok, isTrue);
    expect(batch.stage, 'capture_cleanup');
    expect(batch.caught.keys, ['new']);
    await runner.run(
      const PetTrainingConfig(batchSize: 1, maxAttempts: 1),
      resume: batch,
    );
    expect(calls.where((r) => r.endsWith('capture')), isEmpty);
    expect(calls.where((r) => r.endsWith('finishSingleCopy')), hasLength(1));
    expect(pets.keys, ['old']);
    expect(batch.pending, isNull);
    expect(
      batch.records.any(
        (r) =>
            r['event'] == 'capture_pet_reconciled' && r['unconfirmed'] is Map,
      ),
      isTrue,
    );
  });
  for (final scenario in ['same', 'missing', 'new', 'cost']) {
    test('抓宠恢复按全部唯一ID核对：$scenario', () async {
      final old = {'entityId': 'old', 'id': 170111101};
      final equipped = {'entityId': 'equipped', 'id': 170111101};
      final info = {
        'bag': {
          'pet': {
            if (scenario != 'missing') 'old': old,
            if (scenario == 'new')
              'new': {
                'entityId': 'new',
                'id': 170111101,
                'level': 1,
                'capacity': 4,
              },
          },
        },
        'p1': {
          'equipments': {'pet': equipped},
        },
      };
      final batch = PetTrainingBatch(
        id: 'test',
        accountId: 'a',
        slot: 0,
        initialIds: {'old', 'equipped'},
        original: {0: 'equipped'},
        config: {},
      );
      batch.pending = {
        'route': 'scene.petHandler.capture',
        'body': {'itemId': 101017001, 'petId': 170111101},
        'before': {
          'gourds': 10,
          'ids': ['old', 'equipped'],
        },
      };
      var refreshed = 0, mutations = 0;
      final runner = PetTrainingRunner(
        accountId: 'a',
        slot: 0,
        store: _Store(),
        bindingMatches: () => true,
        ctx: TaskContext(
          log: Logger(),
          saveInfo: () => info,
          refreshSaveInfo: () async {
            refreshed++;
            return info;
          },
          bagCount: (_) => scenario == 'cost' ? 8 : 9,
          onRequest: (_, _) async {
            mutations++;
            return {'code': 200};
          },
        ),
      );
      final result = await runner.reconcile(batch);
      expect(refreshed, 1);
      expect(mutations, 0);
      if (scenario == 'same') {
        expect(result.ok, isTrue, reason: result.message);
        expect(batch.pending, isNull);
        expect(batch.stage, 'capture');
        expect(batch.attempts, 1);
        expect(batch.records.last['unconfirmed'], isA<Map>());
        await runner.reconcile(batch);
        expect(batch.attempts, 1);
      } else {
        expect(result.ok, isFalse);
        expect(batch.pending, isNotNull);
      }
    });
  }
}
