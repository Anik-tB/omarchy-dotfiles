#version 440
// One-pass liquid glass: tinted body, top light, inner glow, and a one-pixel
// bevel lit from the upper left with a softer answering glint lower right.
// Edges come from a signed distance field, so any size stays crisp.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  float radius;
  float midStop;
  float glow;      // 0 = rim only (cards), 1 = full pane
  vec2 size;
  vec4 tint;
  vec4 sheen;
  vec4 rimTop;
  vec4 rimMid;
  vec4 rimBot;
};

float sdf(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}
// Colours arrive premultiplied from Qt.
vec4 over(vec4 a, vec4 b) { return a + b * (1.0 - a.a); }
float hash(vec2 p) { return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715)))); }

void main() {
  vec2 px = qt_TexCoord0 * size;
  vec2 p = px - size * 0.5;
  float r = min(radius, min(size.x, size.y) * 0.5);
  float d = sdf(p, size * 0.5, r);
  float mask = clamp(0.5 - d, 0.0, 1.0);
  float v = qt_TexCoord0.y;

  vec4 rim = v < midStop ? mix(rimTop, rimMid, v / max(midStop, 0.001))
                         : mix(rimMid, rimBot, (v - midStop) / max(1.0 - midStop, 0.001));
  float line = clamp(1.0 - abs(d + 0.5), 0.0, 1.0);
  vec4 c = vec4(0.0);

  if (glow > 0.0) {
    vec2 n = normalize(vec2(sdf(p + vec2(0.5, 0.0), size * 0.5, r) - sdf(p - vec2(0.5, 0.0), size * 0.5, r),
                            sdf(p + vec2(0.0, 0.5), size * 0.5, r) - sdf(p - vec2(0.0, 0.5), size * 0.5, r)) + 1e-5);
    float key = pow(max(dot(n, normalize(vec2(-0.55, -0.83))), 0.0), 5.0);
    float back = pow(max(dot(n, normalize(vec2(0.55, 0.83))), 0.0), 7.0);

    // Light falls off with real distance, so tall and short panes match.
    float top = exp(-px.y / 46.0);
    vec4 body = over(sheen * top, tint);
    float depth = max(-d, 0.0);
    float inner = exp(-depth / 5.0) * (0.10 + 0.55 * key + 0.30 * back);
    c = over(rimTop * inner * glow, body);
    rim = min(rim * (1.0 + 0.9 * key + 1.1 * back), vec4(1.0));
    // Below one 8-bit step: hides banding in the long gradients.
    c.rgb += (hash(gl_FragCoord.xy) - 0.5) / 255.0 * c.a;
  }
  c = over(rim * line, c);
  fragColor = c * mask * qt_Opacity;
}
