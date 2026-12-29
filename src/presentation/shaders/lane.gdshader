// Traffic between a colony and the hexes round it: a faint thread with little lights running along
// it both ways. UV.x = distance along the lane, UV.y across; UV2.x 0..1 along, UV2.y how busy it is.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

varying vec4 tint;

void vertex() {
	tint = COLOR;
}

float bead(float x, float across, float lane) {
	float d = fract(x) - 0.5;
	float tail = smoothstep(-0.22, 0.06, d) * step(d, 0.06);
	float side = exp(-pow((across - lane) * 9.0, 2.0));
	return tail * side;
}

void fragment() {
	float busy = UV2.y;
	float ends = smoothstep(0.0, 0.18, UV2.x) * smoothstep(1.0, 0.82, UV2.x);
	float line = exp(-pow((UV.y - 0.5) * 7.0, 2.0)) * 0.16;
	float go = bead(UV.x * 1.5 - TIME * 0.42, UV.y, 0.34);
	float come = bead(-UV.x * 1.5 - TIME * 0.36 + 0.4, UV.y, 0.66);
	ALBEDO = tint.rgb * ends * (line * busy + (go + come) * (1.0 + 0.5 * busy));
}
