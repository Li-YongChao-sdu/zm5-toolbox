import 'package:flutter_test/flutter_test.dart';
import 'package:zm5/auth/crypto_aes.dart';

/// `CryptoJS.AES.encrypt(plain, passphrase)` 兼容性的**已知答案测试**。
///
/// 依据：CryptoJS 官方文档（字符串口令 = passphrase 模式）——
/// *"If you use a passphrase, then it will generate a **256-bit key**"*，
/// 即 `EVP_BytesToKey(MD5)` 派生 **48 字节**（key=前 32 / iv=后 16），AES-256-CBC。
///
/// 期望值用 **OpenSSL 3.0 独立实现**对拍（同口令、同 salt、同明文，**经文件**而非管道）：
/// ```
/// printf 'test123' | openssl enc -aes-256-cbc -S 0001020304050607 -md md5 \
///   -pass pass:lzYW5qaXVqa
/// ```
/// 拼上 `Salted__`+salt 头后的完整 Base64 即 [expected256]。
///
/// 回归背景：旧实现按 32 字节派生切成 key16/iv16（AES-**128**），与服务端
/// 期望的 AES-256 密文不一致 → `sec=1` 兜底必然失败（本测试修前为红）。
void main() {
  // 口令、明文、固定 salt（00..07）三者固定，输出即确定。
  const passphrase = 'lzYW5qaXVqa';
  const plain = 'test123';
  const salt = <int>[0, 1, 2, 3, 4, 5, 6, 7];

  // AES-256 / CryptoJS 口径（正确）
  const expected256 = 'U2FsdGVkX18AAQIDBAUGB1biWbCBgRtcOwoi58UcS7I=';

  // AES-128 旧口径（错误；留作反例，防止回归到它）
  const wrong128 = 'U2FsdGVkX18AAQIDBAUGB0x1htOvOek1FQyFOGIzCpo=';

  test('派生 AES-256 口径，与 OpenSSL/CryptoJS 一致', () async {
    final out = await cryptoJsAesEncrypt(plain,
        passphrase: passphrase, salt: salt);
    expect(out, expected256);
    expect(out, isNot(wrong128));
  });

  test('EVP_BytesToKey 派生 48 字节（key 32 + iv 16）', () {
    final d = evpBytesToKey(passphrase.codeUnits, salt, keyLen: 48);
    expect(d.length, 48);
    // 前两块 MD5 拼成 32 字节 key，第三块 16 字节 iv。
    expect(d.sublist(0, 32).length, 32);
    expect(d.sublist(32, 48).length, 16);
  });
}
