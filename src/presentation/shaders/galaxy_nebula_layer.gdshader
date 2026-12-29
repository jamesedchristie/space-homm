// High-quality galaxy map: one slice of the coloured regions between the worlds (nebulae, embers,
// living blooms, ice drifts, crystal shoals, storms, the sunlit reach). Slices stacked at different
// heights give the clouds depth and parallax as the camera turns. World-space textures painted by
// GalaxyBoard3D say what is where; colours are premultiplied by density so neighbouring regions
// melt into each other. The explored mask hides what you haven't charted.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D region_tex : filter_linear, repeat_disable;   // rgb main colour x density, a density
uniform sampler2D accent_tex : filter_linear, repeat_disable;   // rgb second colour x density
uniform sampler2D feature_tex : filter_linear, repeat_disable;  // r storm, g ember/dust, b glitter, a sunlight
uniform sampler2D explored_mask : filter_linear, repeat_disable;
uniform sampler2D explored_before : filter_linear, repeat_disable;
uniform float reveal = 1.0;  // 0..1: explored_before melting into explored_mask
uniform vec4 bounds = vec4(0.0, 0.0, 1.0, 1.0);
uniform float layer = 0.0;  // 0 bottom .. 1 top
uniform vec2 sun = vec2(0.0);
uniform float strength = 0.6;

varying vec3 world_pos;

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
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float t = TIME * 0.02;
	float off = layer * 17.3;
	float warp = fbm(p * 0.35 + off + t);
	float warp2 = fbm(p * 0.9 - off);
	vec2 q = p + (vec2(warp, warp2) - 0.5) * 1.5;
	vec2 uv = (q - bounds.xy) / bounds.zw;
	vec4 region = texture(region_tex, uv);
	vec3 accent = texture(accent_tex, uv).rgb;
	vec4 feature = texture(feature_tex, uv);
	vec2 here = (p - bounds.xy) / bounds.zw;
	float charted = mix(texture(explored_before, here).r, texture(explored_mask, here).r, reveal);
	float n = fbm(q * 0.8 + off - t * 1.5);
	float fine = fbm(q * 2.6 + off * 2.0 + t);
	// Billows where the noise piles up, thinner towards the top; the bottom slice keeps a base wash
	// so a region reads as one body of colour.
	float billow = smoothstep(0.32, 0.78, n - layer * 0.1);
	float thick = mix(0.16 + 0.84 * billow, billow, step(0.01, layer)) * (1.0 - layer * 0.45);
	vec3 col = mix(region.rgb, accent, smoothstep(0.34, 0.72, fine)) * thick;
	// Dark lanes carve the cloud into shapes.
	col *= 1.0 - 0.6 * smoothstep(0.5, 0.72, fbm(q * 1.5 + 31.0 + off));
	// Bright filaments.
	col += (region.rgb + accent + region.a * 0.12) * smoothstep(0.62, 0.9, fine * n * 1.75) * 0.65;
	// Sunlight is no cloud: only a faint haze is left of it here, the shafts come below.
	col *= 1.0 - 0.82 * feature.a;
	// Storms: a hard-edged churn, sheet lightning inside.
	float cellular = hash(floor(q * 0.9) + floor(TIME * 3.0));
	float flash = step(0.965, cellular) * fract(TIME * 3.0 + cellular * 7.0) * smoothstep(0.3, 0.7, n);
	col += vec3(0.65, 0.85, 1.0) * feature.r * (flash * 2.2 + smoothstep(0.47, 0.5, abs(fine - 0.5) + 0.46) * 0.25);
	// Embers glow from within.
	float coal = smoothstep(0.58, 0.8, fbm(q * 3.4 - vec2(t * 4.0, t * 2.0)));
	col += vec3(1.0, 0.5, 0.15) * feature.g * coal * (1.0 - layer * 0.6) * 0.8;
	// Ice and crystal glitter.
	vec2 cell = floor(p * 9.0);
	float spark = step(0.93, hash(cell + off)) * (0.5 + 0.5 * sin(TIME * (1.5 + 3.0 * hash(cell + 9.0)) + hash(cell) * 6.28));
	float dot_shape = 1.0 - smoothstep(0.0, 0.32, length(fract(p * 9.0) - 0.5));
	col += (accent * 1.4 + 0.35) * feature.b * spark * dot_shape * 1.6;
	// The sunlit reach: shafts of light turning slowly round the sun.
	vec2 to_sun = p - sun;
	float ray = noise(vec2(atan(to_sun.y, to_sun.x) * 9.0, t * 6.0 + off)) * noise(vec2(atan(to_sun.y, to_sun.x) * 23.0, 4.0 - t * 4.0));
	// (Light has no edge: its reach is read wide and unwarped, and it thins with distance.)
	float reach = 0.0;
	for (int i = 0; i < 6; i++) {
		float a = float(i) * 1.047;
		reach += texture(feature_tex, here + vec2(cos(a), sin(a)) * 1.1 / bounds.zw).a;
	}
	reach = smoothstep(0.0, 1.0, reach / 6.0);
	float thin = 1.0 / (1.0 + 0.05 * dot(to_sun, to_sun));
	col += vec3(1.0, 0.80, 0.42) * reach * thin * (0.08 + 1.5 * ray * ray + 0.35 * ray) * (1.0 - layer * 0.5);
	ALBEDO = col * strength * smoothstep(0.25, 0.85, charted + (n - 0.5) * 0.35);
}
