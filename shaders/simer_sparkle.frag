#version 460 core

#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec2 uOrigin;
uniform float uProgress;
uniform vec4 uColor;

out vec4 fragColor;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

void main() {
  vec2 pos = FlutterFragCoord().xy;
  vec2 safeSize = max(uSize, vec2(1.0));
  vec2 originPx = uOrigin * safeSize;

  float t = clamp(uProgress, 0.0, 1.0);
  float maxR = length(safeSize) * 0.82;
  float waveR = mix(8.0, maxR, 1.0 - pow(1.0 - t, 2.6));
  float dist = length(pos - originPx);

  // Expanding soft radial glow + subtle ring highlight.
  float coreGlow = exp(-pow(dist / max(waveR * 0.55, 1.0), 2.0)) * (1.0 - t);
  float ringBand = exp(-pow((dist - waveR) / max(safeSize.y * 0.22, 14.0), 2.0));

  // Fine subtle sparkle modulation.
  float grain = 0.85 + 0.30 * hash21(floor(pos * 0.5) + vec2(floor(t * 24.0)));

  float envelope = sin(t * 3.14159265) * (1.0 - 0.35 * t);
  float intensity = (coreGlow * 0.55 + ringBand * 0.65) * envelope * grain;
  float alpha = clamp(uColor.a * intensity, 0.0, 0.45);

  fragColor = vec4(uColor.rgb * alpha, alpha);
}
