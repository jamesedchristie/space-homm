// Solid surfaces of the great wonders. style 0: the Listener (a black mirror whose golden iris always
// faces the viewer), 1: the Broken Crown's inner land (seas, green, lit towns), 2: old bone with a
// cold inner glow, 3: molten rock (cracks of light on a dark crust).
shader_type spatial;
render_mode cull_disabled;

uniform int style = 0;
uniform vec4 color : source_color = vec4(1.0, 0.85, 0.4, 1.0);
uniform vec4 accent : source_color = vec4(0.4, 0.9, 1.0, 1.0);
uniform float energy = 1.0;

varying vec3 local;

float hash3(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash3(i), hash3(i + vec3(1, 0, 0)), u.x), mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), u.x), u.y),
		mix(mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), u.x), mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), u.x), u.y), u.z);
}

float fbm(vec3 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise3(p);
		p = p * 2.07 + vec3(1.7, 9.2, 3.4);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	local = VERTEX;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	if (style == 0) {
		ALBEDO = vec3(0.012, 0.012, 0.02);
		METALLIC = 0.9;
		ROUGHNESS = 0.06;
		float r = sqrt(max(1.0 - facing * facing, 0.0));
		float iris = exp(-pow((r - 0.36) / 0.055, 2.0));
		float lash = exp(-pow((r - 0.24) / 0.10, 2.0)) * (0.4 + 0.6 * noise3(vec3(normalize(NORMAL.xy + 0.0001) * 9.0, TIME * 0.4)));
		float limb = pow(1.0 - facing, 3.0);
		EMISSION = (color.rgb * (iris * 2.4 + lash * 0.8) + accent.rgb * limb * 0.5) * energy * (0.8 + 0.2 * sin(TIME * 0.9));
	} else if (style == 1) {
		float land = fbm(local * 3.2);
		vec3 sea = vec3(0.05, 0.22, 0.42);
		vec3 ground = mix(vec3(0.16, 0.42, 0.18), vec3(0.62, 0.55, 0.36), smoothstep(0.55, 0.75, land));
		vec3 c = mix(sea, ground, smoothstep(0.46, 0.5, land));
		c = mix(c, vec3(0.95), smoothstep(0.55, 0.8, fbm(local * 5.0 + vec3(TIME * 0.02))) * 0.6);
		ALBEDO = c;
		ROUGHNESS = 0.7;
		float town = step(0.9, hash3(floor(local * 34.0))) * smoothstep(0.5, 0.56, land);
		EMISSION = c * 0.22 * energy + color.rgb * town * 1.6 * energy;
	} else if (style == 2) {
		float grain = fbm(local * 7.0);
		ALBEDO = mix(vec3(0.62, 0.58, 0.48), vec3(0.86, 0.83, 0.74), grain);
		ROUGHNESS = 0.75;
		EMISSION = accent.rgb * (pow(1.0 - facing, 2.5) * 0.55 + 0.05) * energy;
	} else {
		float crust = fbm(local * 4.0);
		float crack = 1.0 - smoothstep(0.0, 0.022, abs(crust - 0.5));
		ALBEDO = mix(vec3(0.10, 0.07, 0.06), vec3(0.26, 0.19, 0.16), crust);
		ROUGHNESS = 0.95;
		EMISSION = color.rgb * crack * (0.7 + 0.3 * sin(TIME * 0.8 + crust * 20.0)) * 2.0 * energy;
	}
}
