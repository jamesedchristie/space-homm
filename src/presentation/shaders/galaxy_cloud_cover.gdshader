// High-quality galaxy map: unexplored space as soft, dark, slowly drifting cloud cover
// (Civ's "fog of war" clouds), and a thin dark veil over charted space that
// is out of sensor range. One quad over the whole map reads a world-space
// mask (R = explored, G = visible now) so the cover's edge is soft and
// organic rather than hex-shaped.
shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D mask : filter_linear, repeat_disable;
// The mask before the last discovery melts into `mask` as `reveal` goes 0 -> 1.
uniform sampler2D mask_before : filter_linear, repeat_disable;
uniform float reveal = 1.0;
// What lies under the cover (rgb colour x density, blurred): a rumour of it shines through the clouds.
uniform sampler2D rumour_tex : filter_linear, repeat_disable;
uniform float rumour = 0.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
// x0, z0, width, depth of the mask in world units.
uniform vec4 bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 deep_color : source_color = vec4(0.045, 0.055, 0.095, 1.0);
uniform vec4 cloud_color : source_color = vec4(0.10, 0.12, 0.20, 1.0);
uniform vec4 crest_color : source_color = vec4(0.26, 0.31, 0.46, 1.0);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float drift = TIME * 0.0008;
	vec4 a = texture(noise_tex, p / 29.0 + vec2(drift, drift * 0.6));
	vec4 b = texture(noise_tex, p / 13.0 - vec2(drift * 1.7, 0.0));
	// Wobble the lookup so the cover's edge billows instead of following hexes.
	vec2 warp = vec2(a.r - 0.5, b.g - 0.5) * 0.7;
	vec2 uv = (p + warp - bounds.xy) / bounds.zw;
	vec4 m = mix(texture(mask_before, uv), texture(mask, uv), reveal);
	// Past the map's edge the cover thins out into open sky.
	vec2 outside = max(max(bounds.xy - p, p - (bounds.xy + bounds.zw)), vec2(0.0));
	float beyond = smoothstep(0.0, 9.0, length(outside));
	float cover = smoothstep(0.3, 0.7, 1.0 - m.r + (a.r - 0.5) * 0.4);
	// Cloud body: dark, a little lighter where it piles up, with broad light and shade across the bank.
	vec3 col = mix(deep_color.rgb, cloud_color.rgb, smoothstep(0.25, 0.8, a.r * 0.65 + b.r * 0.35)) * (0.7 + 0.6 * a.a);
	// It tells you there is something over there, not exactly what or where.
	col += texture(rumour_tex, (p + (a.ga - 0.5) * 6.0 - bounds.xy) / bounds.zw).rgb * 0.03 * rumour;
	// Its edge catches a little light, more while the cover is being pulled back.
	float rim = cover * (1.0 - cover) * 4.0;
	col += crest_color.rgb * rim * (0.22 + 2.2 * (1.0 - reveal));
	// Charted space out of sensor range: a light dark veil.
	float veil = m.r * (1.0 - m.g) * 0.38;
	ALBEDO = cover < 0.5 && veil > cover ? vec3(0.0, 0.004, 0.02) : col;
	ALPHA = clamp(max(cover * 0.97, veil), 0.0, 1.0) * (1.0 - beyond * 0.85);
}
