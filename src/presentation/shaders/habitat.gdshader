// The skin of a space habitat: plating with rows of lit windows, a few of them blinking on and off.
// Works on any mesh: the pattern is laid out in the part's own space.
shader_type spatial;

uniform vec4 hull : source_color = vec4(0.62, 0.66, 0.74, 1.0);
uniform vec4 team : source_color = vec4(0.25, 0.7, 0.85, 1.0);
uniform vec4 window : source_color = vec4(1.0, 0.84, 0.55, 1.0);
/// Windows per unit of length.
uniform float density = 22.0;
/// 0..1 of the windows that are lit.
uniform float lit = 0.55;

varying vec3 local;
varying vec3 local_n;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5453);
}

void vertex() {
	local = VERTEX;
	local_n = NORMAL;
}

void fragment() {
	vec3 a = abs(local_n);
	vec2 p = a.y > max(a.x, a.z) ? local.xz : (a.x > a.z ? local.zy : local.xy);
	vec2 cell = floor(p * vec2(density, density * 1.6));
	vec2 f = fract(p * vec2(density, density * 1.6));
	float pane = step(0.25, f.x) * step(f.x, 0.75) * step(0.3, f.y) * step(f.y, 0.7);
	float n = hash(cell);
	float on = step(1.0 - lit, n) * (0.6 + 0.4 * step(0.12, fract(TIME * 0.06 + n * 17.0)));
	// Rows skip every third deck, so it reads as floors.
	pane *= step(0.5, mod(cell.y, 3.0));
	vec2 plate = floor(p * density * 0.22);
	vec3 base = hull.rgb * (0.72 + 0.28 * hash(plate));
	float stripe = step(0.93, hash(vec2(floor(local.y * 9.0), 3.0)));
	base = mix(base, team.rgb, 0.10 + 0.55 * stripe);
	// Fade the windows out when they get smaller than a pixel.
	float aa = clamp(1.4 - length(fwidth(p)) * density * 1.6, 0.0, 1.0);
	ALBEDO = mix(base, vec3(0.05), pane * aa * 0.7);
	METALLIC = 0.5;
	ROUGHNESS = 0.42;
	EMISSION = window.rgb * (pane * on * 1.5 * aa + (1.0 - aa) * lit * 0.12) + team.rgb * stripe * 0.35;
	RIM = 0.4;
	RIM_TINT = 0.5;
}
