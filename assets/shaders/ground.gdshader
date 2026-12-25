shader_type canvas_item;
// The whole vale in one quad: blended ground textures, roads grown from the road
// network, an animated sea and river with cut banks, seasons, and the build grid.
render_mode blend_disabled;

uniform sampler2DArray ground : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D terrain : repeat_disable, filter_linear;   // R shore, G sand, B forest/rock, A meadow
uniform sampler2D noise : repeat_enable, filter_linear_mipmap;
uniform sampler2D cells : repeat_disable, filter_nearest;    // R surface, G wear, B build flag, A near-road
uniform vec3 grass_tint = vec3(1.0);
uniform float snow = 0.0;
uniform float leaves = 0.0;
uniform float grid = 0.0;
uniform float wet = 0.0;
const vec2 ORIGIN = vec2(-60.0);
const float SIZE = 120.0;
varying vec2 wp;

void vertex() { wp = VERTEX; }

vec2 to_grid(vec2 p) { return vec2(p.x / 128.0 + p.y / 64.0, p.y / 64.0 - p.x / 128.0); }
float shore(vec2 g) { return (0.5 - texture(terrain, (g - ORIGIN) / SIZE).r) * 12.0; }
float seg(vec2 p, vec2 a, vec2 b) { vec2 d = b - a; return length(p - a - d * clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0)); }
vec4 cell(ivec2 c) { return (c.x < 0 || c.y < 0 || c.x > 119 || c.y > 119) ? vec4(0.0) : texelFetch(cells, c, 0); }

