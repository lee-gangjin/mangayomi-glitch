#version 460 core
#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uFold;
uniform vec2 uNormal;
uniform float uRadius;
uniform float uSpine;
uniform float uSheet;
uniform float uMirror;
uniform float uSpread;
uniform float uLift;
uniform vec3 uBackground;
uniform vec3 uPaper;
uniform vec4 uBounds;
uniform float uReverse;
uniform sampler2D uA;
uniform sampler2D uB;

out vec4 fragColor;

const float PI = 3.14159265;
const float SHOW_THROUGH = 0.10;
const float CURVE_SHADE = 0.38;
const float BACK_SHADE = 0.08;
const float SPINE_SHADE = 0.12;
const float SHADOW = 0.36;
const float SHADOW_EDGE = 0.04;
const float SHEEN = 0.07;

vec2 uvOf(vec2 q) {
  vec2 uv = q / uSize;
  if (uMirror > 0.5) uv.x = 1.0 - uv.x;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return uv;
}

float sheetDistance(vec2 q) {
  vec2 c = (uBounds.xy + uBounds.zw) * 0.5;
  vec2 e = abs(q - c) - (uBounds.zw - uBounds.xy) * 0.5;
  return length(max(e, 0.0)) + min(max(e.x, e.y), 0.0);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  if (uMirror > 0.5) p.x = uSize.x - p.x;
  float r = max(uRadius, 1e-4);
  float d = dot(p - uFold, uNormal);
  float edge = max(uSheet * SHADOW_EDGE, 1.0);

  float turn = clamp(d / r, 0.0, 1.0);
  float rise = r * (asin(turn) - turn);
  vec2 lower = p + uNormal * rise;
  vec2 upper = p + uNormal * (PI * r - 2.0 * d - rise);
  float over = sheetDistance(upper);
  bool back = d <= r && over <= 0.0;
  bool sheet = back || (d <= r && sheetDistance(lower) <= 0.0);
  float height = 1.0 - sqrt(1.0 - turn * turn);

  vec4 c;
  float light = 1.0;
  float sheen = 0.0;
  if (sheet) {
    float facing = back ? (d > 0.0 ? 1.0 : 1.0 - smoothstep(0.0, 2.0 * r, -d)) : height;
    sheen = uLift * SHEEN * facing;
    light -= uLift * CURVE_SHADE * height;
    if (back) {
      light -= uLift * BACK_SHADE * facing;
      vec4 ink = texture(uA, uvOf(upper));
      vec4 blank = vec4(mix(uPaper, ink.rgb + uPaper * (1.0 - ink.a), SHOW_THROUGH), 1.0);
      c = mix(blank, texture(uB, uvOf(vec2(uSize.x - upper.x, upper.y))), uReverse);
    } else {
      c = texture(uA, uvOf(lower));
      if (uSpread > 0.5) light *= 1.0 - uLift * SPINE_SHADE * exp(-abs(lower.x - uSpine) / (uSheet * 0.035));
    }
  } else {
    c = uSpread > 0.5 && p.x < uSpine ? texture(uA, uvOf(p)) : texture(uB, uvOf(p));
  }

  if (!back) {
    float shadow = SHADOW * (1.0 - smoothstep(0.0, edge, over));
    if (d > r) {
      vec2 foot = p - uNormal * (d - r);
      float fade = max(1.0 - (d - r) / (r * 2.5), 0.0);
      shadow = SHADOW * (1.0 - smoothstep(0.0, edge, sheetDistance(foot))) * fade * fade;
    } else if (!sheet) {
      shadow = max(shadow, SHADOW * (1.0 - smoothstep(0.0, edge, sheetDistance(p))) * height);
    }
    vec2 under = vec2(uSpread > 0.5 ? uSpine + abs(p.x - uSpine) : p.x, p.y);
    if (!sheet && sheetDistance(under) > 0.0) shadow = 0.0;
    light *= 1.0 - uLift * shadow;
  }
  vec3 lit = (c.rgb + uBackground * (1.0 - c.a)) * light;
  fragColor = vec4(lit + sheen * (1.0 - lit), 1.0);
}
