shader_type canvas_item;
// The way down in a delve (DelveView): a tunnel drawn from polar coordinates, walls and all. `motif` picks
// the place: 0 a frozen city-ship, 1 clockwork, 2 singing crystal, 3 a hive, 4 a tomb of warships. `travel`
// moves the eye along it, `depth` 0..1 is how far down it is (darker walls, brighter heart), `alarm` 0..1
// turns it red and `heart` 0..1 opens the light at the end.

uniform int motif = 0;
uniform vec4 tint : source_color = vec4(0.5, 0.8, 1.0, 1.0);
uniform float travel = 0.0;
uniform float depth = 0.0;
uniform float alarm = 0.0;
uniform float heart = 0.0;
uniform float hush = 0.0;  // held breath: everything dims
uniform vec2 aspect = vec2(1.78, 1.0);
uniform vec2 sway = vec2(0.0);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
vec2 hash2(vec2 p) { return vec2(hash(p), hash(p + 17.3)); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 5; i++) { v += a * noise(p); p = p * 2.03 + 7.1; a *= 0.5; }
	return v;
}
float ridge(float x, float w) { return smoothstep(w, 0.0, min(fract(x), 1.0 - fract(x))); }

// Nearest and second nearest cell of a jittered grid that wraps every `wrap` cells round the shaft.
vec3 cells(vec2 p, float wrap, float jitter) {
	vec2 ip = floor(p), f = fract(p);
	float d1 = 9.0, d2 = 9.0, id = 0.0;
	for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
		vec2 g = vec2(float(x), float(y));
		vec2 c = ip + g;
		c.x = mod(c.x, wrap);
		vec2 o = 0.5 + (hash2(c) - 0.5) * jitter;
		float d = length(g + o - f);
		if (d < d1) { d2 = d1; d1 = d; id = hash(c + 3.7); } else if (d < d2) { d2 = d; }
	}
	return vec3(d1, d2 - d1, id);
}

