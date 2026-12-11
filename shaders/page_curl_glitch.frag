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
uniform sampler2D uA;
uniform sampler2D uB;

out vec4 fragColor;

const float PI = 3.14159265;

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
  return max(e.x, e.y);
}

vec4 over(vec4 top, vec4 under) { return top + under * (1.0 - top.a); }

vec4 paperColor(vec4 c) { return vec4(c.rgb + uBackground * (1.0 - c.a), 1.0); }

vec4 front(vec2 q) {
  vec4 c = texture(uA, uvOf(q));
  float gutter = uSpread * uLift * 0.12 * exp(-abs(q.x - uSpine) / (uSheet * 0.035));
  return paperColor(vec4(c.rgb * (1.0 - gutter), c.a));
}

vec4 back(vec2 q) {
  if (uSpread > 0.5) return paperColor(texture(uB, uvOf(vec2(uSize.x - q.x, q.y))));
  vec4 c = texture(uA, uvOf(q));
  return vec4(uPaper * (1.0 - 0.10 * (c.a - c.rgb)), 1.0);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  if (uMirror > 0.5) p.x = uSize.x - p.x;
  float d = dot(p - uFold, uNormal);
  bool stationary = uSpread > 0.5 && p.x < uSpine;
  vec4 base = stationary ? texture(uA, uvOf(p)) : texture(uB, uvOf(p));
  vec4 under = paperColor(base);
  vec4 color = under;
  float shadow = 0.0;
  float shadowMask = base.a;
  float edge = max(uSize.x * 0.02, 1.0);

  if (uRadius <= 0.0) {
    vec2 q = p - uNormal * (2.0 * d);
    if (d <= 0.0 && sheetDistance(q) <= 0.0) {
      color = over(back(q), under);
    } else if (d <= 0.0 && sheetDistance(p) <= 0.0) {
      color = over(front(p), under);
    }
  } else if (d > uRadius) {
    vec2 foot = p - uNormal * (d - uRadius);
    float ends = 1.0 - smoothstep(0.0, edge, sheetDistance(foot));
    shadow = 0.36 * uLift * ends * exp(-(d - uRadius) / (uRadius * 0.9));
  } else if (d > 0.0) {
    float phi = asin(d / uRadius);
    vec2 foot = p - uNormal * d;
    vec2 upper = foot + uNormal * (uRadius * (PI - phi));
    vec2 lower = foot + uNormal * (uRadius * phi);
    float turn = d / uRadius;
    if (sheetDistance(upper) <= 0.0) {
      vec4 c = back(upper);
      float glint = (turn - 0.78) / 0.16;
      float highlight = 0.035 * uLift * exp(-glint * glint);
      color = over(vec4(min(c.rgb * (1.0 - 0.24 * turn * turn) + uPaper * highlight, vec3(1.0)), c.a), under);
    } else if (sheetDistance(lower) <= 0.0) {
      vec4 c = front(lower);
      color = over(vec4(c.rgb * (1.0 - 0.30 * turn * turn), c.a), under);
    } else {
      shadow = 0.45 * uLift * (1.0 - smoothstep(0.0, edge * 2.0, sheetDistance(upper)));
    }
  } else {
    vec2 flap = p + uNormal * (PI * uRadius - 2.0 * d);
    float reach = sheetDistance(flap);
    if (reach <= 0.0) {
      vec4 c = back(flap);
      float near = 1.0 - smoothstep(0.0, uRadius * 2.0, -d);
      color = over(vec4(c.rgb * (1.0 - 0.08 * near), c.a), under);
    } else {
      if (sheetDistance(p) <= 0.0) {
        color = over(front(p), under);
        shadowMask = texture(uA, uvOf(p)).a;
      }
      shadow = 0.34 * uLift * (1.0 - smoothstep(0.0, edge * 1.6, reach));
    }
  }

  vec2 support = stationary ? vec2(uSize.x - p.x, p.y) : p;
  if (sheetDistance(support) > 0.0) shadowMask = 0.0;
  fragColor = vec4(color.rgb * (1.0 - shadow * shadowMask), color.a);
}
