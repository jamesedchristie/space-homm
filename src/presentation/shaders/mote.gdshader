// A soft point of light on a camera-facing quad: young stars in a nebula, embers, spores, far lamps.
// INSTANCE_CUSTOM: x phase, y colour mix, z how fast it drifts.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(1.0);
uniform vec4 accent : source_color = vec4(1.0);
uniform float energy = 1.0;
uniform float twinkle = 0.35;
uniform float rays = 0.0;  // 0..1: a star's cross-shaped flare

varying float phase;
varying float blend;

void vertex() {
	phase = INSTANCE_CUSTOM.x * 6.283;
	blend = INSTANCE_CUSTOM.y;
	vec4 at = MODEL_MATRIX[3];
	at.y += sin(TIME * (0.3 + INSTANCE_CUSTOM.z) + phase) * 0.12 * INSTANCE_CUSTOM.z;
	at.x += cos(TIME * (0.2 + INSTANCE_CUSTOM.z) + phase * 1.7) * 0.12 * INSTANCE_CUSTOM.z;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], at);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(vec4(length(MODEL_MATRIX[0].xyz), 0, 0, 0), vec4(0, length(MODEL_MATRIX[1].xyz), 0, 0),
			vec4(0, 0, length(MODEL_MATRIX[2].xyz), 0), vec4(0, 0, 0, 1));
}

void fragment() {
	vec2 d = UV * 2.0 - 1.0;
	float r = length(d);
	float glow = exp(-r * 6.0) * (1.0 - smoothstep(0.8, 1.0, r));
	float core = exp(-r * 26.0) * 3.0;
	float flare = rays * (exp(-abs(d.x) * 30.0) * exp(-abs(d.y) * 5.0) + exp(-abs(d.y) * 30.0) * exp(-abs(d.x) * 5.0)) * (1.0 - smoothstep(0.7, 1.0, r));
	float wink = 1.0 - twinkle * (0.5 + 0.5 * sin(TIME * (1.0 + 2.0 * fract(phase)) + phase * 3.0));
	vec3 c = mix(color.rgb, accent.rgb, blend);
	ALBEDO = (c * (glow + flare) + mix(c, vec3(1.0), 0.6) * core) * energy * wink;
}
