shader_type canvas_item;
// What passes between the land and the eye: slow cloud shadows over the vale, and
// the mist that swallows its northern and western edges.
render_mode unshaded;
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform vec3 tint = vec3(0.86, 0.91, 0.95);
uniform float clouds = 1.0;
varying vec2 wp;
void vertex() { wp = VERTEX; }
void fragment() {
	vec2 g = vec2(wp.x / 128.0 + wp.y / 64.0, wp.y / 64.0 - wp.x / 128.0);
	float n = texture(noise, g / 23.0 + vec2(TIME * 0.004, TIME * 0.0025)).r * 0.6 + texture(noise, g / 9.0 - vec2(TIME * 0.006, 0.0)).g * 0.4;
	float e = min(g.x, g.y) + (n - 0.5) * 9.0;
	float m = smoothstep(-49.5, -57.0, e);
	vec2 q = g / 96.0 + vec2(TIME * 0.0011, -TIME * 0.0007);
	float c = texture(noise, q).r * 0.65 + texture(noise, q * 3.1 + 0.4).g * 0.35;
	float s = smoothstep(0.54, 0.68, c) * 0.17 * clouds;
	float a = 1.0 - (1.0 - m) * (1.0 - s);
	vec3 col = mix(vec3(0.05, 0.07, 0.16), tint * (0.94 + 0.12 * n), a > 0.0 ? m / a : 0.0);
	COLOR = vec4(col, a);
}
