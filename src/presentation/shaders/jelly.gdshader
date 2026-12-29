// Drifting living things (verdant blooms, the Lantern Shoal): soft luminous bells that bob and pulse.
// INSTANCE_CUSTOM: x phase, y colour mix, z how far it swims round its parent's middle.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.2, 0.9, 0.5, 1.0);
uniform vec4 accent : source_color = vec4(0.75, 1.0, 0.3, 1.0);
uniform float energy = 1.0;
uniform float swim = 0.0;  // radians a second round the middle

varying float phase;
varying float blend;
varying float bell;

void vertex() {
	phase = INSTANCE_CUSTOM.x * 6.283;
	blend = INSTANCE_CUSTOM.y;
	bell = VERTEX.y;
	float beat = sin(TIME * 1.6 + phase);
	VERTEX.xz *= 1.0 + 0.16 * beat;
	VERTEX.y *= 1.0 - 0.12 * beat;
	vec3 at = MODEL_MATRIX[3].xyz;
	vec4 world = MODEL_MATRIX * vec4(VERTEX, 1.0);
	world.y += sin(TIME * 0.7 + phase * 2.0) * 0.06;
	if (swim != 0.0) {
		float a = TIME * swim * (0.6 + 0.8 * INSTANCE_CUSTOM.z);
		vec3 middle = NODE_POSITION_WORLD;
		vec2 d = world.xz - middle.xz;
		world.xz = middle.xz + mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * d;
	}
	VERTEX = (inverse(MODEL_MATRIX) * world).xyz;
}

void fragment() {
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 1.6);
	vec3 c = mix(color.rgb, accent.rgb, blend);
	float glow = 0.75 + 0.25 * sin(TIME * 2.1 + phase);
	ALBEDO = c * (0.12 + 0.95 * rim) * glow * energy;
}
