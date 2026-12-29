// A shaft of light on a cone or tube (pulsar beams, comet tails, the Spire's song): bright down the
// middle, fading along its length (UV.y 0 = far end).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.6, 0.85, 1.0, 1.0);
uniform float energy = 1.0;
uniform float fade = 1.4;
uniform float ripple = 0.0;

void fragment() {
	float edge = pow(abs(dot(normalize(NORMAL), VIEW)), 1.8);
	float along = clamp(UV.y, 0.0, 1.0);
	float wave = 1.0 - ripple * (0.5 + 0.5 * sin(along * 38.0 + TIME * 7.0));
	ALBEDO = color.rgb * edge * pow(along, fade) * energy * wave;
}
