// The shaders of the solid scenery in the Hi-Res view, which are those at the end of Sources/AviatorApp/SceneryRenderer.swift put into
// WebGL's language, under the same names. A change there must be made here too. BBCGameKit's Web/painted/metal.js says how they are given
// their numbers.

export const depth = 'nearest is 1';

export const common = `
// Metal counts depth from 0 to 1, and WebGL from -1.
#ifdef METAL_DEPTH
vec4 placed(vec4 p) { return p; }
#else
vec4 placed(vec4 p) { return vec4(p.xy, 2. * p.z - p.w, p.w); }
#endif
vec3 linear(vec3 c) { return mix(pow((c + .055) / 1.055, vec3(2.4)), c / 12.92, vec3(lessThanEqual(c, vec3(.04045)))); }
vec3 coded(vec3 c) { return mix(1.055 * pow(c, vec3(1. / 2.4)) - .055, c * 12.92, vec3(lessThanEqual(c, vec3(.0031308)))); }
layout(std140) uniform B1 { mat4 view; vec4 eye, haze, sun, sky; };
`;

export const vertex = {
  sceneryVertex: { stride: 20, fields: [[3, 'FLOAT', 0], [2, 'UNSIGNED_SHORT', 12], [4, 'UNSIGNED_BYTE', 16]], code: `
layout(location = 0) in vec3 position; layout(location = 1) in vec2 at; layout(location = 2) in vec4 tint;
out vec3 p, colour; out vec2 place; out float cover; flat out int kind;
void main() {
  p = position;
  gl_Position = placed(view * vec4(p, 1));
  place = at / 65535.;
  kind = int(tint.a);
  colour = kind == 129 ? (tint.rgb - 128.) / 127. : linear(tint.rgb / 255.);        // which way it faces, on the Spitfire
  cover = kind > 0 && kind < 128 ? tint.a / 127. : 1.;        // hills fade into the grass at their feet
}` },
};

export const fragment = {
  sceneryFragment: `
uniform sampler2D T0;
in vec3 p, colour; in vec2 place; in float cover; flat in int kind;
out vec4 result;
void main() {
  vec3 stored = texture(T0, place).rgb;
  float away = distance(eye.xyz, p);
  float there = 1. - smoothstep(haze.y * .8, haze.y, away);
  if (kind == 128) { result = vec4(0, 0, 0, (1. - coded(stored).g) * .85 * there * exp(-away / haze.x)); return; }
  float clear = exp(-max(0., away - 1500.) / haze.x);
  vec3 c = kind == 0 ? stored : colour;
  if (kind == 129) {        // the Spitfire turns in the light, so its light is worked out here
    vec3 n = normalize(colour), halfway = normalize(sun.xyz + normalize(eye.xyz - p));
    float lit = .62 + .30 * dot(n, sky.xyz) + 1.10 * max(0., dot(n, sun.xyz));
    c = stored * lit + .10 * pow(max(0., dot(n, halfway)), 24.);
  }
  c = coded(mix(vec3(.29, .45, .31), c, clear));
  if (haze.z > 0.) {
    float grey = dot(c, vec3(.299, .587, .114));
    c = grey * (haze.z == 1. ? vec3(.18, 1, .28) : vec3(1, .72, .16));
  }
  there *= cover * sky.w;
  result = vec4(c * there, there);
}`,
};
