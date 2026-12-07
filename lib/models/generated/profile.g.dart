// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../profile.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_SubscriptionInfo _$SubscriptionInfoFromJson(Map<String, dynamic> json) =>
    _SubscriptionInfo(
      upload: (json['upload'] as num?)?.toInt() ?? 0,
      download: (json['download'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      expire: (json['expire'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$SubscriptionInfoToJson(_SubscriptionInfo instance) =>
    <String, dynamic>{
      'upload': instance.upload,
      'download': instance.download,
      'total': instance.total,
      'expire': instance.expire,
    };

_Profile _$ProfileFromJson(Map<String, dynamic> json) => _Profile(
  id: (json['id'] as num).toInt(),
  type:
      $enumDecodeNullable(_$ProfileTypeEnumMap, json['type']) ??
      ProfileType.file,
  label: json['label'] as String? ?? '',
  currentGroupName: json['currentGroupName'] as String?,
  url: json['url'] as String? ?? '',
  ageSecretKey: json['ageSecretKey'] as String? ?? '',
  lastUpdateDate: json['lastUpdateDate'] == null
      ? null
      : DateTime.parse(json['lastUpdateDate'] as String),
  autoUpdateDuration: Duration(
    microseconds: (json['autoUpdateDuration'] as num).toInt(),
  ),
  subscriptionInfo: json['subscriptionInfo'] == null
      ? null
      : SubscriptionInfo.fromJson(
          json['subscriptionInfo'] as Map<String, dynamic>,
        ),
  autoUpdate: json['autoUpdate'] as bool? ?? true,
  selectedMap:
      (json['selectedMap'] as Map<String, dynamic>?)?.map(
        (k, e) => MapEntry(k, e as String),
      ) ??
      const {},
  unfoldSet:
      (json['unfoldSet'] as List<dynamic>?)?.map((e) => e as String).toSet() ??
      const {},
  scriptId: (json['scriptId'] as num?)?.toInt(),
  exitTargets:
      (json['exitTargets'] as Map<String, dynamic>?)?.map(
        (k, e) => MapEntry(k, e as String),
      ) ??
      const {},
  order: (json['order'] as num?)?.toInt(),
  overrides: json['overrides'] == null
      ? const ProfileOverrides()
      : ProfileOverrides.safeFromJson(
          json['overrides'] as Map<String, Object?>,
        ),
  panelEmail: json['panelEmail'] as String? ?? '',
  panelPassword: json['panelPassword'] as String? ?? '',
  panelSiteConfigs:
      (json['panelSiteConfigs'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
  subscribeEncrypted: json['subscribeEncrypted'] as bool? ?? false,
  subscribeIv: json['subscribeIv'] as String? ?? '',
);

Map<String, dynamic> _$ProfileToJson(_Profile instance) => <String, dynamic>{
  'id': instance.id,
  'type': _$ProfileTypeEnumMap[instance.type]!,
  'label': instance.label,
  'currentGroupName': instance.currentGroupName,
  'url': instance.url,
  'ageSecretKey': instance.ageSecretKey,
  'lastUpdateDate': instance.lastUpdateDate?.toIso8601String(),
  'autoUpdateDuration': instance.autoUpdateDuration.inMicroseconds,
  'subscriptionInfo': instance.subscriptionInfo,
  'autoUpdate': instance.autoUpdate,
  'selectedMap': instance.selectedMap,
  'unfoldSet': instance.unfoldSet.toList(),
  'scriptId': instance.scriptId,
  'exitTargets': instance.exitTargets,
  'order': instance.order,
  'overrides': instance.overrides,
  'panelEmail': instance.panelEmail,
  'panelPassword': instance.panelPassword,
  'panelSiteConfigs': instance.panelSiteConfigs,
  'subscribeEncrypted': instance.subscribeEncrypted,
  'subscribeIv': instance.subscribeIv,
};

const _$ProfileTypeEnumMap = {
  ProfileType.file: 'file',
  ProfileType.url: 'url',
  ProfileType.custom: 'custom',
  ProfileType.panel: 'panel',
};
