// Living crystal (crystal shoals, the Singing Spire): dark glass with light travelling up inside it,
// bright facets and edges. INSTANCE_CUSTOM.x offsets the pulse per shard.
shader_type spatial;
render_mode cull_back;

uniform vec4 color : source_color = vec4(1.0, 0.4, 0.8, 1.0);
uniform vec4 accent : source_color = vec4(0.5, 0.95, 1.0, 1.0);
uniform float energy = 1.0;

varying float along;
varying float phase;

void vertex() {
	along = VERTEX.y;
	phase = INSTANCE_CUSTOM.x * 6.283;
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	float pulse = pow(0.5 + 0.5 * sin(along * 5.0 - TIME * 1.3 + phase), 6.0);
	vec3 body = mix(color.rgb, accent.rgb, clamp(along * 0.9 + 0.25, 0.0, 1.0));
	ALBEDO = body * body * 0.3;
	METALLIC = 0.35;
	ROUGHNESS = 0.12;
	SPECULAR = 0.8;
	EMISSION = (body * body * (0.3 + 0.8 * rim) + mix(body, vec3(1.0), 0.25) * pulse * 0.55) * energy;
}
