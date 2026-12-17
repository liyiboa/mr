import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_miuix/miuix.dart';

/// 单个底栏项。
class YunxLiquidTab {
  const YunxLiquidTab({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// 加载 & 持有液态玻璃 shader 与纹理缓存。
class _LensRenderer extends ChangeNotifier {
  ui.FragmentProgram? _program;
  ui.FragmentShader? _barShader;
  ui.FragmentShader? _lensShader;
  ui.Image? _processedImage;
  Object? _processedKey;
  bool _disposed = false;

  Future<void> load() async {
    if (_program != null || _disposed) return;
    try {
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/yunx_liquid_lens.frag',
      );
      if (_disposed) return;
      _program = program;
      _barShader = program.fragmentShader();
      _lensShader = program.fragmentShader();
    } catch (e) {
      debugPrint('yunx liquid lens shader load error: $e');
    }
    if (!_disposed) notifyListeners();
  }

  bool get isReady => _program != null;

  void _disposeProcessed() {
    _processedImage?.dispose();
    _processedImage = null;
    _processedKey = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _disposeProcessed();
    _barShader?.dispose();
    _lensShader?.dispose();
    super.dispose();
  }

  static const double _barPadding = 28.0;
  static const double _blurSigma = 4.0;
  static const double _saturation = 1.5;

  /// 把底栏背后区域裁出来，做 4dp 高斯模糊 + 1.5 饱和度（YunX 的 vibrancy + blur）。
  ui.Image? _ensureProcessed(
    MiuixBackdrop backdrop,
    Rect barGlobalRect,
    double textureScale,
    Color baseColor,
  ) {
    final snapshot = backdrop.snapshot;
    final origin = backdrop.globalOffset;
    if (snapshot == null || origin == null) return null;

    final key = (
      snapshot,
      origin,
      barGlobalRect,
      textureScale,
      baseColor,
    );
    if (_processedKey == key && _processedImage != null) {
      return _processedImage;
    }

    const pad = _barPadding;
    final logicalW = barGlobalRect.width + pad * 2;
    final logicalH = barGlobalRect.height + pad * 2;
    final pxW = math.max(1, (logicalW * textureScale).ceil());
    final pxH = math.max(1, (logicalH * textureScale).ceil());
    final bounds = Rect.fromLTWH(0, 0, logicalW, logicalH);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(textureScale);
    canvas.clipRect(bounds);
    canvas.drawRect(bounds, Paint()..color = baseColor);

    const lr = 0.213;
    const lg = 0.715;
    const lb = 0.072;
    final inv = 1.0 - _saturation;
    final matrix = <double>[
      lr * inv + _saturation, lg * inv, lb * inv, 0, 0,
      lr * inv, lg * inv + _saturation, lb * inv, 0, 0,
      lr * inv, lg * inv, lb * inv + _saturation, 0, 0,
      0, 0, 0, 1, 0,
    ];
    final layerPaint = Paint()
      ..colorFilter = ColorFilter.matrix(matrix)
      ..imageFilter = ui.ImageFilter.blur(
        sigmaX: _blurSigma,
        sigmaY: _blurSigma,
        tileMode: ui.TileMode.clamp,
      );
    canvas.saveLayer(bounds, layerPaint);
    final snapshotLogicalW = snapshot.width / backdrop.pixelRatio;
    final snapshotLogicalH = snapshot.height / backdrop.pixelRatio;
    final dst = Rect.fromLTWH(
      origin.dx - barGlobalRect.left + pad,
      origin.dy - barGlobalRect.top + pad,
      snapshotLogicalW,
      snapshotLogicalH,
    );
    canvas.drawImageRect(
      snapshot,
      Rect.fromLTWH(0, 0, snapshot.width.toDouble(), snapshot.height.toDouble()),
      dst,
      Paint()..filterQuality = ui.FilterQuality.medium,
    );
    canvas.restore();

    final picture = recorder.endRecording();
    final image = picture.toImageSync(pxW, pxH);
    picture.dispose();

    final old = _processedImage;
    _processedImage = image;
    _processedKey = key;
    if (old != null) {
      // 等当前帧光栅化完成后再释放旧图
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) old.dispose();
      });
    }
    return image;
  }

  void paintBar(
    Canvas canvas,
    Size size,
    MiuixBackdrop backdrop, {
    required Rect barGlobalRect,
    required Color surfaceContainer,
    required Color baseColor,
    required bool isDark,
    required double textureScale,
    required double radius,
  }) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final shader = _barShader;
    ui.Image? processed;
    if (shader != null && isReady) {
      processed = _ensureProcessed(
        backdrop,
        barGlobalRect,
        textureScale,
        baseColor,
      );
    }

    canvas.save();
    canvas.clipRRect(rrect);
    if (shader != null && processed != null) {
      shader
        ..setFloat(0, processed.width.toDouble())
        ..setFloat(1, processed.height.toDouble())
        ..setFloat(2, size.width)
        ..setFloat(3, size.height)
        ..setFloat(4, _barPadding)
        ..setFloat(5, _barPadding)
        ..setFloat(6, textureScale)
        ..setFloat(7, radius)
        ..setFloat(8, radius)
        ..setFloat(9, radius)
        ..setFloat(10, radius)
        ..setFloat(11, 24.0)
        ..setFloat(12, -24.0)
        ..setFloat(13, 0.0)
        ..setFloat(14, 0.0)
        ..setImageSampler(0, processed);
      canvas.drawRect(rect, Paint()..shader = shader);
    } else {
      canvas.drawRect(
        rect,
        Paint()..color = surfaceContainer.withValues(alpha: 0.82),
      );
    }
    // 表面着色：surfaceContainer alpha 0.4（对齐 YunX onDrawSurface）
    canvas.drawRect(
      rect,
      Paint()..color = surfaceContainer.withValues(alpha: 0.4),
    );
    canvas.restore();

    // 玻璃胶囊边缘高光（顶部亮、底部暗的 1dp 渐变描边）
    final rimColors = isDark
        ? [
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.03),
          ]
        : [
            Colors.white.withValues(alpha: 0.45),
            Colors.white.withValues(alpha: 0.10),
          ];
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        Offset(0, size.height),
        rimColors,
      );
    canvas.drawRRect(rrect.deflate(0.5), rimPaint);
  }

  void paintLens(
    Canvas canvas,
    Size size,
    MiuixBackdrop backdrop, {
    required Offset lensGlobalTopLeft,
    required double progress,
    required double radius,
  }) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final shader = _lensShader;
    final snapshot = backdrop.snapshot;
    final origin = backdrop.globalOffset;
    if (progress <= 0.001) return;

    canvas.save();
    canvas.clipRRect(rrect);
    if (shader != null && snapshot != null && origin != null) {
      shader
        ..setFloat(0, snapshot.width.toDouble())
        ..setFloat(1, snapshot.height.toDouble())
        ..setFloat(2, size.width)
        ..setFloat(3, size.height)
        ..setFloat(4, lensGlobalTopLeft.dx - origin.dx)
        ..setFloat(5, lensGlobalTopLeft.dy - origin.dy)
        ..setFloat(6, backdrop.pixelRatio)
        ..setFloat(7, radius)
        ..setFloat(8, radius)
        ..setFloat(9, radius)
        ..setFloat(10, radius)
        ..setFloat(11, 10.0 * progress)
        ..setFloat(12, -14.0 * progress)
        ..setFloat(13, 1.0)
        ..setFloat(14, 0.5)
        ..setImageSampler(0, snapshot);
      canvas.drawRect(rect, Paint()..shader = shader);
    }
    canvas.restore();
  }
}