void fragment() {
	vec2 g = to_grid(wp);
	vec2 uv = wp / vec2(1024.0, 512.0);
	vec4 n = texture(noise, g / 15.0);
	vec4 nf = texture(noise, g / 4.7);
	vec4 nb = texture(noise, g / 57.0 + 0.3);
	vec2 tg = g + (nf.rg - 0.5) * 0.5;
	vec4 t = texture(terrain, (tg - ORIGIN) / SIZE);
	float d = (0.5 - t.r) * 12.0;

	// ── living ground ──
	vec3 grass = texture(ground, vec3(uv, 0.0)).rgb;
	vec3 meadow = texture(ground, vec3(uv, 1.0)).rgb;
	vec3 forest = texture(ground, vec3(uv, 2.0)).rgb;
	vec3 dirt = texture(ground, vec3(uv, 3.0)).rgb;
	vec3 sandc = texture(ground, vec3(uv, 4.0)).rgb;
	vec3 rock = texture(ground, vec3(uv, 5.0)).rgb;
	vec3 snowc = texture(ground, vec3(uv, 8.0)).rgb;
	vec3 col = mix(grass, meadow, smoothstep(0.52, 0.72, t.a + (n.b - 0.5) * 0.7) * (1.0 - snow));
	col *= grass_tint;
	col *= 0.86 + 0.34 * nb.r;                                            // broad light and shade
	col = mix(col, col * vec3(1.16, 1.03, 0.72), smoothstep(0.45, 0.8, nb.g) * 0.7);   // sun-dried patches
	col = mix(col, col * vec3(0.80, 0.96, 0.92), smoothstep(0.5, 0.85, nb.b) * 0.6);   // cool, lush patches
	col = mix(vec3(dot(col, vec3(0.3, 0.59, 0.11))), col, 0.88) * 1.10 + vec3(0.012, 0.014, 0.004);
	float fo = smoothstep(0.55, 0.85, t.b + (n.g - 0.5) * 0.45);
	col = mix(col, forest * mix(vec3(1.0), grass_tint, 0.5), fo);
	float bare = smoothstep(0.7, 0.8, n.g * 0.6 + nf.b * 0.4);
	col = mix(col, dirt, bare * 0.55 * (1.0 - fo));
	col = mix(col, vec3(0.80, 0.42, 0.16) * (0.7 + 0.6 * nf.g), leaves * smoothstep(0.56, 0.74, nf.a * 0.55 + n.a * 0.45) * 0.65);
	float ro = smoothstep(0.46, 0.22, t.b - (n.r - 0.5) * 0.3);
	float sa = smoothstep(0.34, 0.60, t.g + (n.r - 0.5) * 0.4);
	col = mix(col, rock, ro);
	col = mix(col, sandc, sa);
	float river_bank = (1.0 - sa) * (1.0 - ro);
	col = mix(col, dirt * 0.86, smoothstep(0.42, 0.12, d + (nf.r - 0.5) * 0.35) * river_bank * 0.8);
	col *= mix(1.0, 0.74, smoothstep(0.55, 0.0, d + (n.r - 0.5) * 0.3) * sa);        // wet sand
	float sn = snow * smoothstep(0.18, 0.34, n.r * 0.5 + nf.r * 0.3 + 0.12);
	col = mix(col, snowc, sn * mix(1.0, 0.72, sa) * smoothstep(0.0, 0.35, d));

	// ── roads ──
	ivec2 c = ivec2(floor(g - ORIGIN));
	vec4 here = cell(c);
	if (here.a > 0.5) {
		vec2 p = fract(g) - 0.5;
		float r[9]; float w[9];
		for (int j = 0; j < 3; j++) for (int i = 0; i < 3; i++) { vec4 q = cell(c + ivec2(i - 1, j - 1)); r[j * 3 + i] = floor(q.r * 255.0 + 0.5); w[j * 3 + i] = q.g; }
		float dist = 9.0; float best = 9.0; float kind = 0.0;
		for (int j = 0; j < 3; j++) for (int i = 0; i < 3; i++) {
			int k = j * 3 + i; if (r[k] < 0.5) continue;
			vec2 a = vec2(float(i - 1), float(j - 1));
			float e = length(p - a);
			if (e < best) { best = e; kind = r[k]; }
			dist = min(dist, e);
			bool ea = i < 2 && r[k + 1] > 0.5; bool so = j < 2 && r[k + 3] > 0.5;
			if (ea) dist = min(dist, seg(p, a, a + vec2(1.0, 0.0)));
			if (so) dist = min(dist, seg(p, a, a + vec2(0.0, 1.0)));
			if (ea && so && r[k + 4] > 0.5) { vec2 b = abs(p - a - 0.5) - 0.5; dist = min(dist, max(b.x, b.y)); }
		}
		if (kind > 0.5 && kind < 4.5) {
			bool paved = kind > 1.5 && kind < 3.5;
			float width = paved ? 0.41 : 0.37;
			float rough = (nf.r - 0.5) * (paved ? 0.07 : 0.24) + (n.g - 0.5) * 0.08;
			float m = smoothstep(width + 0.03, width - 0.04, dist + rough);
			vec3 rc = dirt * 1.04;
			if (paved) rc = texture(ground, vec3(uv, kind < 2.5 ? 6.0 : 7.0)).rgb * 1.08;
			else rc *= mix(0.90, 1.12, smoothstep(0.05, 0.22, abs(dist - 0.17) + (nf.g - 0.5) * 0.12));   // wheel ruts
			rc = mix(rc, snowc * 0.96, snow * (paved ? 0.35 : 0.5) * smoothstep(0.10, 0.34, dist + (nf.b - 0.5) * 0.3));
			float lip = smoothstep(width - 0.13, width + 0.02, dist + rough);
			rc *= 1.0 - 0.28 * lip;
			col *= 1.0 - 0.24 * smoothstep(width + 0.13, width, dist + rough);        // the verge sits in soft shade
			col = mix(col, rc, m * smoothstep(0.0, 0.12, d));
		}
		// trodden grass
		vec2 f = p + 0.5; vec2 o = step(0.5, f); ivec2 b0 = ivec2(o);
		vec2 q2 = fract(f + 0.5); int bi = b0.y * 3 + b0.x;
		float wear = mix(mix(w[bi], w[bi + 1], q2.x), mix(w[bi + 3], w[bi + 4], q2.x), q2.y);
		col = mix(col, dirt * 0.98, smoothstep(0.18, 0.62, wear + (nf.r - 0.5) * 0.5) * 0.8 * (kind > 0.5 && dist < 0.4 ? 0.0 : 1.0) * smoothstep(0.02, 0.1, wear));
	}
	col *= 1.0 - wet * 0.22;

	// ── water ──
	float wd = -((0.5 - texture(terrain, (g + (n.rg - 0.5) * 0.25 - ORIGIN) / SIZE).r) * 12.0);
	if (wd > 0.0) {
		float tm = TIME;
		float h1 = texture(noise, g / 6.0 + vec2(tm * 0.018, tm * 0.011)).r;
		float h2 = texture(noise, g / 3.4 + vec2(-tm * 0.021, tm * 0.017)).g;
		float h = h1 + h2;
		float dep = wd + (h - 1.0) * 0.5;
		vec3 wc = mix(vec3(0.45, 0.80, 0.74), vec3(0.17, 0.60, 0.68), smoothstep(0.0, 1.3, dep));
		wc = mix(wc, vec3(0.09, 0.42, 0.57), smoothstep(1.0, 4.0, dep));
		wc = mix(wc, vec3(0.06, 0.31, 0.48), smoothstep(3.5, 6.0, dep));
		vec3 bed = mix(dirt * 0.8, sandc, clamp(sa + 0.3, 0.0, 1.0));
		wc = mix(bed * vec3(0.72, 0.95, 0.92), wc, smoothstep(-0.1, 0.75, wd));
		wc *= 0.92 + 0.20 * h1;
		float caust = pow(1.0 - abs(texture(noise, g / 2.1 + vec2(tm * 0.03, -tm * 0.02)).b * 2.0 - 1.0), 9.0) * pow(1.0 - abs(texture(noise, g / 2.6 - vec2(tm * 0.02, tm * 0.026)).r * 2.0 - 1.0), 5.0);
		wc += vec3(0.55, 0.65, 0.55) * caust * smoothstep(2.4, 0.1, wd) * 0.9;
		float gl = texture(noise, g / 1.9 + vec2(tm * 0.03, tm * 0.013)).a + texture(noise, g / 2.7 + vec2(-tm * 0.024, tm * 0.03)).b;
		float glint = smoothstep(1.34, 1.52, gl + (h - 1.0) * 0.45);
		wc += vec3(0.75, 0.85, 0.85) * glint * 0.20 * smoothstep(0.4, 1.5, wd);
		// surf rolling in, and a bright line where it meets the land
		float roll = sin(wd * 5.5 + tm * 1.15 + n.r * 7.0);
		float surf = smoothstep(0.80, 0.98, roll + (nf.g - 0.5) * 0.5) * smoothstep(1.5, 0.15, wd) * smoothstep(0.35, 0.6, nf.r + 0.18);
		float lace = smoothstep(0.13 + 0.05 * sin(tm * 1.1 + n.g * 9.0), 0.05, wd + (nf.b - 0.5) * 0.14);
		wc = mix(wc, vec3(0.95, 0.99, 0.98), clamp(surf * 0.55 * clamp(sa + ro + 0.15, 0.0, 1.0) + lace * 0.8, 0.0, 1.0));
		wc = mix(wc, vec3(0.80, 0.90, 0.96) * (0.9 + 0.15 * nf.r), snow * smoothstep(0.75, 0.25, wd + (n.b - 0.5) * 0.7) * 0.85);   // ice along the edge
		// a cut earth bank under any grassy edge above the water
		vec2 up = to_grid(wp - vec2(0.0, 17.0));
		float du = shore(up + (n.rg - 0.5) * 0.25);
		float sand_up = texture(terrain, (up - ORIGIN) / SIZE).g;
		float bank = step(0.0, du) * (1.0 - smoothstep(0.25, 0.5, sand_up));
		vec2 up2 = to_grid(wp - vec2(0.0, 6.0));
		float low = step(0.0, shore(up2 + (n.rg - 0.5) * 0.25));
		vec3 bc = mix(vec3(0.24, 0.16, 0.12), dirt * 0.78, low) * (0.8 + 0.5 * nf.r);
		wc = mix(wc * (1.0 - 0.35 * smoothstep(0.35, 0.0, wd) * (1.0 - sand_up)), bc, bank);
		col = mix(col, wc, smoothstep(0.0, 0.03, wd));
	}

	// ── the build grid ──
	if (grid > 0.0) {
		vec2 e = abs(fract(g) - 0.5);
		float ln = smoothstep(0.47, 0.495, max(e.x, e.y));
		float ok = here.b;
		if (ok > 0.75) col = mix(col, vec3(1.0, 0.98, 0.86), grid * (0.07 + ln * 0.42));
		else if (ok < 0.25 && wd <= 0.0) col = mix(col, vec3(0.32, 0.20, 0.22), grid * 0.30);
	}
	COLOR = vec4(col, 1.0);
}
