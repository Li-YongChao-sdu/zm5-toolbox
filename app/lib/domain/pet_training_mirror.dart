import 'pet_training.dart';

/// 服务端宠物对象合并；只由 SaveState 的回包/推送入口调用。
void applyTrainingPet(Map<String, Object?> info, Object? raw) {
  final pet = petTrainingMap(raw);
  final id = '${pet['entityId'] ?? ''}';
  if (id.isEmpty) return;
  for (final role in ['p1', 'p2']) {
    final character = info[role];
    final equips = character is Map ? character['equipments'] : null;
    final old = equips is Map ? equips['pet'] : null;
    if (old is Map && '${old['entityId']}' == id) {
      equips!['pet'] = <String, Object?>{...petTrainingMap(old), ...pet};
      return;
    }
  }
  final bag = info['bag'];
  if (bag is! Map) return;
  final pets = bag['pet'];
  if (pets is Map) {
    final old = pets[id];
    pets[id] = <String, Object?>{...petTrainingMap(old), ...pet};
  }
}

void applyPetTrainingResponse(
  Map<String, Object?> info,
  String route,
  Object? response,
  Object? request,
) {
  final reply = petTrainingMap(response), req = petTrainingMap(request);
  if (petTrainingInt(reply['code']) != 200 ||
      route != 'scene.petHandler.capture' &&
          reply['error'] != null &&
          reply['error'] != '')
    return;
  final bag = info['bag'];
  final pets = bag is Map ? bag['pet'] : null;
  if (route == 'scene.petHandler.capture' && reply['give'] is List) {
    for (final entry in reply['give'] as List) {
      final give = petTrainingMap(entry);
      if (give['type'] == 'pet') applyTrainingPet(info, give['data']);
    }
  } else if (route == 'scene.petHandler.free' && pets is Map) {
    pets.remove('${req['entityId']}');
  } else if (route == 'scene.petHandler.removePassivitySkill') {
    final id = '${req['entityId']}';
    final pet = trainingPets(info)[id];
    if (pet == null) return;
    final returned = reply['pet'] ?? reply['data'];
    if (returned is Map && returned['entityId'] == id) {
      applyTrainingPet(info, returned);
    } else {
      final skill = pet['skill'];
      final passivity = skill is Map ? skill['passivity'] : null;
      if (passivity is Map) passivity.remove('${req['skillId']}');
      applyTrainingPet(info, pet);
    }
  } else if (route == 'scene.characterHandler.putOnEquip' &&
      req['type'] == 'pet' &&
      pets is Map) {
    final id = '${reply['equipEntityId'] ?? ''}';
    final index = petTrainingInt(reply['index'], -1);
    if (id != req['entityId'] || index != petTrainingInt(req['index'], -2))
      return;
    final role = info['p${index + 1}'];
    final equips = role is Map ? role['equipments'] : null;
    final pet = pets[id];
    if (equips is! Map || pet is! Map) return;
    final old = equips['pet'];
    if (old is Map && old['entityId'] != null) pets['${old['entityId']}'] = old;
    equips['pet'] = pet;
    pets.remove(id);
  } else if (route == 'scene.characterHandler.takeOffEquip' &&
      req['part'] == 'pet' &&
      pets is Map) {
    final role = info['p${petTrainingInt(req['index']) + 1}'];
    final equips = role is Map ? role['equipments'] : null;
    final old = equips is Map ? equips['pet'] : null;
    if (old is! Map || old['entityId'] == null) return;
    pets['${old['entityId']}'] = old;
    equips!.remove('pet');
  }
}

void applyPetTrainingPush(
  Map<String, Object?> info,
  String route,
  Object? body,
) {
  if (route != 'onPetUpgrade') return;
  final data = petTrainingMap(body);
  applyTrainingPet(info, data['data']);
}
