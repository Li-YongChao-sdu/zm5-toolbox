import '../../domain/pet_training.dart';
import '../../tasks/dungeon_defaults.dart';
import '../../tasks/dungeon_run.dart';
import '../../tasks/task.dart';
import 'store.dart';

typedef PetTrainingChanged = void Function(PetTrainingBatch batch);

/// Python pet_training_capture/level/harvest/cycle 的同一批次流程。
/// 注入已经过收费准入的 TaskContext，所有进度以统一存档镜像为准。
class PetTrainingRunner {
  PetTrainingRunner({
    required this.ctx,
    required this.accountId,
    required this.slot,
    required this.store,
    required this.bindingMatches,
    this.changed,
    this.trainRound,
  });
  final TaskContext ctx;
  final String accountId;
  final int slot;
  final PetTrainingStore store;
  final bool Function() bindingMatches;
  final PetTrainingChanged? changed;
  final Future<void> Function(int mapId, PetTrainingConfig config)? trainRound;
  PetTrainingBatch? current;
  String _password = '';
  int _spiritSpent = 0;
  Map<String, Object?> get _info {
    if (!bindingMatches()) throw StateError('账号或存档已变化');
    final data = petTrainingMap(ctx.saveInfo?.call());
    if (data.isEmpty) throw StateError('存档数据未就绪');
    return data;
  }

  bool get _stopped => ctx.shouldStop?.call() ?? false;
  Future<void> _save() async {
    final batch = current!;
    await store.save(batch);
    changed?.call(batch);
  }

  void _checkStop() {
    if (_stopped) throw const PetTrainingStopped();
    _info;
  }

  int _item(int id) {
    final count = ctx.stock.count('$id');
    if (!count.complete || count.known == null) throw StateError('材料数量未就绪：$id');
    return count.known!;
  }

  Future<Map<String, Object?>> _request(
    String route,
    Map<String, Object?> body,
  ) async {
    _info;
    final response = await ctx.requestEssential(route, body);
    final result = petTrainingMap(response);
    final ordinaryMiss =
        route == 'scene.petHandler.capture' &&
        petTrainingInt(result['code'], -1) == 200;
    if (petTrainingInt(result['code']) != 200 ||
        result['error'] != null && result['error'] != '' && !ordinaryMiss) {
      if (current?.pending != null) {
        current!.records.add({
          'event': 'request_rejected',
          'route': route,
          'code': result['code'],
          'error': result['error'],
        });
        await _save();
      }
      throw StateError('操作失败：$route（${result['error'] ?? result['code']}）');
    }
    return result;
  }

  // CatchPetCmd.as consumes code-200 outcomes even when a failed catch carries
  // its normal warning. Contradictory success=1 and other errors remain fatal.
  bool _isCaptureMiss(Map<String, Object?> reply) =>
      petTrainingInt(reply['code'], -1) == 200 &&
      reply['error'] == '没有捕捉到该宠物!' &&
      (reply['success'] == null || '${reply['success']}' == '0');

  Future<Map<String, Object?>> _wallet() async {
    final response = await _request('connector.roleHandler.getUserInfo', {});
    final wallet = petTrainingMap(response['user']);
    if (int.tryParse('${wallet['ticket']}') == null)
      throw StateError('点券余额未就绪');
    final havePassword = petTrainingMap(wallet['secondPassword'])['havePwd'];
    if ((havePassword == true || '$havePassword' == '1') && _password.isEmpty) {
      throw StateError('请填写本次二级密码');
    }
    return wallet;
  }

  Future<void> _ticketUnchanged(int ticket) async {
    if (petTrainingInt((await _wallet())['ticket'], -1) != ticket)
      throw StateError('点券余额变化，已停止');
  }

