// Hyperlane between two systems: a soft glow round a thin bright core, faded out
// at both ends, with faint pulses of traffic running both ways along it.
// UV.x runs across the ribbon (0..1), UV.y along it in world units;
// UV2.x is the lane's length and UV2.y a per-lane phase so lanes don't pulse in step.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 glow_color : source_color = vec4(0.32, 0.58, 1.0, 1.0);
uniform vec4 core_color : source_color = vec4(0.78, 0.9, 1.0, 1.0);
uniform float glow = 0.16;
uniform float core = 0.5;
uniform float pulse = 0.55;
uniform float pulse_speed = 0.9;   // world units per second
uniform float pulse_spacing = 4.5; // world units between pulses

float train(float along, float phase) {
	float p = fract(along / pulse_spacing + phase);
	// A short bright head with a longer fading tail behind it.
	return smoothstep(0.0, 0.03, p) * (1.0 - smoothstep(0.03, 0.22, p));
}

void fragment() {
	float x = abs(UV.x * 2.0 - 1.0);
	float along = UV.y;
	float len = UV2.x;
	float ends = smoothstep(0.0, 0.9, along) * smoothstep(0.0, 0.9, len - along);
	float g = exp(-x * x * 5.0) * glow;
	float c = exp(-x * x * 70.0) * core;
	float travel = TIME * pulse_speed;
	float p = (train(along - travel, UV2.y) + train(len - along - travel, UV2.y + 0.5)) * exp(-x * x * 18.0) * pulse;
	ALBEDO = (glow_color.rgb * g + core_color.rgb * (c + p)) * ends;
	ALPHA = 1.0;
}
