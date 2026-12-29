shader_type canvas_item;
// Red alert at the edges of the screen while a warband is close (GalaxyHud): `strength` 0..1.

uniform float strength = 0.0;
uniform vec4 tint : source_color = vec4(1.0, 0.16, 0.1, 1.0);

void fragment() {
	vec2 p = abs(UV - 0.5) * 2.0;
	float edge = max(pow(p.x, 9.0), pow(p.y, 7.0));
	edge = max(edge, pow(length(p) * 0.72, 7.0));
	float beat = 0.55 + 0.45 * sin(TIME * 3.4);
	float scan = 0.9 + 0.1 * sin(UV.y * 900.0);
	COLOR = vec4(tint.rgb, clamp(edge, 0.0, 1.0) * strength * beat * scan * 0.75);
}
