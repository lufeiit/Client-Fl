import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';

/// 侧栏与手机底部导航里隐藏的页面。
///
/// 代理和配置的入口改到仪表盘的卡片上（节点选择 / 配置卡），请求、DNS、
/// 工具箱是二开不面向普通用户的功能。
const hiddenNavigationLabels = {
  PageLabel.proxies,
  PageLabel.profiles,
  PageLabel.requests,
  PageLabel.dns,
  PageLabel.tools,
};

/// 桌面侧栏与手机底部导航共用同一份可见项，避免两端菜单不一致。
List<NavigationItem> visibleNavigationItems(List<NavigationItem> items) => [
  for (final item in items)
    if (!hiddenNavigationLabels.contains(item.label)) item,
];

/// 当前页在可见列表里的下标；当前页被隐藏时返回 -1（不选中任何项）。
int visibleNavigationIndex({
  required List<NavigationItem> items,
  required int currentIndex,
  required List<NavigationItem> visible,
}) {
  if (currentIndex < 0 || currentIndex >= items.length) {
    return -1;
  }
  final label = items[currentIndex].label;
  return visible.indexWhere((item) => item.label == label);
}
