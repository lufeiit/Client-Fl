part of 'database.dart';

class StringMapConverter extends TypeConverter<Map<String, String>, String> {
  const StringMapConverter();

  @override
  Map<String, String> fromSql(String fromDb) {
    return decodeOrRestoreDefault(
      'string map',
      () => Map<String, String>.from(json.decode(fromDb)),
      () => {},
    );
  }

  @override
  String toSql(Map<String, String> value) {
    return json.encode(value);
  }
}

class StringListConverter extends TypeConverter<List<String>, String> {
  const StringListConverter();

  @override
  List<String> fromSql(String fromDb) {
    return decodeOrRestoreDefault(
      'string list',
      () => List<String>.from(json.decode(fromDb)),
      () => [],
    );
  }

  @override
  String toSql(List<String> value) {
    return json.encode(value.toList());
  }
}

class StringSetConverter extends TypeConverter<Set<String>, String> {
  const StringSetConverter();

  @override
  Set<String> fromSql(String fromDb) {
    return decodeOrRestoreDefault(
      'string set',
      () => Set<String>.from(json.decode(fromDb)),
      () => {},
    );
  }

  @override
  String toSql(Set<String> value) {
    return json.encode(value.toList());
  }
}

class JsonMapConverter extends TypeConverter<Map<String, dynamic>, String> {
  const JsonMapConverter();

  @override
  Map<String, dynamic> fromSql(String fromDb) {
    return Map<String, dynamic>.from(json.decode(fromDb));
  }

  @override
  String toSql(Map<String, dynamic> value) {
    return json.encode(value);
  }
}

class IconSetIconsConverter extends TypeConverter<List<IconSetIcon>, String> {
  const IconSetIconsConverter();

  @override
  List<IconSetIcon> fromSql(String fromDb) {
    return [
      for (final item in json.decode(fromDb) as List)
        IconSetIcon.fromJson(Map<String, Object?>.from(item as Map)),
    ];
  }

  @override
  String toSql(List<IconSetIcon> value) {
    return json.encode([for (final icon in value) icon.toJson()]);
  }
}

class IpQualityConverter extends TypeConverter<IpQuality, String> {
  const IpQualityConverter();

  @override
  IpQuality fromSql(String fromDb) {
    return IpQuality.fromJson(Map<String, Object?>.from(json.decode(fromDb)));
  }

  @override
  String toSql(IpQuality value) {
    return json.encode(value.toJson());
  }
}

/// 敏感文本列：写库前 `enc1:` 信封，读库时解开。未初始化密钥时原样返回，
/// 已有明文行由 [Database._encryptLegacyProfileSecrets] 一次性转密文。
class EncryptedStringConverter extends TypeConverter<String, String> {
  const EncryptedStringConverter();

  @override
  String fromSql(String fromDb) => SensitiveCipher.decrypt(fromDb) ?? fromDb;

  @override
  String toSql(String value) => SensitiveCipher.encrypt(value) ?? value;
}

/// 敏感字符串列表：先 JSON 再整段加密（面板 API 地址列表含 IP/域名）。
class EncryptedStringListConverter
    extends TypeConverter<List<String>, String> {
  const EncryptedStringListConverter();

  @override
  List<String> fromSql(String fromDb) {
    final plain = SensitiveCipher.decrypt(fromDb) ?? fromDb;
    return decodeOrRestoreDefault(
      'encrypted string list',
      () => List<String>.from(json.decode(plain)),
      () => [],
    );
  }

  @override
  String toSql(List<String> value) {
    final raw = json.encode(value.toList());
    return SensitiveCipher.encrypt(raw) ?? raw;
  }
}
