import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 预测返回阶段。
enum MiuixPredictiveBackPhase { idle, gesture, commit, cancel }

/// 路由侧提供给检测器 / 转场的预测返回状态（实现方：AppPageRoute）。
abstract class MiuixPredictiveBackRoute {
  MiuixPredictiveBackPhase get predictivePhase;
  set predictivePhase(MiuixPredictiveBackPhase value);

  /// 松手提交时的 route 动画值（1 = 完全显示，0 = 完全退出）
  double get predictiveCommitFromValue;
  set predictiveCommitFromValue(double value);

  /// 是否从屏幕左边缘开始的手势（决定缩放支点与滑出方向）
  bool get predictiveFromLeft;
  set predictiveFromLeft(bool value);

  /// 阶段/方向变化时自增，供转场组件监听重绘
  ValueListenable<int> get predictiveRevision;
}

/// 把 [route] 接入 Android 14+ 预测返回手势。
///
/// Flutter 的预测返回事件通过 [WidgetsBindingObserver] 的
/// `handleStartBackGesture` / `handleUpdateBackGestureProgress` /
/// `handleCancelBackGesture` / `handleCommitBackGesture` 下发，但框架里只有
/// Material 的 `PredictiveBackPageTransitionsBuilder` 注册了监听。
/// MR 的路由是自定义 [PageRouteBuilder]，所以在转场树里挂这个组件：
/// - 手势进行中驱动 route 的动画进度；
/// - 取消时回弹，松手完成才真正 pop；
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
    final route = widget.route;
    if (route is MiuixPredictiveBackRoute) {
      (route as MiuixPredictiveBackRoute).predictiveFromLeft =
          backEvent.swipeEdge == SwipeEdge.left;
    }
    // route 动画值 1 = 完全显示，0 = 完全退出；
    // Android 的 progress 0→1 表示手指离起始边越远
    route.handleStartBackGesture(progress: 1 - backEvent.progress);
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

/// 按 YunX 本地 OverlayNav.kt（MIUIX NavDisplay ScalePop）移植的预测返回视觉：
/// - 手势中：上层页面绕边缘支点缩到 85%，补 32dp 圆角，页面全程不透明；
/// - 松手提交：从当前位置以 200ms FastOutSlowIn 继续收敛并朝手势方向滑出屏幕，
///   背后遮罩从 50% 渐渐淡出；
/// - 取消：Spring(stiffness=1500) 平滑回到 100%；
/// - 普通 push/pop（无手势）：右侧滑入/滑出 + 轻微缩放圆角。
class MiuixPredictiveBackTransition extends StatelessWidget {
  const MiuixPredictiveBackTransition({
    super.key,
    required this.animation,
    required this.route,
    required this.child,
  });

  final Animation<double> animation;
  final MiuixPredictiveBackRoute route;
  final Widget child;

  static const double _maxScrim = 0.5;
  static final Cubic _backGestureEasing = Cubic(0.1, 0.1, 0.0, 1.0);

  double _eased(double progress) {
    return 1.0 - _backGestureEasing.transform((1.0 - progress).clamp(0.0, 1.0).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, route.predictiveRevision]),
      child: child,
      builder: (context, child) {
        final phase = route.predictivePhase;
        final animValue = animation.value.clamp(0.0, 1.0).toDouble();
        final p = 1.0 - animValue;
        if (phase == MiuixPredictiveBackPhase.idle && p <= 0.001) {
          return child!;
        }
        final width = MediaQuery.sizeOf(context).width;

        if (phase == MiuixPredictiveBackPhase.idle) {
          // 普通 push / pop：右侧滑入/滑出 + 轻微缩放 + 圆角
          return Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.18 * p),
              ),
              Transform.translate(
                offset: Offset(width * p, 0),
                child: Transform.scale(
                  scale: 1 - 0.08 * p,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24 * p),
                    child: child,
                  ),
                ),
              ),
            ],
          );
        }

        final fromLeft = route.predictiveFromLeft;
        final sign = fromLeft ? 1.0 : -1.0;
        final pivotX = fromLeft ? 0.8 : 0.2;
        final alignment = Alignment(pivotX * 2 - 1, 0);

        if (phase == MiuixPredictiveBackPhase.gesture ||
            phase == MiuixPredictiveBackPhase.cancel) {
          final eased = _eased(p);
          final scale = 0.85 + (1.0 - 0.85) * eased;
          final radius = 32.0 * eased;
          final scrim = _maxScrim * eased;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (scrim > 0.001)
                ColoredBox(
                  color: Colors.black.withValues(alpha: scrim),
                ),
              Transform.scale(
                scale: scale,
                alignment: alignment,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: child,
                ),
              ),
            ],
          );
        }

        // commit：从当前进度继续收敛，同时朝手势方向滑出屏幕
        final startValue =
            route.predictiveCommitFromValue.clamp(0.0, 1.0).toDouble();
        final p0 = (1.0 - startValue).clamp(0.0, 1.0).toDouble();
        final eased0 = _eased(p0);
        final scaleStart = 0.85 + (1.0 - 0.85) * eased0;
        final q = p0 >= 0.999
            ? 1.0
            : ((p - p0) / (1.0 - p0)).clamp(0.0, 1.0).toDouble();
        final scale = scaleStart + (0.85 - scaleStart) * q;
        final radius = (32.0 * eased0) + (32.0 - 32.0 * eased0) * q;
        final scrim = _maxScrim * eased0 * (1.0 - q);
        final translationX = sign * q * width;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (scrim > 0.001)
              ColoredBox(
                color: Colors.black.withValues(alpha: scrim),
              ),
            Transform.translate(
              offset: Offset(translationX, 0),
              child: Transform.scale(
                scale: scale,
                alignment: alignment,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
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