  Future<Map<String, Object?>> _mutation(
    String route,
    Map<String, Object?> body, {
    Map<String, Object?> before = const {},
  }) async {
    if (current!.pending != null) throw StateError('存在未确认操作，请先核对批次');
    current!.pending = {
      'route': route,
      'body': {...body}..remove('password'),
      'before': before,
    };
    await _save();
    return _request(route, body);
  }

  Future<void> _confirmed(String event, Map<String, Object?> details) async {
    current!.records.add({
      'time': DateTime.now().toUtc().toIso8601String(),
      'event': event,
      ...details,
    });
    current!.pending = null;
    await _save();
  }

  /// 显式核对只读当前镜像；无法证明结果的操作保持 pending，绝不补发。
  Future<TaskResult> reconcile(PetTrainingBatch batch) async {
    try {
      if (batch.accountId != accountId || batch.slot != slot)
        throw StateError('批次账号或存档不符');
      current = batch;
      await ctx.refreshSaveInfo?.call();
      final pending = batch.pending;
      if (pending == null) return TaskResult.ok('本批没有未确认操作');
      final route = '${pending['route']}',
          body = petTrainingMap(pending['body']);
      final before = petTrainingMap(pending['before']);
      final id = '${body['entityId'] ?? ''}';
      if (route == 'scene.petHandler.free' &&
          batch.owns(id) &&
          !trainingPets(_info).containsKey(id)) {
        batch.released.add(id);
        await _confirmed('release_reconciled', {'id': id});
        return TaskResult.ok('已确认宠物离开，未重复放生');
      }
      if (route == 'training_round') {
        final oldPets = petTrainingMap(pending['pets']);
        final actual = trainingPets(_info);
        if (oldPets.isNotEmpty &&
            oldPets.entries.every((entry) {
              final old = petTrainingMap(entry.value), pet = actual[entry.key];
              return batch.owns(entry.key) &&
                  pet != null &&
                  (petTrainingInt(pet['level']) >
                          petTrainingInt(old['level']) ||
                      petTrainingInt(pet['level']) ==
                              petTrainingInt(old['level']) &&
                          petTrainingInt(pet['petEXP']) >
                              petTrainingInt(old['petEXP']));
            })) {
          await _confirmed('level_reconciled', {'ids': oldPets.keys.toList()});
          return TaskResult.ok('已核对服务器经验增长，未重复提交本局');
        }
      }
      if (route == 'scene.petHandler.capture') {
        final known = before['ids'] is List
            ? (before['ids'] as List).map((e) => '$e').toSet()
            : <String>{};
        final newcomers = trainingPets(_info).entries
            .where((e) => !known.contains(e.key))
            .toList();
        final actualIds = trainingPets(_info).keys.toSet();
        final beforeGourds = int.tryParse('${before['gourds']}');
        if (known.isNotEmpty &&
            batch.initialIds.every(known.contains) &&
            actualIds.length == known.length &&
            actualIds.containsAll(known) &&
            beforeGourds != null &&
            beforeGourds > 0 &&
            _item(101017001) == beforeGourds - 1 &&
            '${body['itemId']}' == '101017001' &&
            const {'170111101', '170121101'}.contains('${body['petId']}')) {
          // Reconcile the inventory effect, not the historical response or exit.
          // A resumed capture first creates a fresh instance; never resend this
          // unknown capture, and retain its exact evidence in the batch journal.
          final minimumAttempts =
              batch.records
                  .where(
                    (r) =>
                        r['event'] == 'captured' ||
                        r['event'] == 'capture_no_pet_reconciled',
                  )
                  .length +
              1;
          if (batch.attempts < minimumAttempts)
            batch.attempts = minimumAttempts;
          batch.stage = 'capture';
          batch.status = 'ready';
          await _confirmed('capture_no_pet_reconciled', {
            'unconfirmed': pending,
            'ids': actualIds.toList(),
            'gourds': beforeGourds - 1,
          });
          return TaskResult.ok('已核对原有宠物ID均保留、葫芦减少1个且无新宠；旧记录已保存，继续时重新进图，不补发旧捕捉');
        }
        if (known.isNotEmpty &&
            newcomers.length == 1 &&
            actualIds.containsAll(known) &&
            _item(101017001) == petTrainingInt(before['gourds']) - 1 &&
            batch.records.any(
              (r) =>
                  r['event'] == 'capture_entered' &&
                  int.tryParse('${r['rnd']}') != null &&
                  int.tryParse('${r['clientRnd']}') != null,
            )) {
          final pet = newcomers.single.value;
          if (const {'170111101', '170121101'}.contains('${pet['id']}') &&
              petTrainingInt(pet['level']) == 1 &&
              !batch.initialIds.contains(newcomers.single.key) &&
              '${pet['nickName'] ?? ''}'.isEmpty &&
              petTrainingMap(pet['equipments']).isEmpty) {
            batch.caught[newcomers.single.key] = pet;
            final attempts =
                batch.records
                    .where(
                      (r) =>
                          r['event'] == 'captured' ||
                          r['event'] == 'capture_no_pet_reconciled',
                    )
                    .length +
                1;
            if (batch.attempts < attempts) batch.attempts = attempts;
            batch.stage = 'capture_cleanup';
            batch.status = 'ready';
            await _confirmed('capture_pet_reconciled', {
              'id': newcomers.single.key,
              'unconfirmed': pending,
            });
            return TaskResult.ok('已按唯一ID确认本批新宠；继续时先重新进图并退出，未补发旧捕捉');
          }
        }
      }
      return TaskResult.fail('现有状态不足以确认该操作，记录已保留，请人工核对');
    } on Object catch (error) {
      return TaskResult.fail('核对失败：$error');
    }
  }

