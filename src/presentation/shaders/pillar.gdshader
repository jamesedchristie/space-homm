// The Cradle: a towering pillar of gas on a camera-facing quad, lit from inside by the suns forming
// in it.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.45, 0.75, 1.0);
uniform vec4 accent : source_color = vec4(0.35, 0.55, 1.0, 1.0);
uniform float energy = 1.0;
uniform float seed = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = p * 2.05 + vec2(3.1, 1.7);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	// Turns round the vertical only, so it stands up out of the map.
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - at;
	vec3 side = normalize(vec3(to_cam.z, 0.0, -to_cam.x) + vec3(0.0001, 0.0, 0.0));
	vec3 up = normalize(mix(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[1].xyz, 0.55));
	vec3 world = at + side * VERTEX.x * length(MODEL_MATRIX[0].xyz) + up * VERTEX.y * length(MODEL_MATRIX[1].xyz);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
}

void fragment() {
	vec2 p = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y);
	float t = TIME * 0.02;
	float n = fbm(p * vec2(1.6, 2.6) + seed + vec2(0.0, -t));
	float lean = (fbm(vec2(p.y * 1.7 + seed, 3.0)) - 0.5) * 0.7;
	float width = mix(0.62, 0.2, smoothstep(0.0, 0.95, p.y)) * (0.7 + 0.6 * n);
	float body = 1.0 - smoothstep(width * 0.35, width, abs(p.x - lean * p.y));
	body *= smoothstep(0.0, 0.22, p.y) * (1.0 - smoothstep(0.72, 0.98, p.y + (n - 0.5) * 0.35));
	float knots = fbm(p * vec2(4.0, 5.5) - seed);
	vec3 c = mix(accent.rgb, color.rgb, smoothstep(0.35, 0.65, knots + (p.x - lean * p.y) * 0.4));
	float edge = smoothstep(width, width * 0.6, abs(p.x - lean * p.y)) * smoothstep(width * 0.25, width * 0.75, abs(p.x - lean * p.y));
	ALBEDO = c * body * (0.18 + 0.75 * knots) * energy + mix(c, vec3(1.0), 0.45) * edge * body * knots * 1.4 * energy;
}
