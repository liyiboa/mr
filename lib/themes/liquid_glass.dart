import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

/// 苹果 iOS 26 Liquid Glass 风格参数。
///
/// 相比 flutter_miuix 默认的 OS4 `puredThinGlass`：材质更通透（白色混色层更淡）、
/// 模糊更轻，配合折射更强的 `bionicMediumNormal` 风格（ior 4.0 / 高饱和 / 强边缘反射），
/// 内容从玻璃后面滚过时会有明显的透镜扭曲与镜面边缘高光。
class AppleLiquidGlass {
  AppleLiquidGlass._();

  static const _lightMaterial = MiuixGlassMaterial(
    blurRadius: 12,
    first: MiuixGlassColorLayer(
      Color(0x0F000000),
      MiuixGlassColorBlendMode.plusDarker,
    ),
    second: MiuixGlassColorLayer(
      Color(0x38FFFFFF),
      MiuixGlassColorBlendMode.softLight,
    ),
    third: MiuixGlassColorLayer(
      Color(0x1FFFFFFF),
      MiuixGlassColorBlendMode.hardLight,
    ),
  );

  static const _darkMaterial = MiuixGlassMaterial(
    blurRadius: 12,
    first: MiuixGlassColorLayer(
      Color(0x33000000),
      MiuixGlassColorBlendMode.plusDarker,
    ),
    second: MiuixGlassColorLayer(
      Color(0x24FFFFFF),
      MiuixGlassColorBlendMode.softLight,
    ),
    third: MiuixGlassColorLayer(
      Color(0x12FFFFFF),
      MiuixGlassColorBlendMode.hardLight,
    ),
  );

  static MiuixGlassMaterial material(bool dark) =>
      dark ? _darkMaterial : _lightMaterial;

  static MiuixGlassStyle style(bool dark) {
    final base = MiuixGlassStyles.bionicMediumNormal;
    if (!dark) return base;
    return base.copyWith(
      inner: base.inner.copyWith(
        tint: const Color(0xFF101010),
        tintStrength: 0.35,
        colorWhite: 0.08,
        colorMix: 0.6,
      ),
      blend: base.blend.copyWith(brightness: 0.04, darker: 0.22),
    );
  }
}
