shader_type canvas_item;
// A relic (DelveView, LegacyView): a jewel of folded light nobody could have built, turning in its case.
// `seed` decides its shape, so every relic looks like itself.

uniform vec4 tint : source_color = vec4(1.0, 0.8, 0.4, 1.0);
uniform float seed = 0.0;
uniform vec2 aspect = vec2(1.0, 1.0);

mat2 rot(float a) { return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))); }

float shape(vec3 p) {
	float kind = floor(mod(seed * 7.0, 4.0));
	float size = 0.62;
	float d;
	if (kind < 1.0) {
		p = abs(p);
		d = (p.x + p.y + p.z - size) * 0.577;  // octahedron
	} else if (kind < 2.0) {
		vec2 q = vec2(length(p.xz) - 0.44, p.y);
		q *= rot(atan(p.z, p.x) * 1.5);
		q = abs(q);
		d = max(q.x, q.y) - 0.13;  // a twisted square ring
	} else if (kind < 3.0) {
		p.xy *= rot(p.z * 2.2);
		p = abs(p);
		d = max(max(p.x, p.y) - 0.24, p.z - 0.62) * 0.7;  // a twisted column
	} else {
		d = length(p) - 0.42;
		d = max(d, -(length(abs(p) - vec3(0.3)) - 0.24));  // a sphere with bites taken out
	}
	return d - 0.02;
}

void fragment() {
	vec2 uv = (UV - 0.5) * 2.0 * aspect;
	vec3 c = tint.rgb;
	float t = TIME * 0.6 + seed;
	float r = length(uv);
	float a = atan(uv.y, uv.x);
	float rays = pow(0.5 + 0.5 * sin(a * 9.0 + t * 0.6), 6.0) + pow(0.5 + 0.5 * sin(a * 15.0 - t * 0.8), 8.0);
	vec3 col = c * (0.05 + 0.34 * exp(-r * 1.9)) + c * rays * exp(-r * 1.3) * 0.22;
	vec3 ro = vec3(uv * 0.02, -2.4), rd = normalize(vec3(uv * 0.42, 1.0));
	float z = 1.2, glow = 0.0;
	bool hit = false;
	vec3 p;
	for (int i = 0; i < 48; i++) {
		p = ro + rd * z;
		p.xz *= rot(t);
		p.yz *= rot(0.5 + 0.25 * sin(t * 0.7));
		float d = shape(p);
		glow += 0.012 / (0.02 + d * d * 26.0);
		if (d < 0.002) { hit = true; break; }
		z += d * 0.85;
		if (z > 4.5) break;
	}
	if (hit) {
		vec2 e = vec2(0.003, 0.0);
		vec3 n = normalize(vec3(shape(p + e.xyy) - shape(p - e.xyy), shape(p + e.yxy) - shape(p - e.yxy), shape(p + e.yyx) - shape(p - e.yyx)));
		float light = max(dot(n, normalize(vec3(0.5, 0.8, -0.6))), 0.0);
		float rim = pow(1.0 - abs(n.z), 2.0);
		float vein = pow(0.5 + 0.5 * sin(p.x * 22.0 + sin(p.y * 17.0 + t * 2.0) * 2.0 + p.z * 19.0), 14.0);
		col = c * (0.16 + 0.75 * light) + mix(c, vec3(1.0), 0.7) * (rim * 0.55 + pow(light, 24.0)) + vec3(1.0, 0.95, 0.85) * vein * 0.9;
	}
	col += c * glow * 0.16;
	COLOR = vec4(col, 1.0);
}
