// The galaxy map's backdrop (SectorMapView): dust lanes and a star field, the territory of each
// power as a soft wash with a bright border, and the glowing suns of the systems you know of.
shader_type canvas_item;

const int MAX_SYSTEMS = 16;
const int MAX_OWNERS = 8;

uniform vec2 size_px = vec2(1200.0, 700.0);
uniform float seed = 3.0;
uniform int system_count = 0;
uniform vec4 suns[MAX_SYSTEMS];        // xy: position (px), z: radius (px), w: brightness
uniform vec4 sun_colors[MAX_SYSTEMS];
uniform int claim_count = 0;
uniform vec4 claims[MAX_SYSTEMS];      // xy: position (px), z: reach (px), w: owner index
uniform vec4 owner_colors[MAX_OWNERS];

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 7.31) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(5.3, 1.9);
		a *= 0.5;
	}
	return v;
}

float stars(vec2 px, float cell_px, float threshold) {
	vec2 sp = px / cell_px;
	vec2 cell = floor(sp);
	float h = hash(cell);
	if (h < threshold) {
		return 0.0;
	}
	vec2 off = (vec2(hash(cell + 1.3), hash(cell + 7.9)) - 0.5) * 0.6;
	float bright = 0.35 + 0.65 * hash(cell + 3.1);
	float twinkle = 0.75 + 0.25 * sin(TIME * (0.6 + h * 2.0) + h * 80.0);
	return smoothstep(1.3 / cell_px, 0.0, length(fract(sp) - 0.5 - off)) * bright * twinkle;
}

void fragment() {
	vec2 px = UV * size_px;
	vec2 uv = (px - size_px * 0.5) / size_px.y;

	// Dust, wound into loose arms around the middle of the map.
	float r = length(uv);
	float turn = 1.7 * log(r + 0.25);
	vec2 arm = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * uv;
	float warp = fbm(arm * 2.2 + seed);
	float dust = fbm(arm * vec2(3.0, 5.5) + warp * 1.5 + TIME * 0.004);
	float veil = fbm(uv * 3.2 - warp + seed * 2.0);
	vec3 col = vec3(0.010, 0.014, 0.032);
	col += vec3(0.085, 0.15, 0.36) * smoothstep(0.34, 0.80, dust) * (1.15 - 0.5 * r);
	col += vec3(0.24, 0.09, 0.30) * smoothstep(0.46, 0.90, veil) * 0.7;
	col += vec3(0.8, 0.88, 1.0) * (stars(px, 11.0, 0.965) * 0.55 + stars(px + 37.0, 34.0, 0.93));

	// Territory: overlapping fields per power, so neighbouring systems of one owner flow together.
	float field[MAX_OWNERS];
	for (int i = 0; i < MAX_OWNERS; i++) {
		field[i] = 0.0;
	}
	vec2 wobble = (vec2(noise(px / 46.0), noise(px / 46.0 + 19.0)) - 0.5) * 20.0;
	for (int i = 0; i < claim_count; i++) {
		float d = distance(px + wobble, claims[i].xy) / max(claims[i].z, 1.0);
		float f = max(0.0, 1.0 - d * d);
		field[int(claims[i].w)] += f * f;
	}
	float best = 0.0;
	float second = 0.0;
	int who = 0;
	for (int i = 0; i < MAX_OWNERS; i++) {
		if (field[i] > best) {
			second = best;
			best = field[i];
			who = i;
		} else if (field[i] > second) {
			second = field[i];
		}
	}
	float inside = min(best - 0.16, best - second);
	float line = 1.0 - smoothstep(0.0, 1.8, abs(inside) / max(fwidth(inside), 0.0001));
	if (best > 0.10) {
		vec3 oc = owner_colors[who].rgb;
		if (inside > 0.0) {
			float hatch = 0.5 + 0.5 * step(0.5, fract((px.x + px.y) / 9.0));
			col += oc * (0.055 + 0.20 * exp(-inside * 11.0)) * mix(0.82, 1.0, hatch);
		}
		col = mix(col, oc * 1.1, line * 0.75);
	}

	// The suns: a hot core, a halo and slowly turning rays.
	for (int i = 0; i < system_count; i++) {
		vec2 to = px - suns[i].xy;
		float sr = suns[i].z;
		float d = length(to);
		if (d > sr * 9.0) {
			continue;
		}
		float ang = atan(to.y, to.x);
		float fi = float(i) * 1.7;
		float rays = 0.72 + 0.28 * sin(ang * 6.0 + TIME * 0.25 + fi) * sin(ang * 11.0 - TIME * 0.17 + fi * 2.0);
		float falloff = 1.0 - smoothstep(sr * 3.0, sr * 9.0, d);
		float halo = (exp(-max(d - sr, 0.0) / (sr * 0.75)) * 0.75 * rays + 0.16 * sr / (d + sr * 0.5)) * falloff;
		vec3 sc = sun_colors[i].rgb;
		col += sc * halo * suns[i].w;
		float core = smoothstep(sr, sr - 1.8, d);
		float limb = sqrt(max(0.0, 1.0 - (d * d) / (sr * sr)));
		float grain = 0.9 + 0.2 * noise(to / sr * 5.0 + vec2(TIME * 0.12, fi));
		col = mix(col, mix(sc * 0.95, vec3(1.0, 0.98, 0.94), 0.25 + 0.6 * limb) * grain * suns[i].w, core);
	}

	// Darker towards the edges, so labels and the frame stay readable.
	col *= 1.0 - 0.35 * smoothstep(0.45, 1.05, length((UV - 0.5) * 1.6));
	COLOR = vec4(col, 1.0);
}