  Future<TaskResult> run(
    PetTrainingConfig config, {
    String password = '',
    PetTrainingBatch? resume,
  }) async {
    final error = config.validate();
    if (error != null) return TaskResult.fail(error);
    _password = password;
    var completed = 0, flowers = 0;
    try {
      if (resume != null &&
          (resume.accountId != accountId || resume.slot != slot)) {
        throw StateError('批次账号或存档不匹配');
      }
      if (resume != null && resume.pending != null)
        throw StateError('上次操作结果未确认，先核对记录');
      if (resume != null && resume.status == 'complete')
        throw StateError('本批已完成');
      while (config.cycles == 0 || completed < config.cycles) {
        _checkStop();
        final info = _info;
        current = completed == 0 && resume != null
            ? resume
            : PetTrainingBatch(
                id: 'pet_${DateTime.now().microsecondsSinceEpoch}',
                accountId: accountId,
                slot: slot,
                initialIds: trainingPets(info).keys.toSet(),
                original: {
                  for (
                    var index = 0;
                    index < (info['p2'] is Map ? 2 : 1);
                    index++
                  )
                    index: trainingEquipped(info, index)['entityId'] as String?,
                },
                config: config.toJson(),
              );
        _spiritSpent += current!.spiritSpent;
        current!.status = 'running';
        await _save();
        final ticket = petTrainingInt((await _wallet())['ticket'], -1);
        if (current!.stage == 'capture_cleanup') await _cleanupCapture();
        if (current!.stage == 'capture') await _capture(config, ticket);
        if (current!.stage == 'level') {
          try {
            await _level(config);
          } finally {
            if (current!.pending == null) await _restore();
          }
        }
        if (current!.stage == 'harvest') {
          if (config.harvest) await _harvest(config, ticket);
          current!.stage = 'finalize';
          await _save();
        }
        if (current!.stage == 'finalize') await _finalize(config);
        await _ticketUnchanged(ticket);
        current!.status = 'complete';
        current!.stage = 'complete';
        await _save();
        completed++;
        flowers += current!.flowers;
      }
      return TaskResult.ok('完成 $completed 批，益灵花 $flowers 朵');
    } on PetTrainingStopped {
      final batch = current;
      if (batch != null) {
        batch.status = 'stopped';
        batch.message = '已停止';
        await _save();
      }
      return TaskResult.ok('已停止，完成 $completed 批，益灵花 $flowers 朵');
    } on Object catch (error) {
      final batch = current;
      if (batch != null) {
        batch.status = 'failed';
        batch.message = '$error';
        await _save();
      }
      return TaskResult.fail('培养停止：$error');
    } finally {
      _password = '';
    }
  }

