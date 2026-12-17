#version 460 core
#include <flutter/runtime_effect.glsl>

// 移植自 YunX(本地) 的 miuix liquid Lens.kt（Kyant0/AndroidLiquidGlass / compose-miuix-ui）：
// 圆角矩形 SDF 边缘折射 + 可选纵深效应 + 色散（chromatic aberration）。
// 输入纹理：
//  - 主胶囊：已做高斯模糊(4dp)+饱和度(1.5) 的局部小纹理（uMapOffset 为局部 padding）
//  - 选中透镜：整屏内容快照（uMapOffset 为透镜左上角在快照中的逻辑偏移）
uniform vec2 uTextureSize;
uniform vec2 uSize;
uniform vec2 uMapOffset;
uniform float uScale;
uniform vec4 uRadii;
uniform float uRefractionHeight;
uniform float uRefractionAmount;
uniform float uDepthEffect;
uniform float uChromaticAberration;
uniform sampler2D uTexture;

out vec4 fragColor;

float radiusAt(vec2 p, vec4 r) {
  if (p.x >= 0.0) {
    return p.y <= 0.0 ? r.y : r.z;
  }
  return p.y <= 0.0 ? r.x : r.w;
}

float sdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
  vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
  float outside = length(max(cornerCoord, vec2(0.0))) - radius;
  float inside = min(max(cornerCoord.x, cornerCoord.y), 0.0);
  return outside + inside;
}

vec2 gradSdRoundedRect(vec2 coord, vec2 halfSize, float radius) {
  vec2 cornerCoord = abs(coord) - (halfSize - vec2(radius));
  if (cornerCoord.x >= 0.0 || cornerCoord.y >= 0.0) {
    vec2 m = max(cornerCoord, vec2(0.0));
    float len = length(m);
    return len > 0.00001 ? sign(coord) * (m / len) : vec2(0.0);
  } else {
    float gradX = step(cornerCoord.y, cornerCoord.x);
    return sign(coord) * vec2(gradX, 1.0 - gradX);
  }
}

float circleMap(float x) {
  return 1.0 - sqrt(max(0.0, 1.0 - x * x));
}

vec4 sampleContent(vec2 local) {
  vec2 px = (local + uMapOffset) * uScale;
  vec2 uv = clamp(px / uTextureSize, vec2(0.0), vec2(1.0));
  return texture(uTexture, uv);
}

void main() {
  vec2 coord = FlutterFragCoord().xy;
  vec2 halfSize = uSize * 0.5;
  if (uRefractionHeight <= 0.0001 || uRefractionAmount >= -0.0001) {
    fragColor = sampleContent(coord);
    return;
  }
  vec2 centered = coord - halfSize;
  float radius = min(radiusAt(centered, uRadii), min(halfSize.x, halfSize.y));
  float sd = sdRoundedRect(centered, halfSize, radius);
  if (-sd >= uRefractionHeight) {
    fragColor = sampleContent(coord);
    return;
  }
  sd = min(sd, 0.0);

  float d = circleMap(1.0 - (-sd) / uRefractionHeight) * uRefractionAmount;
  float gradRadius = min(radius * 1.5, min(halfSize.x, halfSize.y));
  vec2 depthDir = centered / max(length(centered), 0.00001);
  vec2 gradBase = gradSdRoundedRect(centered, halfSize, gradRadius);
  vec2 grad = gradBase + uDepthEffect * depthDir;
  float gradLen = length(grad);
  grad = gradLen > 0.00001 ? grad / gradLen : vec2(0.0);
  vec2 refracted = coord + d * grad;

  if (uChromaticAberration <= 0.0001) {
    fragColor = sampleContent(refracted);
    return;
  }

  float dispersion = uChromaticAberration *
      ((centered.x * centered.y) / max(halfSize.x * halfSize.y, 1.0));
  vec2 dispersed = d * grad * dispersion;
  vec4 color = vec4(0.0);

  vec4 red = sampleContent(refracted + dispersed);
  color.r += red.r / 3.5;
  color.a += red.a / 7.0;

  vec4 orange = sampleContent(refracted + dispersed * (2.0 / 3.0));
  color.r += orange.r / 3.5;
  color.g += orange.g / 7.0;
  color.a += orange.a / 7.0;

  vec4 yellow = sampleContent(refracted + dispersed * (1.0 / 3.0));
  color.r += yellow.r / 3.5;
  color.g += yellow.g / 3.5;
  color.a += yellow.a / 7.0;

  vec4 green = sampleContent(refracted);
  color.g += green.g / 3.5;
  color.a += green.a / 7.0;

  vec4 cyan = sampleContent(refracted - dispersed * (1.0 / 3.0));
  color.g += cyan.g / 3.5;
  color.b += cyan.b / 3.0;
  color.a += cyan.a / 7.0;

  vec4 blue = sampleContent(refracted - dispersed * (2.0 / 3.0));
  color.b += blue.b / 3.0;
  color.a += blue.a / 7.0;

  vec4 purple = sampleContent(refracted - dispersed);
  color.r += purple.r / 7.0;
  color.b += purple.b / 3.0;
  color.a += purple.a / 7.0;

  fragColor = color;
}
