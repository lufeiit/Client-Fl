import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fl_clash/views/chatwoot/chatwoot_launcher.dart';

import 'navigation_rail.dart';
import 'navigation_visibility.dart';

/// 桌面侧栏的整块实现（官方 `NavigationSidebar` 的替代）。
///
/// 放在这个文件里，`app_manager.dart` 只保留一行接线：官方以后改侧栏时，
/// 冲突面就是那一行和一个类名，其余逻辑都在这里自成一体。
class AppSidebar extends ConsumerWidget {
  const AppSidebar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onSelected,
  });

  final List<NavigationItem> items;
  final int currentIndex;
  final void Function(int index) onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(versionProvider);
    // 代理页从侧栏下掉，入口改为仪表盘的「节点选择」；页面本身仍要能选中，
    // 所以这里只过滤显示，索引按可见项重新映射。手机底部导航共用这份列表。
    final visible = visibleNavigationItems(items);
    final selectedIndex = visibleNavigationIndex(
      items: items,
      currentIndex: currentIndex,
      visible: visible,
    );
    return AppNavigationRail(
      header: const AppSidebarBrand(),
      footer: const ChatwootSidebarEntry(),
      destinations: [
        for (final item in visible)
          AppRailDestination(glyph: item.glyph, label: item.label.label),
      ],
      // 当前页被侧栏隐藏时（代理页）不选中任何一项，避免高亮错位。
      selectedIndex: selectedIndex,
      onSelected: (index) {
        if (index < 0 || index >= visible.length) {
          return;
        }
        final target = visible[index].label;
        final itemIndex = items.indexWhere((item) => item.label == target);
        onSelected(itemIndex < 0 ? index : itemIndex);
      },
      windowControls: windowControlsOverSidebar(
        isMacOS: system.isMacOS,
        version: version,
      ),
    );
  }
}

/// 品牌区：品牌图标 + 站点中文名 + 站点英文名（对齐旧二开）。
class AppSidebarBrand extends StatelessWidget {
  const AppSidebarBrand({super.key});

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final isZh = locale.languageCode.toLowerCase().startsWith('zh');
    final primary = currentSite.displayName(locale);
    final secondary = isZh ? siteAppName : currentSite.nameZh;
    final colorScheme = context.colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          'assets/brand/logo.png',
          width: 36,
          height: 36,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) =>
              Image.asset('assets/images/icon.png', width: 36, height: 36),
        ),
        const SizedBox(height: 6),
        Text(
          primary,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurface,
          ),
        ),
        if (secondary.isNotEmpty) ...[
          const SizedBox(height: 1),
          Text(
            secondary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10, color: colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