  Future<void> _capture(PetTrainingConfig config, int ticket) async {
    final info = _info;
    final free =
        petTrainingInt(petTrainingMap(info['bag'])['petMaxNum']) -
        trainingPets(info).length;
    if (free < config.batchSize - current!.caught.length)
      throw StateError('宠物空格不足目标数量');
    while (current!.caught.length < config.batchSize) {
      _checkStop();
      if (current!.attempts >= config.maxAttempts)
        throw StateError('已达到本批捕捉尝试上限');
      if (_item(101017001) < 1) await _buyGourds(config, ticket);
      final clientRnd = ctx.rng.nextInt(10000) + 1;
      final created = await _mutation(
        'scene.copyHandler.createSinglePlayerCopy',
        {'mid': 10001, 'rnd': clientRnd, 'costGem': 0},
      );
      final serverRnd = int.tryParse('${created['rnd']}');
      if (serverRnd == null) throw StateError('捕捉副本随机参数缺失');
      if (_hasConsume(created)) throw StateError('捕捉副本出现额外消耗');
      await _confirmed('capture_entered', {
        'rnd': serverRnd,
        'clientRnd': clientRnd,
      });
      final before = _item(101017001);
      final knownIds = trainingPets(_info).keys.toSet();
      final reply = await _mutation(
        'scene.petHandler.capture',
        {'itemId': 101017001, 'petId': 170111101},
        before: {'gourds': before, 'ids': knownIds.toList()},
      );
      current!.attempts++;
      if (before - _item(101017001) != 1) throw StateError('葫芦消耗核对失败');
      final actualIds = trainingPets(_info).keys.toSet();
      final unchanged =
          actualIds.length == knownIds.length &&
          actualIds.containsAll(knownIds);
      final success =
          int.tryParse('${reply['success']}') ??
          (_isCaptureMiss(reply) && unchanged
              ? 0
              : reply['error'] == '恭喜你！宠物捕捉成功!' &&
                    actualIds.length == knownIds.length + 1 &&
                    actualIds.containsAll(knownIds)
              ? 1
              : -1);
      if (success != 0 && success != 1 || success == 0 && !unchanged) {
        throw StateError('捕捉结果不明确');
      }
      if (success == 1 && reply['error'] == '没有捕捉到该宠物!') {
        throw StateError('捕捉回包互相矛盾');
      }
      String? reject;
      if (success == 1) {
        final gives = reply['give'];
        final caught = gives is List
            ? gives
                  .map(petTrainingMap)
                  .where((g) => g['type'] == 'pet')
                  .toList()
            : [];
        if (caught.length != 1) throw StateError('新宠物身份不明确');
        final pet = petTrainingMap(caught.single['data']);
        final id = '${pet['entityId'] ?? ''}';
        if (id.isEmpty ||
            current!.initialIds.contains(id) ||
            current!.caught.containsKey(id) ||
            !trainingPets(_info).containsKey(id))
          throw StateError('新宠物身份核对失败');
        current!.caught[id] = pet;
        if (!trainingQualifies(pet)) reject = id;
      }
      await _confirmed('captured', {
        'success': success,
        'warning': reply['error'],
      });
      await _mutation('scene.copyHandler.finishSingleCopy', {
        'win': 0,
        'rnd': serverRnd ^ clientRnd,
        'star': 0,
      });
      await _confirmed('capture_exited', {});
      if (reject != null) {
        await _release(reject);
        current!.caught.remove(reject);
        await _save();
      }
    }
    await _ticketUnchanged(ticket);
    current!.stage = 'level';
    await _save();
  }

