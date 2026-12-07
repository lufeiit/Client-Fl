import 'package:flutter/foundation.dart';

/// 侧栏点击时递增，让当前菜单页回到「初始页面」。
///
/// 页面内的子视图（商店的订阅确认、用户中心的订单详情等）都是页面自己的
/// state，用 toPage 切页不会重建它。把 tick 混进页面 key，点侧栏就会拿到
/// 一个全新的页面实例，效果等同于「回到菜单第一页」。
final navigationResetTick = ValueNotifier<int>(0);

void resetNavigationPage() {
  navigationResetTick.value++;
}
