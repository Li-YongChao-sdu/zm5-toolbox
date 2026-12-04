import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/gameinfo/cg1.dart';

import 'local_config.dart';

void main() {
  test('完整快照包含历史清单之外的表及非字典数据', () async {
    final config = await loadLocalConfig();
    final count = config.snapshot.value!.tableCount;
    expect(count, greaterThan(Cg1Bundle.hotTables.length));
    expect(config.tableSizes.length, count + Cg1Bundle.generatedTables.length);
    expect(config.table('MAi'), isA<Map>());
    expect(config.table('filterworld'), isA<List>());
    expect(config.table('Behavior'), isA<String>());
    expect(config.table('filter_chat'), isA<String>());
    for (final name in [
      'FashionSuit',
      'EquExtract',
      'PetEXP',
      'TongtianRiver',
      'UnionReDevote',
      'CollectPhoto',
      'WingId',
    ]) {
      expect(config.table(name), isNotNull, reason: name);
    }
    config.dispose();
  });
}
