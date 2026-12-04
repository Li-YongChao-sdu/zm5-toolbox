/// AMF3 读取器 —— 复刻客户端 `AssetLoader.parseFz` 用到的子集。
///
/// 与客户端一致：**每个 fz 文档各自 `readObject()`**，所以每次 [Amf3Reader.read]
/// 都从空上下文（字符串表/类表/对象表）开始，不跨文档共享。
///
/// 解析语义对齐 AMF3 规范与 `swf/scripts/gen_gameinfo.py` 的 `Amf3`：
/// U29 前 3 字节各 7 位、**第 4 字节完整 8 位**；整数按 29 位有符号还原。
library;

import 'dart:convert';
import 'dart:typed_data';

/// AMF3 类型标记。
const int _undefined = 0x00;
const int _null = 0x01;
const int _false = 0x02;
const int _true = 0x03;
const int _integer = 0x04;
const int _double = 0x05;
const int _string = 0x06;
const int _xmlDoc = 0x07;
const int _array = 0x09;
const int _object = 0x0A;
const int _xml = 0x0B;
const int _byteArray = 0x0C;

class _Traits {
  const _Traits(this.names, this.externalizable, this.dynamic);
  final List<String> names;
  final bool externalizable;
  final bool dynamic;
}

/// 单文档 AMF3 读取器。
class Amf3Reader {
  Amf3Reader(this._bytes);

  final Uint8List _bytes;
  int _offset = 0;

  final List<String> _strings = [];
  final List<_Traits> _traits = [];
  final List<Object> _objects = [];

  /// 当前读取位置（诊断用）。
  int get offset => _offset;

  /// 读一个值（文档根）。
  Object? read() => _value(_bytes[_offset]);

  /// U29 的前 3 字节每字节 7 位（最高位是续位），**第 4 字节是完整 8 位**。
  /// 早期实现把第 4 字节也只取 7 位，导致所有 4 字节整数（≥ 2²¹ 的正数与全部负数）
  /// 被读错：`-1` 变成 `268435455`，Boss 生命约减半。
  int _u29() {
    var value = 0;
    for (var i = 0; i < 4; i++) {
      final c = _bytes[_offset++];
      if (i == 3) return (value << 8) | c;
      value = (value << 7) | (c & 0x7F);
      if ((c & 0x80) == 0) return value;
    }
    return value;
  }

  String _readString() {
    final v = _u29();
    if ((v & 1) != 0) {
      final n = v >> 1;
      final s = utf8.decode(
        Uint8List.sublistView(_bytes, _offset, _offset + n),
        allowMalformed: true,
      );
      _offset += n;
      if (n > 0) _strings.add(s);
      return s;
    }
    final idx = v >> 1;
    return idx < _strings.length ? _strings[idx] : '';
  }

  /// [marker] 是**已经读到**的类型标记；本函数负责把它跳过。
  Object? _value(int marker) {
    _offset++; // 消耗 marker
    switch (marker) {
      case _undefined:
      case _null:
        return null;
      case _false:
        return false;
      case _true:
        return true;
      case _integer:
        final v = _u29();
        return (v & (1 << 28)) != 0 ? v - (1 << 29) : v;
      case _double:
        final v = ByteData.sublistView(
          _bytes,
          _offset,
          _offset + 8,
        ).getFloat64(0);
        _offset += 8;
        return v;
      case _string:
      case _xmlDoc: // 参考实现把 XML 当字符串处理
      case _xml:
        return _readString();
      case _object:
        return _readObject();
      case _array:
        return _readArray();
      case _byteArray:
        final header = _u29();
        if ((header & 1) == 0) return _objects[header >> 1];
        final n = header >> 1;
        final out = Uint8List.fromList(
          Uint8List.sublistView(_bytes, _offset, _offset + n),
        );
        _offset += n;
        _objects.add(out);
        return out;
      default:
        throw FormatException(
          '未知 AMF3 标记 ${marker.toRadixString(16)} @$_offset',
        );
    }
  }

  Object? _readArray() {
    final header = _u29();
    if ((header & 1) == 0) return _objects[header >> 1];
    final n = header >> 1;
    final key = _readString();
    if (key.isEmpty) {
      final out = <Object?>[];
      _objects.add(out);
      for (var i = 0; i < n; i++) {
        out.add(_value(_bytes[_offset]));
      }
      return out;
    }
    final out = <String, Object?>{};
    _objects.add(out);
    var name = key;
    while (name.isNotEmpty) {
      out[name] = _value(_bytes[_offset]);
      name = _readString();
    }
    for (var i = 0; i < n; i++) {
      out['$i'] = _value(_bytes[_offset]);
    }
    return out;
  }

  Object? _readObject() {
    final traits = _u29();
    if ((traits & 1) == 0) return _objects[traits >> 1];
    late final List<String> names;
    late final bool externalizable;
    late final bool dynamic;
    if ((traits & 3) == 3) {
      final count = traits >> 4;
      externalizable = (traits & 4) != 0;
      dynamic = (traits & 8) != 0;
      _readString(); // class alias（参考实现丢弃）
      names = [for (var i = 0; i < count; i++) _readString()];
      _traits.add(_Traits(names, externalizable, dynamic));
    } else {
      final t = _traits[traits >> 2];
      names = t.names;
      externalizable = t.externalizable;
      dynamic = t.dynamic;
    }
    final obj = <String, Object?>{};
    _objects.add(obj);
    for (final n in names) {
      obj[n] = _value(_bytes[_offset]);
    }
    if (externalizable) {
      throw const FormatException('不支持外部序列化 AMF3 类');
    }
    if (dynamic) {
      while (true) {
        final k = _readString();
        if (k.isEmpty) break;
        obj[k] = _value(_bytes[_offset]);
      }
    }
    return obj;
  }
}
