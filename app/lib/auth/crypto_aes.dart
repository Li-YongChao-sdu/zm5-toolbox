/// CryptoJS.AES.encrypt(msg, passphrase) 兼容实现（4399 `validation.js` 用的那套）。
///
/// CryptoJS 用**字符串**作 passphrase 时（官方文档：*"If you use a passphrase,
/// then it will generate a **256-bit key**"*）：
///   key/iv = EVP_BytesToKey(MD5, passphrase, salt=随机8字节, keyLen=48)
///   **key = 前 32 字节**（AES-256）、**iv = 后 16 字节**
///   AES-256-CBC + PKCS7
///   输出 Base64("Salted__" + salt + ciphertext)
///
/// 注意：实测 `sec=0`（明文）即可正常登录，`sec=1`（本函数）作为兜底。
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';


const String cryptoJsPassphrase = 'lzYW5qaXVqa';

/// OpenSSL `EVP_BytesToKey`，MD5 摘要、无迭代次数（=1）。
Uint8List evpBytesToKey(List<int> password, List<int> salt, {int keyLen = 32}) {
  final derived = BytesBuilder();
  List<int> block = const <int>[];
  while (derived.length < keyLen) {
    final input = <int>[...block, ...password, ...salt];
    block = md5.convert(input).bytes;
    derived.add(block);
  }
  return Uint8List.sublistView(derived.takeBytes(), 0, keyLen);
}

/// 与 Python `cryptojs_aes_encrypt()` 字节级一致（可用作对拍）。
Future<String> cryptoJsAesEncrypt(
  String plain, {
  String passphrase = cryptoJsPassphrase,
  List<int>? salt,
}) async {
  final s = salt ?? _randomBytes(8);
  // 派生 **48 字节**：key = 前 32（AES-256）、iv = 后 16 —— 与 CryptoJS/OpenSSL 一致。
  final keyIv = evpBytesToKey(utf8.encode(passphrase), s, keyLen: 48);
  final key = keyIv.sublist(0, 32);
  final iv = keyIv.sublist(32, 48);

  final algo = AesCbc.with256bits(macAlgorithm: MacAlgorithm.empty);
  final box = await algo.encrypt(
    utf8.encode(plain),
    secretKey: SecretKey(key),
    nonce: iv,
  );

  final out = Uint8List(16 + box.cipherText.length);
  out.setAll(0, utf8.encode('Salted__'));
  out.setAll(8, s);
  out.setAll(16, box.cipherText);
  return base64Encode(out);
}

Uint8List _randomBytes(int n) {
  final rnd = Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => rnd.nextInt(256)));
}