class _BarGlassPainter extends CustomPainter {
  _BarGlassPainter({
    required this.renderer,
    required this.backdrop,
    required this.barGlobalRect,
    required this.surfaceContainer,
    required this.baseColor,
    required this.isDark,
    required this.textureScale,
    required this.radius,
  }) : super(repaint: Listenable.merge([backdrop, renderer]));

  final _LensRenderer renderer;
  final MiuixBackdrop backdrop;
  final Rect barGlobalRect;
  final Color surfaceContainer;
  final Color baseColor;
  final bool isDark;
  final double textureScale;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    renderer.paintBar(
      canvas,
      size,
      backdrop,
      barGlobalRect: barGlobalRect,
      surfaceContainer: surfaceContainer,
      baseColor: baseColor,
      isDark: isDark,
      textureScale: textureScale,
      radius: radius,
    );
  }

  @override
  bool shouldRepaint(covariant _BarGlassPainter oldDelegate) {
    return oldDelegate.backdrop != backdrop ||
        oldDelegate.barGlobalRect != barGlobalRect ||
        oldDelegate.surfaceContainer != surfaceContainer ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.isDark != isDark ||
        oldDelegate.textureScale != textureScale ||
        oldDelegate.radius != radius ||
        oldDelegate.renderer != renderer;
  }
}

