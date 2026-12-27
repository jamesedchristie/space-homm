shader_type spatial;
// A point of interest on a deck (BattleBoard3D.set_markers): a soft patch of light on the floor of
// each cell, and a thin column of light that fades as it rises (`beam`).

render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 color : source_color = vec4(1.0);
uniform float beam = 0.0;

void fragment() {
	float a;
	if (beam > 0.5) {
		// A cylinder's side runs over the upper half of its UVs. Clamped: a negative base makes
		// pow() invalid, and the bloom would smear that over the screen.
		float down = clamp(UV.y * 2.0, 0.0, 1.0);
		float up = 1.0 - down;
		// Soft at the rim, so it reads as light and not as a tube.
		float facing = abs(dot(normalize(NORMAL), VIEW));
		a = down * down * 0.3 * facing * facing * (0.85 + 0.15 * sin(TIME * 2.0 - up * 7.0));
	} else {
		vec2 p = abs(UV - 0.5) * 2.0;
		float d = max(p.x, p.y);
		// Corner brackets, and a glow that breathes.
		float edge = smoothstep(0.80, 0.84, d) * (1.0 - smoothstep(0.90, 0.94, d)) * step(0.5, min(p.x, p.y));
		a = edge * 0.9 + (1.0 - smoothstep(0.0, 0.95, length(p))) * (0.17 + 0.05 * sin(TIME * 2.0));
	}
	ALBEDO = color.rgb * a;
	ALPHA = 1.0;
}
