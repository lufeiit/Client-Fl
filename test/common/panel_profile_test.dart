import 'package:fl_clash/common/panel_profile.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

Profile _profile(
  int id, {
  ProfileType type = ProfileType.file,
  String panelEmail = '',
  String panelPassword = '',
  bool subscribeEncrypted = false,
}) => Profile(
  id: id,
  label: 'P$id',
  type: type,
  autoUpdateDuration: Duration.zero,
  panelEmail: panelEmail,
  panelPassword: panelPassword,
  subscribeEncrypted: subscribeEncrypted,
);

void main() {
  group('isPanelSubscription', () {
    test('账号字段非空即认', () {
      expect(isPanelSubscription(_profile(1, panelEmail: 'a@b.c')), isTrue);
      expect(isPanelSubscription(_profile(2, panelPassword: 'x')), isTrue);
    });

    test('只剩加密标记也认（登出清理/恢复备份后的老记录）', () {
      expect(
        isPanelSubscription(_profile(3, subscribeEncrypted: true)),
        isTrue,
      );
    });

    test('普通订阅与文件配置不误判', () {
      expect(isPanelSubscription(_profile(4)), isFalse);
      expect(isPanelSubscription(_profile(5, type: ProfileType.url)), isFalse);
    });
  });

  group('pickPanelSubscription', () {
    test('正牌面板订阅优先，即使它排在后面', () {
      final encrypted = _profile(1, subscribeEncrypted: true);
      final panel = _profile(2, panelEmail: 'a@b.c');
      expect(pickPanelSubscription([encrypted, panel]), same(panel));
    });

    test('没有正牌面板订阅时退到只剩加密标记的那条', () {
      final plain = _profile(1, type: ProfileType.url);
      final encrypted = _profile(2, subscribeEncrypted: true);
      expect(pickPanelSubscription([plain, encrypted]), same(encrypted));
    });

    test('一条都没有返回 null', () {
      expect(
        pickPanelSubscription([_profile(1, type: ProfileType.url)]),
        isNull,
      );
      expect(pickPanelSubscription(const []), isNull);
    });
  });

  group('isRefreshableProfile', () {
    test('面板订阅无论落盘类型都能刷', () {
      expect(isRefreshableProfile(_profile(1, panelEmail: 'a@b.c')), isTrue);
      expect(
        isRefreshableProfile(_profile(2, subscribeEncrypted: true)),
        isTrue,
      );
    });

    test('URL 订阅能刷', () {
      expect(isRefreshableProfile(_profile(3, type: ProfileType.url)), isTrue);
    });

    test('手动导入的文件配置没有可拉的地址', () {
      expect(isRefreshableProfile(_profile(4)), isFalse);
    });
  });
}
