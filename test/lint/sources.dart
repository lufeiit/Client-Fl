import 'dart:io';

const sourceRoots = ['lib'];

/// 2.0.0 自有的 UI 线（商城/用户/登录/工单/客服/解锁/知识库）与 [lib/ui] 的
/// 导航实现来自另一套样式体系，不跟官方 prism_ui 的 lint 规则；规则对其余
/// 代码继续生效。
const exemptPrefixes = <String>[
  'lib/ui/',
  'lib/views/shop/',
  'lib/views/user/',
  'lib/views/auth/',
  'lib/views/support/',
  'lib/views/chatwoot/',
  'lib/views/unlock.dart',
  'lib/views/knowledge.dart',
  'lib/common/reminder.dart',
  'lib/common/oauth_service.dart',
  'lib/views/dashboard/dashboard.dart',
  'lib/views/dashboard/widgets/connections_table.dart',
  'lib/views/tools.dart',
  'lib/pages/auth_gate.dart',
  'lib/views/proxies/',
  'lib/views/dashboard/widgets/panel_actions.dart',
  'lib/views/dashboard/widgets/proxy_groups.dart',
  'lib/widgets/icon.dart',
];

bool isExempt(String path) => exemptPrefixes.any(
  (prefix) => path == prefix || path.startsWith(prefix),
);

List<FileSystemEntity> sourceEntities() => [
  for (final root in sourceRoots)
    ...Directory(
      root,
    ).listSync(recursive: true).where((entity) => !isExempt(entity.path)),
];
