// High-quality galaxy map: what fills the space between the worlds (nebulae, embers, blooms, ice,
// crystal shoals, storms, sunlight) as one quiet wash of colour lying under the hexes, like the ground
// colours of a map. It also lays a dark plate over the sky beneath charted space, so ships, worlds and
// borders stand out. World-space textures painted by GalaxyBoard3D say what is where; colours are
// premultiplied by density so neighbouring regions melt into each other. Noise comes from a texture
// (tools/bake_noise.py): this covers the whole screen, so it has to be cheap.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D region_tex : filter_linear, repeat_disable;   // rgb main colour x density, a density
uniform sampler2D accent_tex : filter_linear, repeat_disable;   // rgb second colour x density
uniform sampler2D feature_tex : filter_linear, repeat_disable;  // r storm, g ember
uniform sampler2D explored_mask : filter_linear, repeat_disable;
uniform sampler2D explored_before : filter_linear, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float reveal = 1.0;  // 0..1: explored_before melting into explored_mask
uniform vec4 bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 sun = vec3(0.0, 0.0, 6.0);  // x, z, how far its light reaches
uniform float strength = 0.2;
uniform float plate = 0.8;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float t = TIME * 0.0015;
	vec4 broad = texture(noise_tex, p / 30.0 + vec2(t, -t * 0.6));
	vec2 q = p + (broad.rg - 0.5) * 1.3;
	vec4 grain = texture(noise_tex, q / 17.0 - vec2(t * 1.4, t * 0.5));
	vec2 uv = (q - bounds.xy) / bounds.zw;
	vec4 region = texture(region_tex, uv);
	vec3 accent = texture(accent_tex, uv).rgb;
	vec4 feature = texture(feature_tex, uv);
	vec2 here = (p - bounds.xy) / bounds.zw;
	float charted = mix(texture(explored_before, here).r, texture(explored_mask, here).r, reveal);
	// One body of colour with soft billows in it; its second colour only shows in the thick of them.
	float billow = smoothstep(0.25, 0.8, grain.r);
	vec3 col = mix(region.rgb, accent, 0.45 * smoothstep(0.5, 0.85, grain.g)) * (0.5 + 0.7 * billow);
	// A touch of what the region is: streaks in a storm, coals in embers.
	col *= 1.0 - 0.35 * feature.r * smoothstep(0.45, 0.6, abs(grain.b - 0.5) + 0.42);
	col += vec3(0.8, 0.28, 0.06) * feature.g * smoothstep(0.62, 0.85, grain.b) * 0.5;
	// Less colour than the things that matter: a third of the way to grey.
	col = mix(col, vec3(dot(col, vec3(0.3, 0.55, 0.15))), 0.3);
	// Sunlight is no cloud: a warm glow that thins with distance.
	float glow = 1.0 - smoothstep(0.0, sun.z, distance(p, sun.xy));
	col += vec3(1.0, 0.70, 0.34) * glow * glow * 0.9;
	float shown = smoothstep(0.25, 0.85, charted + (broad.r - 0.5) * 0.35);
	ALPHA = plate * shown;
	ALBEDO = vec3(0.006, 0.008, 0.016) + col * strength / plate;
}