  Future<void> _cleanupCapture() async {
    final clientRnd = ctx.rng.nextInt(10000) + 1;
    final created = await _mutation(
      'scene.copyHandler.createSinglePlayerCopy',
      {'mid': 10001, 'rnd': clientRnd, 'costGem': 0},
    );
    final serverRnd = int.tryParse('${created['rnd']}');
    if (serverRnd == null || _hasConsume(created)) {
      throw StateError('捕捉恢复进图结果未确认');
    }
    await _confirmed('capture_cleanup_entered', {});
    await _mutation('scene.copyHandler.finishSingleCopy', {
      'win': 0,
      'rnd': serverRnd ^ clientRnd,
      'star': 0,
    });
    await _confirmed('capture_cleanup_exited', {});
    for (final id in current!.caught.keys.toList()) {
      if (!trainingQualifies(trainingPets(_info)[id])) {
        await _release(id);
        current!.caught.remove(id);
      }
    }
    current!.stage = 'capture';
    await _save();
  }

  bool _hasConsume(Map<String, Object?> reply) {
    final consume = reply['consume'];
    return consume != null &&
        !(consume is List && consume.isEmpty) &&
        !(consume is Map && consume.isEmpty);
  }

  Future<void> _buyGourds(PetTrainingConfig config, int ticket) async {
    if (!config.buyGourds) throw StateError('木灵葫芦不足');
    final shop = petTrainingMap(petTrainingMap(ctx.tables?.call('Shop'))['1']);
    if (shop['consume_type'] != 'coin' ||
        shop['consume_subType'] != 'spirit' ||
        petTrainingInt(shop['extTicket']) != 0 ||
        '${shop['sell_subType']}' != '101017001' ||
        petTrainingInt(shop['sell_count'], 1) != 1)
      throw StateError('木灵葫芦商品配置不符');
    final unit = petTrainingInt(shop['consume_count']);
    final cost = unit * config.purchaseCount;
    final spirit = int.tryParse(
      '${_info['spirit'] ?? petTrainingMap(_info['p1'])['spirit']}',
    );
    if (cost < 1 ||
        spirit == null ||
        spirit < cost ||
        _spiritSpent + cost > config.spiritBudget) {
      throw StateError('灵魂或补购预算不足');
    }
    final before = _item(101017001);
    await _mutation(
      'scene.shopHandler.buy',
      {
        'shopId': 1,
        'count': config.purchaseCount,
        if (_password.isNotEmpty) 'password': _password,
      },
      before: {'spirit': spirit, 'gourds': before},
    );
    final afterSpirit = petTrainingInt(
      _info['spirit'] ?? petTrainingMap(_info['p1'])['spirit'],
      -1,
    );
    if (_item(101017001) - before != config.purchaseCount ||
        spirit - afterSpirit != cost) {
      throw StateError('葫芦购买到账核对失败');
    }
    await _ticketUnchanged(ticket);
    current!.spiritSpent += cost;
    _spiritSpent += cost;
    await _confirmed('gourds_purchased', {
      'count': config.purchaseCount,
      'spirit': cost,
    });
  }

  Future<void> _equip(int index, String? id) async {
    final equipped = trainingEquipped(_info, index)['entityId'];
    if (equipped == id || equipped == null && id == null) return;
    if (id != null && !trainingPets(_info).containsKey(id))
      throw StateError('出战宠物缺失');
    await _mutation(
      id == null
          ? 'scene.characterHandler.takeOffEquip'
          : 'scene.characterHandler.putOnEquip',
      {
        'type': 'pet',
        'index': index,
        if (id == null) 'part': 'pet' else 'entityId': id,
      },
    );
    if (trainingEquipped(_info, index)['entityId'] != id)
      throw StateError('出战宠物核对失败');
    await _confirmed('equipped', {'index': index, 'id': id});
  }

