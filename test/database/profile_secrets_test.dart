import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:fl_clash/common/sensitive_cipher.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Database database;

  setUp(() {
    database = Database(NativeDatabase.memory());
  });

  tearDown(() async {
    await database.close();
    SensitiveCipher.debugReset();
  });

  Future<Map<String, Object?>> rawRow(int id) async {
    final row = await database
        .customSelect(
          'select url, age_secret_key, panel_email, panel_password, '
          'panel_site_configs from profiles where id = ?',
          variables: [Variable.withInt(id)],
        )
        .getSingle();
    return {
      'url': row.read<String>('url'),
      'age_secret_key': row.read<String?>('age_secret_key'),
      'panel_email': row.read<String>('panel_email'),
      'panel_password': row.read<String>('panel_password'),
      'panel_site_configs': row.read<String>('panel_site_configs'),
    };
  }

  test('profile secrets are written as enc1 envelopes', () async {
    SensitiveCipher.debugSetKeysForTest(currentAnchor: 'test-anchor');

    await database
        .into(database.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: const Value(1),
            label: '迷途云',
            autoUpdateDurationMillis: 1000,
            autoUpdate: false,
            selectedMap: const {},
            unfoldSet: const {},
            type: ProfileType.url,
            extendType: 'script',
            url: 'https://panel.example/sub?token=secret',
            ageSecretKey: const Value('age-secret'),
            panelEmail: const Value('user@example.com'),
            panelPassword: const Value('pw-123456'),
            panelSiteConfigs: const Value(['http://1.2.3.4:18181/mitu']),
          ),
        );

    final raw = await rawRow(1);
    for (final entry in raw.entries) {
      expect(
        entry.value.toString(),
        startsWith('enc1:'),
        reason: '${entry.key} should be encrypted',
      );
    }

    final profile = await (database.select(
      database.profiles,
    )..where((t) => t.id.equals(1))).getSingle();
    expect(profile.url, 'https://panel.example/sub?token=secret');
    expect(profile.ageSecretKey, 'age-secret');
    expect(profile.panelEmail, 'user@example.com');
    expect(profile.panelPassword, 'pw-123456');
    expect(profile.panelSiteConfigs, ['http://1.2.3.4:18181/mitu']);
  });

  test('legacy plaintext columns are encrypted in place exactly once', () async {
    await database
        .into(database.profiles)
        .insert(
          ProfilesCompanion.insert(
            id: const Value(2),
            label: '旧档',
            autoUpdateDurationMillis: 1000,
            autoUpdate: false,
            selectedMap: const {},
            unfoldSet: const {},
            type: ProfileType.url,
            extendType: 'script',
            url: 'https://old.example/sub',
            panelEmail: const Value('old@example.com'),
            panelPassword: const Value('old-pw'),
            panelSiteConfigs: const Value(['http://5.6.7.8:18181/mitu']),
          ),
        );

    final before = await rawRow(2);
    expect(before['panel_email'], 'old@example.com');

    SensitiveCipher.debugSetKeysForTest(currentAnchor: 'test-anchor');
    await database.encryptLegacyProfileSecrets();

    final after = await rawRow(2);
    for (final entry in after.entries) {
      final value = entry.value;
      if (value == null || value.toString().isEmpty || value == '[]') {
        continue;
      }
      expect(value.toString(), startsWith('enc1:'), reason: entry.key);
    }

    final once = after['panel_password'];
    await database.encryptLegacyProfileSecrets();
    expect((await rawRow(2))['panel_password'], once);
  });
}
