#version 460 core
#include <flutter/runtime_effect.glsl>

// A full-turn picture (45 degrees above and below level) seen from its middle.
uniform vec2 uSize;
uniform float uFocal;
uniform vec3 uUp;
uniform vec3 uNorth;
uniform vec3 uEast;
uniform vec2 uTex;
uniform sampler2D uPlace;

out vec4 colour;

const float PI = 3.14159265;

vec3 at(vec2 p) {
  return texture(uPlace, vec2(fract((p.x + .5) / uTex.x), clamp((p.y + .5) / uTex.y, .5 / uTex.y, 1. - .5 / uTex.y))).rgb;
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec3 d = normalize(vec3((uSize.y * .5 - p.y) / uFocal, -(p.x - uSize.x * .5) / uFocal, -1.));
  float yaw = atan(dot(d, uEast), dot(d, uNorth));
  float elev = asin(clamp(dot(d, uUp), -1., 1.));
  vec2 q = vec2((yaw / (2. * PI) + .5) * uTex.x, (.5 - elev / (PI * .5)) * uTex.y) - .5;
  // smoothed here: not every phone does it when a picture is enlarged
  vec2 i = floor(q), f = q - i;
  vec3 c = mix(mix(at(i), at(i + vec2(1., 0.)), f.x), mix(at(i + vec2(0., 1.)), at(i + vec2(1., 1.)), f.x), f.y);
  // beyond the picture it fades into the dark
  float dark = 1. - clamp((abs(elev) * 180. / PI - 38.) / 14., 0., 1.);
  colour = vec4(c * dark, 1.);
}