class _LensGlassPainter extends CustomPainter {
  _LensGlassPainter({
    required this.renderer,
    required this.backdrop,
    required this.lensGlobalTopLeft,
    required this.progress,
    required this.radius,
  }) : super(repaint: Listenable.merge([backdrop, renderer]));

  final _LensRenderer renderer;
  final MiuixBackdrop backdrop;
  final Offset lensGlobalTopLeft;
  final double progress;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    renderer.paintLens(
      canvas,
      size,
      backdrop,
      lensGlobalTopLeft: lensGlobalTopLeft,
      progress: progress,
      radius: radius,
    );
  }

  @override
  bool shouldRepaint(covariant _LensGlassPainter oldDelegate) {
    return oldDelegate.backdrop != backdrop ||
        oldDelegate.lensGlobalTopLeft != lensGlobalTopLeft ||
        oldDelegate.progress != progress ||
        oldDelegate.radius != radius ||
        oldDelegate.renderer != renderer;
  }
}

class _LensOverlayPainter extends CustomPainter {
  _LensOverlayPainter({required this.progress, required this.isDark});

  final double progress;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipRRect(rrect);
    final tint = isDark
        ? Colors.white.withValues(alpha: 0.10)
        : Colors.black.withValues(alpha: 0.10);
    canvas.drawRect(
      rect,
      Paint()..color = tint.withValues(alpha: tint.a * (1.0 - progress)),
    );
    canvas.drawRect(
      rect,
      Paint()..color = Colors.black.withValues(alpha: 0.03 * progress),
    );
    if (progress > 0.001) {
      final shadowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.min(12.0, size.shortestSide * 0.18) * progress
        ..color = Colors.black.withValues(alpha: 0.15 * progress)
        ..maskFilter = ui.MaskFilter.blur(
          ui.BlurStyle.normal,
          8.0 * progress,
        );
      canvas.drawRRect(rrect.deflate(1.0), shadowPaint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LensOverlayPainter oldDelegate) {
    return oldDelegate.progress != progress || oldDelegate.isDark != isDark;
  }
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter({required this.progress, required this.position});

  final double progress;
  final Offset position;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.03 * progress)
        ..blendMode = BlendMode.plus,
    );
    final radius = size.shortestSide * 1.2;
    final pos = Offset(
      position.dx.clamp(0.0, size.width).toDouble(),
      position.dy.clamp(0.0, size.height).toDouble(),
    );
    final shader = ui.Gradient.radial(
      pos,
      radius,
      [
        Colors.white.withValues(alpha: 0.06 * progress),
        Colors.white.withValues(alpha: 0.06 * progress),
        Colors.white.withValues(alpha: 0.0),
      ],
      [0.0, 0.5, 1.0],
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = shader
        ..blendMode = BlendMode.plus,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HighlightPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.position != position;
  }
}

