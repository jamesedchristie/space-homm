// The Maw's disc: gas winding into a black hole, faster and hotter towards the middle; the side
// spinning towards you burns brighter. On a flat quad (mode 0), or as the light bent over and
// under the hole on a camera-facing quad (mode 1).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 hot : source_color = vec4(1.0, 0.9, 0.7, 1.0);
uniform vec4 warm : source_color = vec4(1.0, 0.45, 0.12, 1.0);
uniform vec4 cool : source_color = vec4(0.5, 0.08, 0.2, 1.0);
uniform float inner = 0.24;
uniform float energy = 2.0;
uniform int mode = 0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p, float wrap) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 i1 = vec2(mod(i.x + 1.0, wrap), i.y);
	i.x = mod(i.x, wrap);
	return mix(mix(hash(i), hash(i1), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i1 + vec2(0.0, 1.0)), u.x), u.y);
}

void vertex() {
	if (mode == 1) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		float s = length(MODEL_MATRIX[0].xyz);
		MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(s, 0, 0, 0), vec4(0, s, 0, 0), vec4(0, 0, s, 0), vec4(0, 0, 0, 1));
	}
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	float a = atan(d.y, d.x) / 6.2831853 + 0.5;
	if (mode == 1) {
		// The photon ring, and the far side of the disc lifted over the top.
		float ring = exp(-pow((r - inner * 1.16) / 0.022, 2.0)) * 1.5;
		float arc = exp(-pow((r - inner * 1.42) / 0.085, 2.0)) * (0.25 + 0.75 * pow(abs(d.y) / max(r, 0.001), 1.5));
		float stir = 0.7 + 0.6 * noise(vec2(a * 14.0 + TIME * 0.6, r * 12.0), 14.0);
		ALBEDO = (hot.rgb * ring + mix(warm.rgb, hot.rgb, 0.45) * arc * stir) * energy * (1.0 - smoothstep(0.9, 1.0, r));
	} else {
		float x = clamp((r - inner) / (1.0 - inner), 0.0, 1.0);
		float spin = TIME * 0.35 / (0.25 + x);
		float streaks = noise(vec2((a + spin * 0.1 + x * 0.55) * 24.0, x * 9.0), 24.0) * 0.6
				+ noise(vec2((a + spin * 0.13 + x * 0.8) * 61.0, x * 22.0), 61.0) * 0.4;
		float body = smoothstep(0.0, 0.06, x) * pow(1.0 - x, 1.5) * (0.25 + 1.3 * streaks);
		vec3 col = mix(hot.rgb, warm.rgb, smoothstep(0.0, 0.32, x));
		col = mix(col, cool.rgb, smoothstep(0.35, 0.95, x));
		float doppler = 1.0 + 0.55 * sin(a * 6.2831853 + 0.6);
		ALBEDO = col * body * energy * doppler;
	}
}
