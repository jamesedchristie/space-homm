// Lightning between the clouds of an ion storm: a jagged arc on a camera-facing quad that is mostly
// dark and now and then cracks.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.7, 0.85, 1.0, 1.0);
uniform float seed = 0.0;

float hash(float p) {
	return fract(sin(p * 127.1 + seed * 3.7) * 43758.5453);
}

float jag(float x, float t) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		float c = floor(x);
		v += a * (mix(hash(c + t * 13.0), hash(c + 1.0 + t * 13.0), fract(x)) - 0.5);
		x = x * 2.1 + 7.0;
		a *= 0.55;
	}
	return v;
}

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}

void fragment() {
	float beat = floor(TIME * 1.3 + seed * 0.37);
	float on = step(0.7, hash(beat + 3.0));
	float in_beat = fract(TIME * 1.3 + seed * 0.37);
	float flash = on * (exp(-in_beat * 9.0) + 0.7 * exp(-abs(in_beat - 0.22) * 30.0));
	float y = (UV.y - 0.5) * 2.0 - jag(UV.x * 4.0, beat) * 1.1;
	float ends = smoothstep(0.0, 0.2, UV.x) * smoothstep(1.0, 0.8, UV.x);
	float line = exp(-abs(y) * 55.0) * 2.4 + exp(-abs(y) * 9.0) * 0.3;
	ALBEDO = color.rgb * line * ends * flash * 1.6;
}
