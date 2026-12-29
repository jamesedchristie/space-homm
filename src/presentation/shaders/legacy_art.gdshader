shader_type canvas_item;
// The living emblem on a legacy card (LegacyCard): a deep-space backdrop and a glowing motif drawn
// from distance fields. `family` picks the motif: 0 commerce, 1 industry, 2 science, 3 people, 4 war,
// 5 frontier; `seed` varies it from card to card; `power` 0..1 is the hover glow; `rank` 0 common,
// 1 rare, 2 epic adds rays and sparks.

uniform int family = 2;
uniform vec4 tint : source_color = vec4(0.4, 0.8, 1.0, 1.0);
uniform float seed = 0.0;
uniform float power = 0.0;
uniform float rank = 0.0;
uniform vec2 aspect = vec2(1.3, 1.0);
uniform float dim = 0.0;  // a ship's picture lies on top: calmer motif

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7)) + seed) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + 7.1; a *= 0.5; }
	return v;
}
mat2 rot(float a) { return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))); }
float line(float d, float w) { return w / (abs(d) + w) ; }
float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a, ba = b - a;
	return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
}
float hexd(vec2 p) { p = abs(p); return max(p.x * 0.866 + p.y * 0.5, p.y); }

void fragment() {
	vec2 p = (UV - 0.5) * aspect * 2.0;
	float t = TIME * 0.5 + seed;
	float r = length(p), a = atan(p.y, p.x);
	vec3 c = tint.rgb;
	vec3 warm = mix(c, vec3(1.0, 0.95, 0.85), 0.55);

	// Backdrop: gas in the card's colour, stars, and rays for the rarer cards.
	float gas = fbm(p * 1.6 + vec2(t * 0.06, seed * 3.0));
	float gas2 = fbm(p * 3.1 - vec2(t * 0.05, seed));
	vec3 col = mix(vec3(0.012, 0.018, 0.04), c * 0.32, smoothstep(0.35, 0.85, gas) * (1.0 - r * 0.35));
	col += c.brg * 0.12 * smoothstep(0.5, 0.9, gas2);
	vec2 g = floor(UV * aspect * 42.0);
	float s = hash(g);
	vec2 sp = fract(UV * aspect * 42.0) - 0.5;
	col += vec3(0.9, 0.95, 1.0) * step(0.975, s) * smoothstep(0.22, 0.0, length(sp)) * (0.55 + 0.45 * sin(t * 4.0 + s * 90.0));
	float rays = pow(0.5 + 0.5 * sin(a * (9.0 + floor(mod(seed * 5.0, 5.0))) + t * 0.5), 5.0) + pow(0.5 + 0.5 * sin(a * 14.0 - t * 0.7), 8.0);
	col += warm * rays * smoothstep(1.5, 0.1, r) * (0.05 + 0.13 * rank);

	// The motif.
	float m = 0.0, fill = 0.0;
	if (family == 0) {
		// Coins circling a bright hub, joined by their trade routes.
		m += line(r - 0.6, 0.006) * 0.5;
		float n = 5.0 + floor(mod(seed * 3.0, 3.0));
		for (float i = 0.0; i < n; i++) {
			float an = i / n * TAU + t * 0.35;
			vec2 q = p - vec2(cos(an), sin(an)) * 0.6;
			q.x /= max(abs(cos(t * 0.9 + i)), 0.25);
			fill += smoothstep(0.125, 0.11, length(q)) * 0.55;
			m += line(length(q) - 0.12, 0.007) + line(length(q) - 0.075, 0.004) * 0.6;
			float bn = (i + 2.0) / n * TAU + t * 0.35;
			m += line(seg(p, vec2(cos(an), sin(an)) * 0.6, vec2(cos(bn), sin(bn)) * 0.6), 0.0025) * 0.35;
		}
		m += line(r - 0.16, 0.012);
		fill += smoothstep(0.2, 0.0, r) * 1.2;
	} else if (family == 1) {
		// A toothed wheel turning in a hexagonal frame.
		vec2 q = rot(t * 0.25) * p;
		float teeth = 10.0 + 2.0 * floor(mod(seed * 7.0, 3.0));
		float ga = atan(q.y, q.x);
		float edge = 0.46 + 0.06 * smoothstep(-0.25, 0.25, sin(ga * teeth));
		m += line(r - edge, 0.008) + line(r - 0.2, 0.008);
		fill += smoothstep(edge, edge - 0.02, r) * smoothstep(0.2, 0.22, r) * 0.28;
		m += line(hexd(rot(0.52) * p) - 0.74, 0.007) + line(hexd(rot(0.52) * p) - 0.8, 0.003) * 0.5;
		vec2 k = rot(-t * 0.5) * p;
		for (float i = 0.0; i < 3.0; i++) { m += line(seg(rot(i * 2.094) * k, vec2(0.0), vec2(0.18, 0.0)), 0.006) * 0.8; }
	} else if (family == 2) {
		// Orbits about a nucleus, each with its running spark.
		float n = 3.0 + floor(mod(seed * 5.0, 2.0));
		for (float i = 0.0; i < n; i++) {
			vec2 q = rot(i * PI / n + seed) * p;
			float d = (length(q / vec2(0.72, 0.25)) - 1.0) * 0.25;
			m += line(d, 0.006) * 0.8;
			float an = t * (1.4 + i * 0.3) + i * 2.0;
			fill += smoothstep(0.06, 0.0, length(q - vec2(cos(an) * 0.72, sin(an) * 0.25))) * 1.6;
		}
		fill += smoothstep(0.17, 0.02, r) * 1.3;
		m += line(r - 0.13, 0.008) * 0.6;
	} else if (family == 3) {
		// A flower opening.
		float n = 3.0 + floor(mod(seed * 3.0, 3.0));
		for (float i = 0.0; i < 3.0; i++) {
			float open = 0.32 + i * 0.17 + 0.02 * sin(t * 1.4 + i);
			float petal = open * (0.62 + 0.38 * abs(cos((a + i * 0.35 + t * 0.07) * n)));
			m += line(r - petal, 0.007) * (1.0 - i * 0.2);
			fill += smoothstep(petal, petal - 0.3, r) * 0.13;
		}
		fill += smoothstep(0.11, 0.0, r) * 1.4;
	} else if (family == 4) {
		// Crossed blades before a shield.
		vec2 q = vec2(abs(p.x), p.y + 0.02);
		float shield = max(q.x - 0.5 + max(q.y, 0.0) * 0.62, max(-q.y - 0.5, q.y - 0.68 + q.x * 0.5));
		m += line(shield, 0.008) + line(shield + 0.07, 0.004) * 0.6;
		fill += smoothstep(0.0, -0.3, shield) * 0.22;
		for (float i = -1.0; i < 2.0; i += 2.0) {
			vec2 b = rot(i * (0.7 + 0.08 * sin(seed * 9.0))) * (p + vec2(0.0, 0.02));
			float blade = max(abs(b.x) - 0.045 * smoothstep(-0.95, -0.55, b.y), max(-b.y - 0.95, b.y - 0.42));
			m += line(blade, 0.006);
			fill += smoothstep(0.0, -0.03, blade) * 0.5;
			m += line(seg(b, vec2(-0.15, 0.42), vec2(0.15, 0.42)), 0.01);
		}
	} else {
		// A compass star over a dashed ring.
		float ring = line(r - 0.68, 0.006) * step(0.0, sin(a * 24.0 + t));
		m += ring + line(r - 0.36, 0.005) * 0.6;
		for (float i = 0.0; i < 8.0; i++) {
			vec2 q = rot(i * PI / 4.0 + sin(t * 0.3) * 0.12) * p;
			float len = mod(i, 2.0) < 0.5 ? 0.86 : 0.42;
			float spike = max(abs(q.y) - 0.085 * (1.0 - q.x / len), -q.x);
			spike = max(spike, q.x - len);
			m += line(spike, 0.005) * 0.6;
			fill += smoothstep(0.0, -0.05, spike) * (q.y > 0.0 ? 0.55 : 0.2);
		}
		fill += smoothstep(0.09, 0.0, r) * 1.4;
	}
	float strength = (0.62 + 0.38 * power) * mix(1.0, 0.35, dim);
	col += c * m * strength + warm * fill * strength * 0.8;
	col += c * exp(-r * 2.6) * (0.25 + 0.35 * power + 0.12 * rank);

	// Sparks rising on the rarest.
	if (rank > 1.5) {
		for (float i = 0.0; i < 9.0; i++) {
			float ph = fract(t * (0.09 + 0.02 * mod(i, 4.0)) + hash(vec2(i, 3.0)));
			vec2 q = p - vec2((hash(vec2(i, 1.0)) - 0.5) * 2.3 + 0.08 * sin(t * 2.0 + i), 1.05 - ph * 2.1);
			col += warm * smoothstep(0.03, 0.0, length(q)) * sin(ph * PI) * 1.3;
		}
	}
	col *= 1.0 - 0.45 * smoothstep(0.55, 1.5, r);
	COLOR = vec4(col, 1.0);
}