  Future<void> _level(PetTrainingConfig config) async {
    final roles = config.dual && _info['p2'] is Map ? [0, 1] : [0];
    final levels = roles
        .map((i) => petTrainingInt(petTrainingMap(_info['p${i + 1}'])['level']))
        .toList();
    if (levels.any((level) => level < 1)) throw StateError('角色等级未就绪');
    final ceiling = [
      ...levels,
      config.maxLevel,
    ].reduce((a, b) => a < b ? a : b);
    final map = config.mapId == 0 ? trainingLatestMap(_info) : config.mapId;
    final opened = petTrainingMap(petTrainingMap(_info['dungeon'])['$map']);
    if (map < 1 || map > 100 || map == 61 || map == 80 || opened['id'] == null)
      throw StateError('培养地图未开放或不适用');
    while (current!.trained.length < current!.caught.length) {
      _checkStop();
      final unfinished = current!.caught.keys
          .where((id) => !current!.trained.contains(id))
          .toList();
      final active = <String>[];
      for (final id in unfinished) {
        final pet = trainingPets(_info)[id];
        if (pet == null || !current!.owns(id)) throw StateError('本批宠物缺失或受保护');
        final reason = trainingEarlyReason(pet, config, ceiling);
        if (reason != null) {
          current!.trained.add(id);
          current!.records.add({
            'event': 'early_stop',
            'id': id,
            'reason': reason,
            'level': pet['level'],
            'petEXP': pet['petEXP'],
            'passives': {...trainingPassives(pet)},
          });
        } else if (active.length < roles.length) {
          active.add(id);
        }
      }
      await _save();
      if (active.isEmpty) continue;
      for (var i = 0; i < roles.length; i++) {
        await _equip(roles[i], i < active.length ? active[i] : null);
      }
      final before = {for (final id in active) id: trainingPets(_info)[id]};
      current!.pending = {
        'route': 'training_round',
        'map': map,
        'pets': before,
      };
      await _save();
      if (trainRound != null) {
        await trainRound!(map, config);
      } else {
        final defaults = dungeonLevelDefaults(ctx.tables, map);
        final options = dungeonRoundOptsOf({
          'clearSec': config.secondsPerRound,
          'jitterSec': 0,
          'intervalSec': 0,
          'materialDeal': 'keep',
        }, defaults);
        final outcome = await runDungeonLevel(
          ctx,
          map,
          wantTimes: 1,
          opts: options,
        );
        if (outcome.ok != 1 ||
            outcome.failedRounds != 0 ||
            outcome.error != null) {
          throw StateError(
            '本局培养未确认：${outcome.error ?? outcome.direct?.message ?? '未完成'}',
          );
        }
      }
      await ctx.wait(const Duration(milliseconds: 250));
      for (final id in active) {
        final old = before[id]!, pet = trainingPets(_info)[id];
        if (pet == null ||
            petTrainingInt(pet['level']) < petTrainingInt(old['level']) ||
            petTrainingInt(pet['level']) == petTrainingInt(old['level']) &&
                petTrainingInt(pet['petEXP']) <=
                    petTrainingInt(old['petEXP'])) {
          throw StateError('服务器未确认宠物经验增长');
        }
      }
      current!.rounds++;
      await _confirmed('trained_round', {'map': map, 'ids': active});
    }
    current!.stage = 'harvest';
    await _save();
  }

  Future<void> _restore() async {
    for (final entry in current!.original.entries) {
      await _equip(entry.key, entry.value);
    }
  }

  int _returnCount(int level) {
    final vip = petTrainingInt(petTrainingMap(_info['vip'])['level'], -1);
    final row = petTrainingMap(petTrainingMap(ctx.tables?.call('VIP'))['$vip']);
    final raw = row['petPerksReturnCount'];
    if (raw == null) throw StateError('当前 VIP 返花配置未就绪');
    final counts = '$raw'.split(';').map(int.parse).toList();
    return counts[level < counts.length ? level : counts.length - 1];
  }

