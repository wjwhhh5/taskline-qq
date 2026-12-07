#version 320 es
#include <flutter/runtime_effect.glsl>

// Engine-populated automatically by Flutter Impeller ImageFilter.shader
uniform vec2 u_size;
uniform sampler2D u_texture;

// Screen-space physical pixel rect of THIS glass lens (float indices 2..5)
uniform vec4 u_rect;         // xy = top-left physical px, zw = width, height physical px
uniform float u_radius;      // index 6: physical px corner radius
uniform float u_bevel;       // index 7: physical px curved edge refraction width
uniform float u_strength;    // index 8: physical px Snell refraction displacement
uniform float u_is_dark;     // index 9: 0.0 light, 1.0 dark
uniform float u_dispersion;  // index 10: physical px RGB chromatic aberration split

out vec4 frag_color;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec2 toTexUv(vec2 screenPx) {
  return clamp(screenPx / max(u_size, vec2(1.0)), vec2(0.0005), vec2(0.9995));
}

vec3 sampleCrystal(vec2 screenPx, float softPx) {
  vec3 c = texture(u_texture, toTexUv(screenPx)).rgb;
  if (softPx <= 0.15) {
    return c;
  }
  vec3 s1 = texture(u_texture, toTexUv(screenPx + vec2(softPx, 0.0))).rgb;
  vec3 s2 = texture(u_texture, toTexUv(screenPx - vec2(softPx, 0.0))).rgb;
  vec3 s3 = texture(u_texture, toTexUv(screenPx + vec2(0.0, softPx))).rgb;
  vec3 s4 = texture(u_texture, toTexUv(screenPx - vec2(0.0, softPx))).rgb;
  return c * 0.56 + (s1 + s2 + s3 + s4) * 0.11;
}

void main() {
  vec2 fragPx = FlutterFragCoord().xy;

  // Local coordinates relative to THIS glass lens's exact live screen rect
  vec2 halfSize = max(u_rect.zw * 0.5, vec2(2.0));
  vec2 rectCenter = u_rect.xy + halfSize;
  vec2 p = fragPx - rectCenter;

  float minHalf = max(2.0, min(halfSize.x, halfSize.y));
  float r = clamp(u_radius, 2.0, minHalf);
  float bevel = clamp(u_bevel, 4.0, minHalf * 0.92);

  float sd = sdRoundedBox(p, halfSize, r);
  float edgeDist = max(0.0, -sd);

  // Outward normal of the curved rounded-rectangle lens edge
  vec2 grad = vec2(
    sdRoundedBox(p + vec2(1.25, 0.0), halfSize, r) - sdRoundedBox(p - vec2(1.25, 0.0), halfSize, r),
    sdRoundedBox(p + vec2(0.0, 1.25), halfSize, r) - sdRoundedBox(p - vec2(0.0, 1.25), halfSize, r)
  );
  float gLen = length(grad);
  vec2 n = gLen > 1e-4 ? (grad / gLen) : vec2(0.0, -1.0);

  // t = 1.0 at the curved outer edge, 0.0 across the crystal-clear interior
  float t = clamp(1.0 - edgeDist / bevel, 0.0, 1.0);
  float lensSlope = pow(t, 2.0);

  // Convex optical water-lens refraction: bends background rays inward around the curved rim
  vec2 refractPx = fragPx - n * (lensSlope * u_strength);
  float dispPx = pow(t, 1.7) * u_dispersion;

  // RGB chromatic prism dispersion along the curved glass rim (0 dispersion in center -> crystal sharp!)
  float softPx = mix(0.6, 1.8, t);
  float red   = sampleCrystal(refractPx - n * dispPx, softPx).r;
  float green = sampleCrystal(refractPx,              softPx).g;
  float blue  = sampleCrystal(refractPx + n * dispPx, softPx).b;
  vec3 col = vec3(red, green, blue);

  // Optical glass clarity & color vibrancy boost
  float luma = dot(col, vec3(0.299, 0.587, 0.114));
  col = mix(vec3(luma), col, u_is_dark > 0.5 ? 1.18 : 1.16);

  // Dual-corner Fresnel specular glints (incident top-left + total internal reflection bottom-right)
  vec2 lightDir = normalize(vec2(-0.70, -0.71));
  float rimBand = smoothstep(0.42, 1.0, t);
  float outerRim = smoothstep(0.84, 1.0, t);
  float specTopLeft = pow(max(dot(n, lightDir), 0.0), 2.0) * rimBand;
  float specBottomRight = pow(max(dot(n, -lightDir), 0.0), 2.4) * rimBand;
  float fresnel = pow(t, 3.4);

  // Curved glass wall thickness shadow right inside the bright outer rim
  float innerWall = smoothstep(0.22, 0.68, t) * (1.0 - smoothstep(0.68, 0.94, t));

  // Subtle glossy meniscus catchlight near top of the glass
  float localYNorm = clamp((fragPx.y - u_rect.y) / max(u_rect.w, 1.0), 0.0, 1.0);
  float topSheen = smoothstep(0.36, 0.0, localYNorm) * (1.0 - t * 0.35);

  if (u_is_dark > 0.5) {
    // Crystal smoked sapphire liquid glass — zero milky fog, sharp optical refraction rim
    col = mix(col, vec3(0.05, 0.10, 0.22), 0.12);
    col = mix(col, col * vec3(0.82, 0.88, 0.98), innerWall * 0.26);
    col += vec3(0.86, 0.95, 1.0) * (topSheen * 0.06);
    col += vec3(1.0) * (specTopLeft * 0.58 + specBottomRight * 0.36 + outerRim * 0.24);
    col += vec3(0.28, 0.82, 1.0) * (specBottomRight * 0.28 + fresnel * 0.10);
  } else {
    // Crystal-clear water droplet glass — near-zero white fog, crisp curved lens rim
    col = mix(col, vec3(1.0), 0.08);
    col = mix(col, col * vec3(0.88, 0.93, 0.99), innerWall * 0.34);
    col += vec3(1.0) * (topSheen * 0.14);
    col += vec3(1.0) * (specTopLeft * 0.82 + specBottomRight * 0.56 + outerRim * 0.36);
    col += vec3(0.22, 0.74, 0.98) * (specBottomRight * 0.20 + fresnel * 0.07);
  }

  frag_color = vec4(clamp(col, 0.0, 1.0), 1.0);
}
