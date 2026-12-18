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

/// 预测返回视觉（纯线性映射，页面全程不透明）：
/// - 进度 p = 1 - animation.value，与系统返回手势进度线性一致；
/// - 页面直接朝手势方向平移 width * p，同时线性缩小 8%、补 24dp 圆角，
///   背后叠 0.2 * p 压暗遮罩；不再使用支点缩放或非线性贝塞尔缓动；
/// - 提交/取消由 route 以按剩余距离缩放的线性时长收尾；
/// - 普通 push/pop（无手势）：右侧线性滑入/滑出 + 轻微缩放圆角。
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

  static const double _maxScrim = 0.20;
  static const double _scaleDelta = 0.08;
  static const double _cornerRadius = 24.0;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, route.predictiveRevision]),
      child: child,
      builder: (context, child) {
        final phase = route.predictivePhase;
        final animValue = animation.value.clamp(0.0, 1.0).toDouble();
        final p = (1.0 - animValue).clamp(0.0, 1.0).toDouble();
        if (phase == MiuixPredictiveBackPhase.idle && p <= 0.001) {
          return child!;
        }
        final width = MediaQuery.sizeOf(context).width;
        final fromLeft = route.predictiveFromLeft;
        final sign = fromLeft ? 1.0 : -1.0;

        if (phase == MiuixPredictiveBackPhase.idle) {
          return _buildFrame(
            width: width,
            progress: p,
            directionSign: 1.0,
            scrim: 0.18 * p,
            child: child!,
          );
        }

        if (phase == MiuixPredictiveBackPhase.gesture ||
            phase == MiuixPredictiveBackPhase.cancel) {
          return _buildFrame(
            width: width,
            progress: p,
            directionSign: sign,
            scrim: _maxScrim * p,
            child: child!,
          );
        }

        // commit：继续沿用同一线性映射从当前位置滑出到屏幕外，
        // 遮罩按提交进度淡出，避免页面退场时背景闪一下暗色。
        final startValue =
            route.predictiveCommitFromValue.clamp(0.0, 1.0).toDouble();
        final p0 = (1.0 - startValue).clamp(0.0, 1.0).toDouble();
        final q = p0 >= 0.999
            ? 1.0
            : ((p - p0) / (1.0 - p0)).clamp(0.0, 1.0).toDouble();
        return _buildFrame(
          width: width,
          progress: p,
          directionSign: sign,
          scrim: _maxScrim * p0 * (1.0 - q),
          child: child!,
        );
      },
    );
  }

  Widget _buildFrame({
    required double width,
    required double progress,
    required double directionSign,
    required double scrim,
    required Widget child,
  }) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (scrim > 0.001)
          ColoredBox(color: Colors.black.withValues(alpha: scrim)),
        Transform.translate(
          offset: Offset(directionSign * width * progress, 0),
          child: Transform.scale(
            scale: 1.0 - _scaleDelta * progress,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_cornerRadius * progress),
              child: child,
            ),
          ),
        ),
      ],
    );
  }
}