  Future<void> _harvest(PetTrainingConfig config, int ticket) async {
    final plan = <(String, String, int, int)>[];
    for (final id in current!.caught.keys) {
      final pet = _manageable(id);
      for (final entry in trainingPassives(pet).entries) {
        final level = petTrainingInt(entry.value);
        if (level >= 3) {
          final count = _returnCount(level);
          if (count > 0) plan.add((id, entry.key, level, count));
        }
      }
    }
    if (plan.isEmpty) {
      current!.records.add({
        'event': 'harvest_skipped',
        'reason': '没有达到返花条件的3级潜能',
      });
      await _save();
    }
    if (_item(101704002) < plan.length) {
      current!.records.add({'event': 'harvest_skipped', 'reason': '去灵花不足'});
      await _save();
      return;
    }
    for (final (id, skill, level, expected) in plan) {
      _checkStop();
      final pet = _manageable(id);
      final passives = trainingPassives(pet);
      if (petTrainingInt(passives[skill]) != level) throw StateError('潜能等级已变化');
      final q = _item(101704002), y = _item(101704003);
      await _mutation(
        'scene.petHandler.removePassivitySkill',
        {
          'entityId': id,
          'skillId': int.parse(skill),
          'skLev': level,
          'totalNum': 0,
          'consume_subType': 0,
          if (_password.isNotEmpty) 'password': _password,
        },
        before: {'passives': passives, 'quling': q, 'yiling': y},
      );
      final after = trainingPassives(trainingPets(_info)[id]);
      final expectedSkills = {...passives}..remove(skill);
      if (!_sameMap(after, expectedSkills) ||
          q - _item(101704002) != 1 ||
          _item(101704003) - y != expected) {
        throw StateError('遗忘或益灵花到账核对失败');
      }
      await _ticketUnchanged(ticket);
      current!.flowers += expected;
      await _confirmed('harvested', {
        'id': id,
        'skill': skill,
        'flowers': expected,
      });
    }
  }

  bool _sameMap(Map<String, Object?> a, Map<String, Object?> b) =>
      a.length == b.length &&
      a.entries.every(
        (e) => b.containsKey(e.key) && '${b[e.key]}' == '${e.value}',
      );
  Map<String, Object?> _manageable(String id) {
    if (!current!.owns(id)) throw StateError('原有宠物受保护');
    final pet = trainingPets(_info)[id];
    if (pet == null || '${pet['id']}' != '${current!.caught[id]!['id']}')
      throw StateError('本批宠物身份不符');
    if ('${pet['nickName'] ?? ''}'.isNotEmpty ||
        petTrainingMap(pet['equipments']).isNotEmpty ||
        [0, 1].any((index) => trainingEquipped(_info, index)['entityId'] == id))
      throw StateError('宠物有昵称、装备或正在出战');
    return pet;
  }

  Future<void> _release(String id) async {
    _manageable(id);
    await _mutation('scene.petHandler.free', {
      'entityId': id,
      if (_password.isNotEmpty) 'password': _password,
    });
    if (trainingPets(_info).containsKey(id)) throw StateError('放生结果未确认');
    current!.released.add(id);
    await _confirmed('released', {'id': id});
  }

  Future<void> _finalize(PetTrainingConfig config) async {
    for (final id in current!.caught.keys) {
      _checkStop();
      if (current!.released.contains(id) || current!.retained.contains(id))
        continue;
      final pet = _manageable(id);
      if (trainingBestPassive(pet) >= config.retainPassive) {
        current!.retained.add(id);
        await _save();
      } else {
        await _release(id);
      }
    }
  }
}

class PetTrainingStopped implements Exception {
  const PetTrainingStopped();
}
