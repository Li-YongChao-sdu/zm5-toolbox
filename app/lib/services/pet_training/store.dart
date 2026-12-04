import 'dart:convert';
import 'dart:io';

import '../../domain/pet_training.dart';

abstract interface class PetTrainingStore {
  Future<void> save(PetTrainingBatch batch);
  Future<List<PetTrainingBatch>> load(String accountId, int slot);
}

class FilePetTrainingStore implements PetTrainingStore {
  FilePetTrainingStore(this.directory);
  final Directory directory;
  File _file(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id))
      throw const FormatException('批次编号无效');
    return File('${directory.path}/$id.json');
  }

  @override
  Future<void> save(PetTrainingBatch batch) async {
    await directory.create(recursive: true);
    final file = _file(batch.id);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(batch.toJson()), flush: true);
    if (await file.exists()) await file.copy('${file.path}.bak');
    await temporary.rename(file.path);
  }

  @override
  Future<List<PetTrainingBatch>> load(String accountId, int slot) async {
    if (!await directory.exists()) return [];
    final batches = <PetTrainingBatch>[];
    await for (final file in directory.list()) {
      if (file is! File || !file.path.endsWith('.json')) continue;
      final batch = PetTrainingBatch.fromJson(
        (jsonDecode(await file.readAsString()) as Map).cast<String, Object?>(),
      );
      if (batch.accountId == accountId && batch.slot == slot)
        batches.add(batch);
    }
    return batches..sort((a, b) => b.id.compareTo(a.id));
  }
}
