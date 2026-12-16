import 'package:flutter/widgets.dart';

/// 主页面悬浮底栏给内容区留出的底部空间。
///
/// 液态玻璃模式下内容要滚到底栏后面供玻璃折射，不能再用 `Positioned.bottom`
/// 把内容截断，所以由主页面通过本 InheritedWidget 把底栏高度传下来，各主 Tab
/// 的滚动列表把它加到 padding.bottom 里，保证最后一项能滚出底栏。
class MainBottomInset extends InheritedWidget {
  const MainBottomInset({
    super.key,
    required this.inset,
    required super.child,
  });

  final double inset;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MainBottomInset>()?.inset ?? 0;

  @override
  bool updateShouldNotify(MainBottomInset oldWidget) =>
      oldWidget.inset != inset;
}