/// 按 YunX（BakaSU FloatingBottomBar / IosLiquidGlassNavigationBar）移植的悬浮液态玻璃底栏。
class YunxLiquidBottomBar extends StatefulWidget {
  const YunxLiquidBottomBar({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onTabSelected,
    required this.backdrop,
  });

  final List<YunxLiquidTab> tabs;
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final MiuixBackdrop backdrop;

  @override
  State<YunxLiquidBottomBar> createState() => _YunxLiquidBottomBarState();
}

class _YunxLiquidBottomBarState extends State<YunxLiquidBottomBar>
    with TickerProviderStateMixin {
  late final _LensRenderer _renderer;

  late final AnimationController _valueCtrl;
  late final AnimationController _pressCtrl;
  late final AnimationController _scaleXCtrl;
  late final AnimationController _scaleYCtrl;
  late final AnimationController _offsetCtrl;
  late final AnimationController _highlightCtrl;

  int? _pointer;
  Offset _lastPointer = Offset.zero;
  Offset _highlightPos = Offset.zero;
  double _targetIndex = 0;
  double _slotWidth = 0;
  double _barWidth = 0;
  double _contentWidth = 0;

  static const double _barHeight = 64.0;
  static const double _innerPadding = 4.0;
  static const double _pressedScale = 78.0 / 56.0;

  @override
  void initState() {
    super.initState();
    _targetIndex = widget.selectedIndex.toDouble();
    _renderer = _LensRenderer()
      ..addListener(_onRendererChanged)
      ..load();

    _valueCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.selectedIndex.toDouble(),
    );
    _pressCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    _scaleXCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
    _scaleYCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
    _offsetCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    _highlightCtrl = AnimationController.unbounded(vsync: this, value: 0.0);

    for (final c in [
      _valueCtrl,
      _pressCtrl,
      _scaleXCtrl,
      _scaleYCtrl,
      _offsetCtrl,
      _highlightCtrl,
    ]) {
      c.addListener(_onTick);
    }
  }

  void _onTick() {
    if (mounted) setState(() {});
  }

  void _onRendererChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant YunxLiquidBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        _pointer == null) {
      _targetIndex = widget.selectedIndex.toDouble();
      _animateValue(_targetIndex);
    }
  }

  @override
  void dispose() {
    _renderer.removeListener(_onRendererChanged);
    _renderer.dispose();
    _valueCtrl.dispose();
    _pressCtrl.dispose();
    _scaleXCtrl.dispose();
    _scaleYCtrl.dispose();
    _offsetCtrl.dispose();
    _highlightCtrl.dispose();
    super.dispose();
  }

  void _animateSpring(
    AnimationController controller,
    double target,
    double stiffness,
    double dampingRatio,
  ) {
    final simulation = SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1.0,
        stiffness: stiffness,
        ratio: dampingRatio,
      ),
      controller.value,
      target,
      0.0,
    );
    controller.animateWith(simulation);
  }

  void _animateValue(double target) {
    _valueCtrl.stop();
    _animateSpring(_valueCtrl, target, 1000, 1.0);
  }

  void _press() {
    _animateSpring(_pressCtrl, 1.0, 1000, 1.0);
    _animateSpring(_scaleXCtrl, _pressedScale, 250, 0.6);
    _animateSpring(_scaleYCtrl, _pressedScale, 250, 0.7);
    _animateSpring(_highlightCtrl, 1.0, 300, 0.5);
  }

  void _releasePress() {
    _animateSpring(_pressCtrl, 0.0, 1000, 1.0);
    _animateSpring(_scaleXCtrl, 1.0, 250, 0.6);
    _animateSpring(_scaleYCtrl, 1.0, 250, 0.7);
    _animateSpring(_highlightCtrl, 0.0, 300, 0.5);
  }

  int _indexAt(double x, bool isRtl) {
    if (_slotWidth <= 0) return widget.selectedIndex;
    final logicalX = isRtl ? _barWidth - x : x;
    return ((logicalX - _innerPadding) / _slotWidth)
        .floor()
        .clamp(0, widget.tabs.length - 1)
        .toInt();
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _lastPointer = event.localPosition;
    _highlightPos = event.localPosition;
    _press();
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    _targetIndex = _indexAt(event.localPosition.dx, isRtl).toDouble();
    _animateValue(_targetIndex);
    _offsetCtrl.value = 0.0;
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_pointer != event.pointer) return;
    final local = event.localPosition;
    final dx = local.dx - _lastPointer.dx;
    _lastPointer = local;
    _highlightPos = local;
    if (_slotWidth <= 0 || dx == 0) return;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final delta = dx / _slotWidth * (isRtl ? -1 : 1);
    _targetIndex = (_targetIndex + delta)
        .clamp(0.0, (widget.tabs.length - 1).toDouble())
        .toDouble();
    _animateValue(_targetIndex);
    _offsetCtrl.value = _offsetCtrl.value + dx;
  }

  void _endDrag() {
    _pointer = null;
    final target = _targetIndex
        .round()
        .clamp(0, widget.tabs.length - 1)
        .toInt();
    if (target != widget.selectedIndex) {
      widget.onTabSelected(target);
    }
    _targetIndex = target.toDouble();
    _animateValue(_targetIndex);
    _animateSpring(_offsetCtrl, 0.0, 300, 1.0);
    Future.delayed(const Duration(milliseconds: 140), () {
      if (mounted && _pointer == null) _releasePress();
    });
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_pointer != event.pointer) return;
    _endDrag();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_pointer != event.pointer) return;
    _endDrag();
  }

  void _activateTab(int index) {
    if (index < 0 || index >= widget.tabs.length) return;
    if (index != widget.selectedIndex) {
      widget.onTabSelected(index);
    }
    _targetIndex = index.toDouble();
    _press();
    _animateValue(_targetIndex);
    Future.delayed(const Duration(milliseconds: 180), () {
      if (mounted) _releasePress();
    });
  }

  Widget _buildTabItem(
    BuildContext context,
    int index, {
    required bool selected,
    required Color color,
    required double scale,
  }) {
    final tab = widget.tabs[index];
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      onTap: () => _activateTab(index),
      child: ExcludeSemantics(
        child: Transform.scale(
          scale: scale,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? tab.activeIcon : tab.icon,
                size: 24,
                color: color,
              ),
              const SizedBox(height: 1),
              Text(
                tab.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  fontSize: 11,
                  height: 14 / 11,
                  color: color,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = MiuixTheme.of(context).colors;
    final isDark = theme.brightness == Brightness.dark;
    // 选中态用 MR 主题的 accent（日间蓝/夜间浅灰），其余用 onSurface，自动适配日夜间
    final accent = theme.colorScheme.secondary;
    final contentColor = theme.colorScheme.onSurface;
    final surfaceContainer = colors.surfaceContainer;
    final scaffoldColor = theme.scaffoldBackgroundColor;
    final baseColor =
        scaffoldColor == Colors.transparent ? colors.surface : scaffoldColor;

    final mq = MediaQuery.of(context);
    final screenSize = mq.size;
    final navBottom = mq.viewPadding.bottom;
    final floatingMargin = navBottom <= 16.0
        ? 16.0
        : (navBottom >= 28.0 ? navBottom : navBottom + 4.0);

    final value = _valueCtrl.value;
    final press = _pressCtrl.value;
    final scaleX = _scaleXCtrl.value;
    final scaleY = _scaleYCtrl.value;
    final pressHigh = _highlightCtrl.value;

    return Padding(
      padding: EdgeInsets.only(
        left: 32.0,
        right: 32.0,
        bottom: floatingMargin,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final barWidth = constraints.maxWidth;
          final barHeight = _barHeight;
          _barWidth = barWidth;
          _contentWidth = barWidth - _innerPadding * 2;
          _slotWidth = _contentWidth / widget.tabs.length;
          final barLeft = 32.0;
          final barTop =
              screenSize.height - floatingMargin - barHeight;
          final barGlobalRect =
              Rect.fromLTWH(barLeft, barTop, barWidth, barHeight);

          final fraction = barWidth <= 0
              ? 0.0
              : (_offsetCtrl.value / barWidth).clamp(-1.0, 1.0).toDouble();
          final rubber = 4.0 *
              (fraction == 0 ? 0.0 : fraction.sign) *
              Curves.easeOut.transform(fraction.abs());
          final indicatorOffset = value * _slotWidth + rubber;
          final indicatorLeft = _innerPadding + indicatorOffset;
          final barPressScale = 1.0 + (16.0 / math.max(barWidth, 1.0)) * press;
          final textureScale = MediaQuery.devicePixelRatioOf(context)
              .clamp(1.5, 2.0)
              .toDouble();

          final hiddenScale = 1.0 + 0.2 * press;

          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerCancel,
            child: SizedBox(
              height: barHeight,
              width: barWidth,
              child: Transform.scale(
                scale: barPressScale,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(barHeight / 2),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // 玻璃胶囊：模糊 + 提高饱和 + 边缘折射 + 表面着色 + 高光描边
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _BarGlassPainter(
                            renderer: _renderer,
                            backdrop: widget.backdrop,
                            barGlobalRect: barGlobalRect,
                            surfaceContainer: surfaceContainer,
                            baseColor: baseColor,
                            isDark: isDark,
                            textureScale: textureScale,
                            radius: barHeight / 2,
                          ),
                        ),
                      ),
                      // 按压时跟随手指的径向高光
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _HighlightPainter(
                              progress: pressHigh,
                              position: _highlightPos,
                            ),
                          ),
                        ),
                      ),
                      // 正常显示的 4 个 Tab 项
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.all(_innerPadding),
                          child: Row(
                            children: [
                              for (var i = 0; i < widget.tabs.length; i++)
                                Expanded(
                                  child: _buildTabItem(
                                    context,
                                    i,
                                    selected: i == widget.selectedIndex,
                                    color: i == widget.selectedIndex
                                        ? accent
                                        : contentColor,
                                    scale: 1.0,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      // 选中的液态透镜：跟手移动、按下放大、纵深折射 + 色散 + 内阴影
                      if (_slotWidth > 0)
                        Positioned(
                          left: indicatorLeft,
                          top: _innerPadding,
                          width: _slotWidth,
                          height: barHeight - _innerPadding * 2,
                          child: Transform(
                            alignment: Alignment.center,
                            transform: Matrix4.diagonal3Values(
                              scaleX,
                              scaleY,
                              1.0,
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                (barHeight - _innerPadding * 2) / 2,
                              ),
                              child: Stack(
                                clipBehavior: Clip.hardEdge,
                                children: [
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _LensGlassPainter(
                                        renderer: _renderer,
                                        backdrop: widget.backdrop,
                                        lensGlobalTopLeft: Offset(
                                          barLeft + indicatorLeft,
                                          barTop + _innerPadding,
                                        ),
                                        progress: press,
                                        radius:
                                            (barHeight - _innerPadding * 2) /
                                                2,
                                      ),
                                    ),
                                  ),
                                  // 被透镜采样并放大的强调色副本
                                  Positioned(
                                    left: -indicatorOffset,
                                    top: 0,
                                    width: _contentWidth,
                                    height:
                                        barHeight - _innerPadding * 2,
                                    child: Row(
                                      children: [
                                        for (var i = 0;
                                            i < widget.tabs.length;
                                            i++)
                                          Expanded(
                                            child: _buildTabItem(
                                              context,
                                              i,
                                              selected:
                                                  i == widget.selectedIndex,
                                              color: accent,
                                              scale: hiddenScale,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: IgnorePointer(
                                      child: CustomPaint(
                                        painter: _LensOverlayPainter(
                                          progress: press,
                                          isDark: isDark,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
