import 'dart:convert';

const _graphKey = '__cg1_graph_v1__';

/// 普通配置保持原 JSON。循环引用表按对象编号保存，避免丢弃数据。
String encodeConfigTable(Object? table) {
  try {
    return jsonEncode(table);
  } on JsonCyclicError {
    final ids = Map<Object, int>.identity();
    final nodes = <Map<String, Object?>>[];
    Object? visit(Object? value) {
      if (value is! Map && value is! List) return value;
      final existing = ids[value];
      if (existing != null) return {'ref': existing};
      final id = nodes.length;
      ids[value!] = id;
      final node = <String, Object?>{};
      nodes.add(node);
      if (value is List) {
        node['kind'] = 'list';
        node['values'] = value.map(visit).toList();
      } else {
        final map = value as Map;
        node['kind'] = 'map';
        node['values'] = {
          for (final entry in map.entries)
            entry.key as String: visit(entry.value),
        };
      }
      return {'ref': id};
    }

    final root = visit(table);
    return jsonEncode({
      _graphKey: {'root': root, 'objects': nodes},
    });
  }
}

Object? decodeConfigTable(Object? encoded) {
  if (encoded is! Map ||
      encoded.length != 1 ||
      !encoded.containsKey(_graphKey)) {
    return encoded;
  }
  final graph = encoded[_graphKey] as Map;
  final nodes = graph['objects'] as List;
  final objects = <Object>[
    for (final node in nodes)
      if ((node as Map)['kind'] == 'list') <Object?>[] else <String, Object?>{},
  ];
  Object? resolve(Object? value) {
    if (value is Map) return objects[value['ref'] as int];
    return value;
  }

  for (var i = 0; i < nodes.length; i++) {
    final node = nodes[i] as Map;
    final target = objects[i];
    if (target is List) {
      target.addAll((node['values'] as List).map(resolve));
    } else {
      final values = node['values'] as Map;
      (target as Map<String, Object?>).addAll({
        for (final entry in values.entries)
          entry.key as String: resolve(entry.value),
      });
    }
  }
  return resolve(graph['root']);
}