void fragment() {
	vec2 p = (UV - 0.5) * aspect * 2.0 - sway * 0.12;
	float t = TIME;
	float a = atan(p.y, p.x);
	float r = length(p);
	// The shape of the shaft: a square corridor, a round bore, a jagged throat...
	if (motif == 0) { vec2 q = abs(p) * vec2(0.8, 1.05); r = pow(pow(q.x, 7.0) + pow(q.y, 7.0), 1.0 / 7.0); }
	if (motif == 2) { float k = floor(a / TAU * 7.0 + 0.5) / 7.0 * TAU; r *= cos(a - k) * 1.05; }
	if (motif == 3) { r *= 1.0 + 0.1 * sin(a * 3.0 + t * 0.4) + 0.05 * sin(a * 7.0 - t * 0.6); }
	if (motif == 4) { vec2 q = abs(p); r = max(max(q.y, q.x * 0.72), (q.x * 0.72 + q.y) * 0.74); }
	r = max(r, 0.002);
	float z = 0.55 / r + travel;
	float u = a / TAU;
	float near = smoothstep(0.02, 1.15, r);
	vec3 c = tint.rgb;
	vec3 cold = c * vec3(0.32, 0.36, 0.42);
	vec3 col = vec3(0.0);
	float lit = 0.0;  // light the walls give off

	if (motif == 0) {
		// Panels, frost creeping out of the joints, rows of windows still lit.
		vec2 g = vec2(u * 24.0, z * 3.0);
		float joint = max(ridge(g.x, 0.05), ridge(g.y, 0.06));
		float frost = fbm(vec2(u * 40.0, z * 5.0));
		float plate = 0.5 + 0.5 * hash(floor(g));
		col = mix(cold * 0.5 * plate, vec3(0.75, 0.9, 1.0) * 0.55, smoothstep(0.45, 0.8, frost));
		col *= 1.0 - joint * 0.7;
		vec2 w = vec2(fract(g.x * 0.5) - 0.5, fract(g.y * 0.5) - 0.5);
		float on = step(0.72, hash(floor(g * 0.5) + 5.0));
		float flick = 0.8 + 0.2 * sin(t * 9.0 + hash(floor(g * 0.5)) * 50.0) * step(0.93, hash(floor(g * 0.5) + 9.0));
		lit = on * smoothstep(0.24, 0.16, abs(w.x)) * smoothstep(0.3, 0.2, abs(w.y)) * flick;
		col += mix(vec3(1.0, 0.8, 0.5), c, 0.35) * lit * 1.3;
	} else if (motif == 1) {
		// Rings of teeth, every other one turning the other way.
		float k = floor(z * 1.6), f = fract(z * 1.6);
		float dir = mod(k, 2.0) * 2.0 - 1.0;
		float teeth = 14.0 + floor(hash(vec2(k, 1.0)) * 12.0);
		float an = u + dir * t * 0.02 * (0.6 + hash(vec2(k, 4.0))) + dir * travel * 0.05;
		float tooth = smoothstep(0.32, 0.26, abs(fract(an * teeth) - 0.5));
		float rim = smoothstep(0.0, 0.05, f) * smoothstep(0.62, 0.55, f);
		float cog = max(rim, tooth * smoothstep(0.0, 0.05, f) * smoothstep(0.9, 0.84, f));
		float brushed = 0.6 + 0.4 * noise(vec2(an * 300.0, f * 6.0));
		col = mix(vec3(0.03, 0.02, 0.02), c * 0.42 * brushed, cog);
		col += c * 0.8 * smoothstep(0.06, 0.0, abs(f - 0.6)) * cog;
		float spoke = smoothstep(0.03, 0.0, abs(fract(an * 6.0) - 0.5)) * rim;
		col *= 1.0 - spoke * 0.6;
		lit = step(0.8, hash(vec2(floor(an * teeth), k))) * smoothstep(0.12, 0.05, length(vec2(fract(an * teeth) - 0.5, (f - 0.3) * 1.6)));
		col += vec3(1.0, 0.7, 0.3) * lit * (1.0 + sin(t * 2.0 + k)) * 0.8;
	} else if (motif == 2) {
		// Facets that catch the light one after another, like a chord being played.
		vec3 v = cells(vec2(u * 14.0, z * 2.6), 14.0, 0.95);
		float chord = 0.5 + 0.5 * sin(t * 1.4 + v.z * 40.0 + z * 1.5);
		float facet = 0.25 + 0.75 * pow(chord, 3.0);
		vec3 hue = mix(c, c.gbr, v.z * 0.6);
		col = hue * facet * (0.55 - v.x * 0.35);
		col += vec3(1.0) * smoothstep(0.06, 0.0, v.y) * 0.5 * (0.4 + chord);
		col += hue * smoothstep(0.35, 0.0, v.x) * chord * 0.5;
		lit = chord * 0.3;
	} else if (motif == 3) {
		// Wax and amber: cells with something in them, breathing.
		vec3 v = cells(vec2(u * 16.0, z * 3.2), 16.0, 0.45);
		float breath = 0.5 + 0.5 * sin(t * 1.1 - z * 1.2);
		float wall = smoothstep(0.16, 0.02, v.y);
		col = mix(vec3(0.42, 0.24, 0.05) * (0.35 + 0.4 * breath), vec3(0.09, 0.07, 0.03) + c * 0.12, wall);
		float body = smoothstep(0.3, 0.12, length(vec2(v.x, 0.05)));
		float awake = step(0.86, v.z);
		col = mix(col, vec3(0.03, 0.03, 0.01), body * 0.75 * (1.0 - awake));
		lit = body * awake * (0.4 + 0.6 * breath);
		col += c * lit * 1.4;
		col += vec3(0.5, 0.35, 0.12) * pow(fbm(vec2(u * 30.0, z * 4.0 + t * 0.05)), 3.0) * 1.2;
	} else {
		// Ribs and rivets, cracks with fire behind them, and dead ships' lamps in rows.
		float rib = ridge(z * 1.4, 0.13);
		float crack = pow(1.0 - abs(fbm(vec2(u * 34.0, z * 4.0)) * 2.0 - 1.0), 9.0);
		col = vec3(0.07, 0.055, 0.055) * (0.6 + fbm(vec2(u * 60.0, z * 9.0)));
		col += vec3(0.16, 0.12, 0.11) * rib;
		col += mix(vec3(1.0, 0.25, 0.05), vec3(1.0, 0.75, 0.3), crack) * crack * (0.55 + 0.45 * sin(t * 1.7 + z * 2.0)) * (1.0 - rib);
		vec2 g = vec2(u * 20.0, z * 1.4);
		lit = smoothstep(0.1, 0.04, length((fract(g) - vec2(0.5, 0.5)) * vec2(1.0, 0.8))) * step(0.55, hash(floor(g)));
		col += vec3(1.0, 0.3, 0.2) * lit;
	}

	// Lamps of the party light what is near; the deeper, the less they reach.
	float lamp = pow(near, 1.25) * mix(1.25, 0.8, depth);
	col *= lamp;
	col += c * 0.05 * near;
	// The light at the end.
	float core = exp(-r * mix(9.0, 3.6, depth)) * (0.35 + 0.95 * depth);
	col += mix(c, vec3(1.0, 0.95, 0.85), 0.35) * core;
	float rays = pow(0.5 + 0.5 * sin(a * 11.0 + t * 0.35), 6.0) + pow(0.5 + 0.5 * sin(a * 17.0 - t * 0.5), 8.0);
	col += mix(c, vec3(1.0, 0.95, 0.8), 0.6) * heart * (exp(-r * 2.4) * 1.6 + rays * exp(-r * 1.5) * 0.7);
	// Dust drifting past the lamps.
	for (float i = 0.0; i < 3.0; i++) {
		vec2 g = vec2(u * (26.0 + i * 13.0), z * (2.0 + i) - t * (0.12 + i * 0.07));
		vec2 h = hash2(floor(g) + i * 31.0);
		col += c * smoothstep(0.07, 0.0, length((fract(g) - 0.2 - h * 0.6) * vec2(1.0, 0.7))) * step(0.82, h.x) * near * 0.7;
	}
	col *= 1.0 - hush * 0.82;
	col += c * hush * exp(-r * 6.0) * (0.45 + 0.4 * pow(max(sin(t * 6.3), 0.0), 6.0));
	float grey = dot(col, vec3(0.3, 0.5, 0.2));
	col = mix(col, vec3(1.0, 0.12, 0.06) * (grey * 1.25 + 0.04), alarm);
	// Room for the words: darker along the top, the bottom and the ladder's side.
	col *= 1.0 - 0.62 * smoothstep(0.24, 0.05, UV.y);
	col *= 1.0 - 0.62 * smoothstep(0.74, 0.92, UV.y);
	col *= 1.0 - 0.5 * smoothstep(0.24, 0.04, UV.x);
	vec2 v = UV * (1.0 - UV);
	col *= mix(0.45, 1.0, clamp(pow(v.x * v.y * 16.0, 0.35), 0.0, 1.0));
	COLOR = vec4(col, 1.0);
}
