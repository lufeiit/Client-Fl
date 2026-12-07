import 'dart:convert';

import 'package:fl_clash/common/obf_key.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 固定向量由 scripts/gen_config_key.py 生成
  // （seed = sha256('lfexp-oss-urls|test')），与 Python 生成端逐字节对齐：
  // 算法一改（掩码/置换/切分），这里的校验就会红。
  const seedA = <int>[
    251,
    227,
    125,
    177,
    9,
    243,
    252,
    43,
    84,
    217,
    193,
    24,
    228,
    128,
    182,
    101,
  ];
  const seedB = <int>[
    227,
    69,
    171,
    215,
    127,
    237,
    17,
    27,
    102,
    1,
    95,
    37,
    223,
    72,
    155,
    228,
  ];
  const bodyA = <int>[
    185,
    162,
    66,
    220,
    18,
    210,
    26,
    109,
    216,
    237,
    113,
    164,
    18,
    109,
    113,
    97,
    110,
    248,
    226,
    115,
    6,
    2,
    129,
    146,
  ];
  const bodyB = <int>[
    26,
    247,
    122,
    18,
    207,
    163,
    173,
    115,
    163,
    216,
    112,
    135,
    253,
    242,
    37,
    55,
    76,
    255,
    183,
    94,
    140,
    250,
    6,
    240,
    136,
  ];
  const check = 40;
  const plain = '["https://a.test/x.json","https://b.test/y.json"]';

  String decode(List<int> bodyA, List<int> bodyB) => restoreObfuscatedString(
    seedA,
    seedB,
    bodyA,
    bodyB,
    check,
    emptyMessage: 'empty',
    checksumMessage: 'checksum',
  );

  group('restoreObfuscatedString（OSS 地址混淆）', () {
    test('两片拼回去能还原原始 JSON', () {
      expect(decode(bodyA, bodyB), plain);
      expect(jsonDecode(decode(bodyA, bodyB)), isA<List<dynamic>>());
    });

    test('篡改任意一片都会校验失败', () {
      final tamperedA = [...bodyA]..[0] ^= 0xff;
      final tamperedB = [...bodyB]..[0] ^= 0xff;
      expect(() => decode(tamperedA, bodyB), throwsA(isA<StateError>()));
      expect(() => decode(bodyA, tamperedB), throwsA(isA<StateError>()));
    });

    test('空片段直接报错', () {
      expect(() => decode(const [], const []), throwsA(isA<StateError>()));
    });
  });
}
