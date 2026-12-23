shader_type spatial;
// The cabin from the driver's seat (pipeline/blender/build_cabin.py): no light
// of its own - the daylight coming through the windows is in the vertex colour.
render_mode unshaded, cull_back, shadows_disabled, ambient_light_disabled;

uniform vec3 albedo : source_color = vec3(0.2);
// The car's own inside: light trim (roof, pillars) above the window sill.
uniform vec3 above : source_color = vec3(0.0);
uniform float sill = 100.0;
// The rubber round the windows (COLOR.g = distance to the glass / 0.2 m).
uniform vec3 rubber : source_color = vec3(0.03);
uniform float rubber_width = 0.0;
uniform vec3 light : source_color = vec3(1.0);

varying float height;

void vertex() {
	height = VERTEX.y;
}

void fragment() {
	// A little shape from the facing, so flat panels do not merge.
	float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
	vec3 base = mix(albedo, above, smoothstep(sill - 0.004, sill + 0.004, height));
	base = mix(rubber, base, smoothstep(rubber_width - 0.002, rubber_width + 0.002, COLOR.g * 0.2 + 0.003));
	ALBEDO = base * light * (0.42 + 1.35 * COLOR.r) * (0.92 + 0.14 * up);
}
