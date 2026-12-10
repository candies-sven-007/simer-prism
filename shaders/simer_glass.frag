#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uRadius;
uniform vec4 uTint;
uniform float uIsDark;
uniform float uLens;
uniform float uIntensity;

out vec4 fragColor;

// Clean-room signed distance field for a rounded rectangle.
float roundedBoxSdf(vec2 p, vec2 halfExtents, float radius) {
  vec2 q = abs(p) - (halfExtents - vec2(radius));
  return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  vec2 halfSize = max(uSize * 0.5, vec2(1.0));
  vec2 p = pos - halfSize;
  float r = clamp(uRadius, 0.0, min(halfSize.x, halfSize.y));

  float sdf = roundedBoxSdf(p, halfSize, r);
  float mask = smoothstep(0.75, -0.75, sdf);
  if (mask <= 0.001) {
    fragColor = vec4(0.0);
    return;
  }

  // Numerical gradient for smooth bevel normal near the glass rim.
  const float eps = 1.0;
  float gx = roundedBoxSdf(p + vec2(eps, 0.0), halfSize, r) -
             roundedBoxSdf(p - vec2(eps, 0.0), halfSize, r);
  float gy = roundedBoxSdf(p + vec2(0.0, eps), halfSize, r) -
             roundedBoxSdf(p - vec2(0.0, eps), halfSize, r);
  vec2 normal = normalize(vec2(gx, gy) + vec2(1e-5));

  float edgeDist = max(-sdf, 0.0);
  float bevelWidth = mix(8.0, 14.0, uLens);
  float rimFactor = 1.0 - smoothstep(0.0, bevelWidth, edgeDist);
  float sharpEdge = 1.0 - smoothstep(0.0, 1.8, edgeDist);

  // Directional overhead key light + soft lower bounce light.
  vec2 keyLight = normalize(vec2(-0.35, -0.94));
  vec2 bounceLight = normalize(vec2(0.30, 0.95));
  float keySpec = pow(max(dot(normal, keyLight), 0.0), 2.4);
  float bounceSpec = pow(max(dot(normal, bounceLight), 0.0), 3.0);

  // Subtle top-to-bottom convex glass sheen.
  float vGrad = clamp(1.0 - (pos.y / max(uSize.y, 1.0)), 0.0, 1.0);
  float topSheen = smoothstep(0.35, 1.0, vGrad) * mix(0.08, 0.16, uLens);

  // Subtle chromatic rim dispersion along the beveled glass edge.
  float dispStrength = uIntensity * rimFactor * mix(0.06, 0.14, uLens);
  vec3 chromatic = vec3(
    max(normal.x, 0.0) * 0.85 + max(-normal.y, 0.0) * 0.35,
    0.45 * (keySpec + bounceSpec),
    max(-normal.x, 0.0) * 0.85 + max(normal.y, 0.0) * 0.45
  ) * dispStrength;

  // Adaptive light/dark glass veil & specular intensity.
  vec3 specColor = vec3(1.0);
  float rimSpecAmount =
      (sharpEdge * mix(0.42, 0.68, uLens) + rimFactor * keySpec * mix(0.24, 0.44, uLens) +
       rimFactor * bounceSpec * mix(0.10, 0.22, uLens)) *
      uIntensity * mix(1.0, 0.68, uIsDark);

  // Inner depth shadow along the bottom edge for lens separation.
  float bottomShadow = rimFactor * max(normal.y, 0.0) * mix(0.05, 0.12, uLens) * mix(0.65, 1.0, uIsDark);

  vec3 baseRgb = uTint.rgb;
  vec3 color = baseRgb + specColor * (topSheen * uIntensity + rimSpecAmount) + chromatic - vec3(bottomShadow);
  color = clamp(color, 0.0, 1.0);

  float alpha = clamp(
    uTint.a + (rimSpecAmount * 0.55) + (topSheen * 0.35 * uIntensity),
    0.0,
    0.96
  ) * mask;

  // Output premultiplied RGBA as required by Flutter RuntimeEffect.
  fragColor = vec4(color * alpha, alpha);
}
