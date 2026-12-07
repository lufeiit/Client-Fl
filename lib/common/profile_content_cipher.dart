import 'dart:io';

import 'package:cryptography/cryptography.dart';

import 'crypto_keys.dart';

/// Per-profile on-disk AES-GCM envelope. Ciphertext is piped in bounded chunks.
class ProfileContentCipher {
  ProfileContentCipher._();

  static const _magic = [0x4c, 0x46, 0x50, 0x52, 0x4f, 0x46, 0x32, 0x21];
  static const _nonceLength = 12;
  static const _tagLength = 16;
  static final _algorithm = AesGcm.with256bits();

  static Future<bool> isEncrypted(File file) async {
    if (!await file.exists() ||
        await file.length() < _magic.length + _nonceLength + _tagLength) {
      return false;
    }
    final header = await _readRange(file, 0, _magic.length);
    for (var i = 0; i < _magic.length; i++) {
      if (header[i] != _magic[i]) return false;
    }
    return true;
  }

  static Future<void> encryptFile(
    File source,
    File target,
    int profileId,
  ) async {
    final key = SecretKey(
      await deriveInstallDataKey('lfexp-profile-$profileId-content-v2'),
    );
    final nonce = _algorithm.newNonce();
    final temp = File(target.path + '.enc-tmp');
    await temp.parent.create(recursive: true);
    final sink = temp.openWrite();
    List<int>? tag;
    try {
      sink.add([..._magic, ...nonce]);
      await sink.addStream(
        _algorithm.encryptStream(
          source.openRead(),
          secretKey: key,
          nonce: nonce,
          aad: _magic,
          onMac: (mac) => tag = mac.bytes,
        ),
      );
      sink.add(tag!);
      await sink.flush();
      await sink.close();
      await temp.rename(target.path);
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      await temp.safeDelete();
      rethrow;
    }
  }

  static Future<bool> decryptFile(
    File source,
    File target,
    int profileId,
  ) async {
    final length = await source.length();
    final headerLength = _magic.length + _nonceLength;
    if (length < headerLength + _tagLength) return false;
    final header = await _readRange(source, 0, headerLength);
    for (var i = 0; i < _magic.length; i++) {
      if (header[i] != _magic[i]) return false;
    }
    final nonce = header.sublist(_magic.length);
    final tag = await _readRange(source, length - _tagLength, length);
    final key = SecretKey(
      await deriveInstallDataKey('lfexp-profile-$profileId-content-v2'),
    );
    final temp = File(target.path + '.dec-tmp');
    await temp.parent.create(recursive: true);
    final sink = temp.openWrite();
    try {
      await sink.addStream(
        _algorithm.decryptStream(
          source.openRead(headerLength, length - _tagLength),
          secretKey: key,
          nonce: nonce,
          mac: Mac(tag),
          aad: _magic,
        ),
      );
      await sink.flush();
      await sink.close();
      await temp.rename(target.path);
      return true;
    } catch (_) {
      // close 本身可能抛（sink 已因上游异常关闭）——曾导致 Unhandled
      // FileSystemException: File closed，把 profile 加载流程打断成静默失败。
      try {
        await sink.close();
      } catch (_) {}
      await temp.safeDelete();
      return false;
    }
  }

  static Future<List<int>> _readRange(File file, int start, int end) async {
    return file.openRead(start, end).expand((chunk) => chunk).toList();
  }
}

extension _FileCleanup on File {
  Future<void> safeDelete() async {
    try {
      if (await exists()) await delete();
    } catch (_) {}
  }
}
