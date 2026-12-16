import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 把 [route] 接入 Android 14+ 预测返回手势。
///
/// Flutter 的预测返回事件通过 [WidgetsBindingObserver] 的
/// `handleStartBackGesture` / `handleUpdateBackGestureProgress` /
/// `handleCancelBackGesture` / `handleCommitBackGesture` 下发，但框架里只有
/// Material 的 `PredictiveBackPageTransitionsBuilder` 注册了监听。
/// MR 的路由是自定义 [PageRouteBuilder]，所以在转场树里挂这个组件：
/// - 手势进行中驱动 route 的动画进度（页面跟手缩小 / 右移 / 加圆角）；
/// - 取消时弹回原状，松手完成才真正 pop；
/// - 非 Android、首路由、`PopScope(canPop: false)` 时不接管，保持原有返回逻辑。
class MiuixPredictiveBackDetector extends StatefulWidget {
  const MiuixPredictiveBackDetector({
    super.key,
    required this.route,
    required this.child,
  });

  final PageRoute<dynamic> route;
  final Widget child;

  @override
  State<MiuixPredictiveBackDetector> createState() =>
      _MiuixPredictiveBackDetectorState();
}

class _MiuixPredictiveBackDetectorState
    extends State<MiuixPredictiveBackDetector>
    with WidgetsBindingObserver {
  bool get _enabled {
    if (kIsWeb || !Platform.isAndroid) return false;
    final route = widget.route;
    return route.isCurrent && route.popGestureEnabled;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    // 系统返回键（isButtonEvent）不接管，保持普通返回行为
    if (backEvent.isButtonEvent || !_enabled) return false;
    // route 动画值 1 = 完全显示，0 = 完全退出；
    // Android 的 progress 0→1 表示手指离起始边越远
    widget.route.handleStartBackGesture(progress: 1 - backEvent.progress);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!widget.route.isCurrent) return;
    widget.route.handleUpdateBackGestureProgress(
      progress: 1 - backEvent.progress,
    );
  }

  @override
  void handleCancelBackGesture() {
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    widget.route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// MIUIX / HyperOS 风格的页面转场与预测返回视觉：
/// 进度 `p = 1 - animation.value`，页面保持完全不透明，按手指进度向右滑出屏幕、
/// 略微缩小并补 24dp 圆角，底部露出下层页面（其后叠一层轻压暗遮罩）。
class MiuixPredictiveBackTransition extends StatelessWidget {
  const MiuixPredictiveBackTransition({
    super.key,
    required this.animation,
    required this.child,
  });

  final Animation<double> animation;
  final Widget child;

  static const double _scaleDelta = 0.08;
  static const double _cornerRadius = 24;
  static const double _scrimAlpha = 0.18;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final progress = (1 - animation.value).clamp(0.0, 1.0);
        if (progress <= 0.001) return child!;
        final width = MediaQuery.sizeOf(context).width;
        return Stack(
          fit: StackFit.expand,
          children: [
            // 下层压暗遮罩：页面滑出时露出「浮在上面」的层次感
            ColoredBox(
              color: Colors.black.withValues(alpha: _scrimAlpha * progress),
            ),
            // 上层页面全程不透明：整页跟手向右滑出屏幕 + 轻微缩小 + 圆角
            Transform.translate(
              offset: Offset(width * progress, 0),
              child: Transform.scale(
                scale: 1 - _scaleDelta * progress,
                child: ClipRRect(
                  borderRadius:
                      BorderRadius.circular(_cornerRadius * progress),
                  child: child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
