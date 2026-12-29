shader_type canvas_item;
// The band behind an alarm (AlarmBanner): a dark strip lit in `tint`, with hazard stripes running along
// its edges and a light sweeping through it.

uniform vec4 tint : source_color = vec4(1.0, 0.2, 0.12, 1.0);
uniform vec2 size = vec2(1600.0, 170.0);
uniform float age = 0.0;

void fragment() {
	vec2 px = UV * size;
	float ends = smoothstep(0.0, 0.16, UV.x) * smoothstep(1.0, 0.84, UV.x);
	vec3 col = mix(vec3(0.02, 0.012, 0.02), tint.rgb * 0.34, 0.35 + 0.35 * sin(UV.y * 3.14159));
	float a = 0.92 * ends;
	float border = step(px.y, 13.0) + step(size.y - 13.0, px.y);
	float stripe = step(0.5, fract((px.x + px.y * sign(size.y * 0.5 - px.y) + TIME * 60.0) / 34.0));
	col = mix(col, mix(vec3(0.03), tint.rgb, stripe), border);
	float sweep = exp(-pow((UV.x - fract(age * 0.55) * 1.5 + 0.25) * 7.0, 2.0));
	col += tint.rgb * sweep * 0.5 * (1.0 - border);
	col += tint.rgb * 0.05 * sin(px.y * 1.9) * (1.0 - border);
	COLOR = vec4(col, a);
}
